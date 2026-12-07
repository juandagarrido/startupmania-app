-- Tests for migration 20261201000000_bevy_tickets.sql: masked-email matching, the pull
-- (database sessions only), likely matches, clear cases confirming themselves (after a pull and at
-- sign-in), confirming a ticket (role / listing payment / request), undo, claim-once, gone
-- tickets, pull status, provider ticket link, the email a provider paid with, paid listings nobody
-- fits. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000b7101', 'boss@example.com'),        -- admin
  ('00000000-0000-0000-0000-0000000b7102', 'founder@sisu.company'),    -- applicant (one of the 64)
  ('00000000-0000-0000-0000-0000000b7103', 'anna@example.com'),        -- plain account, bought with another email
  ('00000000-0000-0000-0000-0000000b7104', 'prov@acme.co'),            -- provider with an unpublished listing
  ('00000000-0000-0000-0000-0000000b7105', 'nobody@example.com'),      -- plain account
  ('00000000-0000-0000-0000-0000000b7108', 'zoe@beta.io');             -- provider who paid with another email
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'boss@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recBEVYTEST00001' from portal.people where email = 'founder@sisu.company';
update portal.people set first_name = 'Eugenia', last_name = 'Di Marco' where email = 'founder@sisu.company';
insert into portal.access_requests (person_id, ticket, order_email)
select id, 'attendee', 'ana.gomez99@gmail.com' from portal.people where email = 'anna@example.com';
insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000b7201', 'service_business', 'Acme Advisors');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
select '00000000-0000-0000-0000-0000000b7301', id, '00000000-0000-0000-0000-0000000b7201', 'directory',
       'Books', 'Startups', 'acme.co', true
from portal.people where email = 'prov@acme.co';
insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000b7202', 'service_business', 'Beta Law');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
select '00000000-0000-0000-0000-0000000b7302', id, '00000000-0000-0000-0000-0000000b7202', 'directory',
       'Law', 'Startups', 'beta.io', true
from portal.people where email = 'zoe@beta.io';
-- A demo person whose email fits a mask must never be offered.
insert into portal.people (email, is_demo) values ('xavie@gmail.com', true);

create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
do $$ begin
  assert portal_private.bevy_mask_matches('Founder@SISU.company', 'f******@sisu.company'), 'case-insensitive fit';
  assert not portal_private.bevy_mask_matches('found@sisu.company', 'f******@sisu.company'), 'length must match';
  assert not portal_private.bevy_mask_matches('founder@sisu.co', 'f******@sisu.company'), 'domain must match';
  assert not portal_private.bevy_mask_matches('gounder@sisu.company', 'f******@sisu.company'), 'first letter must match';
  assert portal_private.bevy_mask_matches('a@b.co', 'a@b.co'), 'a full email has to be equal';
  assert not portal_private.bevy_mask_matches('x@b.co', '@b.co.'), 'no local part: no match';

  assert portal_private.bevy_ticket_kind('Tournament Competitor Pass') = 'competing_founder';
  assert portal_private.bevy_ticket_kind('Startup Pass') = 'attendee';
  assert portal_private.bevy_ticket_kind('Attendee Tickets') = 'attendee';
  assert portal_private.bevy_ticket_kind('Guest Pass') = 'guest';
  assert portal_private.bevy_ticket_kind('Services Expo - Directory') = 'listing:directory';
  assert portal_private.bevy_ticket_kind('Expo Listing: Directory + Matching') = 'listing:matching';
  assert portal_private.bevy_ticket_kind('Services Expo Listing (Early)') = 'listing:matching';
  assert portal_private.bevy_ticket_kind('Sponsor') is null;
  assert portal_private.bevy_ticket_kind(null) is null;
  assert portal_private.fold_name(' González ') = 'gonzalez';
  assert portal_private.is_webmail('gmail.com') and portal_private.is_webmail('Yahoo.co.uk')
     and portal_private.is_webmail('outlook.com') and portal_private.is_webmail('icloud.com');
  assert not portal_private.is_webmail('sisu.company') and not portal_private.is_webmail('gmailer.com')
     and not portal_private.is_webmail('lee.dev'), 'company domains are not webmail';
