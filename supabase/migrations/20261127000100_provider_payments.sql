-- Paid Expo listings from the Bevy CSV (no Bevy API: HQ won't issue a key).
--
-- Providers pay for a listing in Bevy and fill in their listing themselves at /provider. Until now
-- an organizer had to look each one up in the Bevy dashboard before publishing. Now the Bevy
-- attendee CSV that organizers already upload in /admin → Bevy import can carry the Expo listing
-- tickets too: those rows don't grant a role, they record "this email paid for a listing" in
-- portal.provider_payments. /admin → Listings then shows "Paid" on a listing whose contact email
-- matches a payment, and lists payments with no listing yet (providers to nudge).
--
-- Publishing stays an organizer click: they still review the listing and its level (directory vs
-- matching). Claim-once holds: a Bevy ticket id marks one email only; re-importing changes nothing.

create table portal.provider_payments (
  id          uuid primary key default gen_random_uuid(),
  email       extensions.citext not null,
  first_name  text,
  last_name   text,
  source      portal.entitlement_source not null default 'bevy',
  source_ref  text not null,               -- Bevy attendee/order id
  ticket      text,                        -- ticket title, e.g. the listing level they bought
  imported_by uuid references portal.people (id) on delete set null,
  imported_at timestamptz not null default now(),
  unique (source, source_ref)
);
create index on portal.provider_payments (email);
create index on portal.provider_payments (imported_by);

alter table portal.provider_payments enable row level security;
revoke all on portal.provider_payments from anon, authenticated;
grant select on portal.provider_payments to authenticated;
create policy "payments admin read" on portal.provider_payments for select using (portal_private.has_role('admin'));

-- p_rows as before ([{email, first_name, last_name, role, ref}]); role 'provider' (with an optional
-- ticket title) records a paid listing instead of granting a role.
create or replace function portal_private.admin_import_bevy(p_rows jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_actor    uuid := portal_private.current_person_id();
  r          jsonb;
  v_email    extensions.citext;
  v_first    text;
  v_last     text;
  v_role     portal.role;
  v_ref      text;
  v_person   uuid;
  v_inserted boolean;
  v_ent      uuid;
  v_owner    uuid;
  n_people   int := 0;
  n_granted  int := 0;
  n_already  int := 0;
  n_paid     int := 0;
  v_ticket   text;
  v_paid_by  extensions.citext;
  v_pay      uuid;
  skipped    jsonb := '[]'::jsonb;
begin
  perform portal_private.assert_admin('admin_import_bevy');
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 1000 then
    raise exception 'admin_import_bevy: send an array of at most 1000 rows' using errcode = '22023';
  end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_email := nullif(lower(btrim(r ->> 'email')), '')::extensions.citext;
    v_first := nullif(btrim(r ->> 'first_name'), '');
    v_last  := nullif(btrim(r ->> 'last_name'), '');
    v_ref   := nullif(btrim(r ->> 'ref'), '');
    -- An Expo listing ticket isn't a role: it records that this email paid (organizers publish).
    if r ->> 'role' = 'provider' then
      v_ticket := left(nullif(btrim(r ->> 'ticket'), ''), 200);
      if v_email is null or v_email::text !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email::text) > 254
         or v_ref is null or length(v_ref) > 200 then
        skipped := skipped || jsonb_build_object('row', r, 'reason', 'invalid');
        continue;
      end if;
      select email into v_paid_by from portal.provider_payments where source = 'bevy' and source_ref = v_ref;
      if v_paid_by is not null and v_paid_by operator(extensions.<>) v_email then
        skipped := skipped || jsonb_build_object('row', r, 'reason', 'claimed');
        continue;
      end if;
      v_pay := null;
      insert into portal.provider_payments (email, first_name, last_name, source, source_ref, ticket, imported_by)
      values (v_email, left(v_first, 80), left(v_last, 80), 'bevy', v_ref, v_ticket, v_actor)
      on conflict (source, source_ref) do nothing
      returning id into v_pay;
      if v_pay is not null then n_paid := n_paid + 1; else n_already := n_already + 1; end if;
      continue;
    end if;

    v_role  := case when r ->> 'role' in ('attendee', 'competing_founder', 'guest', 'judge', 'investor')
                    then (r ->> 'role')::portal.role end;

    if v_email is null or v_email::text !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email::text) > 254
       or v_role is null or v_ref is null or length(v_ref) > 200 then
      skipped := skipped || jsonb_build_object('row', r, 'reason', 'invalid');
      continue;
    end if;

    -- A ticket already claimed by someone else stays theirs (claim-once).
    select person_id into v_owner from portal.entitlements
    where source = 'bevy' and source_ref = v_ref and role = v_role;
    if v_owner is not null and not exists (
      select 1 from portal.people where id = v_owner and email operator(extensions.=) v_email
    ) then
      skipped := skipped || jsonb_build_object('row', r, 'reason', 'claimed');
      continue;
    end if;

    insert into portal.people (email, first_name, last_name)
    values (v_email, left(v_first, 80), left(v_last, 80))
    on conflict (email) do update
      set first_name = coalesce(portal.people.first_name, excluded.first_name),
          last_name = coalesce(portal.people.last_name, excluded.last_name)
    returning id, (xmax = 0) into v_person, v_inserted;
    if v_inserted then n_people := n_people + 1; end if;

    v_ent := null;
    insert into portal.entitlements (person_id, role, source, source_ref, granted_by)
    values (v_person, v_role, 'bevy', v_ref, v_actor)
    on conflict (source, source_ref, role) do nothing  -- revoked stays revoked
    returning id into v_ent;
    if v_ent is not null then n_granted := n_granted + 1; else n_already := n_already + 1; end if;
  end loop;

  insert into portal.audit_log (actor_id, action, detail)
  values (v_actor, 'bevy.imported', jsonb_build_object(
    'rows', jsonb_array_length(p_rows), 'people_created', n_people, 'granted', n_granted,
    'already', n_already, 'listings_paid', n_paid, 'skipped', jsonb_array_length(skipped)));

  return jsonb_build_object('people_created', n_people, 'granted', n_granted,
                            'already', n_already, 'listings_paid', n_paid, 'skipped', skipped);
end $$;
