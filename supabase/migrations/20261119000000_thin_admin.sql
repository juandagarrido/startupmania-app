-- Build step 7: thin admin (minimum slice of ADM-01…04) + Bevy tickets without the Bevy API.
--
-- Organizer actions all go through security-definer functions in portal_private with thin
-- SECURITY INVOKER wrappers in portal (same pattern as step 5). Each one checks the caller is an
-- admin, or a direct database session (SQL editor / service role: no auth.uid()), and writes an
-- audit_log row. Reads (people, roles, organizations, matches, suggestions) already work for
-- admins through RLS.
--
-- 1. Roles: grant a role by hand (source manual), revoke any active entitlement. Revokes stick:
--    the Airtable sync doesn't re-grant a revoked applicant, and a Bevy re-import doesn't either.
--    The provider role comes from publishing a listing, so it isn't granted or revoked here, and
--    the last active admin can't be revoked (no lockout).
-- 2. Organizations: connect / disconnect a person and an existing organization.
-- 3. Expo close date: set or clear portal.settings.expo_match_close_at.
-- 4. Bevy import. There's no usable Bevy API (the Bevy MCP masks emails), so organizers export the
--    attendee CSV from the Bevy dashboard and upload it in /admin. The app parses it and maps each
--    ticket type to a role; this function creates missing people (matched by email; the auth
--    trigger links them when they first sign in) and grants entitlements with source bevy and
--    source_ref = the Bevy attendee/order id. Claim-once still holds: a ticket id grants its role
--    to one person only. Re-importing the same file changes nothing.
-- 5. Access requests ("I bought a ticket"): someone signed in with no roles says which ticket
--    they bought and the email on the order; an organizer checks Bevy and approves (grants the
--    role, source bevy, ref request:<id>) or declines.

-- ---------------------------------------------------------------------------
-- Shared guard
-- ---------------------------------------------------------------------------
create or replace function portal_private.assert_admin(p_what text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is not null and not portal_private.has_role('admin') then
    raise exception '%: organizers only', p_what using errcode = '42501';
  end if;
end $$;
revoke execute on function portal_private.assert_admin(text) from public, anon;
grant execute on function portal_private.assert_admin(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 1. Roles
-- ---------------------------------------------------------------------------
create or replace function portal_private.admin_grant_role(p_person uuid, p_role portal.role)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := portal_private.current_person_id();
  v_id    uuid;
begin
  perform portal_private.assert_admin('admin_grant_role');
  if p_role = 'provider' then
    raise exception 'admin_grant_role: publish the provider''s listing instead' using errcode = '22023';
  end if;
  if not exists (select 1 from portal.people where id = p_person) then
    raise exception 'admin_grant_role: no person %', p_person using errcode = 'P0002';
  end if;

  insert into portal.entitlements (person_id, role, source, source_ref, granted_by)
  values (p_person, p_role, 'manual', 'manual:' || p_person, v_actor)
  on conflict (source, source_ref, role) do update
    set revoked_at = null, granted_at = now(), granted_by = excluded.granted_by
    where portal.entitlements.revoked_at is not null
  returning id into v_id;
  if v_id is null then  -- already active
    select id into v_id from portal.entitlements
    where source = 'manual' and source_ref = 'manual:' || p_person and role = p_role;
  end if;

  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, p_person, 'role.granted', jsonb_build_object('role', p_role, 'source', 'manual'));
  return v_id;
end $$;

create or replace function portal_private.admin_revoke_entitlement(p_entitlement uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := portal_private.current_person_id();
  v_ent   portal.entitlements;
begin
  perform portal_private.assert_admin('admin_revoke_entitlement');
  select * into v_ent from portal.entitlements where id = p_entitlement for update;
  if v_ent.id is null then
    raise exception 'admin_revoke_entitlement: no entitlement %', p_entitlement using errcode = 'P0002';
  end if;
  if v_ent.revoked_at is not null then return; end if;
  if v_ent.role = 'provider' and v_ent.source_ref like 'provider:%' then
    raise exception 'admin_revoke_entitlement: unpublish the provider''s listing instead'
      using errcode = '22023';
  end if;
  if v_ent.role = 'admin' and not exists (
    select 1 from portal.entitlements e
    where e.role = 'admin' and e.revoked_at is null and e.person_id <> v_ent.person_id
  ) then
    raise exception 'admin_revoke_entitlement: that''s the last organizer' using errcode = '22023';
  end if;

  update portal.entitlements set revoked_at = now() where id = p_entitlement;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, v_ent.person_id, 'role.revoked',
          jsonb_build_object('role', v_ent.role, 'source', v_ent.source, 'source_ref', v_ent.source_ref));
end $$;

-- ---------------------------------------------------------------------------
-- 2. Organizations
-- ---------------------------------------------------------------------------
create or replace function portal_private.admin_set_membership(p_person uuid, p_org uuid, p_member boolean)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := portal_private.current_person_id();
begin
  perform portal_private.assert_admin('admin_set_membership');
  if p_member then
    if not exists (select 1 from portal.people where id = p_person)
       or not exists (select 1 from portal.organizations where id = p_org) then
      raise exception 'admin_set_membership: unknown person or organization' using errcode = 'P0002';
    end if;
    insert into portal.memberships (person_id, org_id, approved_by)
    values (p_person, p_org, v_actor)
    on conflict (person_id, org_id) do nothing;
  else
    delete from portal.memberships where person_id = p_person and org_id = p_org;
  end if;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, p_person, case when p_member then 'membership.added' else 'membership.removed' end,
          jsonb_build_object('org_id', p_org));
