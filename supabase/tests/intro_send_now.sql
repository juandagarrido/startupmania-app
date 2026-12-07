-- Tests for migration 20261207000000_intro_send_now.sql: an approval asks the intro email function
-- to run right away, only for intros that would be sent, and never blocks the approval.
-- pg_net and Vault are stubbed here (the local stub has neither). Everything rolls back.
begin;

-- Approvals work with no pg_net at all (local / broken setups): warning only.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000d1001', 'prov@example.com'),
  ('00000000-0000-0000-0000-0000000d1002', 'founder@example.com'),
  ('00000000-0000-0000-0000-0000000d1003', 'founder2@example.com');

create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

insert into portal.organizations (id, kind, name) values
  ('00000000-0000-0000-0000-0000000d2001', 'service_business', 'Prov LLC');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url,
                              capacity_confirmed, published_at)
values ('00000000-0000-0000-0000-0000000d3001', public.t_person('prov@example.com'),
        '00000000-0000-0000-0000-0000000d2001', 'matching', 'Legal', 'Founders', 'https://example.com', true, now());
insert into portal.provider_categories values ('00000000-0000-0000-0000-0000000d3001', 'legal');
insert into portal.entitlements (person_id, role, source, source_ref)
select public.t_person(e), 'applicant', 'airtable', 'recSENDNOW' || e
from unnest(array['founder@example.com', 'founder2@example.com']) e;
insert into portal.person_categories (person_id, category)
select public.t_person(e), 'legal' from unnest(array['founder@example.com', 'founder2@example.com']) e;
update portal.settings set value = 'true' where key = 'intro_emails_enabled';

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000d1002';
update portal.matches set status = 'approved';  -- no net schema: must still succeed
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select count(*) from portal.introductions) = 1, 'approved without pg_net';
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

-- A real approval calls the function once, with the URL and secret.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000d1003';
update portal.matches set status = 'approved';
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select count(*) from net.calls) = 1, 'one call per approval: ' || (select count(*) from net.calls);
  assert (select url = 'https://example.test/functions/v1/expo-intro-emails' and headers ->> 'x-sync-secret' = 's3cret'
          from net.calls), 'url + secret';
end $$;

-- Switch off: no call.
update portal.settings set value = 'false' where key = 'intro_emails_enabled';
delete from net.calls;
delete from portal.introductions where match_id in (select id from portal.matches where person_id = public.t_person('founder2@example.com'));
insert into portal.introductions (match_id)
select id from portal.matches where person_id = public.t_person('founder2@example.com');
do $$ begin
  assert (select count(*) from net.calls) = 0, 'switch off: no call';
end $$;
update portal.settings set value = 'true' where key = 'intro_emails_enabled';

-- Sample (demo) intros: no call. Seeded intros involve sample people only.
delete from net.calls;
select portal_private.reset_demo('demo.founder@test.example', 'demo.provider@test.example');
do $$ begin
  assert (select count(*) from portal.introductions i join portal.matches m on m.id = i.match_id
          join portal.people p on p.id = m.person_id where p.is_demo) > 0, 'seed made intros';
  assert (select count(*) from net.calls) = 0, 'sample intros: no call';
end $$;

-- A failing pg_net never blocks the approval.
create or replace function net.http_post(url text, headers jsonb, body jsonb, timeout_milliseconds int)
returns bigint language plpgsql as $$ begin raise exception 'pg_net down'; end $$;
delete from portal.introductions where match_id in (select id from portal.matches where person_id = public.t_person('founder2@example.com'));
insert into portal.introductions (match_id)
select id from portal.matches where person_id = public.t_person('founder2@example.com');
do $$ begin
  assert (select count(*) from portal.introductions i join portal.matches m on m.id = i.match_id
          where m.person_id = public.t_person('founder2@example.com')) = 1, 'intro saved despite pg_net failure';
  assert not has_function_privilege('authenticated', 'portal_private.send_intro_now()', 'execute'), 'not callable';
end $$;

\echo 'intro_send_now: all assertions passed'
rollback;
