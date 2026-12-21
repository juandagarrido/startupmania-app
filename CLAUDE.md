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
  Look matches the site (Dec 13): an app-only block at the end of `styles.css` points the shadcn
  roles at the brand (foreground = ink, primary = coral-deep: plain coral is 4.2:1 under white
  text, ring = coral-deep) and adds `surface` (the site's card) and `page-title` (bold uppercase
  display heading). Buttons are pills (coral-deep primary, ink `secondary`), inputs have the
  site's thick soft border. Logo (`src/assets/startup-mania-logo.png`, the site's wordmark,
  trimmed and resized to 800px) in the header and on sign-in; `SiteFooter` = the site's Chicago skyline over an ink band
  (in the page flow, not fixed). App icons in `public/` were already the SM3 mark.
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
- Attendee matching (EXPO-06) is built (Dec 12, see step 6). Deferred past v1 launch: six-month
  check-in (EXPO-17).

Admin (minimum slice of ADM-01…04)
- See people, roles, payment source; grant/revoke entitlements manually; connect people ↔ orgs;
  set `expo_match_close_at`; list providers with zero matches; list provider suggestions.
- Admin = `admin` entitlement for now. Configurable roles (ADM-01) later. First admin: Juanda
  (`manual`, granted Nov 12); Brittany (her Inciteful address, since Dec 15; the Gmail test account
  she'd been given Dec 14 was deleted with its test listing). Who holds what:
  `/admin` → People. `.claude/settings.json` lets Claude sessions run SQL on the live project
  without asking each time (Juanda, Dec 14); migrations and function deploys still ask.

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
   `AIRTABLE_PAT` is Juanda's personal token (a PAT acts as its creator) and his access to the
   Applications base had been removed. Restored read-only; the catch-up run added 9 missed
   applicants. Accepted risk: the token stays Juanda's, so losing his access to the base breaks
   the sync again; the alert below catches it within a day. Sync health (migration `20261130300000_sync_health`): every nightly run and failed
   sign-in lookup is logged in `portal_private.sync_runs`; `/admin` → People shows the last run, or
   a red box when failing or stale (>26h); a failed nightly run emails every real organizer once a
   day (`syncAlertEmail` in `copy.ts`).
   Sign-in email: 6-digit code only (`{{ .Token }}`, no link), sent by Supabase through Resend SMTP
   from `hello@mail.startupmania.org` (Resend domain verified Nov 11; free tier 100/day, shared by
   every email; auth email limit raised 30 → 60/hour Dec 7, for launch rushes). Sign-in creates a login for any email; Airtable/entitlements decide access.
   Who-is-who at sign-in (agreed Oct 29): only Airtable/Bevy say what someone *is*. Applicants
   (now) and investors (v2 Airtable form) are looked up by email; attendees come from Bevy (daily
   pull + masked-email match an organizer confirms, step 8); providers self-select in onboarding
   but stay unpublished until paid/approved; anyone else gets a plain account.
4. ~~Directory + category editing for applicants.~~ Live Nov 16. Include an opt-in switch for Expo matching
   (`people.expo_opt_in`, already self-editable) so people who didn't tick consent can join later.
   Built Nov 12, migration `20261112000000_expo_directory_categories` applied to live Nov 16:
   `/home` has the category picker + opt-in switch (founders only), `/directory` lists published
   providers (search + category filter). Matchable = `expo_opt_in` AND active `applicant`/
   `competing_founder` (`portal_private.expo_matchable`); opting in backfills matches; opting out
   stops new ones and keeps pending. Only founders can add categories; anyone can remove their own.
5. Provider signup/profile; publish flow; intro email on approval. Built Nov 16; migration
   `20261116180000_expo_providers` applied to live Nov 17 (recorded as `20261117040418`); function
   `expo-intro-emails` deployed Nov 30, intro emails **on** since Nov 30). Providers pay by invoice
   (see "Listing invoices" below); an organizer marks it paid, then publishes. `/provider`: any signed-in person can submit a listing (plain accounts reach it from
   the no-access screen); it stays unpublished, with no role and no directory access, until an
   organizer publishes it. Providers write only through `portal.save_provider_profile` (creates
   the `service_business` org + membership); direct writes to `providers`/`provider_categories`
   are closed, so `published_at` and (once published) `level` are organizer-controlled. Publish:
   `/admin` (admins) or `select portal_private.set_provider_published('<id>', true)` in the SQL
   editor; sets `published_at` + grants `provider` (source `manual`, ref `provider:<id>`).
   Payment-agnostic ("Paid" = an invoice marked paid, or a confirmed Bevy listing ticket, step 8).
   **Listing invoices (Brittany, Dec 13; migration `20261213000000_provider_invoices`, applied to
   live Dec 14, recorded as `20261214033705`):** listings are paid by Bevy invoice, not a ticket: a hidden Bevy event
   pays out only after the event closes, an invoice as it's paid. The invoice is made by hand (an
   organizer submits the provider as a sponsor/partner in the Bevy dashboard with the amount; Bevy
   emails it, Raj cc'd; the payment notice goes to HQ finance, not the chapter, and Raj asks HQ to
   remit), so the app only tracks it. `/admin` → Listings per listing: "Needs an invoice" →
   **Invoice sent** → "Says they paid" (the provider's **I've paid** on `/provider`,
   `portal.mark_my_invoice_paid`) → **Mark paid** → Publish; the tab badge counts listings needing
   an invoice or saying they paid. `portal.provider_invoices` (sent date, level invoiced, said-paid
   date; a warning shows if the listing's level changed since); "paid" is a `provider_payments` row
   (source `manual`, ref `invoice:<provider id>`) via `portal.admin_set_listing_invoice(provider,
   'sent'|'paid'|'none')`, undoable, audited. `/provider` shows "Next: your invoice" → "Invoice
   sent" + I've paid → "Payment received".
   **New-listing email to organizers (Brittany, Dec 15; migration
   `20261215000000_listing_submitted_emails`, applied to live Dec 15, recorded as
   `20261215164624`; `expo-intro-emails` v6 deployed Dec 15; no real listing has triggered one
   yet):** a first submit queues one notice (`portal_private.listing_emails`; never
   for demo listings or edits) and `expo-intro-emails` sends one email to all real organizers
   (business, contact, listing type + amount, listing text, link to `/admin?tab=listings`;
   `listingSubmittedEmail` in `copy.ts`), right away via pg_net with the 5-min cron as safety net.
   Listings rows show the amount next to the type (`admin.listingPrices`). Approval → `introductions` row (trigger; approvals are final, `decided_at`
   stamped) → `expo-intro-emails` emails the provider (Reply-To founder) seconds later (trigger
   `trg_send_intro_now` → pg_net, migration `20261207000000_intro_send_now`), with pg_cron every
   5 min as the safety net, while `portal.settings.intro_emails_enabled` is on (**on**). No daily cap (see step 6).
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
   **Brittany's Dec 8 requests + her Expo flow (Dec 12, migration
   `20261212000000_expo_requests_attendees`, applied to live Dec 12, recorded as `20261212225352`;
   `expo-intro-emails` v4 deployed Dec 12):** directory category chips
   wrap with counts (categories nobody offers are hidden); `/matches` is tabs opening on "Waiting
   for you". "Tell providers about you" on `/home` (founders + attendees): startup name or "just
   exploring an idea", one-liner (≤200), optional LinkedIn/website, via `portal.save_about_me`
   (`people.one_liner`/`exploring_idea`; a startup name is a `startup` org + primary membership;
   Airtable startups can't be renamed there). Attendees are matchable once they've answered
   (`expo_matchable`) and can pick categories. "Request introduction" on every directory card
   (`portal.request_intro`: approves the pair's match, creating it if needed, so the same intro
   email goes out; `matches.requested_at`). Tiers (Brittany, Dec 9): directory $250 = founders
   find you and ask; matching $1,200/$2,000 = also auto-matched into every relevant founder's
   inbox. No daily cap on intro emails (Juanda, Dec 14; migration
   `20261214100000_intro_emails_no_cap`, applied to live Dec 14, recorded as `20261214033713`, removes the Dec 12
   `intro_emails_daily_cap` setting of 60): 25 per run, every waiting intro goes. The intro email follows
   Brittany's template (HTML + text in `copy.ts`): one-liner (else the start of the Airtable
   description), "At Startup Mania" status, LinkedIn or website, footer "Created by Inciteful"
   (her mock said "powered by").
