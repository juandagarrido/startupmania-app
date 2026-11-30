-- Tests for migration 20261130200000_demo_login_intro_emails.sql: a demo intro is emailed only when
-- both sides are signed-in demo logins; sample people never are. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000e0011', 'demo.founder@test.example'),
  ('00000000-0000-0000-0000-0000000e0012', 'demo.provider@test.example');
select portal_private.reset_demo('demo.founder@test.example', 'demo.provider@test.example');
update portal.settings set value = 'true' where key in ('intro_emails_enabled', 'onboarding_emails_enabled');

create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

-- Seeded intros involve sample people: nothing queued.
do $$ begin
  assert (select count(*) from portal.introductions) > 0, 'seed has intros';
  assert not exists (select 1 from portal_private.pending_intro_emails(100)), 'sample intro queued';
end $$;

-- The founder login approves the provider login's listing (and a sample provider's).
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000e0011';
update portal.matches m set status = 'approved'
where m.status = 'pending';
reset role;
set local request.jwt.claim.sub = '';

do $$
declare r record;
begin
  assert (select count(*) from portal_private.pending_intro_emails(100)) = 1, 'exactly the login-to-login intro';
  select * into r from portal_private.pending_intro_emails(100);
  assert r.provider_email = 'demo.provider@test.example' and r.founder_email = 'demo.founder@test.example',
         'emails the provider login, founder login as Reply-To';
  assert r.business_name = 'Lakefront Legal', 'the provider login''s listing';

  -- Sample founders approving the provider login's listing: still never emailed.
  update portal.matches m set status = 'approved'
  from portal.providers p
  where p.id = m.provider_id and p.person_id = public.t_person('demo.provider@test.example')
    and m.status = 'pending';
  assert (select count(*) from portal_private.pending_intro_emails(100)) = 1, 'sample founder intro queued';

  -- A login that hasn't signed in doesn't count.
  update portal.people set auth_user_id = null where email = 'demo.provider@test.example';
  assert not exists (select 1 from portal_private.pending_intro_emails(100)), 'unlinked login emailed';

  -- Onboarding emails still skip every demo person.
  assert not exists (select 1 from portal_private.pending_onboarding_emails(100) q
                     join portal.people pe on pe.id = q.person_id where pe.is_demo), 'demo onboarding';
end $$;

\echo 'demo_login_intro_emails: all assertions passed'
rollback;
