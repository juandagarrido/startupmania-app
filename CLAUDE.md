# Startup Mania 3 — Participant Portal

Participant-facing web app for Startup Mania 3 (Chicago, March 23–25, 2027), run by Startup Grind
Chicago. Lives at **app.startupmania.org** (renamed from portal.startupmania.org, Oct 27), linked from the marketing site (startupmania.org,
built in Lovable, repo `juandagarrido/startupmania`).

Engineering lead: Juanda. Design: Dan (hard to reach — Brittany's Claude Design system and the
marketing site are the working references). Product owner: Brittany Canty (Inciteful). Her
requirements doc is the source of truth:
https://docs.google.com/document/d/1Ja6lOzG16rwJguW4wC_Y7_fZFzZhhKB9a4tBlmdiyH0/edit
Requirement IDs below (PLAT-, PROF-, EXPO-, ADM-, INPUT-) refer to that doc.

## Stack (mirrors the marketing site so tokens and components carry over)

- TanStack Start + Vite + React 19 + TypeScript, `@/` alias → `src/`
- Tailwind v4 with the design tokens in `src/styles.css` — copied verbatim from the site.
  Use the semantic tokens (`bg-background`, `text-muted-foreground`, `font-display`, `text-coral`…),
  never raw hex. Fonts: Space Grotesk (display) + Inter (body).
- shadcn/ui components in `src/components/ui` (copied from the site; same `components.json`).
- Supabase: Postgres + Auth. Schema is namespaced under `portal.*` (`supabase/migrations`).
  Client in `src/integrations/supabase/client.ts` (defaults to the `portal` schema). Regenerate
  `types.ts` after schema changes — from a local Postgres with the migrations applied, since the
  hosted generator only emits `public` (command at the top of `types.ts`).
- SQL tests: `supabase/tests/run.sh` rebuilds a local Postgres 16 from a Supabase stub
  (`00_local_stub.sql`) + all migrations and runs every test file. Add a test file per migration.
- RLS helpers (`current_person_id`, `has_role`) live in `portal_private`, which the Data API doesn't
  expose. Security-definer functions never go in `portal` (the advisor flags them as public RPCs).
- People can update only their profile columns; `email`, `auth_user_id`, `airtable_record_id`
  are owned by the auth trigger / sync / admin.
- Email: Resend. Auth: emailed one-time code + Google. **No magic links.**
- PWA ("add to home screen"), no App Store.
- Deploy: Netlify (`netlify.toml` + `@netlify/vite-plugin-tanstack-start`), same place as the
  startupmania.org DNS. Zero-cost constraint: free tiers only.
- Routes: `/` is sign-in. Signed-in pages are children of the pathless `_authed` layout
  (`src/routes/_authed.*.tsx` → `/home`, later `/directory`, `/matches`…), never under an `/app` prefix.

## Milestones

- **v1 (now, target late Nov 2026):** accounts + Services Expo. Everything in this file.
- v2: Investor Match Day ranking & scheduling (opens after the 64 are picked, ~Jan 15).
- v3: live bracket, schedules, live updates. v4: feedback and post-event check-ins.

## v1 scope — what "done" means

Accounts (PLAT-01, PROF-01…11)
- Person-first profiles; organizations as separate records; many people per org (`memberships`).
- Roles come from `portal.entitlements`, never from the auth provider. One person, many roles.
- Access gating reads entitlements. Sources: `airtable` (applicants), `manual` (admin), later
  `bevy` (attendees/providers) and `stripe` if providers pay outside Bevy.
- Ticket claim-once rule: `unique (source, source_ref, role)`.

Services Expo (EXPO-01…17)
- Applicant is onboarded from Airtable `Applications` (base `appYLepmTBjd39JSF`, table
  `tblkU3R3Cihaq2y9H`) the moment they apply: person + startup org + `applicant` entitlement +
  starting categories from the multiselect
  `What types of outside support would be most valuable to your startup right now?` (INPUT-03).
  `Partner Connections Consent` checkbox → `people.expo_opt_in`.
- Provider signup: required fields + capacity checkbox + categories + level (directory/matching).
- Directory visible to applicants/attendees/providers while `expo_match_close_at` is unset or in
  the future.
- Matching runs in the DB (triggers → `portal_private.add_matches`): category selected ↔
  matching-level provider in that category. **One match per founder–provider pair** with every
  shared category in `matches.categories` (a newly shared category joins the existing match, never
  a second intro). Inbox ranks pending matches by number of shared categories. Directory-level
  providers never match. Removing a category leaves pending matches in place.