end $$;

-- ---------------------------------------------------------------------------
-- The pull (no auth.uid(): the scheduled task / SQL editor)
-- ---------------------------------------------------------------------------
create temp table t_pull as select portal_private.bevy_pull_start(31950) as s;
do $$
declare s jsonb := (select s from t_pull); r jsonb;
begin
  assert (s ->> 'known')::int = 0 and (s ->> 'full_due')::boolean, 'first pull: nothing known, full due';
  r := portal_private.ingest_bevy_tickets(31950, $j$[
    {"id": 101, "first_name": "Eugenia", "last_name": "Di Marco", "email": "f******@sisu.company",
     "ticket_title": "Tournament Competitor Pass", "created_date": "2027-01-20T10:00:00Z", "is_checked_in": false},
    {"id": 102, "first_name": "Ana", "last_name": "Gómez", "email": "a**********@gmail.com",
     "ticket_title": "Startup Pass", "created_date": "2027-01-21T10:00:00Z"},
    {"id": 103, "first_name": "Pat", "last_name": "Rov", "email": "p***@acme.co",
     "ticket_title": "Services Expo Listing - Matching (Early)", "created_date": "2027-01-22T10:00:00Z"},
    {"id": 104, "first_name": "Host", "last_name": "Person", "email": "f******@sisu.company", "ticket_title": null},
    {"id": 105, "first_name": "Xavi", "last_name": "Er", "email": "x****@gmail.com", "ticket_title": "Startup Pass"},
    {"first_name": "No", "last_name": "Id"}
  ]$j$);
  assert (r ->> 'new')::int = 5 and (r ->> 'bad')::int = 1, 'ingest: ' || r::text;
  r := portal_private.bevy_pull_finish(31950, (s ->> 'started_at')::timestamptz, 5, true);
  assert (r ->> 'active')::int = 5 and (r ->> 'gone')::int = 0 and not (r ->> 'count_mismatch')::boolean,
         'finish: ' || r::text;
  -- 101 fits the applicant's own email and name, 103 a nameless provider on a company domain:
  -- both confirmed by themselves. 102 fits only a request's order email: it waits.
  -- Host row, nobody, demo: ignored.
  assert (r ->> 'auto_confirmed')::int = 2 and (r ->> 'matches_waiting')::int = 1,
         'two confirmed by themselves, one waiting: ' || r::text;
  assert exists (select 1 from portal.entitlements where person_id = public.t_person('founder@sisu.company')
                 and role = 'competing_founder' and source = 'bevy' and source_ref = '101' and revoked_at is null),
         'competing_founder from Bevy ticket 101';
  assert (select claimed_auto and claimed_actor is null and claimed_by = public.t_person('founder@sisu.company')
          from portal.bevy_tickets where attendee_id = '101'), 'claimed automatically';
  assert exists (select 1 from portal.audit_log where action = 'bevy.ticket_auto_claimed'
                 and actor_id is null), 'auto claim audited';
  assert (select first_name = 'Eugenia' from portal.people where email = 'founder@sisu.company'),
         'names already there are kept';
  -- The listing payment: recorded, level follows the ticket (unpublished), no role.
  assert exists (select 1 from portal.provider_payments where email = 'prov@acme.co' and source = 'bevy'
                 and source_ref = '103' and ticket like 'Services Expo%'), 'payment recorded by itself';
  assert (select level = 'matching' from portal.providers where id = '00000000-0000-0000-0000-0000000b7301'),
         'level set from the ticket';
  assert not exists (select 1 from portal.entitlements where person_id = public.t_person('prov@acme.co')),
         'a paid listing grants no role (publishing does)';
  assert (portal_private.bevy_pull_start(31950) ->> 'known')::int = 5
     and not (portal_private.bevy_pull_start(31950) ->> 'full_due')::boolean, 'next pull knows 5, full not due';
