-- Tests for migration 20261201000000_bevy_tickets.sql: masked-email matching, the pull
-- (database sessions only), likely matches, confirming a ticket (role / listing payment / request),
-- claim-once, gone tickets, pull status, provider ticket link. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000b7101', 'boss@example.com'),        -- admin
  ('00000000-0000-0000-0000-0000000b7102', 'founder@sisu.company'),    -- applicant (one of the 64)
  ('00000000-0000-0000-0000-0000000b7103', 'anna@example.com'),        -- plain account, bought with another email
  ('00000000-0000-0000-0000-0000000b7104', 'prov@acme.co'),            -- provider with an unpublished listing
  ('00000000-0000-0000-0000-0000000b7105', 'nobody@example.com');      -- plain account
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
  assert (r ->> 'matches_waiting')::int = 3, 'three likely matches (host row, nobody, demo ignored): ' || r::text;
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
    $q$select portal.admin_set_provider_ticket_url('https://example.com')$q$,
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
  assert (select count(*) from portal.admin_bevy_matches()) = 3, 'three matches';

  select * into m from portal.admin_bevy_matches() where attendee_id = '101';
  assert m.person_id = public.t_person('founder@sisu.company') and m.via = 'email' and m.name_match
     and m.kind = 'competing_founder', 'competitor pass fits the applicant by sign-in email and name';
  assert (select name_match from portal.admin_bevy_matches() limit 1), 'name matches sort first';

  select * into m from portal.admin_bevy_matches() where attendee_id = '102';
  assert m.person_id = public.t_person('anna@example.com') and m.via = 'order_email'
     and m.request_id is not null and not m.name_match, 'startup pass fits the request''s order email';

  select * into m from portal.admin_bevy_matches() where attendee_id = '103';
  assert m.kind = 'listing:matching' and m.provider_id = '00000000-0000-0000-0000-0000000b7301',
         'listing ticket fits the provider';

  -- Confirm the competitor pass: role, claim-once.
  v := portal.admin_claim_bevy_ticket('101', public.t_person('founder@sisu.company'));
  assert v = 'role', 'gave a role';
  assert exists (select 1 from portal.entitlements where person_id = public.t_person('founder@sisu.company')
                 and role = 'competing_founder' and source = 'bevy' and source_ref = '101' and revoked_at is null),
         'competing_founder from Bevy ticket 101';
  assert (select claimed_by = public.t_person('founder@sisu.company') and claimed_actor is not null
          from portal.bevy_tickets where attendee_id = '101'), 'ticket claimed';
  assert portal.admin_claim_bevy_ticket('101', public.t_person('founder@sisu.company')) = 'already',
         'confirming again for the same person is a no-op';
  begin
    perform portal.admin_claim_bevy_ticket('101', public.t_person('nobody@example.com'));
    assert false, 'ticket claimed twice';
  exception when unique_violation then null;
  end;

  -- Startup pass for the requester: role + request approved.
  perform portal.admin_claim_bevy_ticket('102', public.t_person('anna@example.com'));
  assert (select status = 'approved' and decided_by is not null from portal.access_requests
          where person_id = public.t_person('anna@example.com')), 'their request is approved';
  assert exists (select 1 from portal.entitlements where person_id = public.t_person('anna@example.com')
                 and role = 'attendee' and source_ref = '102'), 'attendee from Bevy ticket 102';

  -- Listing ticket: payment recorded, level follows the ticket (unpublished), no role.
  assert portal.admin_claim_bevy_ticket('103', public.t_person('prov@acme.co')) = 'payment', 'payment';
  assert exists (select 1 from portal.provider_payments where email = 'prov@acme.co' and source = 'bevy'
                 and source_ref = '103' and ticket like 'Services Expo%'), 'payment recorded';
  assert (select level = 'matching' from portal.providers where id = '00000000-0000-0000-0000-0000000b7301'),
         'level set from the ticket';
  assert not exists (select 1 from portal.entitlements where person_id = public.t_person('prov@acme.co')),
         'a paid listing grants no role (publishing does)';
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
    {"id": 106, "first_name": "Nob", "last_name": "Ody", "email": "n*****@example.com", "ticket_title": "Mystery Thing"}
  ]$j$);
  r := portal_private.bevy_pull_finish(31950, now() - interval '1 hour', 5, true);
  assert (r ->> 'gone')::int = 1 and (select gone_at is not null from portal.bevy_tickets where attendee_id = '105'),
         'missing from a full pull: gone: ' || r::text;
  assert (select registered_at is not null from portal.bevy_tickets where attendee_id = '101'),
         'a row without created_date keeps its registration time';
  assert (r ->> 'matches_waiting')::int = 1, 'unknown ticket type still offered: ' || r::text;

  r := portal_private.bevy_pull_finish(31950, now(), null, false, 'Bevy connector: 503');
  assert (select count(*) from portal_private.bevy_pulls where not ok) = 1, 'failure logged';
end $$;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$
declare s record;
begin
  select * into s from portal.admin_bevy_status();
  assert s.last_run_ok = false and s.last_error like 'Bevy connector%' and s.last_success_at is not null
     and s.tickets = 4 and s.unclaimed = 1, 'status shows the failure and the counts';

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

reset role;
do $$
declare f text;
begin
  foreach f in array array['portal.admin_claim_bevy_ticket(text,uuid,portal.role)', 'portal.admin_bevy_matches()',
    'portal.admin_bevy_status()', 'portal.admin_set_provider_ticket_url(text)'] loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon can run ' || f;
    assert (select not prosecdef from pg_proc where oid = f::regprocedure), f || ' must be security invoker';
  end loop;
  foreach f in array array['portal_private.ingest_bevy_tickets(bigint,jsonb)', 'portal_private.bevy_pull_start(bigint)',
    'portal_private.bevy_pull_finish(bigint,timestamptz,integer,boolean,text)', 'portal_private.bevy_match_rows()'] loop
    assert not has_function_privilege('authenticated', f, 'execute'), 'app users can run ' || f;
  end loop;
  assert not has_table_privilege('anon', 'portal.bevy_tickets', 'select'), 'anon can''t read tickets';
  assert not has_table_privilege('authenticated', 'portal.bevy_tickets', 'insert'), 'no direct writes';
end $$;

\echo 'bevy_tickets: all assertions passed'
rollback;
