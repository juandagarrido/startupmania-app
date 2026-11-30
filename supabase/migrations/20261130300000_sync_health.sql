-- Airtable sync health: a log of sync runs, a status line in /admin, and (in the edge function)
-- an email to organizers when the nightly run fails.
--
-- Why: on Nov 30 we found the nightly sync had been failing quietly (Airtable 403 after a
-- collaborator change), so new applicants weren't coming in and nobody knew.
--
-- airtable-sync writes one row per nightly run (ok or not) and one per failed sign-in lookup
-- (successful lookups aren't logged: there's one per new login). Organizers read the summary
-- through portal.admin_sync_status(); the log itself isn't exposed.

create table portal_private.sync_runs (
  id          bigint generated always as identity primary key,
  kind        text not null check (kind in ('nightly', 'lookup')),
  ok          boolean not null,
  records     int,                     -- Airtable records read (nightly)
  summary     jsonb not null default '{}'::jsonb,
  error       text check (length(error) <= 2000),
  created_at  timestamptz not null default now()
);
create index on portal_private.sync_runs (kind, created_at desc);
revoke all on portal_private.sync_runs from public, anon, authenticated;
grant select, insert on portal_private.sync_runs to service_role;

-- What /admin shows. Real organizers only (the sync is real-world plumbing; demo organizers get
-- refused and the page hides it for them).
create or replace function portal_private.admin_sync_status()
returns table (
  last_success_at       timestamptz,
  last_run_at           timestamptz,
  last_run_ok           boolean,
  last_error            text,
  failures_since_success int,
  failed_lookups_24h    int
)
language plpgsql stable security definer set search_path = '' as $$
declare v_success timestamptz;
begin
  perform portal_private.assert_admin('admin_sync_status');
  perform portal_private.assert_not_demo('admin_sync_status');
  select max(created_at) into v_success from portal_private.sync_runs where kind = 'nightly' and ok;
  return query
  select v_success,
         r.created_at, r.ok, r.error,
         (select count(*)::int from portal_private.sync_runs f
          where f.kind = 'nightly' and not f.ok and (v_success is null or f.created_at > v_success)),
         (select count(*)::int from portal_private.sync_runs l
          where l.kind = 'lookup' and not l.ok and l.created_at > now() - interval '24 hours')
  from (select null) seed
  left join lateral (
    select created_at, ok, error from portal_private.sync_runs
    where kind = 'nightly' order by created_at desc limit 1
  ) r on true;
end $$;
revoke execute on function portal_private.admin_sync_status() from public, anon;
grant execute on function portal_private.admin_sync_status() to authenticated;

create or replace function portal.admin_sync_status()
returns table (
  last_success_at       timestamptz,
  last_run_at           timestamptz,
  last_run_ok           boolean,
  last_error            text,
  failures_since_success int,
  failed_lookups_24h    int
)
language sql stable security invoker set search_path = '' as $$
  select * from portal_private.admin_sync_status();
$$;
revoke execute on function portal.admin_sync_status() from public, anon;
grant execute on function portal.admin_sync_status() to authenticated;

-- Who gets the failure email: real organizers (active admin entitlement, not demo).
create or replace function portal_private.sync_alert_recipients()
returns table (email text, first_name text)
language sql stable security definer set search_path = '' as $$
  select distinct p.email::text, p.first_name
  from portal.people p
  join portal.entitlements e on e.person_id = p.id
  where e.role = 'admin' and e.revoked_at is null and not p.is_demo;
$$;
revoke execute on function portal_private.sync_alert_recipients() from public, anon, authenticated;
grant execute on function portal_private.sync_alert_recipients() to service_role;