end $$;

-- ---------------------------------------------------------------------------
-- Non-organizers: no tickets, no matches, no pull
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7105';
do $$
declare stmt text;
begin
  assert (select count(*) from portal.bevy_tickets) = 0, 'non-admin reads no tickets';
  foreach stmt in array array[
    $q$select portal.admin_bevy_matches()$q$,
    $q$select portal.admin_bevy_status()$q$,
    $q$select portal.admin_claim_bevy_ticket('105', portal_private.current_person_id())$q$,
    $q$select portal.admin_release_bevy_ticket('101')$q$,
    $q$select portal.admin_set_provider_ticket_url('https://example.com')$q$,
    $q$select portal.admin_bevy_unmatched_listings()$q$,
    $q$select portal_private.ingest_bevy_tickets(31950, '[]')$q$,
    $q$select portal_private.bevy_pull_finish(31950, now(), 0, true)$q$
  ] loop
    begin
      execute stmt;
      assert false, 'non-admin ran: ' || stmt;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Organizer: matches, then confirm each
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$
declare m record; v text;
begin
  -- Even organizers can't run the pull from the app.
  begin perform portal_private.ingest_bevy_tickets(31950, '[]'); assert false, 'admin ingested from the app';
  exception when insufficient_privilege then null; end;

  assert (select count(*) from portal.bevy_tickets) = 5, 'admin reads tickets';
  assert (select count(*) from portal.admin_bevy_matches()) = 1, 'one match';

  select * into m from portal.admin_bevy_matches() where attendee_id = '102';
  assert m.person_id = public.t_person('anna@example.com') and m.via = 'order_email'
     and m.request_id is not null and not m.name_match, 'startup pass fits the request''s order email';


  -- The auto-confirmed competitor pass: claim-once holds, confirming again is a no-op.
  assert portal.admin_claim_bevy_ticket('101', public.t_person('founder@sisu.company')) = 'already',
         'confirming again for the same person is a no-op';
  begin
    perform portal.admin_claim_bevy_ticket('101', public.t_person('nobody@example.com'));
    assert false, 'ticket claimed twice';
  exception when unique_violation then null;
  end;

  -- Undo it: the role goes, the ticket is offered again, and never confirms itself again.
  perform portal.admin_release_bevy_ticket('101');
  assert not exists (select 1 from portal.entitlements where source = 'bevy' and source_ref = '101'),
         'undo removes the role';
  assert (select claimed_by is null and released_at is not null and not claimed_auto
          from portal.bevy_tickets where attendee_id = '101'), 'ticket free again, marked released';
  select * into m from portal.admin_bevy_matches() where attendee_id = '101';
  assert m.person_id = public.t_person('founder@sisu.company') and m.via = 'email' and m.name_match
     and m.kind = 'competing_founder', 'offered to organizers again';
  assert (select name_match from portal.admin_bevy_matches() limit 1), 'name matches sort first';
  assert exists (select 1 from portal.audit_log where action = 'bevy.ticket_released'
                 and (detail ->> 'was_auto')::boolean), 'undo audited';
  v := portal.admin_claim_bevy_ticket('101', public.t_person('founder@sisu.company'));
  assert v = 'role' and (select not claimed_auto and claimed_actor is not null
                         from portal.bevy_tickets where attendee_id = '101'), 'organizer confirms it by hand';

  -- Startup pass for the requester: role + request approved.
  perform portal.admin_claim_bevy_ticket('102', public.t_person('anna@example.com'));
  assert (select status = 'approved' and decided_by is not null from portal.access_requests
          where person_id = public.t_person('anna@example.com')), 'their request is approved';
  assert exists (select 1 from portal.entitlements where person_id = public.t_person('anna@example.com')
                 and role = 'attendee' and source_ref = '102'), 'attendee from Bevy ticket 102';

  -- Listing payment: undo removes the payment; the organizer confirms it by hand.
  perform portal.admin_release_bevy_ticket('103');
  assert not exists (select 1 from portal.provider_payments where source_ref = '103'), 'undo removes the payment';
  select * into m from portal.admin_bevy_matches() where attendee_id = '103';
  assert m.kind = 'listing:matching' and m.provider_id = '00000000-0000-0000-0000-0000000b7301',
         'listing ticket offered to organizers again';
  assert portal.admin_claim_bevy_ticket('103', public.t_person('prov@acme.co')) = 'payment', 'payment';
  assert exists (select 1 from portal.provider_payments where email = 'prov@acme.co' and source_ref = '103'),
         'payment recorded';
  begin
    perform portal.admin_claim_bevy_ticket('105', public.t_person('nobody@example.com'), 'provider');
    assert false, 'paid listing for someone without one';
  exception when invalid_parameter_value then null;
  end;

  assert (select count(*) from portal.admin_bevy_matches()) = 0, 'nothing left to confirm';
  assert (select count(*) from portal.audit_log where action = 'bevy.ticket_claimed') = 3, 'audited';