7. ~~Thin admin.~~ Live Nov 19 (PR #10); migration `20261119000000_thin_admin` applied to live
   Nov 19 (recorded as `20261119174348`). `/admin` tabs (organizers only; every write is a `portal.admin_*`
   wrapper around a security-definer in `portal_private` that checks admin, or no `auth.uid()` for
   the SQL editor, and writes `audit_log`):
   People (search, role filter, roles + source, grant/revoke, connect/disconnect orgs; provider
   role only via publish; last organizer can't be revoked; revokes stick), Listings (step 5 publish
   + match counts + "live matching with no matches" filter), Requests ("I bought a ticket", see 8),
   Bevy (ticket matches, see 8), Expo (set/clear `expo_match_close_at`).
   Trimmed Dec 15 (Juanda: keep explaining off the app, add copy only where needed): the Expo tab
   lost the provider ticket link field (the setting and `portal.admin_set_provider_ticket_url`
   remain, SQL only) and the provider suggestions list (founders have no form to suggest one;
   table `portal.provider_suggestions` remains); Listings lost "copy emails of unpaid listings";
   tab intros are one line or gone.
   Guests and other roles without app features yet see a holding line on `/home`.
8. ~~Bevy~~, without the API (decided Nov 19: no API key coming; only HQ issues them).
   **Verified Nov 30: Bevy never gives a chapter attendee emails.** The dashboard CSV and the Bevy
   connector both mask them (`a*****@example.com`): first letter, one `*` per hidden character, domain.
   So the step-7 CSV import (created people from emails) was dropped in migration
   `20261201000000_bevy_tickets` (built Nov 30; applied to live Dec 7, recorded as `20261207162516`;
   first pull by hand Dec 7: 13 rows, all hosts/speakers with no ticket type). Instead:
   (a) **Hourly pull** by a scheduled Claude task (`Bevy pull (Startup Mania app)`, set up in Juanda's
   Startup Grind project in claude.ai, which holds the Bevy Startup Grind + Supabase Startup Mania
   connectors; a quiet hour is 4 small calls): Bevy connector → `get_event_attendees` for
   `portal.settings.bevy_event_ids` (`[31950]`, SM3 on the Chicago dashboard; search can't see it
   while unpublished) → Supabase connector → `portal_private.bevy_pull_start` /
   `ingest_bevy_tickets` / `bevy_pull_finish` (DB sessions only) → `portal.bevy_tickets` (one row
   per Bevy attendee id). Prompt and setup: `supabase/bevy-pull.md`. The connector ignores
   `ordering` (always by first name), so: same count → no fetch; changed count → full pull; full
   pull weekly regardless (missing tickets marked gone). Runs logged in `portal_private.bevy_pulls`;
   `/admin` → Bevy shows a red box when failing or >6h stale (was 48h from the daily-pull days; Dec 15). No CSV upload: its columns are
   unverified and it would be a second path to maintain.
   (b) **Matching**: `portal.admin_bevy_matches()` pairs unclaimed tickets with logins whose email
   (or pending request's order email) fits the mask, where the ticket gives something new: a role,
   or "paid" on their Expo listing. Confirming (`portal.admin_claim_bevy_ticket`): role tickets
   grant the role (source `bevy`, ref = attendee id, claim-once), listing tickets record
   `portal.provider_payments` and set the level of an unpublished listing, and a pending access
   request is approved. Shown in `/admin` → Bevy (all), Requests (next to the request, plus
   find-ticket-by-name) and Listings ("likely paid").
   **Clear cases confirm themselves** (agreed Nov 30; `portal_private.bevy_auto_claim`), after every
   pull and at sign-in (`portal.claim_my_bevy_ticket`, called by `useMe` when a login has no roles
   and Airtable has nothing): mask fits the sign-in email, role ticket or listing payment (with a
   listing; added Dec 7), one candidate on both sides, and first+last name match OR the account has no name yet on a
   non-webmail domain (`portal_private.is_webmail`); a nameless account takes the ticket's name.
   Everything else waits for an organizer. `/admin` → Bevy lists auto-confirmed tickets with Undo
   (`portal.admin_release_bevy_ticket`: deletes the role/payment, `released_at` so it never
   auto-confirms again). Rationale: an organizer sees the same masked data; faking a match needs an
   address with the same first letter, length and domain, and buys app access, not event entry.
   Ticket → what it gives: `portal_private.bevy_ticket_kind` (attendee tickets / "Startup Pass" →
   attendee, Tournament Competitor Pass → competing_founder, guest → guest, provider/expo/listing →
   listing paid, "directory" without "match" = directory level; unknown types → organizer picks).
   (c) **Access requests**: the no-access screen asks which ticket + the email used in Bevy (only if
   different from the sign-in email); organizers approve with the matched ticket, or without one
   (role, source `bevy`, ref `request:<id>`), or decline. No Bevy order IDs: the connector doesn't
   expose them (only attendee ids), and buyers can't see attendee ids.
   (d) **Provider payment by Bevy ticket: unused** since listings are paid by invoice (step 5); it
   only shows on `/provider` if `portal.settings.provider_ticket_url` is set (SQL only since
   Dec 15: the `/admin` field was removed). Either order works: listing first or pay first: unpublished listings
   on `/provider` show "Pay for your listing" with `portal.settings.provider_ticket_url` (set in
   `/admin` → Expo; until then "we'll email you the link") and the email to buy with, until a
   payment is matched. "Paid with a different email?" saves `portal.provider_payment_emails` (own
   table, not a `providers` column: published provider rows are directory-readable) through
   `portal.set_my_payment_email`; matches through it (`via = 'payment_email'`) always wait for an
   organizer. `/admin` → Listings lists "Paid in Bevy, no listing yet" (`portal.admin_bevy_unmatched_listings`: listing
   tickets nobody fits, by ticket name + masked email) so organizers can nudge them.
   Onboarding attendees: no app email is possible (no addresses); a Bevy newsletter to "People with
   event ticket" for 31950 carries the app link (Bevy newsletters can't target a ticket type).
   Roles vs teams (agreed Nov 19): `guest` stays its own role (Day 2 only, fewer rights than
   attendee); the startup link is a `memberships` row added when the competing founder approves
   (PROF-08, later, with startup profiles), for any ticket type.
9. Email lists by role, in Resend, and sending to them from the app (Brittany OK'd Resend over
   Mailchimp Dec 13; lists built Dec 14, migration `20261214000000_email_lists` applied to live
   Dec 14, recorded as `20261214033712`; function `email-lists-sync` v1 deployed Dec 14, JWT
   check off). The app keeps one Resend segment per list filled: Applicants, Competing startups,
   Startup teammates (guest pass), Attendees, Providers (live listing), Providers (listing not
   live: no role, so their own list), Investors, Judges, Organizers. Real people only. The DB
   says who is out of date (`portal_private.email_contacts_pending()`: desired lists from roles vs
   what was last pushed, `portal_private.email_contacts`, keyed by email); the function pushes a
   batch and reports back; pg_cron every 10 min, only while there is something to do. Never
   deletes a contact or writes "unsubscribed"; segments organizers make by hand are untouched; a
   rejected address retries hourly; a key/account problem stops the run. Needs a Full access
   Resend key: `RESEND_LISTS_API_KEY` if set (set Dec 14), else `RESEND_API_KEY` (the intro
   emails' key, Sending access).
   **Three lists on, and send from `/admin` → Emails (Juanda, Dec 15; migration
   `20261215100000_email_send`, applied to live Dec 15, recorded as `20261215171007`;
   `email-lists-sync` redeployed Dec 15; first run loaded 60 contacts, 0 rejected; no email has
   been sent through it yet):** Resend's free plan allows three segments and the nine-list run stopped there (nobody
   was ever loaded), so lists have an `active` flag: on are Applicants, Attendees, Providers
   (live listing); the rest wait for the Resend upgrade (`update portal_private.email_lists set
   active = true where key = '...'`). Only active lists get a segment, show in `/admin` and count
   people; a list switched off gives its segment back; a segment Resend refuses is recorded on
   the list and retried hourly while the others carry on. All three have their segment (Juanda
   deleted Resend's "General" and the old "Competing startups" segment Dec 15). Organizers no longer go to Resend to write: the tab
   has list, subject, plain-text message, live preview, "Send me a test" and "Send to N people"
   (`portal.admin_send_email`, queue `portal_private.email_sends`, one try each, audited, real
   organizers only). The function sends a test as one email and a list send as a Resend broadcast
   (Resend adds the unsubscribe link and skips the unsubscribed), after syncing the list; Reply-To
   is the organizer. Frame and footer: `newsletterEmail` in `copy.ts`. Paths/fields come from
   Resend's SDK and docs and were tested against a stand-in; live, the segment and contact calls
   have run, sending hasn't: send a test first, and compare the counts with Resend. Setup: `supabase/functions/email-lists-sync/README.md`.
   Next (Juanda, Dec 14): push notifications in the same tab, MVP = an organizer sends one by hand
   to a list (web push; iPhones only after "Add to Home Screen"). Not started. No walkthrough
   doc for sending from Resend: Juanda has it covered (Dec 14).

## Demo world (built Nov 30, migration `20261130000000_demo_world.sql` applied to live Nov 30, recorded as `20261130154435`; seeded)

Sample data lives in prod, flagged `is_demo` on `people` and `organizations`; everything else
belongs to its person's world. Rule, enforced in the DB: **you only see, match with, or act on
your own world.** Real users/organizers never see demo rows (so admin counts stay clean); demo
logins never see real people. Matching never crosses worlds; no email is queued for demo people,
except an intro between two signed-in demo logins (end-to-end test; migration
`20261130200000_demo_login_intro_emails`, recorded as `20261130162252`);
demo organizers can't set the close date or touch Bevy tickets (real world only). Only
`portal_private.reset_demo()` writes the flag (a demo person's new org inherits it). Logins
(sign in with the emailed code), three pairs in `portal_private.demo_logins` (migration
`20261208000000_demo_login_pairs`, applied to live Dec 8, recorded as `20261208165543`; slot 3 added by
`20261221000000_demo_login_slot3`, applied to live Dec 21, recorded as `20261221182241`) sharing the one demo world:
slot 1 (Juanda's `+demo` / `+demo-provider` addresses: Jordan Avery, founder + organizer /
Maya Okafor, Lakefront Legal); slot 2 (Brittany's, same pattern: Nina Patel, competing founder +
organizer / Daniel Reyes, Ledgerline CPAs); slot 3 (Rob's, same pattern, Dec 21: Carlos Mendez,
founder + organizer / Sam Whitfield, Signal & Co. Growth). A provider login never gets North Pier
(the seed approves every founder login's North Pier match, so it would get emails at each reset). The login emails are in that table
(`select * from portal_private.demo_logins;`), not in this file (the repo is public). Each founder login
matches its own slot's listing, so approving it emails that provider login. Change a pair: upsert
the row, then reset (SQL in the migration header). Reset: `select portal_private.reset_demo();` in the
SQL editor or the button in `/admin` → Expo (either demo organizer; rebuilds it for both pairs). **Any new cross-person policy
or admin action must add `portal_private.in_my_world(...)` / `assert_my_world(...)`**; the
`portal.admin_*` wrappers hold the world checks. Ad-hoc SQL analytics: add `where not is_demo`.
Tests: `supabase/tests/demo_world.sql`, `demo_login_pairs.sql`, `demo_login_slot3.sql`.

## Hard constraints

- No paid services, except Resend: build as if it's on the paid plan (Juanda, Dec 14), so no
  free-tier workarounds or caps there (segments, contacts, emails per day). Until the account
  is upgraded, Resend's own free limits apply (100 emails/day shared with sign-in codes, and
  fewer segments than the nine lists need). Supabase free tier, free hosting.
- Minimize vendors. Prefer DB triggers/functions over external schedulers where possible.
- Investor ↔ founder connectivity is **not** v1 (Rob will raise it; it's Match Day, v2).
- Keep copy in one place (`src/lib/copy.ts` once it exists) so the team can edit voice.

## Open decisions

- **Supabase project — decided Oct 25: dedicated free-tier project, separate from the site.**
  Lovable Cloud (`xdwlctlavtblelpyofiv`) isn't reachable via the Supabase API and its limits
  (service-role key, exposed schemas, shared auth settings, no staging) would bite later. The
  marketing site has no participant login, so separate auth costs little. Project
  `nypoyjirtyqrjfhdgbho` in the Startup Grind org `vjgqyrwhhxoxpariglif`. Reverses the Oct 19
  decision (Brittany and Raj know).
- **Provider payment — decided Dec 13 (Brittany): Bevy invoices**, tracked in the app (step 5,
  "Listing invoices"). App-first still holds: outreach links to `/provider`, the provider builds
  the listing, gets invoiced (directory $250; matching $1,200 early / $2,000 late), pays, and an
  organizer publishes. The hidden-Bevy-event idea is out (payout waits for the event to close).
  Brittany is open to another way if the money still arrives as it's paid.
- **When applicants get the app link** (now, or Jan 15 to the accepted 64): waiting on the
  engagement plan; Brittany needs Raj's input. Onboarding emails stay off until then.
- **Email lists and newsletters — Resend, not Mailchimp** (Brittany, Dec 13): built, see step 9.
  Brittany asked again Dec 15 (she uses Mailchimp free; what does Resend cost? Raj would need to
  know). Three lists run on Resend's free plan; the upgrade is only for the other six.
  The Resend connector in Juanda's Claude sessions is Aldea's account, not Startup Mania's; the
  sync doesn't need it (it uses the function secret).
- **Bevy ticket confirmation email** is a system email only HQ can edit, for every chapter. Ask HQ
  to add the app link? Undecided.
- **Provider listing discount** for existing ticket holders (committee).
- **Domain — done Nov 10.** `app.startupmania.org` is live on Netlify project `startupmania-app`
  (also `startupmania-app.netlify.app`), in the "Startup Mania" Netlify team (Pro). The repo is
  public (Dec 12) so commits build without a paid Netlify seat: Netlify bills Git contributors
  only on private repos. Keep secrets out of the repo (they live in Supabase Vault, function
  secrets and Netlify env vars) and people's emails out of the docs. Don't touch that team's other projects (`startupmania2`,
  `startupmaniav1`). The earlier cross-team forwarder failed: Netlify doesn't allow proxy rewrites
  between projects in different teams. DNS for startupmania.org is Netlify DNS in that team
  (registrar Gandi); it also holds ProtonMail and Lovable records, so add, never replace. Resend's
  records for `mail.startupmania.org` were added Nov 3 (DKIM TXT + `send.mail`/`rsend.mail` CNAMEs;
  the existing `_dmarc` p=quarantine stays).

## People

- Brittany — product, Expo, requirements.
- Rob Zweig — stakeholder, UX feedback, Airtable owner (free plan), domain.
- Sid — Bevy/HQ contact, marketing. Raj — chapter director, pricing, Lovable owner.
- Dan — design. Maria Gracia — investors (v2).
