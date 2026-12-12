# Bevy pull (scheduled Claude task)

Bevy never gives a chapter attendee emails: the dashboard CSV and the Bevy connector both mask
them (`a*****@example.com`), and only Startup Grind HQ can issue API keys. So the app can't call Bevy
itself. Instead, a scheduled Claude task reads the attendee list through the **Bevy Startup
Grind** connector and writes it to the app's database through the **Supabase Startup Mania**
connector, every hour (scheduled task `Bevy pull (Startup Mania app)` in the Startup Grind project
in claude.ai, which has both connectors). Migration `20261201000000_bevy_tickets.sql` has the functions it calls.

What happens to the rows: the app pairs each unclaimed ticket with logins whose email fits the
mask (same first letter, same length, same domain; one `*` per hidden character). Clear cases
confirm themselves at the end of every run (`bevy_pull_finish`) and when the person signs in:
sign-in email fits, role ticket, the only candidate on both sides, and the name matches (or the
account has no name yet and the email isn't gmail-type webmail). The rest wait in `/admin` for an
organizer. Confirming grants the ticket's role (source `bevy`, ref = Bevy attendee id,
claim-once) or marks an Expo listing paid. Organizers can undo any automatic one in `/admin` →
Bevy. Matches through an email someone typed (the order email on an access request, or the email a
provider says they paid with) always wait for an organizer.

- Events pulled: `portal.settings.bevy_event_ids` (starts as `[31950]`, SM3 on the Chicago
  dashboard). Add the hidden provider event here if there is one:
  `update portal.settings set value = '[31950, <id>]' where key = 'bevy_event_ids';`
- Health: every run is logged in `portal_private.bevy_pulls`. `/admin` → Bevy shows the last run,
  or a red box when it failed or nothing ran for 48 hours.
- Cost: when Bevy's attendee count equals ours, the task fetches nothing. Otherwise it pulls the
  whole list (the connector ignores `ordering` and always sorts by first name, so "just the new
  ones" isn't possible), and it does a full pull once a week anyway. Tickets missing from a full
  pull are marked gone (refunds).
- To run it now: fire the scheduled task, or paste the prompt below into any Claude session with
  both connectors.

## Task prompt

```
Pull the Bevy attendee list into the Startup Mania app. Use only the Bevy Startup Grind connector
(read-only: never change anything in Bevy) and the Supabase Startup Mania connector's execute_sql
on project nypoyjirtyqrjfhdgbho. Copy attendee data exactly as Bevy returns it: never retype,
guess or fix names or emails.

1. execute_sql: select value from portal.settings where key = 'bevy_event_ids';
   This is a JSON list of Bevy event ids. Do steps 2–5 for each id E.
2. execute_sql: select portal_private.bevy_pull_start(E);
   It returns {known, started_at, full_due}.
3. Bevy get_event_attendees(event_id = E, limit = 1). Its "count" is C.
   If C = known and full_due is false, nothing changed: go to step 5 with full = false.
   Otherwise full = true.
4. Fetch every attendee: get_event_attendees(event_id = E, limit = 100, offset = o) for
   o = 0, 100, 200, … while o < C. After each page, execute_sql:
     select portal_private.ingest_bevy_tickets(E, $bevy$[...]$bevy$::jsonb);
   with that page's attendees array, keeping only the keys id, first_name, last_name, email,
   ticket_title and created_date.
5. execute_sql: select portal_private.bevy_pull_finish(E, '<started_at>', C, <full>);
If a Bevy or SQL call still fails after one retry, record it and move on to the next event:
  select portal_private.bevy_pull_finish(E, '<started_at>', null, false, '<short error>');

Reply with one line per event: active tickets, gone, confirmed automatically, matches waiting for
organizers, and any error.
```
