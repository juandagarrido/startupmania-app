// Build step 5 (EXPO-11): email each provider an introduction when a founder approves a match
// or requests one from the directory (Brittany's template, Dec 12: HTML + plain-text versions).
//
// Approving a match (status → approved) inserts a portal.introductions row in the database
// (trigger). A pg_cron job calls this function every 5 minutes, but only while an intro email is
// waiting and organizers have switched `intro_emails_enabled` on (see
// supabase/migrations/20261116180000_expo_providers.sql). This sends the waiting ones through
// Resend and records each attempt; failures are retried up to 5 times, 10 minutes apart.
// No daily cap (removed Dec 14: built as if Resend is on the paid plan). 25 per run.
//
// Also sends organizers a notice when a provider submits a listing (Dec 15, migration
// 20261215000000_listing_submitted_emails.sql): one email per new listing, addressed to every
// real organizer, so someone can make its invoice. Same trigger-then-cron pattern, its own queue
// (portal_private.listing_emails), not tied to the intro switch.
//
// Called only by pg_cron and the two database triggers, with the shared secret (x-sync-secret: SYNC_SECRET — the same one the
// airtable-sync function uses; Supabase function secrets are project-wide). Deploy with JWT
// verification off. Secrets: SYNC_SECRET, RESEND_API_KEY, EMAIL_FROM. SUPABASE_DB_URL is provided.

import postgres from "npm:postgres@3.4.5";
import { type IntroStatus, introEmail, listingSubmittedEmail } from "../../../src/lib/copy.ts";

const EMAILS_PER_RUN = 25;
const LISTING_NOTICES_PER_RUN = 10;
const APP_URL = Deno.env.get("APP_URL") ?? "https://app.startupmania.org";
// Overridable only for local testing against a mock; production uses Resend.
const RESEND_URL = Deno.env.get("RESEND_API_URL") ?? "https://api.resend.com/emails";

type PendingIntro = {
  match_id: string;
  provider_email: string;
  provider_first_name: string | null;
  business_name: string;
  founder_first_name: string | null;
  founder_last_name: string | null;
  founder_email: string;
  startup_name: string | null;
  category_labels: string[];
  founder_one_liner: string | null;
  founder_status: IntroStatus;
  founder_link: string | null;
  requested: boolean;
};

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

async function sendPending() {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!apiKey || !from) return { skipped: "RESEND_API_KEY / EMAIL_FROM not set" };

  const pending = await sql<PendingIntro[]>`
    select * from portal_private.pending_intro_emails(${EMAILS_PER_RUN})`;
  let sent = 0;
  let failed = 0;
  for (const p of pending) {
    const founderName =
      [p.founder_first_name, p.founder_last_name].filter(Boolean).join(" ") || p.founder_email;
    const intro = {
      providerFirstName: p.provider_first_name,
      businessName: p.business_name,
      founderName,
      founderEmail: p.founder_email,
      startupName: p.startup_name,
      categoryLabels: p.category_labels,
      oneLiner: p.founder_one_liner,
      status: p.founder_status,
      link: p.founder_link,
      requested: p.requested,
    };
    let emailId: string | null = null;
    let error: string | null = null;
    try {
      const res = await fetch(RESEND_URL, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${apiKey}`,
          "content-type": "application/json",
          // Resend dedupes on this for 24h, so a crash between send and record can't double-send.
          "Idempotency-Key": `intro-${p.match_id}`,
        },
        body: JSON.stringify({
          from,
          to: p.provider_email,
          reply_to: p.founder_email,
          subject: introEmail.subject(intro),
          text: introEmail.body(intro),
          html: introEmail.html(intro),
        }),
      });
      if (res.ok) emailId = ((await res.json()) as { id: string }).id;
      else error = `Resend ${res.status}: ${await res.text()}`;
    } catch (e) {
      error = String(e);
    }
    await sql`select portal_private.record_intro_email(${p.match_id}, ${emailId}, ${error})`;
    if (emailId) sent++;
    else {
      failed++;
      console.error(`intro email ${p.match_id}: ${error}`);
    }
  }
  return { pending: pending.length, sent, failed };
}

type PendingListing = {
  provider_id: string;
  recipients: string[];
  business_name: string;
  contact_first_name: string | null;
  contact_last_name: string | null;
  contact_email: string;
  level: "directory" | "matching";
  category_labels: string[];
  what_we_do: string;
  who_we_serve: string;
  link_url: string;
  consultation: string | null;
  proof_points: string | null;
  submitted_at: Date;
};

/** Tell organizers about each newly submitted listing (one email per listing, to all of them). */
async function sendListingNotices() {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!apiKey || !from) return { skipped: "RESEND_API_KEY / EMAIL_FROM not set" };

  const pending = await sql<PendingListing[]>`
    select * from portal_private.pending_listing_emails(${LISTING_NOTICES_PER_RUN})`;
  let sent = 0;
  let failed = 0;
  for (const p of pending) {
    const listing = {
      businessName: p.business_name,
      contactName: [p.contact_first_name, p.contact_last_name].filter(Boolean).join(" ") || null,
      contactEmail: p.contact_email,
      level: p.level,
      categoryLabels: p.category_labels,
      whatWeDo: p.what_we_do,
      whoWeServe: p.who_we_serve,
      linkUrl: p.link_url,
      consultation: p.consultation,
      proofPoints: p.proof_points,
      submitted:
        p.submitted_at.toLocaleString("en-US", {
          timeZone: "America/Chicago",
          dateStyle: "medium",
          timeStyle: "short",
        }) + " (Chicago)",
    };
    let emailId: string | null = null;
    let error: string | null = null;
    try {
      const res = await fetch(RESEND_URL, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${apiKey}`,
          "content-type": "application/json",
          "Idempotency-Key": `listing-${p.provider_id}`,
        },
        body: JSON.stringify({
          from,
          to: p.recipients,
          subject: listingSubmittedEmail.subject(listing),
          text: listingSubmittedEmail.body(listing, APP_URL),
        }),
      });
      if (res.ok) emailId = ((await res.json()) as { id: string }).id;
      else error = `Resend ${res.status}: ${await res.text()}`;
    } catch (e) {
      error = String(e);
    }
    await sql`select portal_private.record_listing_email(${p.provider_id}, ${emailId}, ${error})`;
    if (emailId) sent++;
    else {
      failed++;
      console.error(`listing notice ${p.provider_id}: ${error}`);
    }
  }
  return { pending: pending.length, sent, failed };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  if (!secretMatches(req.headers.get("x-sync-secret"))) return json({ error: "unauthorized" }, 401);
  // Each kind on its own: a problem with listing notices never holds up introductions.
  let listings: unknown;
  try {
    listings = await sendListingNotices();
  } catch (e) {
    console.error("expo-intro-emails (listing notices):", e);
    listings = { error: "send failed" };
  }
  try {
    return json({ ...(await sendPending()), listings });
  } catch (e) {
    console.error("expo-intro-emails:", e);
    return json({ error: "send failed", listings }, 502);
  }
});
