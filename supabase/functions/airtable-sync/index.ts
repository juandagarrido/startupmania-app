// Build step 3: Airtable Applications → portal. Two callers:
//
//   Signed-in user (Authorization: Bearer <their JWT>), from useMe() when their login has no
//   roles yet: looks up *their own* email in Airtable and onboards any applications on the spot,
//   so a new applicant has access seconds after applying. Throttled in SQL
//   (claim_airtable_lookup): no Airtable call for known applicants, at most one a minute per email.
//
//   pg_cron, nightly (x-sync-secret: SYNC_SECRET): every application, then any pending onboarding
//   emails through Resend (if organizers switched them on and RESEND_API_KEY / EMAIL_FROM are set).
//   Every nightly run is logged to portal_private.sync_runs (status in /admin); a failed one also
//   emails the real organizers (once a day). Failed sign-in lookups are logged too.
//
// Deployed with verify_jwt off (pg_cron has no JWT); user tokens are checked against Supabase
// Auth here. Mapping is all in SQL: each record goes to portal_private.sync_applicant() as-is,
// over the function's direct DB connection (portal_private isn't exposed through the Data API).
//
// Secrets: AIRTABLE_PAT (read-only on the base), SYNC_SECRET, RESEND_API_KEY, EMAIL_FROM,
// optional APP_URL. SUPABASE_DB_URL / SUPABASE_URL / SUPABASE_ANON_KEY are provided by Supabase.
// Airtable's free plan allows 1,000 API calls a month: the reconcile costs one call per 100
// applications, a sign-in lookup one call.
// Later (v2): the investor form's table gets looked up the same way.

import postgres from "npm:postgres@3.4.5";
import { onboardingEmail, syncAlertEmail } from "../../../src/lib/copy.ts";

const BASE_ID = Deno.env.get("AIRTABLE_BASE_ID") ?? "appYLepmTBjd39JSF";
const TABLE_ID = Deno.env.get("AIRTABLE_APPLICATIONS_TABLE_ID") ?? "tblkU3R3Cihaq2y9H";
const APP_URL = Deno.env.get("APP_URL") ?? "https://app.startupmania.org";
const EMAILS_PER_RUN = 50; // Resend free tier: 100/day

// Only what sync_applicant reads (keeps attachments and scoring formulas out of the payload).
const FIELDS = [
  "fldm8rCP9nxrArM9w",
  "fldKIeBxDFUK5Nu1T",
  "fldl4hLg3TTkDHTcv",
  "fldqfJCvfloLTnLzq",
  "fldeyqzPbv5eiaTTo",
  "fldIJMICTxvwc9NWS",
  "fldawhtwvqzetl0H4",
  "fldbhp82TmEDwMAXW",
  "fldKth432mIj9GXAC",
  "fld4HLkZ1GNeCNrBq",
  "fldjjx3atcBH1T9q5",
  "fldCijCmQR0qscHjV",
  "fldDoGZMlAFjHmW46",
  "fldr4ktROEq4KKh3Y",
  "fldWC8PdcjHdUPKcB",
  "fldsx9NbWMgcSRLfP",
];
// Formulas can't use field IDs: this is the name of fldl4hLg3TTkDHTcv. Rename both together.
const EMAIL_FIELD_NAME = "email";

type AirtableRecord = { id: string; createdTime: string; fields: Record<string, unknown> };

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "content-type": "application/json" },
  });
}

function secretMatches(given: string | null) {
  const expected = Deno.env.get("SYNC_SECRET") ?? "";
  if (!expected || !given || given.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= given.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

/** The signed-in user's confirmed email, or null if the token isn't a valid login. */
async function verifiedEmail(req: Request): Promise<string | null> {
  const authorization = req.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) return null;
  const res = await fetch(`${Deno.env.get("SUPABASE_URL")}/auth/v1/user`, {
    headers: {
      authorization,
      apikey: req.headers.get("apikey") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    },
  });
  if (!res.ok) return null;
  const user = (await res.json()) as { email?: string; email_confirmed_at?: string | null };
  return user.email && user.email_confirmed_at ? user.email.trim().toLowerCase() : null;
}

async function fetchRecords(filterByFormula?: string): Promise<AirtableRecord[]> {
  const records: AirtableRecord[] = [];
  let offset: string | undefined;
  do {
    const url = new URL(`https://api.airtable.com/v0/${BASE_ID}/${TABLE_ID}`);
    url.searchParams.set("returnFieldsByFieldId", "true");
    url.searchParams.set("pageSize", "100");
    for (const f of FIELDS) url.searchParams.append("fields[]", f);
    if (filterByFormula) url.searchParams.set("filterByFormula", filterByFormula);
    if (offset) url.searchParams.set("offset", offset);
    const res = await fetch(url, {
      headers: { Authorization: `Bearer ${Deno.env.get("AIRTABLE_PAT")}` },
    });
    if (!res.ok) throw new Error(`Airtable ${res.status}: ${await res.text()}`);
    const page = (await res.json()) as { records: AirtableRecord[]; offset?: string };
    records.push(...page.records);
    offset = page.offset;
  } while (offset);
  return records;
}

async function syncRecords(records: AirtableRecord[]) {
  const counts: Record<string, number> = {};
  const problems: unknown[] = [];
  for (const rec of records) {
    try {
      const [{ r }] = await sql<{ r: Record<string, unknown> }[]>`
        select portal_private.sync_applicant(${JSON.stringify(rec)}::text::jsonb) as r`;
      const status = String(r.status);
      counts[status] = (counts[status] ?? 0) + 1;
      if (status === "skipped" || r.unknown_categories) problems.push(r);
    } catch (e) {
      counts.error = (counts.error ?? 0) + 1;
      problems.push({ record_id: rec.id, error: String(e) });
      console.error(`sync ${rec.id}:`, e);
    }
  }
  if (problems.length) console.warn("airtable-sync problems", JSON.stringify(problems));
  return { counts, problems };
}

async function sendOnboardingEmails() {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!apiKey || !from) return { skipped: "RESEND_API_KEY / EMAIL_FROM not set" };

  const pending = await sql<{ person_id: string; email: string; first_name: string | null }[]>`
    select * from portal_private.pending_onboarding_emails(${EMAILS_PER_RUN})`;
  let sent = 0;
  const failed: string[] = [];
  for (const p of pending) {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "content-type": "application/json",
        // Resend dedupes on this for 24h, so a crash between send and insert can't double-send.
        "Idempotency-Key": `onboarding-${p.person_id}`,
      },
      body: JSON.stringify({
        from,
        to: p.email,
        subject: onboardingEmail.subject,
        text: onboardingEmail.body(p.first_name, APP_URL),
      }),
    });
    if (!res.ok) {
      failed.push(p.person_id);
      console.error(`onboarding email ${p.person_id}: ${res.status} ${await res.text()}`);
      continue;
    }
    const { id } = (await res.json()) as { id: string };
    await sql`insert into portal_private.onboarding_emails (person_id, email_id)
              values (${p.person_id}, ${id}) on conflict do nothing`;
    sent++;
  }
  return { pending: pending.length, sent, failed: failed.length };
}

