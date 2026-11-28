-- Tests for migration 20261112000000_expo_directory_categories.sql: category editing,
-- who gets matched, opting in later, directory visibility. Everything rolls back.
begin;

-- Logins (the auth trigger creates the people rows).
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000f001', 'founder@example.com'),   -- applicant, opted out
  ('00000000-0000-0000-0000-00000000f002', 'plain@example.com'),     -- no roles
  ('00000000-0000-0000-0000-00000000f003', 'provider@example.com');  -- matching provider

insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recEXPOTEST00001' from portal.people where email = 'founder@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'provider', 'manual', 'test-provider' from portal.people where email = 'provider@example.com';
update portal.people set expo_opt_in = false where email = 'founder@example.com';

insert into portal.organizations (id, kind, name) values
  ('00000000-0000-0000-0000-00000000b001', 'service_business', 'Ledger LLP'),
  ('00000000-0000-0000-0000-00000000b002', 'service_business', 'Hidden Co');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-00000000c001', id, '00000000-0000-0000-0000-00000000b001',
       'matching', 'books', 'seed startups', 'https://ledger.example', now(), true
from portal.people where email = 'provider@example.com';
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-00000000c001', 'finance'),
  ('00000000-0000-0000-0000-00000000c001', 'legal');
-- An unpublished provider (someone else's) the directory must not show.
insert into portal.people (id, email) values ('00000000-0000-0000-0000-00000000a009', 'hidden@example.com');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
values ('00000000-0000-0000-0000-00000000c002', '00000000-0000-0000-0000-00000000a009',
        '00000000-0000-0000-0000-00000000b002', 'matching', 'x', 'y', 'https://hidden.example', true);

set local role authenticated;

-- Founder (applicant, opted out): edits categories, no matches yet.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000f001';
insert into portal.person_categories (person_id, category)
values (portal_private.current_person_id(), 'finance'), (portal_private.current_person_id(), 'hiring');
do $$ begin
  assert (select count(*) from portal.person_categories) = 2, 'founder: added two categories';
  assert (select count(*) from portal.matches) = 0, 'opted out: no matches';
  assert (select array_agg(o.name) from portal.providers p join portal.organizations o on o.id = p.org_id
          where p.published_at is not null) = '{Ledger LLP}', 'directory: published provider + org visible';
  assert not exists (select 1 from portal.providers where id = '00000000-0000-0000-0000-00000000c002'),
         'directory: unpublished provider hidden';
  assert portal.can_browse_directory(), 'applicant browses';
end $$;

delete from portal.person_categories where category = 'hiring';
do $$ begin
  assert (select array_agg(category) from portal.person_categories) = '{finance}', 'founder: removed a category';
end $$;

-- Opt in: backfills a match for the category already picked.
update portal.people set expo_opt_in = true where id = portal_private.current_person_id();
do $$ begin
  assert (select count(*) from portal.matches where categories = '{finance}' and status = 'pending') = 1,
         'opt-in backfills finance match, got ' || (select count(*) from portal.matches);
end $$;

-- Opted in: a new category shared with the same provider joins the existing match (one match
-- per founder-provider pair); removing it leaves the match as it was.
insert into portal.person_categories (person_id, category) values (portal_private.current_person_id(), 'legal');
delete from portal.person_categories where category = 'legal';
do $$ begin
  assert (select count(*) from portal.matches) = 1, 'still one match for the pair';
  assert (select categories from portal.matches) = '{finance,legal}', 'legal added and survives removal';
end $$;

-- Opting out again: no new matches, existing ones stay; toggling back is idempotent.
update portal.people set expo_opt_in = false where id = portal_private.current_person_id();
insert into portal.person_categories (person_id, category) values (portal_private.current_person_id(), 'legal');
update portal.people set expo_opt_in = true where id = portal_private.current_person_id();
do $$ begin
  assert (select count(*) from portal.matches) = 1
     and (select categories from portal.matches) = '{finance,legal}', 'out → in: no duplicates, pending kept';
end $$;

-- Plain account (no roles): can't add categories, can't browse.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000f002';
do $$ begin
  begin
    insert into portal.person_categories (person_id, category) values (portal_private.current_person_id(), 'finance');
    assert false, 'plain account inserted a category';
  exception when insufficient_privilege then null;  -- RLS violation
  end;
  assert not portal.can_browse_directory(), 'no roles: no directory';
  assert (select count(*) from portal.providers) = 0, 'no roles: sees no providers';
end $$;

-- Founder can't touch someone else's categories.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000f003';
delete from portal.person_categories;  -- RLS limits this to the provider's own (none)
reset role;
do $$ begin
  assert (select count(*) from portal.person_categories pc join portal.people p on p.id = pc.person_id
          where p.email = 'founder@example.com') = 2, 'other people''s categories untouched';
end $$;

-- A revoked applicant isn't matched, even opted in.
update portal.entitlements set revoked_at = now()
where person_id = (select id from portal.people where email = 'founder@example.com');
delete from portal.matches;
insert into portal.person_categories (person_id, category)
select id, 'gtm' from portal.people where email = 'founder@example.com';
insert into portal.provider_categories values ('00000000-0000-0000-0000-00000000c001', 'gtm');
do $$ begin
  assert (select count(*) from portal.matches) = 0, 'revoked applicant: no matches';
  assert not has_function_privilege('authenticated', 'portal_private.expo_matchable(uuid)', 'execute'),
         'expo_matchable not callable by API roles';
end $$;

\echo 'expo_directory_categories: all assertions passed'
rollback;
