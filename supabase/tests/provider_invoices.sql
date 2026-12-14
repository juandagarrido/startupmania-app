-- Tests for migration 20261213000000_provider_invoices.sql: organizers track a listing's invoice
-- (sent → paid, with undo), "paid" lands in provider_payments, the provider reads their own
-- invoice and says "I've paid", nobody else reads or writes, worlds stay apart.
-- Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000b1101', 'boss@example.com'),      -- admin
  ('00000000-0000-0000-0000-0000000b1102', 'acme@example.com'),      -- provider (invoiced)
  ('00000000-0000-0000-0000-0000000b1103', 'bolt@example.com'),      -- provider (not invoiced)
  ('00000000-0000-0000-0000-0000000b1104', 'other@example.com');     -- plain account
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'boss@example.com';
update portal.people set first_name = 'Ada', last_name = 'Acme' where email = 'acme@example.com';

insert into portal.organizations (id, kind, name) values
  ('00000000-0000-0000-0000-0000000b1201', 'service_business', 'Acme Advisory'),
  ('00000000-0000-0000-0000-0000000b1202', 'service_business', 'Bolt Legal');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
select '00000000-0000-0000-0000-0000000b1301', id, '00000000-0000-0000-0000-0000000b1201',
       'matching', 'Fractional CFO work', 'Seed startups', 'acme.example', true
from portal.people where email = 'acme@example.com';
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
select '00000000-0000-0000-0000-0000000b1302', id, '00000000-0000-0000-0000-0000000b1202',
       'directory', 'Startup law', 'Seed startups', 'bolt.example', true
from portal.people where email = 'bolt@example.com';

do $$ begin perform portal_private.reset_demo(); end $$;  -- a demo listing, for the world checks
create temp table t_demo on commit drop as
  select p.id from portal.providers p join portal.people pe on pe.id = p.person_id
  where pe.is_demo and p.published_at is null limit 1;
grant select on t_demo to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------------------
-- Only organizers; only real statuses; only real listings
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1102';
do $$ begin
  begin
    perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'paid');
    assert false, 'a provider marked their own invoice paid';
  exception when insufficient_privilege then null;
  end;
  begin
    perform portal.mark_my_invoice_paid();
    assert false, '"I''ve paid" without an invoice';
  exception when no_data_found then null;
  end;
  begin
    insert into portal.provider_invoices (provider_id, level)
    values ('00000000-0000-0000-0000-0000000b1301', 'matching');
    assert false, 'provider wrote an invoice directly';
  exception when insufficient_privilege then null;
  end;
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1101';
do $$ begin
  begin
    perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'refunded');
    assert false, 'unknown status accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform portal.admin_set_listing_invoice(gen_random_uuid(), 'sent');
    assert false, 'invoice for a listing that doesn''t exist';
  exception when no_data_found then null;
  end;
  begin
    perform portal.admin_set_listing_invoice((select id from t_demo), 'sent');
    assert false, 'real organizer invoiced a demo listing';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------------------
-- Sent → provider says paid → paid → undo
-- ---------------------------------------------------------------------------
do $$ begin
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'sent');
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'sent');  -- twice is fine
  assert (select count(*) from portal.provider_invoices) = 1, 'one invoice row';
  assert (select level = 'matching' and said_paid_at is null
            and sent_by = portal_private.current_person_id()
          from portal.provider_invoices where provider_id = '00000000-0000-0000-0000-0000000b1301'),
         'invoice records the level and who sent it';
  assert not exists (select 1 from portal.provider_payments), 'sent is not paid';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1102';
do $$
declare t1 timestamptz; t2 timestamptz;
begin
  assert (select count(*) from portal.provider_invoices) = 1, 'provider reads their own invoice';
  t1 := portal.mark_my_invoice_paid();
  t2 := portal.mark_my_invoice_paid();
  assert t1 is not null and t1 = t2, '"I''ve paid" stamps once';
  assert not exists (select 1 from portal.provider_payments), 'saying paid is not paid';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1103';
do $$ begin
  assert not exists (select 1 from portal.provider_invoices), 'another provider sees no invoice';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1104';
do $$ begin
  assert not exists (select 1 from portal.provider_invoices), 'others see no invoice';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1101';
do $$ begin
  assert (select said_paid_at is not null from portal.provider_invoices), 'organizer sees "says paid"';
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'paid');
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'paid');
  assert (select count(*) = 1 and bool_and(email = 'acme@example.com' and source = 'manual'
            and source_ref = 'invoice:00000000-0000-0000-0000-0000000b1301'
            and ticket = 'Invoice' and first_name = 'Ada')
          from portal.provider_payments), 'paid records one manual payment for the listing''s email';

  -- Paid without an invoice first (paid some other way): still tracked.
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1302', 'paid');
  assert (select level = 'directory' from portal.provider_invoices
          where provider_id = '00000000-0000-0000-0000-0000000b1302'), 'paid implies invoiced';
  assert (select count(*) from portal.provider_payments) = 2, 'second payment';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1102';
do $$ begin
  assert (select count(*) from portal.provider_payments) = 1, 'provider reads their own payment';
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1101';
do $$ begin
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'sent');
  assert (select count(*) from portal.provider_payments) = 1
     and exists (select 1 from portal.provider_invoices
                 where provider_id = '00000000-0000-0000-0000-0000000b1301' and said_paid_at is not null),
         'back to sent: payment gone, invoice kept';
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1302', 'none');
  assert not exists (select 1 from portal.provider_payments)
     and (select count(*) from portal.provider_invoices) = 1, 'none clears invoice and payment';
end $$;

-- A Bevy-ticket payment for the same email is left alone.
reset role;
insert into portal.provider_payments (email, source, source_ref, ticket)
values ('acme@example.com', 'bevy', '777', 'Expo Listing');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b1101';
do $$ begin
  perform portal.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1301', 'none');
  assert (select count(*) = 1 and bool_and(source = 'bevy') from portal.provider_payments),
         'clearing an invoice keeps the Bevy payment';
end $$;

reset role;
do $$ begin
  assert (select count(*) from portal.audit_log where action like 'provider.invoice_%') = 8, 'every change audited';
  assert exists (select 1 from portal.audit_log where action = 'provider.invoice_paid'
                 and detail ->> 'provider_id' = '00000000-0000-0000-0000-0000000b1301'), 'audit names the listing';
  assert not has_table_privilege('anon', 'portal.provider_invoices', 'select'), 'anon can''t read invoices';
  assert not has_function_privilege('anon', 'portal.admin_set_listing_invoice(uuid, text)', 'execute')
     and not has_function_privilege('anon', 'portal.mark_my_invoice_paid()', 'execute'), 'anon can''t call';
end $$;

-- Deleting the listing takes the invoice with it (demo reset relies on the cascade).
do $$ begin
  perform portal_private.admin_set_listing_invoice('00000000-0000-0000-0000-0000000b1302', 'sent');
  delete from portal.providers where id = '00000000-0000-0000-0000-0000000b1302';
  assert not exists (select 1 from portal.provider_invoices), 'invoice goes with the listing';
end $$;

\echo 'provider_invoices: all assertions passed'
rollback;
