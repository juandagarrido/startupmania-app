// Email lists by role (Brittany, Dec 13: Resend instead of Mailchimp). Organizers write and send
// newsletters in Resend; this keeps one Resend segment per list in portal_private.email_lists
// filled with the right people, so "Attendees" or "Competing startups" is always current.
//
// The database says who is out of date (portal_private.email_contacts_pending: new people, new
// names, changed roles, people who left every list); this pushes a batch to Resend and reports
// each contact back. Rules and queue: supabase/migrations/20261214000000_email_lists.sql.
//
// * Contacts are created with their segments in one call. For anyone Resend already has, the
//   segments are read back from Resend first and only the difference is applied, and only for the
//   segments this function owns: segments organizers make by hand are never touched.
// * Never deletes a contact and never writes "unsubscribed".
// * A contact Resend rejects is recorded and retried after an hour. A problem with the account
//   (bad or send-only API key, quota) stops the run and shows in /admin → Emails.
//
// Called by pg_cron every 10 minutes while something is pending, and by "Sync now" in /admin →
// Emails, with the shared secret (x-sync-secret: SYNC_SECRET). Deploy with JWT verification off.
// Secrets: SYNC_SECRET and a Resend key with Full access (a Sending access key can't manage
// contacts): RESEND_LISTS_API_KEY if set, else the RESEND_API_KEY the intro emails use.
// SUPABASE_DB_URL is provided.

import postgres from "npm:postgres@3.4.5";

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

type List = { key: string; name: string; resend_id: string | null };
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
    message: string,
  ) {
    super(`Resend ${status} ${code}: ${message}`);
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
 * Every list has a segment in Resend: found by its stored id, else by name, else created. If a
 * segment was deleted in Resend, it's made again and everyone on that list is queued to rejoin.
 */
async function segmentIds(): Promise<Map<string, string>> {
  const lists = await sql<List[]>`
    select key, name, resend_id from portal_private.email_lists order by position`;
  const segments = await all<Segment>("/segments");
  const ids = new Map<string, string>();
  for (const list of lists) {
    let id = segments.find((s) => s.id === list.resend_id)?.id;
    if (!id) {
      id =
        segments.find((s) => s.name === list.name)?.id ??
        (await resend<Segment>("POST", "/segments", { name: list.name })).id;
      await sql`update portal_private.email_lists set resend_id = ${id} where key = ${list.key}`;
      if (list.resend_id) {
        await sql`
          update portal_private.email_contacts set lists = array_remove(lists, ${list.key})
          where ${list.key} = any (lists)`;
      }
    }
    ids.set(list.key, id);
  }
  return ids;
}

/** Push one contact. Returns its Resend id when this created it. */
async function syncContact(c: Pending, ids: Map<string, string>): Promise<string | null> {
  const contact = `/contacts/${encodeURIComponent(c.email)}`;
  const wanted = c.lists.map((key) => ids.get(key)!);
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

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!secretMatches(req.headers.get("x-sync-secret"))) return json({ error: "unauthorized" }, 401);
  try {
    const result = await syncPending();
    return json(result, "error" in result ? 502 : 200);
  } catch (e) {
    console.error("email-lists-sync:", e);
    return json({ error: "sync failed" }, 502);
  }
});