- Founder approves/declines each match. Approval → `introductions` row → intro email to provider
  with the founder's contact. No follow-ups from the app.
- Expectation copy at provider signup and at approval (follow-up is the provider's job, no
  outcome guaranteed).
- Reminder emails about the directory, organizer-scheduled.
- Branding line in match messages: **"Created by Inciteful"** (agreed with Brittany, Oct 19 —
  not "Powered by").
- Flexible: recommendations (EXPO-13), suggest-a-provider leads (EXPO-14, build if time).
- Deferred past v1 launch: attendee opt-in (EXPO-06, needs Bevy), six-month check-in (EXPO-17).

Admin (minimum slice of ADM-01…04)
- See people, roles, payment source; grant/revoke entitlements manually; connect people ↔ orgs;
  set `expo_match_close_at`; list providers with zero matches; list provider suggestions.
- Admin = `admin` entitlement for now. Configurable roles (ADM-01) later. First admin: Juanda
  (`juanda@aldea.community`, `manual`, granted Nov 12).

## Build order

1. ~~Apply migration, seed `support_categories` from the live Airtable field options, gen types.~~ Done Oct 26.
2. ~~Auth + `people` row creation on first sign-in (match by email; link `auth_user_id`).~~ Done Oct 26:
   trigger `portal.link_auth_user` on `auth.users`; signed-in guard + no-access screen; `useMe()`.
3. ~~Airtable → Supabase applicant sync. Onboarding email with the portal link.~~ Live Nov 12:
   `portal_private.sync_applicant()` (mapping, SQL-tested) + edge function `airtable-sync`
   (deployed, JWT check off, checks tokens itself), called (a) by the app at sign-in when a login
   has no roles (looks up that email → instant access; Airtable's free plan has no script
   automations) and (b) by pg_cron nightly at 08:17 UTC (secret + URL in Vault). Airtable fills
   blanks only; categories/opt-in set once at onboarding; unchecked consent → `expo_opt_in` false.
   Onboarding email gated by `portal.settings.onboarding_emails_enabled` (**off**; needs function
   secrets `RESEND_API_KEY` + `EMAIL_FROM` before turning on). Setup:
   `supabase/functions/airtable-sync/README.md`.
   **Outage Nov 21?–30, resolved Nov 30:** the sync failed with Airtable 403 because
   `AIRTABLE_PAT` is Juanda's personal token and Rob had removed Juanda's collaborator access to
   the Applications base (a PAT acts as its creator). Rob re-added Juanda read-only; the catch-up
   run added 9 missed applicants (32 total). Accepted risk: the token stays Juanda's (Rob prefers
   not to make one), so removing Juanda's access breaks the sync again; the alert below catches
   it within a day. Sync health (migration `20261130300000_sync_health`): every nightly run and failed
   sign-in lookup is logged in `portal_private.sync_runs`; `/admin` → People shows the last run, or
   a red box when failing or stale (>26h); a failed nightly run emails every real organizer once a
   day (`syncAlertEmail` in `copy.ts`).
   Sign-in email: 6-digit code only (`{{ .Token }}`, no link), sent by Supabase through Resend SMTP
   from `hello@mail.startupmania.org` (Resend domain verified Nov 11; free tier 100/day, auth limit
   30/hour). Sign-in creates a login for any email; Airtable/entitlements decide access.
   Who-is-who at sign-in (agreed Oct 29): only Airtable/Bevy say what someone *is*. Applicants
   (now) and investors (v2 Airtable form) are looked up by email; attendees come from Bevy (API
   or order-ID claim); providers self-select in onboarding but stay unpublished until paid/approved;
   anyone else gets a plain account.
4. ~~Directory + category editing for applicants.~~ Live Nov 16. Include an opt-in switch for Expo matching
   (`people.expo_opt_in`, already self-editable) so people who didn't tick consent can join later.
   Built Nov 12, migration `20261112000000_expo_directory_categories` applied to live Nov 16:
   `/home` has the category picker + opt-in switch (founders only), `/directory` lists published
   providers (search + category filter). Matchable = `expo_opt_in` AND active `applicant`/
   `competing_founder` (`portal_private.expo_matchable`); opting in backfills matches; opting out
   stops new ones and keeps pending. Only founders can add categories; anyone can remove their own.
