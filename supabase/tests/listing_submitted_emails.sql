-- Tests for migration 20261215000000_listing_submitted_emails.sql: a submitted listing queues one
-- notice for the real organizers and asks the email function to run; edits, sample listings and
-- a broken pg_net don't. pg_net and Vault are stubbed (the local stub has neither).
-- Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000f1001', 'acme@example.com'),     -- submits a listing
  ('00000000-0000-0000-0000-0000000f1002', 'second@example.com'),   -- submits another
  ('00000000-0000-0000-0000-0000000f1003', 'zoe@example.com'),      -- organizer
  ('00000000-0000-0000-0000-0000000f1004', 'boss@example.com'),     -- organizer
  ('00000000-0000-0000-0000-0000000f1005', 'old@example.com'),      -- revoked organizer
  ('00000000-0000-0000-0000-0000000f1006', 'third@example.com');    -- submits with pg_net down

insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-' || email from portal.people
where email in ('zoe@example.com', 'boss@example.com', 'old@example.com');
update portal.entitlements set revoked_at = now()
where person_id = (select id from portal.people where email = 'old@example.com');

create function public.t_save(biz text, level portal.provider_level default 'matching',
                              consult boolean default true, details text default '30 minutes, free')
returns uuid language sql as $$
  select portal.save_provider_profile('Ada', 'Acme', biz, level, 'Fractional CFO work',
    'Pre-seed and seed startups', 'acme.example', consult, details, 'Helped 40 startups close rounds',
    true, '{finance,legal}');
$$;
grant execute on function public.t_save to authenticated;

-- Before any listing: nothing waiting.
do $$ begin
  assert (select count(*) from portal_private.pending_listing_emails()) = 0, 'empty at the start';
end $$;

-- A submit works with no pg_net at all (warning only) and queues the notice.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1001';
select public.t_save('Acme Advisory');
reset role;
set local request.jwt.claim.sub = '';

do $$
declare r record;
begin
  assert (select count(*) from portal_private.listing_emails) = 1, 'one notice queued';
  select * into r from portal_private.pending_listing_emails();
  assert r.recipients = array['boss@example.com', 'zoe@example.com'],
         'active real organizers, sorted: ' || r.recipients::text;
  assert r.business_name = 'Acme Advisory' and r.contact_first_name = 'Ada'
         and r.contact_last_name = 'Acme' and r.contact_email = 'acme@example.com', 'who';
  assert r.level = 'matching', 'level';
  assert cardinality(r.category_labels) = 2, 'both categories: ' || r.category_labels::text;
  assert r.what_we_do = 'Fractional CFO work' and r.who_we_serve = 'Pre-seed and seed startups'
         and r.link_url = 'https://acme.example', 'what';
  assert r.consultation = '30 minutes, free' and r.proof_points = 'Helped 40 startups close rounds', 'extras';
  assert r.submitted_at > now() - interval '1 minute', 'submitted time';
end $$;

-- Stub pg_net + Vault and record the calls.
create schema if not exists net;
create table net.calls (url text, headers jsonb, at timestamptz default now());
create function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds int)
returns bigint language sql as $$ insert into net.calls (url, headers) values (url, headers); select 1::bigint $$;
create schema if not exists vault;
create table vault.decrypted_secrets (name text, decrypted_secret text);
insert into vault.decrypted_secrets values
  ('expo_intro_emails_url', 'https://example.test/functions/v1/expo-intro-emails'),
  ('airtable_sync_secret', 's3cret');

-- Editing a listing: no second notice, no call.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1001';
select public.t_save('Acme Advisory LLC', 'directory');
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select count(*) from portal_private.listing_emails) = 1, 'an edit queues nothing';
  assert (select count(*) from net.calls) = 0, 'an edit calls nothing';
  assert (select business_name = 'Acme Advisory LLC' and level = 'directory'
          from portal_private.pending_listing_emails()), 'a waiting notice shows the latest listing';
end $$;

-- A new listing calls the function once, with the URL and secret.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1002';
select public.t_save('Second Co', 'directory', false, 'ignored');
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select count(*) from net.calls) = 1, 'one call per new listing: ' || (select count(*) from net.calls);
  assert (select url = 'https://example.test/functions/v1/expo-intro-emails' and headers ->> 'x-sync-secret' = 's3cret'
          from net.calls), 'url + secret';
  assert (select count(*) from portal_private.pending_listing_emails()) = 2, 'two waiting';
  assert (select count(*) from portal_private.pending_listing_emails(1)) = 1, 'batch size';
  assert (select business_name from portal_private.pending_listing_emails(1)) = 'Acme Advisory LLC', 'oldest first';
  assert (select consultation is null from portal_private.pending_listing_emails()
          where business_name = 'Second Co'), 'no consultation offered: null';
