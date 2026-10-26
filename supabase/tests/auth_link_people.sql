-- Tests for portal.link_auth_user() (migration 20261026100000_link_auth_users.sql).
-- Run on a local stub database (see 00_local_stub.sql / run.sh). Everything rolls back.

begin;

-- 1. New email: a bare person is created and linked.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000001', 'new@example.com');
do $$ begin
  assert (select count(*) from portal.people where email = 'new@example.com') = 1, 'new: one person';
  assert (select auth_user_id from portal.people where email = 'new@example.com')
         = '00000000-0000-0000-0000-000000000001', 'new: linked';
end $$;

-- 2. Existing person (Airtable sync got there first): linked, no duplicate, fields kept.
insert into portal.people (email, first_name, airtable_record_id) values ('applicant@example.com', 'Ada', 'recA');
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000002', 'applicant@example.com');
do $$ begin
  assert (select count(*) from portal.people where email = 'applicant@example.com') = 1, 'existing: no duplicate';
  assert (select auth_user_id from portal.people where airtable_record_id = 'recA')
         = '00000000-0000-0000-0000-000000000002', 'existing: linked';
  assert (select first_name from portal.people where airtable_record_id = 'recA') = 'Ada', 'existing: kept';
end $$;

-- 3. Mixed case on either side matches.
insert into portal.people (email, airtable_record_id) values ('Founder@Example.com', 'recB');
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000003', ' founder@EXAMPLE.com');
do $$ begin
  assert (select count(*) from portal.people where email = 'founder@example.com') = 1, 'case: no duplicate';
  assert (select auth_user_id from portal.people where airtable_record_id = 'recB')
         = '00000000-0000-0000-0000-000000000003', 'case: linked';
end $$;

-- 4. Re-insert: login deleted (FK sets auth_user_id null) and created again → relinked, one row.
delete from auth.users where id = '00000000-0000-0000-0000-000000000002';
do $$ begin
  assert (select auth_user_id from portal.people where airtable_record_id = 'recA') is null, 'reinsert: unlinked on delete';
end $$;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000022', 'APPLICANT@example.com');
do $$ begin
  assert (select count(*) from portal.people where email = 'applicant@example.com') = 1, 'reinsert: no duplicate';
  assert (select auth_user_id from portal.people where airtable_record_id = 'recA')
         = '00000000-0000-0000-0000-000000000022', 'reinsert: relinked';
end $$;

-- 4b. Re-firing for the same login is a no-op.
update auth.users set email = email where id = '00000000-0000-0000-0000-000000000022';
do $$ begin
  assert (select count(*) from portal.people) = 3, 'refire: no new rows';
  assert (select auth_user_id from portal.people where airtable_record_id = 'recA')
         = '00000000-0000-0000-0000-000000000022', 'refire: still linked';
end $$;

-- 5. A second login with an email that's already linked doesn't take the person over.
--    (Real Supabase merges Google + code for one verified email into one auth user; the stub
--    has no unique email index, so this simulates the unverified-OAuth edge case.)
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000005', 'new@example.com');
do $$ begin
  assert (select count(*) from portal.people where email = 'new@example.com') = 1, 'dupe login: no duplicate';
  assert (select auth_user_id from portal.people where email = 'new@example.com')
         = '00000000-0000-0000-0000-000000000001', 'dupe login: first login keeps it';
  assert not exists (select 1 from portal.people where auth_user_id = '00000000-0000-0000-0000-000000000005'),
         'dupe login: second login unlinked';
end $$;

-- 6. Email change to an address nobody has: same person, email updated.
update auth.users set email = 'renamed@example.com' where id = '00000000-0000-0000-0000-000000000001';
do $$ begin
  assert (select email from portal.people where auth_user_id = '00000000-0000-0000-0000-000000000001')
         = 'renamed@example.com', 'email change: person follows';
  assert not exists (select 1 from portal.people where email = 'new@example.com'), 'email change: no leftover';
end $$;

-- 7. Email change to an address an unlinked person already has: the login moves to that person.
insert into portal.people (email, airtable_record_id) values ('cofounder@example.com', 'recC');
update auth.users set email = 'cofounder@example.com' where id = '00000000-0000-0000-0000-000000000001';
do $$ begin
  assert (select auth_user_id from portal.people where airtable_record_id = 'recC')
         = '00000000-0000-0000-0000-000000000001', 'email change: linked to existing person';
  assert (select count(*) from portal.people where auth_user_id = '00000000-0000-0000-0000-000000000001') = 1,
         'email change: one person per login';
end $$;

-- 8. Logins without an email (phone / anonymous) are ignored.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-000000000008', null);
do $$ begin
  assert not exists (select 1 from portal.people where auth_user_id = '00000000-0000-0000-0000-000000000008'),
         'no email: nothing created';
end $$;

-- 9. Signed-in users can edit their profile but not the link fields.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003';
update portal.people set first_name = 'Grace' where airtable_record_id = 'recB';
do $$ begin
  begin
    update portal.people set auth_user_id = null where airtable_record_id = 'recB';
    raise exception 'grants: auth_user_id should not be updatable';
  exception when insufficient_privilege then null;
  end;
  begin
    update portal.people set email = 'someone-else@example.com' where airtable_record_id = 'recB';
    raise exception 'grants: email should not be updatable';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
do $$ begin
  assert (select first_name from portal.people where airtable_record_id = 'recB') = 'Grace', 'grants: profile edit works';
end $$;

-- 10. The trigger function isn't callable through the API roles.
do $$ begin
  assert not has_function_privilege('authenticated', 'portal.link_auth_user()', 'execute'), 'exec: authenticated';
  assert not has_function_privilege('anon', 'portal.link_auth_user()', 'execute'), 'exec: anon';
end $$;

\echo 'auth_link_people: all assertions passed'
rollback;
