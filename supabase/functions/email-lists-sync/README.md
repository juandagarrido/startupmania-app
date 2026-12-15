# email-lists-sync

Email lists by role, kept in Resend (Brittany, Dec 13: Resend instead of Mailchimp), and sending
to them from `/admin` → Emails (Dec 15). This function keeps one Resend segment per active list
filled with the right people, and sends what organizers write in the app. Lists, queue and rules:
`supabase/migrations/20261214000000_email_lists.sql` and `20261215100000_email_send.sql`, tests in
`supabase/tests/email_lists.sql` and `email_send.sql`.

| List (segment name in Resend)  | Who                                                | On  |
| ------------------------------ | -------------------------------------------------- | --- |
| Applicants                     | role `applicant`                                   | yes |
| Competing startups             | role `competing_founder`                           |     |
| Startup teammates (guest pass) | role `guest`                                       |     |
| Attendees                      | role `attendee`                                    | yes |
| Providers (live listing)       | role `provider`                                    | yes |
| Providers (listing not live)   | submitted a listing that isn't published (no role) |     |
| Investors, Judges, Organizers  | roles `investor`, `judge`, `admin`                 |     |

Three lists are on (Dec 15): Resend's free plan allows three segments. Only lists that are on get
a segment, show in `/admin` and count people. Switch one on once the plan allows it (or off):
`update portal_private.email_lists set active = true where key = 'competing';` (keys: `select key,
name, active from portal_private.email_lists order by position;`). The next run makes its segment
and loads its people; a list switched off gives its segment back (its contacts stay in Resend).

Real people only (never the demo world). One person can be on several lists. To add a list: a row
in `portal_private.email_lists` and a line in `portal_private.email_contacts_desired()`.

How it runs: a pg_cron job (`email-lists-sync`, every 10 minutes) calls it only while there is
something to do (`portal_private.email_sync_due()`: someone's lists are out of date, a send is
waiting, or a list needs its segment made or removed); "Sync now" and sending in `/admin` →
Emails call it right away. Up to 200 contacts or ~100 seconds per run; the next run continues.

Sending (`portal.admin_send_email(list, subject, message, test)`, real organizers only): a row in
`portal_private.email_sends`, one try each.

- Test: one email to the organizer's own address, subject prefixed `[Test]`.
- List: a Resend broadcast to the list's segment, sent on creation. Resend fills in each
  person's unsubscribe link and skips anyone who unsubscribed. Replies go to the organizer.
- Order in a run: tests, then the contact sync, then list sends, so a list is up to date before
  it's emailed. If the sync failed, the list send fails with the reason; if people are still
  waiting to load, it goes with the next run.
- The same subject can't go to the same list twice within 10 minutes. A send that started and
  never reported back shows as "didn't report back": check Resend → Broadcasts before resending.
- The email's frame and footer: `newsletterEmail` in `src/lib/copy.ts`.

What it does to Resend:

- New address: creates the contact with its segments.
- Known address: reads its segments from Resend and applies only the difference, and only for
  the segments above. Segments organizers make by hand are never touched.
- Never deletes a contact, never writes "unsubscribed". Someone with no roles left just leaves
  the segments.
- A segment deleted in Resend is made again and its people rejoin.
- When Resend refuses a new segment (the plan's limit), the reason is kept on the list
  (`portal_private.email_lists.error`, shown in `/admin` → Emails), the other lists carry on, and
  it's tried again hourly.
- An address Resend rejects is recorded (`portal_private.email_contacts.error`) and retried after
  an hour. A problem with the key or account stops the run and shows as a red box in `/admin` →
  Emails (`portal_private.email_sync_runs`).

## Setup

1. A Resend key with **Full access** ("Sending access" can't manage contacts). The function uses
   the secret `RESEND_LISTS_API_KEY` if it exists, else `RESEND_API_KEY` (the intro emails' key,
   `startupmania-supabase-intro-emails` in Resend). Either change that key's permission to Full
   access in Resend → API Keys (nothing to redeploy), or keep it send-only and add a separate
   Full access key as `RESEND_LISTS_API_KEY`. `/admin` → Emails says so if the key can only send.
   `SYNC_SECRET` already exists. Sending also uses `EMAIL_FROM` (already set for the intro emails).
2. Deploy with JWT verification off (only the database calls it, with the shared secret):
   `npx supabase functions deploy email-lists-sync --no-verify-jwt --project-ref nypoyjirtyqrjfhdgbho`
3. No Vault entry needed: the URL is derived from `expo_intro_emails_url`. To point it elsewhere,
   add a Vault secret named `email_lists_sync_url`.
4. Apply the migration. The first run creates the segments and loads everyone.

Live since Dec 14. All nine lists need a paid Resend plan (the free plan allows three segments),
which is why only three are on. Paths and fields come from Resend's SDK (v6.45) and were tested
against a stand-in; live, the segment and contact calls have run (60 contacts loaded Dec 15),
sending hasn't. Compare the counts in `/admin` → Emails with the segments in Resend, and send
yourself a test before the first real email.

Check what's waiting: `select * from portal_private.email_contacts_pending();`
Check what failed: `select email, error, failed_at from portal_private.email_contacts where failed_at is not null;`
Runs: `select * from portal_private.email_sync_runs order by id desc limit 20;`
Sends: `select created_at, list_key, subject, test_to is not null as test, status, error from portal_private.email_sends order by created_at desc;`
Resync everyone from scratch: `update portal_private.email_contacts set synced_at = null;` (safe:
known contacts are reconciled, not duplicated).
