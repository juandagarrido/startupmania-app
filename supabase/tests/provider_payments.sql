-- Tests for migration 20261127000100_provider_payments.sql: Expo listing tickets in the Bevy CSV
-- import record paid listings (no role), claim-once, re-import no-op, organizer-only reads.
-- Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a8101', 'boss@example.com'),      -- admin
  ('00000000-0000-0000-0000-0000000a8102', 'acme@example.com');      -- provider (plain account)
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'boss@example.com';

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a8101';
do $$
declare r jsonb;
begin
  r := portal.admin_import_bevy($j$[
    {"email": "ACME@example.com", "first_name": "Ada", "last_name": "Acme", "role": "provider",
     "ref": "ord-1", "ticket": "Services Expo - Matching"},
    {"email": "new@example.com", "first_name": "Nia", "last_name": "New", "role": "provider",
     "ref": "ord-2", "ticket": "Services Expo - Directory"},
    {"email": "fan@example.com", "first_name": "Fay", "last_name": "Fan", "role": "attendee", "ref": "ord-3"},
    {"email": "not-an-email", "role": "provider", "ref": "ord-4"}
  ]$j$);
  assert (r ->> 'listings_paid')::int = 2 and (r ->> 'granted')::int = 1
     and (r ->> 'people_created')::int = 1 and jsonb_array_length(r -> 'skipped') = 1,
     'two paid listings, one attendee role, one bad row: ' || r::text;

  assert (select count(*) from portal.provider_payments) = 2, 'admin reads payments';
  assert (select ticket = 'Services Expo - Matching' and first_name = 'Ada' and imported_by is not null
          from portal.provider_payments where email = 'acme@example.com'),
         'payment keeps the ticket title and who imported it (email matched case-insensitively)';
  assert not exists (select 1 from portal.people where email = 'new@example.com'),
         'a paid listing doesn''t create a person (they sign up themselves)';
  assert not exists (select 1 from portal.entitlements where role = 'provider'),
         'a paid listing grants no role (publishing does)';

  -- Re-import: nothing changes. Same ticket id, other email: refused (claim-once).
  r := portal.admin_import_bevy($j$[
    {"email": "acme@example.com", "role": "provider", "ref": "ord-1"},
    {"email": "thief@example.com", "role": "provider", "ref": "ord-2"}
  ]$j$);
  assert (r ->> 'listings_paid')::int = 0 and (r ->> 'already')::int = 1
     and r -> 'skipped' -> 0 ->> 'reason' = 'claimed', 're-import no-op, claimed ticket refused: ' || r::text;
  assert (select count(*) from portal.provider_payments) = 2, 'still two payments';
  assert exists (select 1 from portal.audit_log where action = 'bevy.imported'
                 and (detail ->> 'listings_paid')::int = 2), 'audited';
end $$;

-- Nobody else reads or writes payments.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a8102';
do $$ begin
  assert (select count(*) from portal.provider_payments) = 0, 'non-admin sees no payments';
  begin
    insert into portal.provider_payments (email, source_ref) values ('acme@example.com', 'fake');
    assert false, 'non-admin inserted a payment';
  exception when insufficient_privilege then null;
  end;
  begin
    perform portal.admin_import_bevy('[{"email": "acme@example.com", "role": "provider", "ref": "x"}]');
    assert false, 'non-admin imported';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
do $$ begin
  assert not has_table_privilege('anon', 'portal.provider_payments', 'select'), 'anon can''t read payments';
end $$;

\echo 'provider_payments: all assertions passed'
rollback;