end $$;

-- ---------------------------------------------------------------------------
-- 3. Expo close date
-- ---------------------------------------------------------------------------
create or replace function portal_private.admin_set_expo_close(p_at timestamptz)
returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_set_expo_close');
  insert into portal.settings (key, value)
  values ('expo_match_close_at', coalesce(to_jsonb(p_at), 'null'::jsonb))
  on conflict (key) do update set value = excluded.value;
  insert into portal.audit_log (actor_id, action, detail)
  values (portal_private.current_person_id(), 'expo.close_at_set', jsonb_build_object('close_at', p_at));
end $$;

-- ---------------------------------------------------------------------------
-- 4. Bevy import
-- ---------------------------------------------------------------------------
-- p_rows: [{email, first_name, last_name, role, ref}], role one of the ticket roles below,
-- ref = the Bevy attendee/order id. Returns counts plus the rows that were skipped.
create or replace function portal_private.admin_import_bevy(p_rows jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_actor    uuid := portal_private.current_person_id();
  r          jsonb;
  v_email    extensions.citext;
  v_first    text;
  v_last     text;
  v_role     portal.role;
  v_ref      text;
  v_person   uuid;
  v_inserted boolean;
  v_ent      uuid;
  v_owner    uuid;
  n_people   int := 0;
  n_granted  int := 0;
  n_already  int := 0;
  skipped    jsonb := '[]'::jsonb;
begin
  perform portal_private.assert_admin('admin_import_bevy');
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 1000 then
    raise exception 'admin_import_bevy: send an array of at most 1000 rows' using errcode = '22023';
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_email := nullif(lower(btrim(r ->> 'email')), '')::extensions.citext;
    v_first := nullif(btrim(r ->> 'first_name'), '');
    v_last  := nullif(btrim(r ->> 'last_name'), '');
    v_ref   := nullif(btrim(r ->> 'ref'), '');
    v_role  := case when r ->> 'role' in ('attendee', 'competing_founder', 'guest', 'judge', 'investor')
                    then (r ->> 'role')::portal.role end;

    if v_email is null or v_email::text !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email::text) > 254
       or v_role is null or v_ref is null or length(v_ref) > 200 then
      skipped := skipped || jsonb_build_object('row', r, 'reason', 'invalid');
      continue;
    end if;

    -- A ticket already claimed by someone else stays theirs (claim-once).
    select person_id into v_owner from portal.entitlements
    where source = 'bevy' and source_ref = v_ref and role = v_role;
    if v_owner is not null and not exists (
      select 1 from portal.people where id = v_owner and email operator(extensions.=) v_email
    ) then
      skipped := skipped || jsonb_build_object('row', r, 'reason', 'claimed');
      continue;
    end if;

    insert into portal.people (email, first_name, last_name)
    values (v_email, left(v_first, 80), left(v_last, 80))
    on conflict (email) do update
      set first_name = coalesce(portal.people.first_name, excluded.first_name),
          last_name = coalesce(portal.people.last_name, excluded.last_name)
    returning id, (xmax = 0) into v_person, v_inserted;
    if v_inserted then n_people := n_people + 1; end if;

    v_ent := null;
    insert into portal.entitlements (person_id, role, source, source_ref, granted_by)
    values (v_person, v_role, 'bevy', v_ref, v_actor)
    on conflict (source, source_ref, role) do nothing  -- revoked stays revoked
    returning id into v_ent;
    if v_ent is not null then n_granted := n_granted + 1; else n_already := n_already + 1; end if;
  end loop;

  insert into portal.audit_log (actor_id, action, detail)
  values (v_actor, 'bevy.imported', jsonb_build_object(
    'rows', jsonb_array_length(p_rows), 'people_created', n_people, 'granted', n_granted,
    'already', n_already, 'skipped', jsonb_array_length(skipped)));

  return jsonb_build_object('people_created', n_people, 'granted', n_granted,
                            'already', n_already, 'skipped', skipped);
end $$;

-- ---------------------------------------------------------------------------
-- 5. Access requests
-- ---------------------------------------------------------------------------
create table portal.access_requests (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references portal.people (id) on delete cascade,
  ticket      portal.role not null check (ticket in ('attendee', 'competing_founder', 'guest')),
  order_email extensions.citext check (length(order_email::text) <= 254),
  note        text check (length(note) <= 500),
  status      text not null default 'pending' check (status in ('pending', 'approved', 'declined')),
  decided_by  uuid references portal.people (id),
  decided_at  timestamptz,
  created_at  timestamptz not null default now()
);
create unique index access_requests_one_pending on portal.access_requests (person_id)
  where status = 'pending';
