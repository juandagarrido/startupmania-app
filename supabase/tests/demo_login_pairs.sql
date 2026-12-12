-- Tests for migration 20261208000000_demo_login_pairs.sql: a second demo login pair gets its own
-- founder + organizer and provider personas, survives resets, and emails only its own logins.
-- Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000f0011', 'demo.founder@test.example'),
  ('00000000-0000-0000-0000-0000000f0012', 'demo.provider@test.example'),
  -- Slot 2's provider signs in before the seed: a bare real account the seed replaces.
  ('00000000-0000-0000-0000-0000000f0022', 'second.provider@test.example');
update portal.settings set value = 'true' where key = 'intro_emails_enabled';

create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

-- Only the owner reads or writes the pairs.
do $$ begin
  assert not has_table_privilege('authenticated', 'portal_private.demo_logins', 'select'), 'pairs readable';
  assert not has_table_privilege('authenticated', 'portal_private.demo_logins', 'insert'), 'pairs writable';
end $$;

select portal_private.reset_demo('demo.founder@test.example', 'demo.provider@test.example');
insert into portal_private.demo_logins (slot, founder, provider)
values (2, 'second.founder@test.example', 'second.provider@test.example');

do $$
declare r jsonb;
begin
  r := portal_private.reset_demo();
  assert r ->> 'login' = 'demo.founder@test.example', 'slot 1 kept: ' || r;
  assert jsonb_array_length(r -> 'logins') = 2, 'two pairs: ' || r;

  -- Slot 2: Nina is the founder + demo organizer, Daniel's Ledgerline the provider.
  assert (select first_name = 'Nina' and is_demo from portal.people where email = 'second.founder@test.example'),
         'slot 2 founder persona';
  assert (select array_agg(role::text order by role::text) from portal.entitlements
          where person_id = public.t_person('second.founder@test.example') and revoked_at is null)
         = array['admin', 'competing_founder'], 'slot 2 founder roles';
  assert (select o.name from portal.providers p join portal.organizations o on o.id = p.org_id
          where p.person_id = public.t_person('second.provider@test.example')) = 'Ledgerline CPAs',
         'slot 2 provider listing';
  assert (select is_demo and auth_user_id = '00000000-0000-0000-0000-0000000f0022'
          from portal.people where email = 'second.provider@test.example'), 'bare slot 2 login replaced and linked';

end $$;

-- Slot 2's founder signs in after the seed (linked by the auth trigger). The seed itself queued no
-- email, even with every login signed in.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000f0021', 'Second.Founder@test.example');
do $$ begin
  assert not exists (select 1 from portal_private.pending_intro_emails(100)), 'seed queued an email';
end $$;

-- Slot 2's founder: inbox history like slot 1's, its own provider among the pending.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f0021';
do $$ begin
  assert portal_private.viewer_is_demo(), 'slot 2 founder is demo';
  assert portal_private.has_role('admin'), 'slot 2 founder is a demo organizer';
  assert (select count(*) filter (where status = 'pending') > 0 and count(*) filter (where status = 'approved') = 1
                 and count(*) filter (where status = 'declined') = 1 from portal.my_matches()), 'inbox history';
end $$;
-- Approving everything emails only provider logins: slot 2's own, and slot 1's (Lakefront Legal
-- matches Nina on Fundraising; one shared world). Sample providers never.
update portal.matches set status = 'approved' where status = 'pending';
reset role;
set local request.jwt.claim.sub = '';
do $$
declare r record;
begin
  for r in select * from portal_private.pending_intro_emails(100) loop
    assert r.founder_email = 'second.founder@test.example', 'founder';
    assert r.provider_email in ('second.provider@test.example', 'demo.provider@test.example'),
           'emailed a sample provider: ' || r.provider_email;
  end loop;
  assert exists (select 1 from portal_private.pending_intro_emails(100)
                 where provider_email = 'second.provider@test.example'), 'own provider emailed';
end $$;

-- The reset button (slot 2's organizer) keeps both pairs.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f0021';
do $$
declare r jsonb;
begin
  r := portal.admin_reset_demo();
  assert jsonb_array_length(r -> 'logins') = 2, 'button keeps both pairs';
end $$;
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select auth_user_id = '00000000-0000-0000-0000-0000000f0021' from portal.people
          where email = 'second.founder@test.example'), 'slot 2 relinked after reset';
  -- Lived-in Listings history is on a sample founder.
  assert exists (select 1 from portal.matches where person_id = public.t_person('demo-founder-4@example.com')
                 and status = 'approved'), 'sample history';
end $$;

-- A login can't be in two places.
do $$ begin
  perform portal_private.reset_demo('second.provider@test.example', null);
  assert false, 'same email in two slots';
exception when invalid_parameter_value then null;
end $$;

-- Without slot 2, the sample people come back.
delete from portal_private.demo_logins where slot = 2;
select portal_private.reset_demo();
do $$ begin
  assert exists (select 1 from portal.people where email = 'demo-founder-1@example.com'), 'sample Nina';
  assert exists (select 1 from portal.people where email = 'demo-provider-2@example.com'), 'sample Daniel';
  assert not exists (select 1 from portal.people where email = 'second.founder@test.example' and is_demo),
         'old slot 2 login gone';
end $$;

\echo 'demo_login_pairs: all assertions passed'
rollback;
