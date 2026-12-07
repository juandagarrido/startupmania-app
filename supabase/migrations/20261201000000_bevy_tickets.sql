-- Bevy tickets without emails: a daily pull of the attendee list, matched to app accounts by the
-- masked email.
--
-- Verified Nov 30: Bevy never gives a chapter attendee emails. The dashboard CSV and the Bevy
-- connector both mask them (`a*****@cogo.now`), so the CSV import from step 8 couldn't work: it
-- created people from emails, and a masked email even passed its email check. It's dropped here.
--
-- What a masked row still tells us: the first letter, the exact length (one * per hidden
-- character, checked on real rows) and the domain, plus the name, ticket type and Bevy attendee
-- id (one per ticket). That's enough to say "this login is very likely that ticket holder".
--
-- 1. portal.bevy_tickets: every attendee row of the events in portal.settings.bevy_event_ids.
--    Written only from a direct database session: a scheduled Claude task reads the attendees
--    through the Bevy connector and calls bevy_pull_start → ingest_bevy_tickets (per page) →
--    bevy_pull_finish through the Supabase connector. Each run is logged (portal_private.bevy_pulls);
--    /admin shows the last one, red when failing or stale.
-- 2. portal.admin_bevy_matches(): unclaimed tickets whose masked email fits someone's sign-in email
--    (or the order email on their pending access request), where the ticket would give them
--    something they don't have yet: a role, or "paid" on their Expo listing.
-- 3. portal.admin_claim_bevy_ticket(): the organizer confirms a match (one click). A role ticket
--    grants the role (source bevy, source_ref = Bevy attendee id, so claim-once holds); an Expo
--    listing ticket records the payment (portal.provider_payments) and, while the listing is
--    unpublished, sets its level from the ticket. A pending access request of that person is
--    approved with it.
-- 3b. Clear cases confirm themselves (portal_private.bevy_auto_claim), after every pull and at
--    sign-in (portal.claim_my_bevy_ticket, so a ticket holder gets in right away): the mask fits
--    the sign-in email (proven by the emailed code, or the Airtable application's email), the
--    ticket gives a role or pays for the person's listing (an organizer still publishes, so a
--    wrong match is caught there), it's the only candidate on both sides (one login for the ticket, one
--    ticket for the login), and either first and last name match, or the account has no name yet
--    (a fresh login) and the domain isn't webmail (an address at that company is the proof). A
--    nameless account gets the ticket's name. Everything else waits for an organizer: a
--    different name, a nameless gmail-type login, a fit only through a typed email (a request's
--    order email, a provider's payment email), unknown ticket types, several candidates. Faking one takes an address with the same first letter, length and domain plus the
--    holder's name, and buys app access, not event entry. Organizers see what was confirmed automatically and can
--    undo it (portal.admin_release_bevy_ticket); an undone ticket never confirms itself again.
-- 4. Providers can list before or after paying. A pending listing shows the pay link until a
--    payment is matched (providers read their own payment); organizers set the Bevy link
--    (portal.settings.provider_ticket_url). A provider who paid with another email says which
--    (portal.provider_payment_emails, portal.set_my_payment_email): it's matched like a request's order
--    email, so an organizer confirms. Listing tickets with no listing yet (paid in Bevy first)
--    are listed for organizers to nudge (portal.admin_bevy_unmatched_listings).
--
-- Real world only: demo organizers can't read tickets, matches or claim (assert_not_demo).

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
insert into portal.settings (key, value) values
  ('bevy_event_ids', '[31950]'::jsonb),        -- SM3 on Bevy (Chicago chapter dashboard)
  ('provider_ticket_url', 'null'::jsonb)       -- Bevy page for the Expo listing ticket
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Tickets + pull log
-- ---------------------------------------------------------------------------
create table portal.bevy_tickets (
  attendee_id   text primary key check (length(attendee_id) <= 64),  -- Bevy attendee id, one per ticket
  event_id      bigint not null,
  first_name    text,
  last_name     text,
  masked_email  text,                       -- as Bevy shows it: a*****@example.com
  ticket_title  text,                       -- null for hosts/speakers added by hand
  registered_at timestamptz,
  first_seen_at timestamptz not null default now(),
  last_seen_at  timestamptz not null default now(),
  gone_at       timestamptz,                -- missing from a full pull (refunded or removed)
  claimed_by    uuid references portal.people (id) on delete set null,
  claimed_at    timestamptz,
  claimed_actor uuid references portal.people (id) on delete set null,
  claimed_auto  boolean not null default false,  -- confirmed by bevy_auto_claim, not an organizer
  released_at   timestamptz                  -- an organizer undid a claim: never auto-confirm again
);
create index on portal.bevy_tickets (event_id);
create index on portal.bevy_tickets (claimed_by);
create index on portal.bevy_tickets (claimed_actor);
create index on portal.bevy_tickets (lower(split_part(masked_email, '@', 2)));

alter table portal.bevy_tickets enable row level security;
revoke all on portal.bevy_tickets from anon, authenticated;
grant select on portal.bevy_tickets to authenticated;
create policy "bevy tickets admin read" on portal.bevy_tickets for select
  using (portal_private.has_role('admin') and not portal_private.viewer_is_demo());

create table portal_private.bevy_pulls (
  id          bigint generated always as identity primary key,
  event_id    bigint not null,
  ok          boolean not null,
  full_pull   boolean not null default false,
  bevy_count  int,                          -- attendees Bevy reported
  active      int,                          -- tickets we hold for the event afterwards
  gone        int,                          -- marked gone by this (full) pull
  error       text check (length(error) <= 2000),
  created_at  timestamptz not null default now()
);
create index on portal_private.bevy_pulls (event_id, created_at desc);
revoke all on portal_private.bevy_pulls from public, anon, authenticated;

-- The email a provider paid with in Bevy, when it isn't their sign-in email (typed by them, so
-- matches through it wait for an organizer). Its own table, not a providers column: published
-- provider rows are readable by everyone who can browse the directory. Only the owner reads it;
-- matching reads it inside security-definer functions.
create table portal.provider_payment_emails (
  provider_id uuid primary key references portal.providers (id) on delete cascade,
  email       extensions.citext not null
              check (length(email::text) <= 254 and email::text ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  updated_at  timestamptz not null default now()
);
alter table portal.provider_payment_emails enable row level security;
revoke all on portal.provider_payment_emails from anon, authenticated;
grant select on portal.provider_payment_emails to authenticated;
create policy "payment email own read" on portal.provider_payment_emails for select using (
  exists (select 1 from portal.providers p
          where p.id = provider_id and p.person_id = portal_private.current_person_id())
);

-- Ticket title → what it gives: a ticket role, 'listing:directory' / 'listing:matching' (an Expo
-- listing payment, not a role), or null (hosts, sponsors, unknown). Same guesses as the old CSV
-- import; organizers can still pick the role by hand when confirming.
create or replace function portal_private.bevy_ticket_kind(p_title text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_title is null or btrim(p_title) = '' then null
    when p_title ~* 'competitor|tournament|competing' then 'competing_founder'
    when p_title ~* 'guest|team member' then 'guest'
    when p_title ~* 'judge' then 'judge'
    when p_title ~* 'investor|vc pass' then 'investor'
    when p_title ~* 'provider|expo|exhibitor|vendor|listing' then
      case when p_title ~* 'directory' and p_title !~* 'match' then 'listing:directory'
           else 'listing:matching' end
    when p_title ~* 'sponsor' then null
    when p_title ~* 'attendee|general|admission|startup pass|vip|ticket|pass' then 'attendee'
  end;
$$;

-- Does this email fit Bevy's mask? Same length, and every character Bevy shows (domain, first
-- letter) is the same, case-insensitively. A full email (no *) has to be equal.
create or replace function portal_private.bevy_mask_matches(p_email text, p_mask text) returns boolean
language sql immutable set search_path = '' as $$
  select p_email is not null and p_mask is not null and position('@' in p_mask) > 1
     and length(lower(btrim(p_email))) = length(lower(btrim(p_mask)))
     and not exists (
       select 1 from generate_series(1, length(btrim(p_mask))) i
       where substr(btrim(p_mask), i, 1) <> '*'
         and substr(lower(btrim(p_mask)), i, 1) <> substr(lower(btrim(p_email)), i, 1));
$$;

-- Public email providers: anyone can make an address there, so a mask fit alone proves little.
create or replace function portal_private.is_webmail(p_domain text) returns boolean
language sql immutable set search_path = '' as $$
  select lower(btrim(p_domain)) ~ ('^(gmail|googlemail|yahoo|ymail|rocketmail|hotmail|outlook|live|msn|'
    || 'icloud|me|mac|aol|proton|protonmail|pm|gmx|mail|zoho|hey|fastmail|yandex|qq|163|126|'
    || 'comcast|att|sbcglobal|verizon)(\.[a-z]{2,3}){1,2}$');
$$;

-- Lowercase without common accents, for "same name" (González = Gonzalez).
create or replace function portal_private.fold_name(p text) returns text
language sql immutable set search_path = '' as $$
  select nullif(btrim(translate(lower(p), 'áàäâãåéèëêíìïîóòöôõúùüûñçß', 'aaaaaaeeeeiiiiooooouuuuncs')), '');
$$;

-- ---------------------------------------------------------------------------
-- The pull (direct database session only: the scheduled task, or the SQL editor)
-- ---------------------------------------------------------------------------
create or replace function portal_private.assert_db_session(p_what text) returns void
language plpgsql stable set search_path = '' as $$
begin
  if auth.uid() is not null then
    raise exception '%: database sessions only', p_what using errcode = '42501';
  end if;
end $$;

-- What the task needs to plan: how many tickets we hold for the event (if Bevy's count is the same,
-- there's nothing to fetch; the connector can't sort by date, so any change means a full pull),
-- when this pull started, and whether a full pull is due anyway (weekly, to catch a refund and a
-- new ticket on the same day, or a changed ticket type).
create or replace function portal_private.bevy_pull_start(p_event bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.assert_db_session('bevy_pull_start');
  return jsonb_build_object(
    'event_id', p_event,
    'known', (select count(*) from portal.bevy_tickets where event_id = p_event and gone_at is null),
    'started_at', now(),
    'full_due', not exists (select 1 from portal_private.bevy_pulls
                            where event_id = p_event and ok and full_pull
                              and created_at > now() - interval '6 days'));
end $$;

-- p_rows: attendees exactly as the Bevy connector returns them
-- ([{id, first_name, last_name, email, ticket_title, created_date, ...}]); extra keys are ignored.
-- Upserts by attendee id; a row seen again is no longer gone.
create or replace function portal_private.ingest_bevy_tickets(p_event bigint, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r        jsonb;
  v_id     text;
  n_new    int := 0;
  n_seen   int := 0;
  n_bad    int := 0;
  v_new    boolean;
begin
  perform portal_private.assert_db_session('ingest_bevy_tickets');
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 500 then
    raise exception 'ingest_bevy_tickets: send an array of at most 500 rows' using errcode = '22023';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_id := nullif(btrim(r ->> 'id'), '');
    if v_id is null or length(v_id) > 64 then n_bad := n_bad + 1; continue; end if;
    insert into portal.bevy_tickets as t
      (attendee_id, event_id, first_name, last_name, masked_email, ticket_title, registered_at)
    values (v_id, p_event,
            left(nullif(btrim(r ->> 'first_name'), ''), 120),
            left(nullif(btrim(r ->> 'last_name'), ''), 120),
            left(nullif(btrim(r ->> 'email'), ''), 254),
            left(nullif(btrim(r ->> 'ticket_title'), ''), 200),
            case when r ->> 'created_date' ~ '^\d{4}-\d{2}-\d{2}' then (r ->> 'created_date')::timestamptz end)
    on conflict (attendee_id) do update
      set event_id = excluded.event_id,
          first_name = excluded.first_name,
          last_name = excluded.last_name,
          masked_email = excluded.masked_email,
          ticket_title = excluded.ticket_title,
          registered_at = coalesce(excluded.registered_at, t.registered_at),
          last_seen_at = now(),
          gone_at = null
    returning (xmax = 0) into v_new;
    if v_new then n_new := n_new + 1; else n_seen := n_seen + 1; end if;
  end loop;
  return jsonb_build_object('new', n_new, 'updated', n_seen, 'bad', n_bad);
end $$;

-- Logs the run. A successful full pull marks tickets not seen since p_started_at as gone.
-- Returns what organizers will see, including how many matches wait for them.
create or replace function portal_private.bevy_pull_finish(
  p_event bigint, p_started_at timestamptz, p_bevy_count int, p_full boolean, p_error text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_gone   int := 0;
  v_active int;
  v_auto   int := 0;
begin
  perform portal_private.assert_db_session('bevy_pull_finish');
  if p_error is null and p_full then
    update portal.bevy_tickets set gone_at = now()
    where event_id = p_event and gone_at is null and last_seen_at < p_started_at;
    get diagnostics v_gone = row_count;
  end if;
  select count(*) into v_active from portal.bevy_tickets where event_id = p_event and gone_at is null;
  insert into portal_private.bevy_pulls (event_id, ok, full_pull, bevy_count, active, gone, error)
  values (p_event, p_error is null, coalesce(p_full, false), p_bevy_count, v_active, v_gone, left(p_error, 2000));
  -- Even with nothing fetched: people who signed in since the last pull may now fit a ticket.
  if p_error is null then v_auto := portal_private.bevy_auto_claim(); end if;
  return jsonb_build_object(
    'active', v_active, 'gone', v_gone, 'auto_confirmed', v_auto,
    'count_mismatch', p_error is null and p_bevy_count is not null and p_bevy_count <> v_active,
    'matches_waiting', (select count(*) from portal_private.bevy_match_rows()));
end $$;

revoke execute on function portal_private.bevy_pull_start(bigint) from public, anon, authenticated;
revoke execute on function portal_private.ingest_bevy_tickets(bigint, jsonb) from public, anon, authenticated;
revoke execute on function portal_private.bevy_pull_finish(bigint, timestamptz, int, boolean, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Likely matches
-- ---------------------------------------------------------------------------
create or replace function portal_private.bevy_match_rows()
returns table (
  attendee_id   text,
  ticket_title  text,
  kind          text,
  ticket_name   text,
  masked_email  text,
  registered_at timestamptz,
  person_id     uuid,
  person_email  text,
  person_name   text,
  name_match    boolean,
  via           text,          -- 'email' (sign-in), 'order_email' (their request), 'payment_email' (their listing)
  request_id    uuid,
  provider_id   uuid
)
language sql stable security definer set search_path = '' as $$
  with t as (
    select bt.*, portal_private.bevy_ticket_kind(bt.ticket_title) as kind
    from portal.bevy_tickets bt
    where bt.claimed_by is null and bt.gone_at is null and bt.ticket_title is not null
      and bt.masked_email like '%_@_%'
  ),
  cand as (
    select t.attendee_id, p.id as person_id, 'email' as via
    from t join portal.people p
      on lower(split_part(p.email::text, '@', 2)) = lower(split_part(t.masked_email, '@', 2))
     and portal_private.bevy_mask_matches(p.email::text, t.masked_email)
    where not p.is_demo
    union
    select t.attendee_id, r.person_id, 'order_email'
    from t join portal.access_requests r
      on r.status = 'pending' and r.order_email is not null
     and lower(split_part(r.order_email::text, '@', 2)) = lower(split_part(t.masked_email, '@', 2))
     and portal_private.bevy_mask_matches(r.order_email::text, t.masked_email)
    join portal.people p on p.id = r.person_id and not p.is_demo
    union
    select t.attendee_id, pr.person_id, 'payment_email'
    from t join portal.provider_payment_emails pe
      on t.kind like 'listing:%'
     and lower(split_part(pe.email::text, '@', 2)) = lower(split_part(t.masked_email, '@', 2))
     and portal_private.bevy_mask_matches(pe.email::text, t.masked_email)
    join portal.providers pr on pr.id = pe.provider_id
    join portal.people p on p.id = pr.person_id and not p.is_demo
  )
  select distinct on (t.attendee_id, p.id)
         t.attendee_id, t.ticket_title, t.kind,
         concat_ws(' ', t.first_name, t.last_name), t.masked_email, t.registered_at,
         p.id, p.email::text, concat_ws(' ', p.first_name, p.last_name),
         coalesce(portal_private.fold_name(p.first_name) = portal_private.fold_name(t.first_name)
                  and portal_private.fold_name(p.last_name) = portal_private.fold_name(t.last_name), false),
         c.via, r.id, pr.id
  from cand c
  join t on t.attendee_id = c.attendee_id
  join portal.people p on p.id = c.person_id
  left join portal.providers pr on pr.person_id = p.id
  left join portal.access_requests r on r.person_id = p.id and r.status = 'pending'
  where case
    when t.kind like 'listing:%' then
      pr.id is not null
      and not exists (select 1 from portal.provider_payments pp where pp.email = p.email)
    when t.kind is null then true      -- unknown ticket type: the organizer picks the role
    else not exists (select 1 from portal.entitlements e
                     where e.person_id = p.id and e.role::text = t.kind and e.revoked_at is null)
  end
  order by t.attendee_id, p.id, (c.via = 'email') desc;
$$;
revoke execute on function portal_private.bevy_match_rows() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Confirm a ticket for a person
-- ---------------------------------------------------------------------------
-- p_role: override what the ticket gives (needed for unknown ticket types); 'provider' means
-- "Expo listing paid". Returns what happened: 'role', 'payment', or 'already' (same person again).
-- No permission check here: callers are admin_claim_bevy_ticket (organizers) and bevy_auto_claim.
create or replace function portal_private.claim_bevy_ticket(
  p_ticket text, p_person uuid, p_role portal.role, p_actor uuid, p_auto boolean
) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_actor  uuid := p_actor;
  v_t      portal.bevy_tickets;
  v_kind   text;
  v_role   portal.role;
  v_email  extensions.citext;
  v_prov   portal.providers;
  v_result text;
begin
  select * into v_t from portal.bevy_tickets where attendee_id = p_ticket for update;
  if v_t.attendee_id is null then
    raise exception 'admin_claim_bevy_ticket: no ticket %', p_ticket using errcode = 'P0002';
  end if;
  if v_t.claimed_by = p_person then return 'already'; end if;
  if v_t.claimed_by is not null then
    raise exception 'admin_claim_bevy_ticket: ticket already claimed' using errcode = '23505';
  end if;
  select email into v_email from portal.people where id = p_person;
  if v_email is null then
    raise exception 'admin_claim_bevy_ticket: no person %', p_person using errcode = 'P0002';
  end if;

  v_kind := case when p_role = 'provider' then 'listing:'
                 when p_role is not null then p_role::text
                 else portal_private.bevy_ticket_kind(v_t.ticket_title) end;
  if v_kind is null then
    raise exception 'admin_claim_bevy_ticket: unknown ticket type, pick a role' using errcode = '22023';
  end if;

  if v_kind like 'listing:%' then
    select * into v_prov from portal.providers where person_id = p_person for update;
    if v_prov.id is null then
      raise exception 'admin_claim_bevy_ticket: they have no Expo listing yet' using errcode = '22023';
    end if;
    insert into portal.provider_payments (email, first_name, last_name, source, source_ref, ticket, imported_by)
    values (v_email, v_t.first_name, v_t.last_name, 'bevy', v_t.attendee_id, v_t.ticket_title, v_actor)
    on conflict (source, source_ref) do nothing;
    if v_prov.published_at is null and v_kind in ('listing:directory', 'listing:matching') then
      update portal.providers set level = substr(v_kind, 9)::portal.provider_level where id = v_prov.id;
    end if;
    v_result := 'payment';
  else
    if v_kind not in ('attendee', 'competing_founder', 'guest', 'judge', 'investor') then
      raise exception 'admin_claim_bevy_ticket: not a ticket role' using errcode = '22023';
    end if;
    v_role := v_kind::portal.role;
    insert into portal.entitlements (person_id, role, source, source_ref, granted_by)
    values (p_person, v_role, 'bevy', v_t.attendee_id, v_actor)
    on conflict (source, source_ref, role) do nothing;
    update portal.access_requests
    set status = 'approved', decided_by = v_actor, decided_at = now()
    where person_id = p_person and status = 'pending';
    v_result := 'role';
  end if;

  update portal.bevy_tickets
  set claimed_by = p_person, claimed_at = now(), claimed_actor = v_actor, claimed_auto = p_auto
  where attendee_id = p_ticket;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, p_person,
          case when p_auto then 'bevy.ticket_auto_claimed' else 'bevy.ticket_claimed' end,
          jsonb_build_object('attendee_id', v_t.attendee_id, 'ticket', v_t.ticket_title,
                             'gave', coalesce(v_role::text, v_kind)));
  return v_result;
end $$;
revoke execute on function portal_private.claim_bevy_ticket(text, uuid, portal.role, uuid, boolean) from public, anon, authenticated;

create or replace function portal_private.admin_claim_bevy_ticket(
  p_ticket text, p_person uuid, p_role portal.role default null
) returns text
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_claim_bevy_ticket');
  return portal_private.claim_bevy_ticket(p_ticket, p_person, p_role,
                                          portal_private.current_person_id(), false);
end $$;
revoke execute on function portal_private.admin_claim_bevy_ticket(text, uuid, portal.role) from public, anon;
grant execute on function portal_private.admin_claim_bevy_ticket(text, uuid, portal.role) to authenticated;

-- 3b. The clear cases (see the top of this file). p_person: only that person's (sign-in).
-- Returns how many tickets it confirmed.
create or replace function portal_private.bevy_auto_claim(p_person uuid default null) returns int
language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n int := 0;
begin
  for r in
    with m as (select * from portal_private.bevy_match_rows())
    select m.attendee_id, m.person_id
    from m
    join portal.bevy_tickets t on t.attendee_id = m.attendee_id and t.released_at is null
    where m.via = 'email'
      and (m.name_match
           or (m.person_name = '' and not portal_private.is_webmail(split_part(m.person_email, '@', 2))))
      and m.kind in ('attendee', 'competing_founder', 'guest', 'judge', 'investor',
                     'listing:directory', 'listing:matching')
      and (p_person is null or m.person_id = p_person)
      and (select count(distinct m2.person_id) from m m2 where m2.attendee_id = m.attendee_id) = 1
      and (select count(distinct m3.attendee_id) from m m3 where m3.person_id = m.person_id) = 1
  loop
    perform portal_private.claim_bevy_ticket(r.attendee_id, r.person_id, null, null, true);
    -- A fresh login has no name yet: take the ticket's (blanks only, like the Airtable sync).
    update portal.people pe
    set first_name = coalesce(pe.first_name, left(t.first_name, 80)),
        last_name = coalesce(pe.last_name, left(t.last_name, 80))
    from portal.bevy_tickets t
    where pe.id = r.person_id and t.attendee_id = r.attendee_id
      and (pe.first_name is null or pe.last_name is null);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function portal_private.bevy_auto_claim(uuid) from public, anon, authenticated;

-- At sign-in, for a login with no roles yet: confirm their own ticket if it's a clear case.
create or replace function portal_private.claim_my_bevy_ticket() returns int
language plpgsql security definer set search_path = '' as $$
declare v_me uuid := portal_private.current_person_id();
begin
  if v_me is null or portal_private.viewer_is_demo() then return 0; end if;
  return portal_private.bevy_auto_claim(v_me);
end $$;
revoke execute on function portal_private.claim_my_bevy_ticket() from public, anon;
grant execute on function portal_private.claim_my_bevy_ticket() to authenticated;

-- Undo a claim (automatic or not): the role or payment it gave goes away and the ticket is offered
-- to organizers again, but never confirms itself again.
create or replace function portal_private.admin_release_bevy_ticket(p_ticket text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_t portal.bevy_tickets;
begin
  perform portal_private.assert_admin('admin_release_bevy_ticket');
  select * into v_t from portal.bevy_tickets where attendee_id = p_ticket for update;
  if v_t.attendee_id is null then
    raise exception 'admin_release_bevy_ticket: no ticket %', p_ticket using errcode = 'P0002';
  end if;
  if v_t.claimed_by is null then return; end if;
  -- Deleted, not revoked: the ticket's (source, ref) must be free for the right person.
  delete from portal.entitlements where source = 'bevy' and source_ref = v_t.attendee_id;
  delete from portal.provider_payments where source = 'bevy' and source_ref = v_t.attendee_id;
  update portal.bevy_tickets
  set claimed_by = null, claimed_at = null, claimed_actor = null, claimed_auto = false, released_at = now()
  where attendee_id = p_ticket;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (portal_private.current_person_id(), v_t.claimed_by, 'bevy.ticket_released',
          jsonb_build_object('attendee_id', v_t.attendee_id, 'ticket', v_t.ticket_title,
                             'was_auto', v_t.claimed_auto));
end $$;
revoke execute on function portal_private.admin_release_bevy_ticket(text) from public, anon;
grant execute on function portal_private.admin_release_bevy_ticket(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Organizer reads: matches + pull status
-- ---------------------------------------------------------------------------
create or replace function portal_private.admin_bevy_matches()
returns table (
  attendee_id text, ticket_title text, kind text, ticket_name text, masked_email text,
  registered_at timestamptz, person_id uuid, person_email text, person_name text,
  name_match boolean, via text, request_id uuid, provider_id uuid
)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_bevy_matches');
  perform portal_private.assert_not_demo('admin_bevy_matches');
  return query select * from portal_private.bevy_match_rows() m
               order by m.name_match desc, m.registered_at nulls last;
end $$;
revoke execute on function portal_private.admin_bevy_matches() from public, anon;
grant execute on function portal_private.admin_bevy_matches() to authenticated;

create or replace function portal_private.admin_bevy_status()
returns table (last_success_at timestamptz, last_run_at timestamptz, last_run_ok boolean,
               last_error text, tickets int, unclaimed int)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_bevy_status');
  perform portal_private.assert_not_demo('admin_bevy_status');
  return query
  select (select max(created_at) from portal_private.bevy_pulls where ok),
         r.created_at, r.ok, r.error,
         (select count(*)::int from portal.bevy_tickets where gone_at is null and ticket_title is not null),
         (select count(*)::int from portal.bevy_tickets
          where gone_at is null and ticket_title is not null and claimed_by is null)
  from (select null) seed
  left join lateral (
    select created_at, ok, error from portal_private.bevy_pulls order by created_at desc, id desc limit 1
  ) r on true;
end $$;
revoke execute on function portal_private.admin_bevy_status() from public, anon;
grant execute on function portal_private.admin_bevy_status() to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Provider pay link + "is my listing paid"
-- ---------------------------------------------------------------------------
create policy "payments own read" on portal.provider_payments for select using (
  email operator(extensions.=) (select email from portal.people where id = portal_private.current_person_id())
);

create or replace function portal_private.admin_set_provider_ticket_url(p_url text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_url text := nullif(btrim(p_url), '');
begin
  perform portal_private.assert_admin('admin_set_provider_ticket_url');
  if v_url is not null and (v_url !~* '^https://\S+$' or length(v_url) > 500) then
    raise exception 'admin_set_provider_ticket_url: use an https:// link' using errcode = '22023';
  end if;
  insert into portal.settings (key, value) values ('provider_ticket_url', coalesce(to_jsonb(v_url), 'null'::jsonb))
  on conflict (key) do update set value = excluded.value;
  insert into portal.audit_log (actor_id, action, detail)
  values (portal_private.current_person_id(), 'expo.provider_ticket_url_set', jsonb_build_object('url', v_url));
end $$;
revoke execute on function portal_private.admin_set_provider_ticket_url(text) from public, anon;
grant execute on function portal_private.admin_set_provider_ticket_url(text) to authenticated;

-- A provider says which email they paid with (null clears it). Their own listing only.
create or replace function portal_private.set_my_payment_email(p_email text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_me    uuid := portal_private.current_person_id();
  v_email text := nullif(lower(btrim(p_email)), '');
  v_prov  uuid;
begin
  if v_me is null then
    raise exception 'set_my_payment_email: sign in first' using errcode = '42501';
  end if;
  if v_email is not null and (v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email) > 254) then
    raise exception 'set_my_payment_email: not an email address' using errcode = '22023';
  end if;
  select id into v_prov from portal.providers where person_id = v_me;
  if v_prov is null then
    raise exception 'set_my_payment_email: no listing yet' using errcode = 'P0002';
  end if;
  if v_email is null then
    delete from portal.provider_payment_emails where provider_id = v_prov;
  else
    insert into portal.provider_payment_emails (provider_id, email) values (v_prov, v_email)
    on conflict (provider_id) do update set email = excluded.email, updated_at = now();
  end if;
end $$;
revoke execute on function portal_private.set_my_payment_email(text) from public, anon;
grant execute on function portal_private.set_my_payment_email(text) to authenticated;

-- Listing tickets nobody fits yet: paid in Bevy, but no listing with a matching email (they paid
-- first and haven't signed up, or used another address). Organizers nudge them by name.
create or replace function portal_private.admin_bevy_unmatched_listings()
returns table (attendee_id text, ticket_name text, masked_email text, ticket_title text,
               kind text, registered_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_bevy_unmatched_listings');
  perform portal_private.assert_not_demo('admin_bevy_unmatched_listings');
  return query
  with m as materialized (select distinct r.attendee_id from portal_private.bevy_match_rows() r)
  select t.attendee_id, concat_ws(' ', t.first_name, t.last_name), t.masked_email, t.ticket_title,
         portal_private.bevy_ticket_kind(t.ticket_title), t.registered_at
  from portal.bevy_tickets t
  where t.claimed_by is null and t.gone_at is null
    and portal_private.bevy_ticket_kind(t.ticket_title) like 'listing:%'
    and not exists (select 1 from m where m.attendee_id = t.attendee_id)
  order by t.registered_at desc nulls last;
end $$;
revoke execute on function portal_private.admin_bevy_unmatched_listings() from public, anon;
grant execute on function portal_private.admin_bevy_unmatched_listings() to authenticated;

-- ---------------------------------------------------------------------------
-- Data API wrappers (world checks here, like the other portal.admin_* wrappers)
-- ---------------------------------------------------------------------------
create or replace function portal.admin_claim_bevy_ticket(
  p_ticket text, p_person uuid, p_role portal.role default null
) returns text
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_claim_bevy_ticket');
  select portal_private.assert_my_world('admin_claim_bevy_ticket', 'person', p_person);
  select portal_private.admin_claim_bevy_ticket(p_ticket, p_person, p_role);
$$;
create or replace function portal.admin_bevy_matches()
returns table (
  attendee_id text, ticket_title text, kind text, ticket_name text, masked_email text,
  registered_at timestamptz, person_id uuid, person_email text, person_name text,
  name_match boolean, via text, request_id uuid, provider_id uuid
)
language sql stable security invoker set search_path = '' as $$
  select * from portal_private.admin_bevy_matches();
$$;
create or replace function portal.admin_bevy_status()
returns table (last_success_at timestamptz, last_run_at timestamptz, last_run_ok boolean,
               last_error text, tickets int, unclaimed int)
language sql stable security invoker set search_path = '' as $$
  select * from portal_private.admin_bevy_status();
$$;
create or replace function portal.admin_release_bevy_ticket(p_ticket text) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_release_bevy_ticket');
  select portal_private.admin_release_bevy_ticket(p_ticket);
$$;
create or replace function portal.set_my_payment_email(p_email text) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.set_my_payment_email(p_email);
$$;
create or replace function portal.admin_bevy_unmatched_listings()
returns table (attendee_id text, ticket_name text, masked_email text, ticket_title text,
               kind text, registered_at timestamptz)
language sql stable security invoker set search_path = '' as $$
  select * from portal_private.admin_bevy_unmatched_listings();
$$;
create or replace function portal.claim_my_bevy_ticket() returns int
language sql security invoker set search_path = '' as $$
  select portal_private.claim_my_bevy_ticket();
$$;
create or replace function portal.admin_set_provider_ticket_url(p_url text) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_set_provider_ticket_url');
  select portal_private.admin_set_provider_ticket_url(p_url);
$$;

revoke execute on function portal.admin_claim_bevy_ticket(text, uuid, portal.role) from public, anon;
revoke execute on function portal.admin_bevy_matches() from public, anon;
revoke execute on function portal.admin_bevy_status() from public, anon;
revoke execute on function portal.admin_set_provider_ticket_url(text) from public, anon;
revoke execute on function portal.admin_release_bevy_ticket(text) from public, anon;
revoke execute on function portal.claim_my_bevy_ticket() from public, anon;
revoke execute on function portal.set_my_payment_email(text) from public, anon;
revoke execute on function portal.admin_bevy_unmatched_listings() from public, anon;
grant execute on function portal.admin_claim_bevy_ticket(text, uuid, portal.role) to authenticated;
grant execute on function portal.admin_bevy_matches() to authenticated;
grant execute on function portal.admin_bevy_status() to authenticated;
grant execute on function portal.admin_set_provider_ticket_url(text) to authenticated;
grant execute on function portal.admin_release_bevy_ticket(text) to authenticated;
grant execute on function portal.claim_my_bevy_ticket() to authenticated;
grant execute on function portal.set_my_payment_email(text) to authenticated;
grant execute on function portal.admin_bevy_unmatched_listings() to authenticated;

-- ---------------------------------------------------------------------------
-- The email-based CSV import can't work with masked emails: gone.
-- ---------------------------------------------------------------------------
drop function portal.admin_import_bevy(jsonb);
drop function portal_private.admin_import_bevy(jsonb);
