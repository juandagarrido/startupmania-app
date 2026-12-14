-- Expo listings are paid by invoice (Brittany, Dec 13), not by a Bevy ticket.
--
-- A hidden Bevy event would hold the money until the event closes (March); a Bevy invoice pays
-- out as it comes in. The invoice is made by hand: an organizer submits the provider as a
-- sponsor/partner in the Bevy dashboard with the amount, Bevy emails the invoice, the payment
-- notice goes to HQ finance (not to the chapter). So the app can't see any of it and tracks it:
--
--   listing submitted → organizer sends the invoice in Bevy, marks "Invoice sent"
--                     → provider pays, taps "I've paid" (the chapter gets no notice otherwise)
--                     → organizer confirms with HQ, marks "Paid" → publishes (unchanged)
--
-- 1. portal.provider_invoices: one row per invoiced listing (when it was sent, the level it was
--    for, when the provider said they paid). The provider reads their own; organizers read their
--    world's. Nobody writes directly.
-- 2. "Paid" stays portal.provider_payments, so everything that already reads it keeps working
--    (/provider "Payment received", /admin → Listings, Bevy matching skipping paid listings):
--    marking an invoice paid adds a row with source 'manual', source_ref 'invoice:<provider id>'.
-- 3. portal.admin_set_listing_invoice(provider, 'sent' | 'paid' | 'none'): organizers, audited.
--    'paid' works without 'sent' first (paid some other way); 'sent' after 'paid' undoes the
--    payment; 'none' clears both. Bevy-ticket payments are untouched (undo those in → Bevy).
-- 4. portal.mark_my_invoice_paid(): the provider's "I've paid".
--
-- The Bevy listing-ticket path (20261201000000_bevy_tickets) stays as it is, unused while
-- portal.settings.provider_ticket_url is empty.

create table portal.provider_invoices (
  provider_id  uuid primary key references portal.providers (id) on delete cascade,
  level        portal.provider_level not null,   -- what was invoiced (the listing's level then)
  sent_at      timestamptz not null default now(),
  sent_by      uuid references portal.people (id) on delete set null,
  said_paid_at timestamptz                        -- the provider tapped "I've paid"
);
create index on portal.provider_invoices (sent_by);

alter table portal.provider_invoices enable row level security;
revoke all on portal.provider_invoices from anon, authenticated;
grant select on portal.provider_invoices to authenticated;
create policy "invoice own read" on portal.provider_invoices for select using (
  exists (select 1 from portal.providers p
          where p.id = provider_id and p.person_id = portal_private.current_person_id())
);
create policy "invoice admin read" on portal.provider_invoices for select using (
  portal_private.has_role('admin')
  and exists (select 1 from portal.providers p
              where p.id = provider_id and portal_private.in_my_world(p.person_id))
);

create or replace function portal_private.admin_set_listing_invoice(p_provider uuid, p_status text)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_actor  uuid := portal_private.current_person_id();
  v_prov   portal.providers;
  v_person portal.people;
  v_ref    text := 'invoice:' || p_provider;
begin
  perform portal_private.assert_admin('admin_set_listing_invoice');
  if p_status is null or p_status not in ('none', 'sent', 'paid') then
    raise exception 'admin_set_listing_invoice: status is none, sent or paid' using errcode = '22023';
  end if;
  select * into v_prov from portal.providers where id = p_provider for update;
  if v_prov.id is null then
    raise exception 'admin_set_listing_invoice: no provider %', p_provider using errcode = 'P0002';
  end if;
  select * into v_person from portal.people where id = v_prov.person_id;

  if p_status = 'none' then
    delete from portal.provider_invoices where provider_id = p_provider;
  else
    insert into portal.provider_invoices (provider_id, level, sent_by)
    values (p_provider, v_prov.level, v_actor)
    on conflict (provider_id) do nothing;
  end if;

  if p_status = 'paid' then
    insert into portal.provider_payments (email, first_name, last_name, source, source_ref, ticket, imported_by)
    values (v_person.email, v_person.first_name, v_person.last_name, 'manual', v_ref, 'Invoice', v_actor)
    on conflict (source, source_ref) do nothing;
  else
    delete from portal.provider_payments where source = 'manual' and source_ref = v_ref;
  end if;

  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, v_prov.person_id,
          case p_status when 'sent' then 'provider.invoice_sent'
                        when 'paid' then 'provider.invoice_paid'
                        else 'provider.invoice_cleared' end,
          jsonb_build_object('provider_id', p_provider, 'level', v_prov.level));
end $$;
revoke execute on function portal_private.admin_set_listing_invoice(uuid, text) from public, anon;
grant execute on function portal_private.admin_set_listing_invoice(uuid, text) to authenticated;

-- The provider's "I've paid": stamps their own invoice once. Organizers still confirm.
create or replace function portal_private.mark_my_invoice_paid() returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := portal_private.current_person_id();
  v_at timestamptz;
begin
  if v_me is null then
    raise exception 'mark_my_invoice_paid: sign in first' using errcode = '42501';
  end if;
  update portal.provider_invoices i set said_paid_at = coalesce(i.said_paid_at, now())
  from portal.providers p
  where p.id = i.provider_id and p.person_id = v_me
  returning i.said_paid_at into v_at;
  if v_at is null then
    raise exception 'mark_my_invoice_paid: no invoice yet' using errcode = 'P0002';
  end if;
  return v_at;
end $$;
revoke execute on function portal_private.mark_my_invoice_paid() from public, anon;
grant execute on function portal_private.mark_my_invoice_paid() to authenticated;

-- Data API wrappers (world check here, like the other portal.admin_* wrappers).
create or replace function portal.admin_set_listing_invoice(p_provider uuid, p_status text) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_my_world('admin_set_listing_invoice', 'provider', p_provider);
  select portal_private.admin_set_listing_invoice(p_provider, p_status);
$$;
create or replace function portal.mark_my_invoice_paid() returns timestamptz
language sql security invoker set search_path = '' as $$
  select portal_private.mark_my_invoice_paid();
$$;
revoke execute on function portal.admin_set_listing_invoice(uuid, text) from public, anon;
revoke execute on function portal.mark_my_invoice_paid() from public, anon;
grant execute on function portal.admin_set_listing_invoice(uuid, text) to authenticated;
grant execute on function portal.mark_my_invoice_paid() to authenticated;
