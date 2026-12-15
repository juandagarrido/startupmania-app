// Email lists by role (Brittany, Dec 13: Resend instead of Mailchimp), and sending to them from
// /admin → Emails (Dec 15). This keeps one Resend segment per active list in
// portal_private.email_lists filled with the right people, and sends what organizers write in the
// app: a test to the organizer's own address, or a Resend broadcast to a list's segment.
//
// The database says who is out of date (portal_private.email_contacts_pending: new people, new
// names, changed roles, people who left every list); this pushes a batch to Resend and reports
// each contact back. Rules and queue: supabase/migrations/20261214000000_email_lists.sql.
//
// * Contacts are created with their segments in one call. For anyone Resend already has, the
//   segments are read back from Resend first and only the difference is applied, and only for the
//   segments this function owns: segments organizers make by hand are never touched.
// * Never deletes a contact and never writes "unsubscribed".
// * Only active lists have a segment (Resend's free plan allows three). A list that was switched
//   off loses its segment (its contacts stay). When Resend refuses a new segment, the reason is
//   recorded on the list and the other lists carry on.
// * Sends (portal_private.email_sends, queued by portal.admin_send_email) get one try each: tests
//   first, then the contact sync, then list sends, so a list is up to date before it's emailed.
//   If the sync failed, list sends fail with the reason (the list may be missing people); if it
//   only ran out of time, they wait for the next run.
// * A contact Resend rejects is recorded and retried after an hour. A problem with the account
//   (bad or send-only API key, quota) stops the run and shows in /admin → Emails.
//
// Called by pg_cron every 10 minutes while something is pending, and by "Sync now" in /admin →
// Emails, with the shared secret (x-sync-secret: SYNC_SECRET). Deploy with JWT verification off.
// Secrets: SYNC_SECRET and a Resend key with Full access (a Sending access key can't manage
// contacts): RESEND_LISTS_API_KEY if set, else the RESEND_API_KEY the intro emails use. Sending
// also needs EMAIL_FROM. SUPABASE_DB_URL is provided.

import postgres from "npm:postgres@3.4.5";
import { newsletterEmail } from "../../../src/lib/copy.ts";

const CONTACTS_PER_RUN = 200;
// Stop taking new contacts after this long; the next run continues (edge functions are cut off
// at 150s on the free plan).
const TIME_BUDGET_MS = 100_000;
// Overridable only for local testing against a mock; production uses Resend.
const API = (Deno.env.get("RESEND_API_URL") ?? "https://api.resend.com").replace(/\/+$/, "");
// Pause between calls. Resend allows a few requests per second per team, shared with the emails
// the app sends; a 429 is retried after the wait Resend asks for.
const GAP_MS = Number(Deno.env.get("RESEND_GAP_MS") ?? 300);
// Its own key if there is one; else the intro emails' key. Either way it needs Full access.
const apiKey = () => Deno.env.get("RESEND_LISTS_API_KEY") ?? Deno.env.get("RESEND_API_KEY");
// Resend swaps this for each recipient's own unsubscribe link when it sends a broadcast.
const RESEND_UNSUBSCRIBE = "{{{RESEND_UNSUBSCRIBE_URL}}}";

type List = { key: string; name: string; resend_id: string | null; active: boolean };
type Send = {
  id: string;
  subject: string;
  body: string;
  test_to: string | null;
  reply_to: string;
  list_name: string;
  segment_id: string | null;
};
type Pending = {
  email: string;
  first_name: string | null;
  last_name: string | null;
  lists: string[];
  is_new: boolean;
};
type Segment = { id: string; name: string };
type Page<T> = { data: T[]; has_more: boolean };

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

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

class ResendError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    /** Resend's own words. */
    readonly detail: string,
  ) {
    super(`Resend ${status} ${code}: ${detail}`);
  }
  /** The account or key is the problem, not this contact: stop the run. */
  get fatal() {
    return this.status === 401 || this.status === 403 || this.status === 429 || this.status >= 500;
  }
}

/** Plain words for /admin → Emails. */
function explain(e: unknown) {
  if (!(e instanceof ResendError)) return `Couldn't reach Resend: ${String(e)}`;
  if (e.code === "restricted_api_key")
    return "The Resend API key can only send emails. Lists need Full access: change the key's permission in Resend → API Keys, or save a Full access key as the RESEND_LISTS_API_KEY function secret.";
  if (e.status === 401 || e.status === 403)
    return `Resend refused the API key (${e.code}). Check the RESEND_API_KEY (or RESEND_LISTS_API_KEY) function secret.`;
  if (e.status === 429) return `Resend's limit was reached (${e.code}). The next run continues.`;
  return e.message;
}