5. Provider signup/profile; publish flow; intro email on approval. Built Nov 16; migration
   `20261116180000_expo_providers` applied to live Nov 17 (recorded as `20261117040418`); function
   `expo-intro-emails` deployed Nov 30, intro emails **on** since Nov 30). Providers pay through Bevy, which isn't connected:
   an organizer checks the payment in Bevy, then publishes. `/provider`: any signed-in person can submit a listing (plain accounts reach it from
   the no-access screen); it stays unpublished, with no role and no directory access, until an
   organizer publishes it. Providers write only through `portal.save_provider_profile` (creates
   the `service_business` org + membership); direct writes to `providers`/`provider_categories`
   are closed, so `published_at` and (once published) `level` are organizer-controlled. Publish:
   `/admin` (admins) or `select portal_private.set_provider_published('<id>', true)` in the SQL
   editor; sets `published_at` + grants `provider` (source `manual`, ref `provider:<id>`).
   Payment-agnostic. Approval → `introductions` row (trigger; approvals are final, `decided_at`
   stamped) → `expo-intro-emails` emails the provider (Reply-To founder), via pg_cron every 5 min
   only while intros wait and `portal.settings.intro_emails_enabled` is on (**on**). 60/day cap.
   Secrets `RESEND_API_KEY` (own Resend key, separate from the Auth SMTP key) + `EMAIL_FROM` set.
   Setup: `supabase/functions/expo-intro-emails/README.md`.
