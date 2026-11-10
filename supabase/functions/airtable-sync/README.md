# airtable-sync

Airtable Applications → portal (build step 3). Each application becomes a person + startup org +
`applicant` entitlement + starting categories; mapping and rules are in
`supabase/migrations/20261028000000_airtable_applicant_sync.sql`, tests in
`supabase/tests/airtable_sync.sql`.

Two callers:

- **The app, at sign-in** (`useMe()` in `src/hooks/use-me.ts`), when a login has no roles yet. The
  function checks the user's token, looks up *their* email in Airtable and onboards them on the
  spot — so a new applicant gets in right after applying. Throttled: no Airtable call for someone
  already synced, at most one a minute per email. (Airtable's free plan has no "Run a script"
  automation, so Airtable can't push new applications to us.)
- **pg_cron, nightly**, with the shared secret (`x-sync-secret`): every application, so people
  who haven't signed in yet exist for matching. Schedule:
  `supabase/migrations/20261028000100_airtable_sync_schedule.sql`.

Airtable free plan: 1,000 API calls a month. Nightly ≈ 30–90 (one per 100 applications), plus
one per first sign-in of someone not yet synced.

The sign-in lookup filters on the Airtable field *name* `email` (formulas can't use field IDs):
if that column is renamed, update `EMAIL_FIELD_NAME` in `index.ts`.

## Setup

1. Airtable personal access token, scope `data.records:read`, access to base `appYLepmTBjd39JSF` only.
2. Function secrets (dashboard → Edge Functions → Secrets, or `supabase secrets set`):
   `AIRTABLE_PAT`, `SYNC_SECRET` (`openssl rand -hex 32`). For onboarding emails, later:
   `RESEND_API_KEY`, `EMAIL_FROM` (e.g. `Startup Mania <hello@mail.startupmania.org>`).
3. Deploy with JWT verification off (pg_cron has no user token; the function checks user
   tokens itself):
   `npx supabase functions deploy airtable-sync --no-verify-jwt --project-ref nypoyjirtyqrjfhdgbho`
   (it imports `src/lib/copy.ts`, which the CLI bundles).
4. Vault entries for the nightly job (SQL editor), same secret as step 2:
   `select vault.create_secret('https://nypoyjirtyqrjfhdgbho.supabase.co/functions/v1/airtable-sync', 'airtable_sync_url');`
   `select vault.create_secret('<SYNC_SECRET>', 'airtable_sync_secret');`
5. Backfill: `curl -X POST -H "x-sync-secret: $SYNC_SECRET" <url>` and check the JSON summary
   (`problems` lists skipped records and Airtable labels with no matching category).

## Onboarding email

Off until organizers flip it, so nobody is emailed about a portal that isn't open:
`update portal.settings set value = 'true' where key = 'onboarding_emails_enabled';`
Then every nightly run emails each active applicant who hasn't signed in yet, once (up to 50 per
run — Resend free tier is 100/day), backlog first. Copy: `onboardingEmail` in `src/lib/copy.ts`. Sent log:
`portal_private.onboarding_emails`.