end $$;

-- Recording attempts: a failure waits 10 minutes and gives up after 5; a success is final.
do $$
declare
  acme uuid := (select provider_id from portal_private.pending_listing_emails() where business_name = 'Acme Advisory LLC');
  second uuid := (select provider_id from portal_private.pending_listing_emails() where business_name = 'Second Co');
begin
  perform portal_private.record_listing_email(acme, null, 'Resend 500: boom');
  assert (select attempts = 1 and last_error = 'Resend 500: boom' and sent_at is null
          from portal_private.listing_emails where provider_id = acme), 'failure recorded';
  assert not exists (select 1 from portal_private.pending_listing_emails() where provider_id = acme),
         'a failed notice waits';
  update portal_private.listing_emails set last_attempt_at = now() - interval '11 minutes' where provider_id = acme;
  assert exists (select 1 from portal_private.pending_listing_emails() where provider_id = acme),
         'retried after 10 minutes';
  update portal_private.listing_emails set attempts = 5 where provider_id = acme;
  assert not exists (select 1 from portal_private.pending_listing_emails() where provider_id = acme),
         'gives up after 5 tries';

  perform portal_private.record_listing_email(second, 'em_123', null);
  assert (select sent_at is not null and email_id = 'em_123' and attempts = 1 and last_error is null
          from portal_private.listing_emails where provider_id = second), 'success recorded';
  assert (select count(*) from portal_private.pending_listing_emails()) = 0, 'nothing left';
end $$;

-- No organizers: nothing to send (the notice stays queued for when there is one).
update portal_private.listing_emails set attempts = 0, last_attempt_at = null;
update portal.entitlements set revoked_at = now() where role = 'admin' and revoked_at is null;
do $$ begin
  assert (select count(*) from portal_private.pending_listing_emails()) = 0, 'no organizers, nothing pending';
end $$;
update portal.entitlements set revoked_at = null
where person_id in (select id from portal.people where email in ('zoe@example.com', 'boss@example.com'));
do $$ begin
  assert (select count(*) from portal_private.pending_listing_emails()) = 1, 'back with organizers (one unsent)';
end $$;

-- Sample (demo) listings: no notice, no call; demo organizers are never recipients.
delete from net.calls;
select portal_private.reset_demo('demo.founder@test.example', 'demo.provider@test.example');
do $$ begin
  assert (select count(*) from portal.providers p join portal.people pe on pe.id = p.person_id where pe.is_demo) > 0,
         'seed made sample listings';
  assert (select count(*) from portal_private.listing_emails e join portal.providers p on p.id = e.provider_id
          join portal.people pe on pe.id = p.person_id where pe.is_demo) = 0, 'sample listings queue nothing';
  assert (select count(*) from net.calls) = 0, 'sample listings call nothing';
  assert (select recipients = array['boss@example.com', 'zoe@example.com']
          from portal_private.pending_listing_emails()), 'demo organizers get nothing';
end $$;

-- A failing pg_net never blocks the submit; the notice is still queued for the 5-minute job.
create or replace function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds int)
returns bigint language plpgsql as $$ begin raise exception 'pg_net down'; end $$;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1006';
select public.t_save('Third Co');
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert exists (select 1 from portal_private.pending_listing_emails() where business_name = 'Third Co'),
         'listing saved and queued despite pg_net failure';
end $$;

-- Deleting a listing drops its notice. Nothing here is callable or readable by users.
delete from portal.providers where person_id = (select id from portal.people where email = 'third@example.com');
do $$ begin
  assert not exists (select 1 from portal_private.pending_listing_emails() where business_name = 'Third Co'),
         'notice goes with the listing';
  assert not has_function_privilege('authenticated', 'portal_private.pending_listing_emails(int)', 'execute'), 'pending';
  assert not has_function_privilege('authenticated', 'portal_private.record_listing_email(uuid,text,text)', 'execute'), 'record';
  assert not has_function_privilege('authenticated', 'portal_private.queue_listing_email()', 'execute'), 'trigger fn';
  assert not has_table_privilege('authenticated', 'portal_private.listing_emails', 'select'), 'table';
  assert has_function_privilege('service_role', 'portal_private.pending_listing_emails(int)', 'execute'), 'service role';
end $$;

\echo 'listing_submitted_emails: all assertions passed'
rollback;