let lastCall = 0;
async function resend<T>(method: string, path: string, body?: unknown): Promise<T> {
  for (let attempt = 0; ; attempt++) {
    const wait = lastCall + GAP_MS - Date.now();
    if (wait > 0) await sleep(wait);
    lastCall = Date.now();
    const res = await fetch(API + path, {
      method,
      headers: { Authorization: `Bearer ${apiKey()}`, "content-type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let data: Record<string, unknown> = {};
    try {
      data = text ? JSON.parse(text) : {};
    } catch {
      data = { message: text.slice(0, 200) };
    }
    if (res.ok) return data as T;
    // Too many requests per second: wait as long as Resend asks, a few times. A used-up daily or
    // monthly quota won't clear in seconds, so that one isn't retried.
    if (res.status === 429 && data["name"] === "rate_limit_exceeded" && attempt < 3) {
      await sleep(Math.min(Number(res.headers.get("retry-after")) || 1, 10) * 1000);
      continue;
    }
    throw new ResendError(
      res.status,
      String(data["name"] ?? "error"),
      String(data["message"] ?? res.statusText),
    );
  }
}

async function all<T extends { id: string }>(path: string): Promise<T[]> {
  const rows: T[] = [];
  for (let after = ""; ;) {
    const page = await resend<Page<T>>(
      "GET",
      `${path}?limit=100${after && `&after=${encodeURIComponent(after)}`}`,
    );
    rows.push(...page.data);
    if (!page.has_more || page.data.length === 0) return rows;
    after = page.data[page.data.length - 1]!.id;
  }
}

/**
 * Every active list has a segment in Resend: found by its stored id, else by name, else created.
 * If a segment was deleted in Resend, it's made again and everyone on that list is queued to
 * rejoin. A list that was switched off gives its segment back first, so its place can go to
 * another list. When Resend won't make a segment (the plan's limit), the list keeps the reason
 * and waits; the others carry on.
 */
async function segmentIds(): Promise<Map<string, string>> {
  const lists = await sql<List[]>`
    select key, name, resend_id, active from portal_private.email_lists order by position`;
  let segments = await all<Segment>("/segments");
  const forget = async (list: List) => {
    await sql`update portal_private.email_lists set resend_id = null where key = ${list.key}`;
    await sql`
      update portal_private.email_contacts set lists = array_remove(lists, ${list.key})
      where ${list.key} = any (lists)`;
  };

  for (const list of lists) {
    if (list.active || !list.resend_id) continue;
    if (segments.some((s) => s.id === list.resend_id)) {
      await resend("DELETE", `/segments/${list.resend_id}`);
      segments = segments.filter((s) => s.id !== list.resend_id);
    }
    await forget(list);
  }

  const ids = new Map<string, string>();
  for (const list of lists) {
    if (!list.active) continue;
    let id = segments.find((s) => s.id === list.resend_id)?.id;
    if (!id) {
      if (list.resend_id) await forget(list);
      try {
        id =
          segments.find((s) => s.name === list.name)?.id ??
          (await resend<Segment>("POST", "/segments", { name: list.name })).id;
      } catch (e) {
        if (!(e instanceof ResendError) || e.fatal) throw e;
        const taken = segments.map((s) => s.name).join(", ");
        await sql`
          update portal_private.email_lists
          set error = ${`${e.detail}${taken ? ` Lists in Resend now: ${taken}.` : ""}`.slice(0, 500)},
              failed_at = now()
          where key = ${list.key}`;
        console.error(`email list ${list.key}: ${e.message}`);
        continue;
      }
      segments.push({ id, name: list.name });
      await sql`
        update portal_private.email_lists set resend_id = ${id}, error = null, failed_at = null
        where key = ${list.key}`;
    }
    ids.set(list.key, id);
  }
  return ids;
}

/** Push one contact. Returns its Resend id when this created it. */
async function syncContact(c: Pending, ids: Map<string, string>): Promise<string | null> {
  const contact = `/contacts/${encodeURIComponent(c.email)}`;
  const wanted = c.lists.map((key) => ids.get(key)).filter((id): id is string => Boolean(id));
  const names = {
    ...(c.first_name ? { first_name: c.first_name } : {}),
    ...(c.last_name ? { last_name: c.last_name } : {}),
  };
  const create = () =>
    resend<{ id: string }>("POST", "/contacts", {
      email: c.email,
      ...names,
      segments: wanted.map((id) => ({ id })),
    });

  let createError: ResendError | null = null;
  if (c.is_new) {
    try {
      return (await create()).id;
    } catch (e) {
      if (!(e instanceof ResendError) || e.fatal) throw e;
      createError = e; // most likely Resend already has this address: check below
    }
  }

  let current: Segment[];
  try {
    current = await all<Segment>(`${contact}/segments`);
  } catch (e) {
    if (!(e instanceof ResendError) || e.status !== 404) throw e;
    if (createError) throw createError; // not there either: the create error is the real one
    // Someone deleted the contact in Resend. Nothing to leave; rejoin if they should be on a list.
    return wanted.length > 0 ? (await create()).id : null;
  }
  if (Object.keys(names).length > 0) await resend("PATCH", contact, names);
  const has = new Set(current.map((s) => s.id));
  const owned = new Set(ids.values());
  for (const id of wanted) {
    if (!has.has(id)) await resend("POST", `${contact}/segments/${id}`);
  }
  for (const id of has) {
    if (owned.has(id) && !wanted.includes(id)) await resend("DELETE", `${contact}/segments/${id}`);
  }
  return null;
}

async function syncPending() {
  if (!apiKey()) return { skipped: "RESEND_API_KEY not set" };
  const started = Date.now();
  let synced = 0;
  let failed = 0;
  let stopped: string | null = null;
  try {
    const ids = await segmentIds();
    const pending = await sql<Pending[]>`
      select email::text, first_name, last_name, lists, is_new
      from portal_private.email_contacts_pending(${CONTACTS_PER_RUN})`;
    for (const c of pending) {
      if (Date.now() - started > TIME_BUDGET_MS) break;
      try {
        const id = await syncContact(c, ids);
        await sql`
          select portal_private.email_contact_synced(
            ${c.email}, ${id}, ${c.first_name}, ${c.last_name}, ${c.lists})`;
        synced++;
      } catch (e) {
        if (!(e instanceof ResendError) || e.fatal) throw e;
        await sql`select portal_private.email_contact_failed(${c.email}, ${e.message})`;
        failed++;
        console.error(`email list contact failed: ${e.message}`);
      }
    }
  } catch (e) {
    stopped = explain(e);
    console.error("email-lists-sync:", e);
  }
  await sql`select portal_private.email_sync_finish(${stopped === null}, ${synced}, ${failed}, ${stopped})`;
  return { synced, failed, ...(stopped ? { error: stopped } : {}) };
}

/**
 * Send what organizers queued in /admin → Emails: tests (one email to the organizer), or list
 * sends (a Resend broadcast to the list's segment, sent on creation). Each send is claimed first
 * and gets one try, so nothing can go out twice; a failure is shown to the organizer.
 */
async function processSends(tests: boolean, problem: string | null = null) {
  const sends = await sql<Send[]>`select * from portal_private.email_sends_claim(${tests})`;
  let sent = 0;
  let failed = 0;
  for (const s of sends) {
    let id: string | null = null;
    let error: string | null = null;
    try {
      if (problem) throw new Error(`Not sent: the lists couldn't be updated first. ${problem}`);
      const from = Deno.env.get("EMAIL_FROM");
      if (!apiKey() || !from) throw new Error("RESEND_API_KEY / EMAIL_FROM not set");
      const email = { subject: s.subject, body: s.body };
      if (s.test_to) {
        id = (
          await resend<{ id: string }>("POST", "/emails", {
            from,
            to: [s.test_to],
            reply_to: s.reply_to,
            subject: newsletterEmail.testSubject(s.subject),
            html: newsletterEmail.html(email, null),
            text: newsletterEmail.text(email, null),
          })
        ).id;
      } else {
        if (!s.segment_id) throw new Error(`"${s.list_name}" isn't in Resend yet.`);
        id = (
          await resend<{ id: string }>("POST", "/broadcasts", {
            name: s.subject,
            segment_id: s.segment_id,
            from,
            reply_to: s.reply_to,
            subject: s.subject,
            html: newsletterEmail.html(email, RESEND_UNSUBSCRIBE),
            text: newsletterEmail.text(email, RESEND_UNSUBSCRIBE),
            send: true,
          })
        ).id;
      }
    } catch (e) {
      error = e instanceof ResendError ? explain(e) : String(e).replace(/^Error:\s*/, "");
      console.error(`email send ${s.id}: ${error}`);
    }
    await sql`select portal_private.email_send_finish(${s.id}, ${id}, ${error})`;
    if (error) failed++;
    else sent++;
  }
  return { sent, failed };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!secretMatches(req.headers.get("x-sync-secret"))) return json({ error: "unauthorized" }, 401);
  try {
    const tests = await processSends(true);
    const result = await syncPending();
    const problem = "error" in result ? result.error : "skipped" in result ? result.skipped : null;
    // People still waiting to reach Resend (a big batch): the list sends go with the next run.
    const [{ waiting }] = await sql<{ waiting: boolean }[]>`
      select exists (select 1 from portal_private.email_contacts_pending(1)) as waiting`;
    const sends =
      waiting && !problem
        ? { sent: 0, failed: 0, waiting: true }
        : await processSends(false, problem);
    return json({ ...result, tests, sends }, "error" in result ? 502 : 200);
  } catch (e) {
    console.error("email-lists-sync:", e);
    return json({ error: "sync failed" }, 502);
  }
});
