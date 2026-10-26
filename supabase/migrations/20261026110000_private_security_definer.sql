-- Supabase advisor fixes after step 2.
-- 0028/0029 *_security_definer_function_executable: security-definer functions in `portal`
-- (an exposed schema) were callable as /rest/v1/rpc/* by anon and signed-in users.

-- Trigger functions: EXECUTE is only checked when the trigger is created, so nobody needs it.
revoke execute on function portal.match_person_category()   from public, anon, authenticated;
revoke execute on function portal.match_provider_category() from public, anon, authenticated;
revoke execute on function portal.match_provider_publish()  from public, anon, authenticated;

-- RLS helpers: policies run them as the caller, so `authenticated` keeps EXECUTE, but they move
-- to a schema the Data API doesn't expose. Policies reference functions by OID and follow the move.
create schema if not exists portal_private;
revoke all on schema portal_private from public;
grant usage on schema portal_private to authenticated, service_role;

alter function portal.current_person_id() set schema portal_private;
alter function portal.has_role(portal.role) set schema portal_private;

-- Bodies referred to each other by name; repoint them (and pin search_path while we're here).
create or replace function portal_private.current_person_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from portal.people where auth_user_id = auth.uid();
$$;

create or replace function portal_private.has_role(r portal.role) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from portal.entitlements e
    where e.person_id = portal_private.current_person_id() and e.role = r and e.revoked_at is null
  );
$$;

create or replace function portal.can_browse_directory() returns boolean
language sql stable set search_path = '' as $$
  select portal.expo_is_open() and (
    portal_private.has_role('applicant') or portal_private.has_role('competing_founder')
    or portal_private.has_role('attendee') or portal_private.has_role('provider')
    or portal_private.has_role('admin')
  );
$$;

revoke execute on function portal_private.current_person_id()        from public, anon;
revoke execute on function portal_private.has_role(portal.role)      from public, anon;
grant  execute on function portal_private.current_person_id()        to authenticated, service_role;
grant  execute on function portal_private.has_role(portal.role)      to authenticated, service_role;