const errorMessage = (e: unknown) => (e instanceof Error ? e.message : String(e));

/** Log a run to portal_private.sync_runs (shown in /admin). Never fails the sync itself. */
async function logRun(
  kind: "nightly" | "lookup",
  ok: boolean,
  extra: { records?: number; summary?: unknown; error?: string },
) {
  try {
    await sql`insert into portal_private.sync_runs (kind, ok, records, summary, error)
              values (${kind}, ${ok}, ${extra.records ?? null},
                      ${JSON.stringify(extra.summary ?? {})}::text::jsonb,
                      ${extra.error ? extra.error.slice(0, 2000) : null})`;
  } catch (e) {
    console.error("logRun:", e);
  }
}

/** Email every real organizer that the nightly sync failed. At most once a day per organizer. */
async function sendSyncAlert(error: string) {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!apiKey || !from) return;
  try {
    const [{ last }] = await sql<{ last: Date | null }[]>`
      select max(created_at) as last from portal_private.sync_runs where kind = 'nightly' and ok`;
    const lastSuccess = last
      ? last.toLocaleString("en-US", {
          timeZone: "America/Chicago",
          dateStyle: "medium",
          timeStyle: "short",
        }) + " (Chicago)"
      : null;
    const day = new Date().toISOString().slice(0, 10);
    const recipients = await sql<{ email: string; first_name: string | null }[]>`
      select * from portal_private.sync_alert_recipients()`;
    for (const r of recipients) {
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${apiKey}`,
          "content-type": "application/json",
          "Idempotency-Key": `sync-alert-${day}-${r.email}`,
        },
        body: JSON.stringify({
          from,
          to: r.email,
          subject: syncAlertEmail.subject,
          text: syncAlertEmail.body(r.first_name, error, lastSuccess, APP_URL),
        }),
      });
      if (!res.ok) console.error(`sync alert ${r.email}: ${res.status} ${await res.text()}`);
    }
  } catch (e) {
    console.error("sendSyncAlert:", e);
  }
}

async function reconcile() {
  let records: AirtableRecord[];
  let result: Awaited<ReturnType<typeof syncRecords>>;
  try {
    records = await fetchRecords();
    result = await syncRecords(records);
  } catch (e) {
    await logRun("nightly", false, { error: errorMessage(e) });
    await sendSyncAlert(errorMessage(e));
    throw e;
  }
  const emails = await sendOnboardingEmails();
  await logRun("nightly", true, {
    records: records.length,
    summary: { counts: result.counts, problems: result.problems.length, emails },
  });
  return json({
    mode: "reconcile",
    records: records.length,
    counts: result.counts,
    problems: result.problems,
    emails,
  });
}

async function lookUp(email: string) {
  // The address goes into an Airtable formula string; quotes/backslashes are never in real
  // sign-in emails, so refuse rather than escape.
  if (/['"\\]/.test(email)) return json({ mode: "lookup", synced: 0 });
  const [{ go }] = await sql<{ go: boolean }[]>`
    select portal_private.claim_airtable_lookup(${email}) as go`;
  if (!go) return json({ mode: "lookup", synced: 0, skipped: true });

  let counts: Record<string, number>;
  try {
    const records = await fetchRecords(`LOWER(TRIM({${EMAIL_FIELD_NAME}}))='${email}'`);
    ({ counts } = await syncRecords(records));
  } catch (e) {
    await logRun("lookup", false, { error: errorMessage(e) });
    throw e;
  }
  return json({ mode: "lookup", synced: (counts.created ?? 0) + (counts.updated ?? 0) });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    if (secretMatches(req.headers.get("x-sync-secret"))) return await reconcile();
    const email = await verifiedEmail(req);
    if (email) return await lookUp(email);
    return json({ error: "unauthorized" }, 401);
  } catch (e) {
    console.error("airtable-sync:", e);
    return json({ error: "sync failed" }, 502);
  }
});
