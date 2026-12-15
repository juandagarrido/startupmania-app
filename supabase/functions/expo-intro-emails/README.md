# expo-intro-emails

Services Expo introduction emails (build step 5, EXPO-11). When a founder approves a match, the
database records an introduction (`portal.introductions`); this function emails the provider the
founder's name, email and startup, with Reply-To set to the founder. Copy: `introEmail` in
`src/lib/copy.ts` (ends with "Created by Inciteful"). Rules and queue:
`supabase/migrations/20261116180000_expo_providers.sql`, tests in `supabase/tests/expo_providers.sql`.

How it runs: when a founder approves, a trigger on `portal.introductions` (`trg_send_intro_now`)
calls this function right away through pg_net, after the approval commits. A pg_cron job
(`expo-intro-emails`, every 5 minutes) is the safety net. Both only call it when an intro email is
waiting **and** `intro_emails_enabled` is on. So nothing runs, and nothing is sent,
until organizers switch it on. Approvals made while it's off are queued and go out once it's on.

Limits: 25 per run, no daily cap (removed Dec 14, migration `20261214100000_intro_emails_no_cap`:
built as if Resend is on the paid plan; while it's on the free plan, Resend's own 100/day, shared
with sign-in codes, is the limit). A failed send is retried up to 5 times, 10 minutes apart. Delivery log:
`portal_private.intro_emails` (sent time, Resend id, attempts, last error).

## New-listing notices to organizers (Dec 15)

The same function also emails every real organizer when a provider submits a listing, so someone
can make its invoice: one email per new listing, addressed to all of them (business, contact,
listing type and amount, categories, the listing text, link to `/admin` → Listings). Copy:
`listingSubmittedEmail` in `src/lib/copy.ts`. Queue and rules:
`supabase/migrations/20261215000000_listing_submitted_emails.sql`, tests in
`supabase/tests/listing_submitted_emails.sql`. A trigger on `portal.providers`
(`trg_queue_listing_email`, first submit only, never for sample listings) queues the notice and
calls this function through pg_net; the 5-minute job also runs while one is waiting. Not tied to
`intro_emails_enabled`. 5 tries, 10 minutes apart. No extra secrets or Vault entries.

Check what's waiting: `select * from portal_private.pending_listing_emails();`
Check what went out: `select * from portal_private.listing_emails order by queued_at desc;`

## Setup (done Nov 30: deployed, secrets set, Vault entry added, switched on)

1. Function secrets (shared by all functions in the project): `RESEND_API_KEY`, `EMAIL_FROM`
   (e.g. `Startup Mania <hello@mail.startupmania.org>`). `SYNC_SECRET` already exists (airtable-sync).
2. Deploy with JWT verification off (only pg_cron calls it, with the shared secret):
   `npx supabase functions deploy expo-intro-emails --no-verify-jwt --project-ref nypoyjirtyqrjfhdgbho`
   (it imports `src/lib/copy.ts`, which the CLI bundles).
3. Vault entry for the cron job (SQL editor):
   `select vault.create_secret('https://nypoyjirtyqrjfhdgbho.supabase.co/functions/v1/expo-intro-emails', 'expo_intro_emails_url');`
4. Switch on: `update portal.settings set value = 'true' where key = 'intro_emails_enabled';`

Check what's waiting: `select * from portal_private.pending_intro_emails();`
Check what went out: `select * from portal_private.intro_emails order by last_attempt_at desc;`
