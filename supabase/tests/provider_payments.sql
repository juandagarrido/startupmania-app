-- Tests for migration 20261127000100_provider_payments.sql (its CSV import was dropped in
-- 20261201000000_bevy_tickets; payments now come from confirmed Bevy tickets, tested in
-- bevy_tickets.sql): organizers read every payment, a provider reads only their own, nobody
-- writes directly. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a8101', 'boss@example.com'),      -- admin
  ('00000000-0000-0000-0000-0000000a8102', 'acme@example.com'),      -- provider (plain account)
  ('00000000-0000-0000-0000-0000000a8103', 'other@example.com');     -- someone else
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'boss@example.com';
insert into portal.provider_payments (email, source_ref, ticket) values
  ('ACME@example.com', 'ord-1', 'Services Expo - Matching'),
  ('new@example.com', 'ord-2', 'Services Expo - Directory');

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a8101';
do $$ begin
  assert (select count(*) from portal.provider_payments) = 2, 'admin reads every payment';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a8102';
do $$ begin
  assert (select count(*) from portal.provider_payments) = 1
     and (select ticket from portal.provider_payments) = 'Services Expo - Matching',
         'a provider reads only their own payment (email matched case-insensitively)';
  begin
    insert into portal.provider_payments (email, source_ref) values ('acme@example.com', 'fake');
    assert false, 'non-admin inserted a payment';
  exception when insufficient_privilege then null;
  end;
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a8103';
do $$ begin
  assert (select count(*) from portal.provider_payments) = 0, 'others see no payments';
end $$;

reset role;
do $$ begin
  assert not has_table_privilege('anon', 'portal.provider_payments', 'select'), 'anon can''t read payments';
end $$;

\echo 'provider_payments: all assertions passed'
rollback;
