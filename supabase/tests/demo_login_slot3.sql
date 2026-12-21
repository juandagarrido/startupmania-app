-- Tests for migration 20261221000000_demo_login_slot3.sql: a third demo login pair gets Carlos
-- (founder + organizer) and Signal & Co. Growth, and the seed emails nobody. Everything rolls back.
begin;

update portal.settings set value = 'true' where key = 'intro_emails_enabled';
create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;

select portal_private.reset_demo('one.founder@test.example', 'one.provider@test.example');
insert into portal_private.demo_logins (slot, founder, provider) values
  (2, 'two.founder@test.example', 'two.provider@test.example'),
  (3, 'three.founder@test.example', 'three.provider@test.example');
-- Every login signed in before the seed (bare accounts the seed replaces and links).
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000f0031', 'one.founder@test.example'),
  ('00000000-0000-0000-0000-0000000f0032', 'one.provider@test.example'),
  ('00000000-0000-0000-0000-0000000f0033', 'two.founder@test.example'),
  ('00000000-0000-0000-0000-0000000f0034', 'two.provider@test.example'),
  ('00000000-0000-0000-0000-0000000f0035', 'three.founder@test.example'),
  ('00000000-0000-0000-0000-0000000f0036', 'three.provider@test.example');

do $$
declare r jsonb;
begin
  r := portal_private.reset_demo();
  assert jsonb_array_length(r -> 'logins') = 3, 'three pairs: ' || r;
  assert (select first_name = 'Carlos' and is_demo and auth_user_id is not null
          from portal.people where email = 'three.founder@test.example'), 'slot 3 founder persona';
  assert (select array_agg(role::text order by role::text) from portal.entitlements
          where person_id = public.t_person('three.founder@test.example') and revoked_at is null)
         = array['admin', 'applicant'], 'slot 3 founder roles';
  assert (select o.name from portal.providers p join portal.organizations o on o.id = p.org_id
          where p.person_id = public.t_person('three.provider@test.example')) = 'Signal & Co. Growth',
         'slot 3 provider listing';
  assert exists (select 1 from portal.people where email = 'demo-provider-3@example.com'),
         'North Pier stays a sample provider';
  assert not exists (select 1 from portal_private.pending_intro_emails(100)), 'seed queued an email';
  assert not exists (select 1 from portal.people where email in ('demo-founder-2@example.com', 'demo-provider-4@example.com')),
         'sample Carlos/Sam replaced';
end $$;

-- Carlos's inbox has the same history as the other slots, and his own provider is pending.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f0035';
do $$ begin
  assert portal_private.has_role('admin'), 'slot 3 founder is a demo organizer';
  assert (select count(*) filter (where status = 'approved') = 1 and count(*) filter (where status = 'declined') = 1
          from portal.my_matches()), 'inbox history';
end $$;
update portal.matches set status = 'approved' where status = 'pending';
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert exists (select 1 from portal_private.pending_intro_emails(100)
                 where founder_email = 'three.founder@test.example'
                   and provider_email = 'three.provider@test.example'), 'own provider emailed';
  assert not exists (select 1 from portal_private.pending_intro_emails(100)
                     where provider_email like 'demo-%@example.com'), 'emailed a sample provider';
end $$;

-- No fourth slot.
do $$ begin
  insert into portal_private.demo_logins (slot, founder, provider) values (4, 'x@test.example', 'y@test.example');
  assert false, 'slot 4 accepted';
exception when check_violation then null;
end $$;

\echo 'demo_login_slot3: all assertions passed'
rollback;
