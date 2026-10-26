-- Minimal stand-in for the bits of a Supabase database the portal migrations touch,
-- so they apply to a plain local Postgres 16 (for SQL tests and `supabase gen types`).
-- Not a migration: never apply this to the hosted project.
--
--   createdb portal_test
--   psql -d portal_test -v ON_ERROR_STOP=1 -f supabase/tests/00_local_stub.sql
--   for f in supabase/migrations/*.sql; do psql -d portal_test -v ON_ERROR_STOP=1 -f "$f"; done
--   psql -d portal_test -v ON_ERROR_STOP=1 -f supabase/tests/auth_link_people.sql
--
-- Or just: supabase/tests/run.sh

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema if not exists extensions;
grant usage on schema extensions to anon, authenticated, service_role;

do $$ begin
  execute format('alter database %I set search_path = public, extensions', current_database());
end $$;
set search_path = public, extensions;

create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;

-- Real auth.users has many more columns; the portal only reads id and email.
create table if not exists auth.users (
  id    uuid primary key default gen_random_uuid(),
  email text
);

create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant execute on function auth.uid() to anon, authenticated, service_role;