end $$;

-- ---------------------------------------------------------------------------
-- Later pulls: refunds go, unknown ticket types need a role, failures show up
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claim.sub = '';
do $$
declare v_start timestamptz := clock_timestamp(); r jsonb;
begin
  -- Rows written in this transaction share now(); pretend the first pull was yesterday.
  update portal.bevy_tickets set last_seen_at = now() - interval '1 day';
  perform portal_private.ingest_bevy_tickets(31950, $j$[
    {"id": 101, "first_name": "Eugenia", "last_name": "Di Marco", "email": "f******@sisu.company", "ticket_title": "Tournament Competitor Pass"},
    {"id": 102, "first_name": "Ana", "last_name": "Gómez", "email": "a**********@gmail.com", "ticket_title": "Startup Pass"},
    {"id": 103, "first_name": "Pat", "last_name": "Rov", "email": "p***@acme.co", "ticket_title": "Services Expo Listing - Matching (Early)"},
    {"id": 104, "first_name": "Host", "last_name": "Person", "email": "f******@sisu.company", "ticket_title": null},
    {"id": 106, "first_name": "Nob", "last_name": "Ody", "email": "n*****@example.com", "ticket_title": "Mystery Thing"},
    {"id": 107, "first_name": "Sam", "last_name": "Lee", "email": "s**@lee.dev", "ticket_title": "Startup Pass"},
    {"id": 108, "first_name": "Kim", "last_name": "Park", "email": "k***@gmail.com", "ticket_title": "Startup Pass"},
    {"id": 109, "first_name": "Zoe", "last_name": "Beta", "email": "b******@beta.io", "ticket_title": "Services Expo - Directory"}
  ]$j$);
  r := portal_private.bevy_pull_finish(31950, now() - interval '1 hour', 8, true);
  assert (r ->> 'gone')::int = 1 and (select gone_at is not null from portal.bevy_tickets where attendee_id = '105'),
         'missing from a full pull: gone: ' || r::text;
  assert (select registered_at is not null from portal.bevy_tickets where attendee_id = '101'),
         'a row without created_date keeps its registration time';
  assert (r ->> 'matches_waiting')::int = 1 and (r ->> 'auto_confirmed')::int = 0,
         'unknown ticket type offered, never confirmed by itself; 107/108 have no login yet, '
         '109 fits nobody: ' || r::text;

  r := portal_private.bevy_pull_finish(31950, now(), null, false, 'Bevy connector: 503');
  assert (select count(*) from portal_private.bevy_pulls where not ok) = 1, 'failure logged';
  assert (select not last_run_ok and last_error like 'Bevy connector%' and last_success_at is not null
          from portal_private.admin_bevy_status()), 'status shows the failure';
