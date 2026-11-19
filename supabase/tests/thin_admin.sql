-- Tests for migration 20261119000000_thin_admin.sql: organizer-only role grants/revokes,
-- memberships, Expo close date, Bevy CSV import, access requests. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a7101', 'boss@example.com'),      -- admin
  ('00000000-0000-0000-0000-0000000a7102', 'founder@example.com'),   -- applicant
  ('00000000-0000-0000-0000-0000000a7103', 'newbie@example.com');    -- plain account

insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'boss@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recADMINTEST0001' from portal.people where email = 'founder@example.com';
update portal.people set first_name = 'Fran' where email = 'founder@example.com';
insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000a7201', 'startup', 'Founder Startup');

create function public.t_person(p_email text) returns uuid language sql stable as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------------------
-- Non-organizers are refused everywhere
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7102';
do $$
declare stmt text;
begin
  foreach stmt in array array[
    $q$select portal.admin_grant_role(public.t_person('founder@example.com'), 'admin')$q$,
    $q$select portal.admin_revoke_entitlement((select id from portal.entitlements limit 1))$q$,
    $q$select portal.admin_set_membership(public.t_person('founder@example.com'), '00000000-0000-0000-0000-0000000a7201', true)$q$,
    $q$select portal.admin_set_expo_close(now())$q$,
    $q$select portal.admin_import_bevy('[]')$q$,
    $q$select portal.admin_decide_access_request(gen_random_uuid(), true)$q$
  ] loop
    begin
      execute stmt;
      assert false, 'non-admin ran: ' || stmt;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- Roles
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7101';
do $$
declare e1 uuid; e2 uuid; v_founder uuid := public.t_person('founder@example.com');
begin
  e1 := portal.admin_grant_role(v_founder, 'competing_founder');
  e2 := portal.admin_grant_role(v_founder, 'competing_founder');
  assert e1 = e2, 'granting twice reuses the entitlement';
  assert (select source = 'manual' and granted_by = portal_private.current_person_id() and revoked_at is null
          from portal.entitlements where id = e1), 'manual grant by the admin';

  perform portal.admin_revoke_entitlement(e1);
  assert (select revoked_at is not null from portal.entitlements where id = e1), 'revoked';
  e2 := portal.admin_grant_role(v_founder, 'competing_founder');
  assert e2 = e1 and (select revoked_at is null from portal.entitlements where id = e1),
         're-grant reactivates the same row';

  -- The Airtable applicant entitlement can be revoked too (the sync won't re-grant it).
  perform portal.admin_revoke_entitlement(
    (select id from portal.entitlements where person_id = v_founder and role = 'applicant'));
  assert (select revoked_at is not null from portal.entitlements where person_id = v_founder and role = 'applicant'),
         'applicant revoked';

  begin
    perform portal.admin_grant_role(v_founder, 'provider');
    assert false, 'granted provider by hand';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform portal.admin_revoke_entitlement(
      (select id from portal.entitlements where role = 'admin' and person_id = portal_private.current_person_id()));
    assert false, 'revoked the last organizer';
  exception when invalid_parameter_value then null;
  end;
  assert exists (select 1 from portal.audit_log where action = 'role.granted')
     and exists (select 1 from portal.audit_log where action = 'role.revoked'), 'audited';
end $$;

-- A provider entitlement from publishing can't be revoked here.
reset role;
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'provider', 'manual', 'provider:00000000-0000-0000-0000-000000000000'
from portal.people where email = 'newbie@example.com';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7101';
do $$ begin
  begin
    perform portal.admin_revoke_entitlement((select id from portal.entitlements where role = 'provider'));
    assert false, 'revoked a publish-granted provider role';
  exception when invalid_parameter_value then null;
  end;
end $$;
reset role;
delete from portal.entitlements where role = 'provider';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7101';

-- ---------------------------------------------------------------------------
-- Memberships + Expo close date
-- ---------------------------------------------------------------------------
do $$
declare v_founder uuid := public.t_person('founder@example.com');
begin
  perform portal.admin_set_membership(v_founder, '00000000-0000-0000-0000-0000000a7201', true);
  perform portal.admin_set_membership(v_founder, '00000000-0000-0000-0000-0000000a7201', true);
  assert (select count(*) from portal.memberships where person_id = v_founder) = 1, 'connected once';
  perform portal.admin_set_membership(v_founder, '00000000-0000-0000-0000-0000000a7201', false);
  assert (select count(*) from portal.memberships where person_id = v_founder) = 0, 'disconnected';

  perform portal.admin_set_expo_close(now() - interval '1 hour');
  assert not portal.expo_is_open(), 'past close date closes the Expo';
  perform portal.admin_set_expo_close(null);
  assert portal.expo_is_open(), 'clearing reopens it';
  perform portal.admin_set_expo_close(now() + interval '30 days');
  assert portal.expo_is_open(), 'future close date: still open';
end $$;

-- ---------------------------------------------------------------------------
-- Bevy import
-- ---------------------------------------------------------------------------
do $$
declare res jsonb; rows jsonb := $j$[
  {"email": "Attendee@Example.com", "first_name": "Ann", "last_name": "Tendee", "role": "attendee", "ref": "1001"},
  {"email": "guest@example.com", "first_name": "Gus", "last_name": "Guest", "role": "guest", "ref": "1002"},
  {"email": "founder@example.com", "first_name": "Frances", "last_name": "Founder", "role": "competing_founder", "ref": "1003"},
  {"email": "not-an-email", "first_name": "X", "role": "attendee", "ref": "1004"},
  {"email": "admin-wannabe@example.com", "role": "admin", "ref": "1005"},
  {"email": "noref@example.com", "role": "attendee", "ref": ""}
]$j$;
begin
  res := portal.admin_import_bevy(rows);
  assert (res ->> 'people_created')::int = 2 and (res ->> 'granted')::int = 3
     and (res ->> 'already')::int = 0 and jsonb_array_length(res -> 'skipped') = 3,
     'first import: ' || res::text;
  assert (select first_name = 'Ann' and last_name = 'Tendee' from portal.people where email = 'attendee@example.com'),
         'new person created with names';
  assert (select first_name = 'Fran' and last_name = 'Founder' from portal.people where email = 'founder@example.com'),
         'existing person: only blank names filled';
  assert (select count(*) from portal.entitlements where source = 'bevy') = 3, 'three bevy entitlements';
  assert not exists (select 1 from portal.entitlements where role = 'admin' and source = 'bevy'),
         'import never grants admin';

  res := portal.admin_import_bevy(rows);
  assert (res ->> 'people_created')::int = 0 and (res ->> 'granted')::int = 0 and (res ->> 'already')::int = 3,
         're-import changes nothing: ' || res::text;

  -- Claim-once: the same ticket id for a different email is skipped.
  res := portal.admin_import_bevy('[{"email": "thief@example.com", "role": "attendee", "ref": "1001"}]');
  assert (res -> 'skipped' -> 0 ->> 'reason') = 'claimed' and (res ->> 'people_created')::int = 0,
         'claimed ticket stays with its owner: ' || res::text;

  -- A revoked Bevy ticket stays revoked on re-import.
  perform portal.admin_revoke_entitlement((select id from portal.entitlements where source = 'bevy' and source_ref = '1002'));
  res := portal.admin_import_bevy(rows);
  assert (select revoked_at is not null from portal.entitlements where source = 'bevy' and source_ref = '1002'),
         'revoked stays revoked';
  assert exists (select 1 from portal.audit_log where action = 'bevy.imported'), 'import audited';
end $$;

-- An imported attendee signs in later: the login links to the imported person, roles included.
reset role;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000a7104', 'attendee@example.com');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7104';
do $$ begin
  assert portal_private.has_role('attendee'), 'imported attendee has access on first sign-in';
  assert portal.can_browse_directory(), 'and can browse the directory';
end $$;

-- ---------------------------------------------------------------------------
-- Access requests
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7103';
insert into portal.access_requests (person_id, ticket, order_email, note)
values (portal_private.current_person_id(), 'attendee', 'Work@Example.com', 'Bought on Nov 18');
do $$ begin
  assert (select count(*) from portal.access_requests) = 1, 'requester sees their request';
  begin
    insert into portal.access_requests (person_id, ticket)
    values (portal_private.current_person_id(), 'guest');
    assert false, 'two pending requests';
  exception when unique_violation then null;
  end;
  begin
    insert into portal.access_requests (person_id, ticket)
    values (public.t_person('founder@example.com'), 'attendee');
    assert false, 'requested for someone else';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into portal.access_requests (person_id, ticket, status)
    values (portal_private.current_person_id(), 'attendee', 'approved');
    assert false, 'self-approved';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into portal.access_requests (person_id, ticket)
    values (portal_private.current_person_id(), 'admin');
    assert false, 'asked for admin';
  exception when check_violation then null;
  end;
  begin
    update portal.access_requests set status = 'approved';
    assert false, 'updated own request';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Others don't see it; the admin does and approves.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7102';
do $$ begin
  assert (select count(*) from portal.access_requests) = 0, 'other people don''t see requests';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7101';
do $$
declare v_req uuid := (select id from portal.access_requests);
begin
  perform portal.admin_decide_access_request(v_req, true);
  assert (select status = 'approved' and decided_at is not null from portal.access_requests where id = v_req), 'approved';
  assert exists (select 1 from portal.entitlements
                 where person_id = public.t_person('newbie@example.com') and role = 'attendee'
                   and source = 'bevy' and source_ref = 'request:' || v_req and revoked_at is null),
         'approval grants the ticket role';
  begin
    perform portal.admin_decide_access_request(v_req, false);
    assert false, 'decided twice';
  exception when invalid_parameter_value then null;
  end;
end $$;

-- A second request (after the first was decided) can be declined.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7103';
insert into portal.access_requests (person_id, ticket) values (portal_private.current_person_id(), 'guest');
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a7101';
do $$ begin
  perform portal.admin_decide_access_request((select id from portal.access_requests where status = 'pending'), false);
  assert not exists (select 1 from portal.entitlements
                     where person_id = public.t_person('newbie@example.com') and role = 'guest'),
         'declined: no role';
end $$;

-- ---------------------------------------------------------------------------
-- SQL editor path + privileges
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claim.sub = '';
do $$
declare f text;
begin
  perform portal_private.admin_set_expo_close(null);  -- no auth.uid(): allowed
  foreach f in array array['portal.admin_grant_role(uuid,portal.role)', 'portal.admin_revoke_entitlement(uuid)',
    'portal.admin_set_membership(uuid,uuid,boolean)', 'portal.admin_set_expo_close(timestamptz)',
    'portal.admin_import_bevy(jsonb)', 'portal.admin_decide_access_request(uuid,boolean,portal.role)'] loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon can run ' || f;
    assert (select not prosecdef from pg_proc where oid = f::regprocedure), f || ' must be security invoker';
  end loop;
  assert not has_table_privilege('anon', 'portal.access_requests', 'insert'), 'anon can''t request access';
end $$;

\echo 'thin_admin: all assertions passed'
rollback;
