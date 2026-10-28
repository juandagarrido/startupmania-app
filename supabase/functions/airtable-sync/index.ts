// Build step 3: Airtable Applications → portal.
//
//   POST {"recordId": "rec…"}  one application (Airtable automation on record create)
//   POST {}                    every application (nightly reconcile, pg_cron)
//
// Auth: header `x-sync-secret` must equal SYNC_SECRET (deployed with verify_jwt off — callers are
// Airtable and pg_cron, not signed-in users). Mapping is all in SQL: each record goes to
// portal_private.sync_applicant() as-is, over the function's direct DB connection (portal_private
// isn't exposed through the Data API). Then any pending onboarding emails go out through Resend,
// if organizers switched them on and RESEND_API_KEY / EMAIL_FROM are set.
//
// Secrets: AIRTABLE_PAT (read-only on the base), SYNC_SECRET, RESEND_API_KEY, EMAIL_FROM,
// optional APP_URL. SUPABASE_DB_URL is provided by Supabase.
// Airtable's free plan allows 1,000 API calls a month: the reconcile costs one call per 100
// applications, a single-record sync one call.

import postgres from "npm:postgres@3.4.5";
import { onboardingEmail } from "../../../src/lib/copy.ts";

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

type AirtableRecord = { id: string; createdTime: string; fields: Record<string, unknown> };

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function secretMatches(given: string | null) {
  const expected = Deno.env.get("SYNC_SECRET") ?? "";
  if (!expected || !given || given.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= given.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

async function fetchRecords(recordId?: string): Promise<AirtableRecord[]> {
  const records: AirtableRecord[] = [];
  let offset: string | undefined;
  do {
    const url = new URL(`https://api.airtable.com/v0/${BASE_ID}/${TABLE_ID}`);
    url.searchParams.set("returnFieldsByFieldId", "true");
    url.searchParams.set("pageSize", "100");
    for (const f of FIELDS) url.searchParams.append("fields[]", f);
    if (recordId) url.searchParams.set("filterByFormula", `RECORD_ID()='${recordId}'`);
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

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!secretMatches(req.headers.get("x-sync-secret"))) return json({ error: "unauthorized" }, 401);

  let body: { recordId?: unknown } = {};
  try {
    body = await req.json();
  } catch {
    // empty body → full reconcile
  }
  const recordId = typeof body.recordId === "string" ? body.recordId : undefined;
  if (recordId !== undefined && !/^rec[A-Za-z0-9]{14}$/.test(recordId)) {
    return json({ error: "recordId must be an Airtable record id" }, 400);
  }

  const records = await fetchRecords(recordId);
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

  const emails = await sendOnboardingEmails();
  return json({
    mode: recordId ? "record" : "reconcile",
    records: records.length,
    counts,
    problems,
    emails,
  });
});