end $$;

-- Sign-in: a fresh login (no name yet) whose company email fits a ticket gets in right away and
-- takes the ticket's name; a nameless gmail login waits for an organizer.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000b7106', 'sam@lee.dev'),
  ('00000000-0000-0000-0000-0000000b7107', 'kimp@gmail.com');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7106';
do $$ begin
  assert portal.claim_my_bevy_ticket() = 1, 'company email fits: confirmed at sign-in';
  assert portal_private.has_role('attendee'), 'and they have access';
  assert (select first_name = 'Sam' and last_name = 'Lee' from portal.people
          where id = portal_private.current_person_id()), 'name filled from the ticket';
  assert portal.claim_my_bevy_ticket() = 0, 'nothing more to claim';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7107';
do $$ begin
  assert portal.claim_my_bevy_ticket() = 0, 'nameless gmail login: no automatic match';
  assert not portal_private.has_role('attendee'), 'still waiting';
end $$;
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select (portal_private.bevy_pull_finish(31950, now(), 8, false) ->> 'auto_confirmed')::int) = 0,
         'the daily run doesn''t take it either';
  assert exists (select 1 from portal_private.bevy_match_rows() where attendee_id = '108'
                 and person_id = public.t_person('kimp@gmail.com')), 'it waits for an organizer';
  -- An undone ticket never confirms itself again, even when it's a clear case.
  update portal.bevy_tickets set released_at = now() where attendee_id = '108';
  update portal.people set first_name = 'Kim', last_name = 'Park' where email = 'kimp@gmail.com';
  assert portal_private.bevy_auto_claim() = 0, 'released ticket stays with the organizers';
  update portal.bevy_tickets set released_at = null where attendee_id = '108';
  assert portal_private.bevy_auto_claim() = 1, 'with the name it would have been a clear case';
