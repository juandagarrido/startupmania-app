-- Tests for migration 20261130300000_sync_health.sql: sync run log, organizer status, alert
-- recipients. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000c0001', 'boss@example.com'),
  ('00000000-0000-0000-0000-0000000c0002', 'founder@example.com'),
  ('00000000-0000-0000-0000-0000000c0003', 'demo.founder@test.example');
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'sync-test-admin' from portal.people where email = 'boss@example.com';
select portal_private.reset_demo('demo.founder@test.example', 'demo.provider@test.example');

-- Nothing logged yet.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c0001';
do $$
declare r record;
begin
  select * into r from portal.admin_sync_status();
  assert r.last_success_at is null and r.last_run_at is null and r.failures_since_success = 0,
         'empty status';
end $$;
reset role;
set local request.jwt.claim.sub = '';

-- A success, then two failed nights and a failed sign-in lookup.
insert into portal_private.sync_runs (kind, ok, records, created_at)
values ('nightly', true, 23, now() - interval '3 days');
insert into portal_private.sync_runs (kind, ok, error, created_at) values
  ('nightly', false, 'Airtable 403: old', now() - interval '2 days'),
  ('nightly', false, 'Airtable 403: newest', now() - interval '1 day'),
  ('lookup', false, 'Airtable 403', now() - interval '1 hour');

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c0001';
do $$
declare r record;
begin
  select * into r from portal.admin_sync_status();
  assert r.last_success_at between now() - interval '3 days 1 minute' and now() - interval '3 days' + interval '1 minute',
         'last success';
  assert not r.last_run_ok and r.last_error = 'Airtable 403: newest', 'latest run failed: ' || coalesce(r.last_error, 'null');
  assert r.failures_since_success = 2, 'two failures since: ' || r.failures_since_success;
  assert r.failed_lookups_24h = 1, 'one failed lookup';
end $$;

-- Non-organizers and demo organizers are refused; the log isn't readable directly.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c0002';
do $$ begin
  perform portal.admin_sync_status();
  assert false, 'non-admin read sync status';
exception when insufficient_privilege then null;
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c0003';
do $$ begin
  perform portal.admin_sync_status();
  assert false, 'demo organizer read sync status';
exception when insufficient_privilege then null;
end $$;
do $$ begin
  perform 1 from portal_private.sync_runs;
  assert false, 'sync_runs readable';
exception when insufficient_privilege then null;
end $$;
reset role;
set local request.jwt.claim.sub = '';

-- Recovery: a successful night resets the failure count.
insert into portal_private.sync_runs (kind, ok, records) values ('nightly', true, 25);
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c0001';
do $$
declare r record;
begin
  select * into r from portal.admin_sync_status();
  assert r.last_run_ok and r.failures_since_success = 0 and r.last_success_at > now() - interval '1 minute',
         'recovered';
end $$;
reset role;
set local request.jwt.claim.sub = '';

-- Alert recipients: real organizers only.
do $$ begin
  assert (select array_agg(email) from portal_private.sync_alert_recipients()) = array['boss@example.com'],
         'recipients: ' || (select string_agg(email, ',') from portal_private.sync_alert_recipients());
  assert not has_function_privilege('authenticated', 'portal_private.sync_alert_recipients()', 'execute'),
         'recipients not callable by users';
  assert not has_function_privilege('anon', 'portal.admin_sync_status()', 'execute'), 'anon';
  assert (select not prosecdef from pg_proc where oid = 'portal.admin_sync_status()'::regprocedure),
         'portal.admin_sync_status must be security invoker';
end $$;

\echo 'sync_health: all assertions passed'
rollback;
