# email-lists-sync

Email lists by role, kept in Resend (Brittany, Dec 13: Resend instead of Mailchimp). Organizers
write and send newsletters in Resend's editor; this function keeps one Resend segment per list
filled with the right people. Lists, queue and rules:
`supabase/migrations/20261214000000_email_lists.sql`, tests in `supabase/tests/email_lists.sql`.

| List (segment name in Resend)  | Who                                                |
| ------------------------------ | -------------------------------------------------- |
| Applicants                     | role `applicant`                                   |
| Competing startups             | role `competing_founder`                           |
| Startup teammates (guest pass) | role `guest`                                       |
| Attendees                      | role `attendee`                                    |
| Providers (live listing)       | role `provider`                                    |
| Providers (listing not live)   | submitted a listing that isn't published (no role) |
| Investors, Judges, Organizers  | roles `investor`, `judge`, `admin`                 |

Real people only (never the demo world). One person can be on several lists. To add a list: a row
in `portal_private.email_lists` and a line in `portal_private.email_contacts_desired()`.

How it runs: a pg_cron job (`email-lists-sync`, every 10 minutes) calls it only while someone's
lists are out of date (`portal_private.email_contacts_pending()`); "Sync now" in `/admin` → Emails
calls it right away. Up to 200 contacts or ~100 seconds per run; the next run continues.

What it does to Resend:

- New address: creates the contact with its segments.
- Known address: reads its segments from Resend and applies only the difference, and only for
  the segments above. Segments organizers make by hand are never touched.
- Never deletes a contact, never writes "unsubscribed". Someone with no roles left just leaves
  the segments.
- A segment deleted in Resend is made again and its people rejoin.
- An address Resend rejects is recorded (`portal_private.email_contacts.error`) and retried after
  an hour. A problem with the key or account stops the run and shows as a red box in `/admin` →
  Emails (`portal_private.email_sync_runs`).

## Setup

1. A Resend key with **Full access** ("Sending access" can't manage contacts). The function uses
   the secret `RESEND_LISTS_API_KEY` if it exists, else `RESEND_API_KEY` (the intro emails' key,
   `startupmania-supabase-intro-emails` in Resend). Either change that key's permission to Full
   access in Resend → API Keys (nothing to redeploy), or keep it send-only and add a separate
   Full access key as `RESEND_LISTS_API_KEY`. `/admin` → Emails says so if the key can only send.
   `SYNC_SECRET` already exists.
2. Deploy with JWT verification off (only the database calls it, with the shared secret):
   `npx supabase functions deploy email-lists-sync --no-verify-jwt --project-ref nypoyjirtyqrjfhdgbho`
3. No Vault entry needed: the URL is derived from `expo_intro_emails_url`. To point it elsewhere,
   add a Vault secret named `email_lists_sync_url`.
4. Apply the migration. The first run creates the segments and loads everyone.

Live since Dec 14. The nine lists need a paid Resend plan: on the free plan the run stops at
"Your plan includes 3 segments" and loads nobody; it retries every 10 minutes and finishes by
itself once the plan allows nine segments. Paths and fields come from Resend's SDK (v6.44) and
were tested against a stand-in; live, only the segment calls have run so far. After the first run
that loads contacts, compare the counts in `/admin` → Emails with the segments in Resend.

Check what's waiting: `select * from portal_private.email_contacts_pending();`
Check what failed: `select email, error, failed_at from portal_private.email_contacts where failed_at is not null;`
Runs: `select * from portal_private.email_sync_runs order by id desc limit 20;`
Resync everyone from scratch: `update portal_private.email_contacts set synced_at = null;` (safe:
known contacts are reconciled, not duplicated).