end $$;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$
declare s record;
begin
  select * into s from portal.admin_bevy_status();
  assert s.last_run_ok = true and s.tickets = 7 and s.unclaimed = 2,
         'status: last run ok, 7 tickets, 106 and 109 unclaimed: ' || row_to_json(s)::text;
  assert (select count(*) from portal.bevy_tickets where claimed_auto) = 2, 'two confirmed by themselves';

  begin
    perform portal.admin_claim_bevy_ticket('106', public.t_person('nobody@example.com'));
    assert false, 'unknown ticket type claimed without a role';
  exception when invalid_parameter_value then null;
  end;
  perform portal.admin_claim_bevy_ticket('106', public.t_person('nobody@example.com'), 'guest');
  assert exists (select 1 from portal.entitlements where person_id = public.t_person('nobody@example.com')
                 and role = 'guest' and source_ref = '106'), 'organizer picked the role';

  -- Provider ticket link.
  begin perform portal.admin_set_provider_ticket_url('http://example.com'); assert false, 'http link';
  exception when invalid_parameter_value then null; end;
  perform portal.admin_set_provider_ticket_url(' https://www.startupgrind.com/events/details/x ');
  assert (select value #>> '{}' from portal.settings where key = 'provider_ticket_url')
         = 'https://www.startupgrind.com/events/details/x', 'link saved';
  perform portal.admin_set_provider_ticket_url('');
  assert (select value = 'null'::jsonb from portal.settings where key = 'provider_ticket_url'), 'link cleared';
end $$;

-- The provider sees their own payment (to stop showing the pay link).
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7104';
do $$ begin
  assert (select count(*) from portal.provider_payments) = 1, 'provider reads their payment';
end $$;

-- Paid in Bevy, no listing fits: 109 (billing@beta.io) is listed for organizers.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$
declare u record;
begin
  select * into u from portal.admin_bevy_unmatched_listings();
  assert u.attendee_id = '109' and u.ticket_name = 'Zoe Beta' and u.masked_email = 'b******@beta.io'
     and u.kind = 'listing:directory' and (select count(*) from portal.admin_bevy_unmatched_listings()) = 1,
         'paid listing nobody fits: ' || row_to_json(u)::text;
end $$;

-- Zoe says which email she paid with. Only she reads it; it's matched for an organizer to confirm.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7108';
do $$ begin
  begin perform portal.set_my_payment_email('not-an-email'); assert false, 'bad email saved';
  exception when invalid_parameter_value then null; end;
  perform portal.set_my_payment_email(' Billing@Beta.io ');
  assert (select email = 'billing@beta.io' from portal.provider_payment_emails), 'saved, trimmed';
  perform portal.set_my_payment_email('billing@beta.io');
  assert (select count(*) from portal.provider_payment_emails) = 1, 'one per listing';
  assert portal.claim_my_bevy_ticket() = 0, 'a typed email never confirms by itself';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7105';
do $$ begin
  assert (select count(*) from portal.provider_payment_emails) = 0, 'others can''t read it';
  begin perform portal.set_my_payment_email('x@y.co'); assert false, 'saved without a listing';
  exception when no_data_found then null; end;
  begin insert into portal.provider_payment_emails values ('00000000-0000-0000-0000-0000000b7302', 'x@y.co');
    assert false, 'direct write';
  exception when insufficient_privilege then null; end;
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$
declare m record;
begin
  assert (select count(*) from portal.admin_bevy_unmatched_listings()) = 0, 'no longer unmatched';
  select * into m from portal.admin_bevy_matches() where attendee_id = '109';
  assert m.person_id = public.t_person('zoe@beta.io') and m.via = 'payment_email'
     and m.provider_id = '00000000-0000-0000-0000-0000000b7302', 'matched through the payment email';
  assert portal.admin_claim_bevy_ticket('109', m.person_id) = 'payment', 'organizer confirms';
  assert exists (select 1 from portal.provider_payments where email = 'zoe@beta.io' and source_ref = '109'),
         'payment recorded under her sign-in email (what her listing page reads)';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7108';
do $$ begin
  perform portal.set_my_payment_email('');
  assert (select count(*) from portal.provider_payment_emails) = 0, 'cleared';
end $$;

reset role;
do $$
declare f text;
begin
  foreach f in array array['portal.admin_claim_bevy_ticket(text,uuid,portal.role)', 'portal.admin_bevy_matches()',
    'portal.admin_bevy_status()', 'portal.admin_set_provider_ticket_url(text)',
    'portal.admin_release_bevy_ticket(text)', 'portal.claim_my_bevy_ticket()',
    'portal.set_my_payment_email(text)', 'portal.admin_bevy_unmatched_listings()'] loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon can run ' || f;
    assert (select not prosecdef from pg_proc where oid = f::regprocedure), f || ' must be security invoker';
  end loop;
  foreach f in array array['portal_private.ingest_bevy_tickets(bigint,jsonb)', 'portal_private.bevy_pull_start(bigint)',
    'portal_private.bevy_pull_finish(bigint,timestamptz,integer,boolean,text)', 'portal_private.bevy_match_rows()',
    'portal_private.bevy_auto_claim(uuid)', 'portal_private.claim_bevy_ticket(text,uuid,portal.role,uuid,boolean)'] loop
    assert not has_function_privilege('authenticated', f, 'execute'), 'app users can run ' || f;
  end loop;
  assert not has_table_privilege('anon', 'portal.bevy_tickets', 'select'), 'anon can''t read tickets';
  assert not has_table_privilege('authenticated', 'portal.bevy_tickets', 'insert'), 'no direct writes';
  assert not has_table_privilege('anon', 'portal.provider_payment_emails', 'select'), 'anon can''t read payment emails';
  assert not has_table_privilege('authenticated', 'portal.provider_payment_emails', 'update'), 'no direct updates';
end $$;

\echo 'bevy_tickets: all assertions passed'
rollback;