6. ~~Founder match inbox (approve/decline).~~ Live Nov 18 (PR #9); migration
   `20261118000000_expo_match_inbox` applied to live Nov 18 (recorded as `20261118042004`). `/matches` (nav link + card on
   `/home`, founders only): pending first, then introduced, then declined; provider name, what they
   do, who they serve, free consultation, track record, link, matched-on category. Approve asks
   first (shows `expo.approveExpectations`, now incl. "no outcome guaranteed" per EXPO-12); decline
   is reversible until approved. The inbox reads through `portal.my_matches()` (security-definer in
   `portal_private`): introductions always (even after close or unpublish, flagged "no longer in
   the directory"); pending/declined only while the provider is listed and the Expo is open. After
   `expo_match_close_at`, founders can't approve/decline (SQLSTATE 55000; SQL editor still can).
   Errors map to friendly copy (already approved / no longer listed / closed). Intro emails on
   since Nov 30 (step 5). Provider side (live Nov 30, migration `20261130100000_provider_introductions`, recorded as `20261130161123`):
   "Founders who want to meet you" card on `/home` for providers, via `portal.my_introductions()`
   (approved matches only: founder name, email, startup + description, categories; survives
   unpublish/close).
7. ~~Thin admin.~~ Live Nov 19 (PR #10); migration `20261119000000_thin_admin` applied to live
   Nov 19 (recorded as `20261119174348`). `/admin` tabs (organizers only; every write is a `portal.admin_*`
   wrapper around a security-definer in `portal_private` that checks admin, or no `auth.uid()` for
   the SQL editor, and writes `audit_log`):
   People (search, role filter, roles + source, grant/revoke, connect/disconnect orgs; provider
   role only via publish; last organizer can't be revoked; revokes stick), Listings (step 5 publish
   + match counts + "live matching with no matches" filter), Requests ("I bought a ticket", see 8),
   Bevy import (see 8), Expo (set/clear `expo_match_close_at`, provider suggestions list).
   Guests and other roles without app features yet see a holding line on `/home`.
8. ~~Bevy~~, without the API (live with step 7; decided Nov 19: no API key coming; the Bevy MCP masks attendee emails,
   so it can't identify people). Built in step 7:
   (a) **CSV import** in `/admin`: organizers export the attendee CSV from the Bevy dashboard
   (assumed to include full emails — confirm on the first real export); columns and ticket → role
   are guessed and editable; `portal_private.admin_import_bevy` creates missing people (matched by
   email; linked at first sign-in) and grants `bevy` entitlements with `source_ref` = Bevy
   attendee/order id (claim-once). Re-import is a no-op; revoked stays revoked.
   Default ticket → role: attendee tickets/"Startup Pass" → attendee, Tournament Competitor Pass →
   competing_founder, guest pass → guest, provider/expo/listing tickets → "Expo listing paid"
   (no role: records `portal.provider_payments`, so `/admin` → Listings shows "Paid ✓" on the
   listing with that email and lists paid emails with no listing yet; organizer still publishes).
   Built Nov 27, live Nov 28 (PR #11; migrations `20261127000000_expo_match_pairs` and
   `20261127000100_provider_payments`, recorded as `20261128232246` / `20261128232315`).
   (b) **Access requests**: the no-access screen lets someone say which ticket they bought + order
   email (`portal.access_requests`, one pending per person); an organizer checks Bevy and approves
   (grants role, source `bevy`, ref `request:<id>`) or declines.
   Roles vs teams (agreed Nov 19): `guest` stays its own role (Day 2 only, fewer rights than
   attendee); the startup link is a `memberships` row added when the competing founder approves
   (PROF-08, later, with startup profiles), for any ticket type.

## Demo world (built Nov 30, migration `20261130000000_demo_world.sql` applied to live Nov 30, recorded as `20261130154435`; seeded)

Sample data lives in prod, flagged `is_demo` on `people` and `organizations`; everything else
belongs to its person's world. Rule, enforced in the DB: **you only see, match with, or act on
your own world.** Real users/organizers never see demo rows (so admin counts stay clean); demo
logins never see real people. Matching never crosses worlds; no email is queued for demo people,
except an intro between two signed-in demo logins (end-to-end test; migration
`20261130200000_demo_login_intro_emails`, recorded as `20261130162252`);
demo organizers can't set the close date or run the Bevy import. Only
`portal_private.reset_demo()` writes the flag (a demo person's new org inherits it). Logins:
`juanda+demo@aldea.community` (founder + organizer) and `juanda+demo-provider@aldea.community`
(provider), signing in with the emailed code. Reset: `select portal_private.reset_demo();` in the
SQL editor or the button in `/admin` → Expo (demo organizer only). **Any new cross-person policy
or admin action must add `portal_private.in_my_world(...)` / `assert_my_world(...)`**; the
`portal.admin_*` wrappers hold the world checks. Ad-hoc SQL analytics: add `where not is_demo`.
Tests: `supabase/tests/demo_world.sql`.

## Hard constraints

- No paid services. Supabase free tier, Resend free tier, free hosting.
- Minimize vendors. Prefer DB triggers/functions over external schedulers where possible.
- Investor ↔ founder connectivity is **not** v1 (Rob will raise it; it's Match Day, v2).
- Keep copy in one place (`src/lib/copy.ts` once it exists) so the team can edit voice.

## Open decisions

- **Supabase project — decided Oct 25: dedicated free-tier project, separate from the site.**
  Lovable Cloud (`xdwlctlavtblelpyofiv`) isn't reachable via the Supabase API and its limits
  (service-role key, exposed schemas, shared auth settings, no staging) would bite later. The
  marketing site has no participant login, so separate auth costs little. Project
  `nypoyjirtyqrjfhdgbho` in the Startup Grind org `vjgqyrwhhxoxpariglif`. Reverses the Oct 19
  decision — tell Brittany/Raj.
- **Provider payment.** Bevy ticket (20% fee, needs Bevy API key from Startup Grind HQ — Sid is
  chasing) vs Stripe payment link vs manual invoice for the first providers.
- **Provider listing discount** for existing ticket holders (committee).
- **Domain — done Nov 10.** `app.startupmania.org` is live on Netlify project `startupmania-app`
  (also `startupmania-app.netlify.app`), now in Rob's team "Startup Mania" (`rmzweig`, Pro; Juanda
  is a Developer, paid seat Rob covers). Don't touch that team's other projects (`startupmania2`,
  `startupmaniav1`). The earlier cross-team forwarder failed: Netlify doesn't allow proxy rewrites
  between projects in different teams. DNS for startupmania.org is Netlify DNS in that team
  (registrar Gandi); it also holds ProtonMail and Lovable records, so add, never replace. Resend's
  records for `mail.startupmania.org` were added Nov 3 (DKIM TXT + `send.mail`/`rsend.mail` CNAMEs;
  the existing `_dmarc` p=quarantine stays).

## People

- Brittany (brittany@incitefulapp.com) — product, Expo, requirements.
- Rob Zweig — stakeholder, UX feedback, Airtable owner (free plan), domain.
- Sid — Bevy/HQ contact, marketing. Raj — chapter director, pricing, Lovable owner.
- Dan — design. Maria Gracia — investors (v2).
