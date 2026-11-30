-- Tests for migration 20261130100000_provider_introductions.sql: a provider sees the founders who
-- approved them (and only those), with contact + startup. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000f1001', 'prov@example.com'),     -- provider A
  ('00000000-0000-0000-0000-0000000f1002', 'otherprov@example.com'),-- provider B
  ('00000000-0000-0000-0000-0000000f1003', 'yes@example.com'),      -- approves A
  ('00000000-0000-0000-0000-0000000f1004', 'no@example.com'),       -- declines A
  ('00000000-0000-0000-0000-0000000f1005', 'later@example.com');    -- leaves A pending

create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

update portal.people set first_name = 'Yara', last_name = 'Ives' where email = 'yes@example.com';
insert into portal.organizations (id, kind, name, description) values
  ('00000000-0000-0000-0000-0000000f2001', 'service_business', 'Prov A LLC', null),
  ('00000000-0000-0000-0000-0000000f2002', 'service_business', 'Prov B LLC', null),
  ('00000000-0000-0000-0000-0000000f2003', 'startup', 'Yes Startup', 'We do yes things.');
insert into portal.memberships (person_id, org_id, is_primary)
values (public.t_person('yes@example.com'), '00000000-0000-0000-0000-0000000f2003', true);
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url,
                              capacity_confirmed, published_at) values
  ('00000000-0000-0000-0000-0000000f3001', public.t_person('prov@example.com'),
   '00000000-0000-0000-0000-0000000f2001', 'matching', 'A', 'Founders', 'https://example.com', true, now()),
  ('00000000-0000-0000-0000-0000000f3002', public.t_person('otherprov@example.com'),
   '00000000-0000-0000-0000-0000000f2002', 'matching', 'B', 'Founders', 'https://example.com', true, now());
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-0000000f3001', 'legal'), ('00000000-0000-0000-0000-0000000f3001', 'fundraising'),
  ('00000000-0000-0000-0000-0000000f3002', 'legal');
insert into portal.entitlements (person_id, role, source, source_ref)
select public.t_person(e), 'applicant', 'airtable', 'recINTRO' || e
from unnest(array['yes@example.com', 'no@example.com', 'later@example.com']) e;
insert into portal.person_categories (person_id, category)
select public.t_person(e), c
from unnest(array['yes@example.com', 'no@example.com', 'later@example.com']) e, unnest(array['legal', 'fundraising']) c;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1003';
update portal.matches set status = 'approved';   -- yes@ approves both A and B
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1004';
update portal.matches set status = 'declined';   -- no@ declines both

-- Provider A: one introduction (yes@), with contact, startup and both categories.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1001';
do $$
declare r record;
begin
  assert (select count(*) from portal.my_introductions()) = 1, 'only the approval shows';
  select * into r from portal.my_introductions();
  assert r.founder_email = 'yes@example.com' and r.founder_first_name = 'Yara' and r.founder_last_name = 'Ives',
         'founder contact';
  assert r.startup_name = 'Yes Startup' and r.startup_description = 'We do yes things.', 'startup';
  assert r.categories = array['fundraising', 'legal'], 'categories in display order: ' || r.categories::text;
  assert r.approved_at is not null, 'approved at';
end $$;

-- Still visible after the listing is unpublished and after the Expo closes.
reset role;
set local request.jwt.claim.sub = '';
update portal.providers set published_at = null where id = '00000000-0000-0000-0000-0000000f3001';
update portal.settings set value = to_jsonb(now() - interval '1 day') where key = 'expo_match_close_at';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1001';
do $$ begin
  assert (select count(*) from portal.my_introductions()) = 1, 'introductions outlive unpublish/close';
end $$;

-- Provider B sees only its own; founders (no listing) see nothing.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1002';
do $$ begin
  assert (select count(*) from portal.my_introductions()) = 1
     and (select founder_email from portal.my_introductions()) = 'yes@example.com', 'provider B: own intro only';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000f1005';
do $$ begin
  assert (select count(*) from portal.my_introductions()) = 0, 'founder without a listing sees none';
end $$;

reset role;
do $$ begin
  assert not has_function_privilege('anon', 'portal.my_introductions()', 'execute'), 'anon';
  assert not has_function_privilege('anon', 'portal_private.my_introductions()', 'execute'), 'anon private';
  assert (select not prosecdef from pg_proc where oid = 'portal.my_introductions()'::regprocedure),
         'portal.my_introductions must be security invoker';
end $$;

\echo 'provider_introductions: all assertions passed'
rollback;
