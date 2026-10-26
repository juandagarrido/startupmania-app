-- RLS helpers live in portal_private (not exposed by the Data API) and policies still use them.
begin;

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'founder@example.com');
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recRLS' from portal.people where email = 'founder@example.com';
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000a2', 'other@example.com');

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
do $$ begin
  assert (select count(*) from portal.people) = 1, 'sees only own person row';
  assert (select array_agg(role) from portal.entitlements where revoked_at is null) = '{applicant}', 'sees own roles';
  assert portal.can_browse_directory(), 'applicant can browse directory';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
do $$ begin
  assert (select count(*) from portal.entitlements) = 0, 'no roles for other';
  assert not portal.can_browse_directory(), 'no roles: no directory';
end $$;
reset role;

do $$ begin
  assert not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                     where n.nspname = 'portal' and p.prosecdef
                       and (has_function_privilege('anon', p.oid, 'execute')
                            or has_function_privilege('authenticated', p.oid, 'execute'))),
         'no security-definer function in portal is callable by API roles';
  assert not has_function_privilege('anon', 'portal_private.has_role(portal.role)', 'execute'), 'anon: has_role';
end $$;

\echo 'rls_helpers: all assertions passed'
rollback;