alter table portal.access_requests enable row level security;
revoke update, delete on portal.access_requests from authenticated;

create policy "own requests read" on portal.access_requests for select
  using (person_id = portal_private.current_person_id() or portal_private.has_role('admin'));
create policy "own requests add" on portal.access_requests for insert
  with check (person_id = portal_private.current_person_id() and status = 'pending'
              and decided_by is null and decided_at is null);

create or replace function portal_private.admin_decide_access_request(
  p_request uuid, p_approve boolean, p_role portal.role default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := portal_private.current_person_id();
  v_req   portal.access_requests;
  v_role  portal.role;
begin
  perform portal_private.assert_admin('admin_decide_access_request');
  select * into v_req from portal.access_requests where id = p_request for update;
  if v_req.id is null then
    raise exception 'admin_decide_access_request: no request %', p_request using errcode = 'P0002';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'admin_decide_access_request: already decided' using errcode = '22023';
  end if;
  v_role := coalesce(p_role, v_req.ticket);
  if p_approve and v_role not in ('attendee', 'competing_founder', 'guest', 'judge', 'investor') then
    raise exception 'admin_decide_access_request: not a ticket role' using errcode = '22023';
  end if;

  if p_approve then
    insert into portal.entitlements (person_id, role, source, source_ref, granted_by)
    values (v_req.person_id, v_role, 'bevy', 'request:' || v_req.id, v_actor)
    on conflict (source, source_ref, role) do nothing;
  end if;
  update portal.access_requests
  set status = case when p_approve then 'approved' else 'declined' end,
      decided_by = v_actor, decided_at = now()
  where id = p_request;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, v_req.person_id,
          case when p_approve then 'access_request.approved' else 'access_request.declined' end,
          jsonb_build_object('request_id', v_req.id, 'role', v_role));
end $$;

-- ---------------------------------------------------------------------------
-- Privileges + Data API wrappers
-- ---------------------------------------------------------------------------
revoke execute on function portal_private.admin_grant_role(uuid, portal.role) from public, anon;
revoke execute on function portal_private.admin_revoke_entitlement(uuid) from public, anon;
revoke execute on function portal_private.admin_set_membership(uuid, uuid, boolean) from public, anon;
revoke execute on function portal_private.admin_set_expo_close(timestamptz) from public, anon;
revoke execute on function portal_private.admin_import_bevy(jsonb) from public, anon;
revoke execute on function portal_private.admin_decide_access_request(uuid, boolean, portal.role) from public, anon;
grant execute on function portal_private.admin_grant_role(uuid, portal.role) to authenticated;
grant execute on function portal_private.admin_revoke_entitlement(uuid) to authenticated;
grant execute on function portal_private.admin_set_membership(uuid, uuid, boolean) to authenticated;
grant execute on function portal_private.admin_set_expo_close(timestamptz) to authenticated;
grant execute on function portal_private.admin_import_bevy(jsonb) to authenticated;
grant execute on function portal_private.admin_decide_access_request(uuid, boolean, portal.role) to authenticated;

create or replace function portal.admin_grant_role(p_person uuid, p_role portal.role) returns uuid
language sql security invoker set search_path = '' as $$
  select portal_private.admin_grant_role(p_person, p_role);
$$;
create or replace function portal.admin_revoke_entitlement(p_entitlement uuid) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.admin_revoke_entitlement(p_entitlement);
$$;
create or replace function portal.admin_set_membership(p_person uuid, p_org uuid, p_member boolean) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.admin_set_membership(p_person, p_org, p_member);
$$;
create or replace function portal.admin_set_expo_close(p_at timestamptz) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.admin_set_expo_close(p_at);
$$;
create or replace function portal.admin_import_bevy(p_rows jsonb) returns jsonb
language sql security invoker set search_path = '' as $$
  select portal_private.admin_import_bevy(p_rows);
$$;
create or replace function portal.admin_decide_access_request(
  p_request uuid, p_approve boolean, p_role portal.role default null
) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.admin_decide_access_request(p_request, p_approve, p_role);
$$;

revoke execute on function portal.admin_grant_role(uuid, portal.role) from public, anon;
revoke execute on function portal.admin_revoke_entitlement(uuid) from public, anon;
revoke execute on function portal.admin_set_membership(uuid, uuid, boolean) from public, anon;
revoke execute on function portal.admin_set_expo_close(timestamptz) from public, anon;
revoke execute on function portal.admin_import_bevy(jsonb) from public, anon;
revoke execute on function portal.admin_decide_access_request(uuid, boolean, portal.role) from public, anon;
grant execute on function portal.admin_grant_role(uuid, portal.role) to authenticated;
grant execute on function portal.admin_revoke_entitlement(uuid) to authenticated;
grant execute on function portal.admin_set_membership(uuid, uuid, boolean) to authenticated;
grant execute on function portal.admin_set_expo_close(timestamptz) to authenticated;
grant execute on function portal.admin_import_bevy(jsonb) to authenticated;
grant execute on function portal.admin_decide_access_request(uuid, boolean, portal.role) to authenticated;
