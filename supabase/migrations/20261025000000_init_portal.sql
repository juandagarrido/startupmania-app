-- Startup Mania 3 portal — v1 foundation + Services Expo.
-- Requirement IDs refer to "Startup Mania App — Requirements" (Brittany Canty).
-- Namespaced under `portal` so it coexists with the marketing site's public.* tables.

create extension if not exists citext with schema extensions;
create schema if not exists portal;
grant usage on schema portal to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------
create type portal.org_kind as enum ('startup', 'investment_firm', 'service_business');

-- PROF-04: roles come from tickets/registrations; one person can hold many.
create type portal.role as enum (
  'applicant',          -- applied to compete (Airtable); Expo access from day one
  'competing_founder',  -- in the top 64 (v1: set by admin)
  'guest',              -- competing team member on a guest pass (v2)
  'attendee',           -- bought a ticket in Bevy (post-Bevy)
  'provider',           -- Services Expo provider
  'judge', 'investor',  -- v2 (Match Day)
  'admin'
);

create type portal.provider_level as enum ('directory', 'matching');
create type portal.match_status as enum ('pending', 'approved', 'declined');
create type portal.entitlement_source as enum ('airtable', 'bevy', 'manual', 'stripe');

-- ---------------------------------------------------------------------------
-- People & organizations (PROF-05, PROF-06)
-- ---------------------------------------------------------------------------
create table portal.people (
  id          uuid primary key default gen_random_uuid(),
  auth_user_id uuid unique references auth.users (id) on delete set null,
  email       citext not null unique,
  first_name  text,
  last_name   text,
  phone       text,
  linkedin_url text,
  airtable_record_id text unique,          -- link back to Applications table
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table portal.organizations (
  id          uuid primary key default gen_random_uuid(),
  kind        portal.org_kind not null,
  name        text not null,
  website_url text,
  description text,                        -- INPUT-01 for startups
  differentiation text,                    -- INPUT-02
  stage       text,                        -- INPUT-05
  sectors     text[] not null default '{}',-- INPUT-04
  airtable_record_id text unique,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Many people per org; a person can represent several orgs.
create table portal.memberships (
  person_id   uuid not null references portal.people (id) on delete cascade,
  org_id      uuid not null references portal.organizations (id) on delete cascade,
  title       text,
  is_primary  boolean not null default false,  -- the "registered founder" for a startup (PROF-07)
  approved_by uuid references portal.people (id), -- PROF-08: guests need founder approval
  created_at  timestamptz not null default now(),
  primary key (person_id, org_id)
);

-- ---------------------------------------------------------------------------
-- Entitlements (PROF-02, PROF-03, PROF-04, ADM-02)
-- Access is decided here, never by which auth provider someone used.
-- Bevy/Airtable/Stripe/manual all write rows; the app only reads.
-- ---------------------------------------------------------------------------
create table portal.entitlements (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references portal.people (id) on delete cascade,
  role        portal.role not null,
  source      portal.entitlement_source not null,
  source_ref  text,                        -- Bevy order/ticket id, Airtable record id, Stripe session…
  granted_by  uuid references portal.people (id),
  granted_at  timestamptz not null default now(),
  revoked_at  timestamptz,
  unique (source, source_ref, role)        -- a ticket can be claimed once (PROF-02)
);
create index on portal.entitlements (person_id) where revoked_at is null;

-- ---------------------------------------------------------------------------
-- Services Expo
-- ---------------------------------------------------------------------------
-- Categories match the Airtable multiselect "What types of outside support…" (INPUT-03).
-- Seed values after reading the field's current options; keep `airtable_label` exact.
create table portal.support_categories (
  slug        text primary key,
  label       text not null,
  airtable_label text unique,
  sort        int not null default 0,
  active      boolean not null default true
);

-- EXPO-02, PROF-11
create table portal.providers (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references portal.people (id) on delete cascade,
  org_id      uuid not null references portal.organizations (id) on delete cascade,
  level       portal.provider_level not null,
  what_we_do  text not null,
  who_we_serve text not null,
  link_url    text not null,
  offers_free_consultation boolean not null default false,
  consultation_details text,
  capacity_confirmed boolean not null default false,  -- required checkbox
  proof_points text,
  published_at timestamptz,                           -- visible in directory once set
  created_at  timestamptz not null default now(),
  unique (person_id, org_id)
);

create table portal.provider_categories (
  provider_id uuid not null references portal.providers (id) on delete cascade,
  category    text not null references portal.support_categories (slug),
  primary key (provider_id, category)
);

-- EXPO-04/05/06/07: what each founder/attendee currently wants help with.
create table portal.person_categories (
  person_id   uuid not null references portal.people (id) on delete cascade,
  category    text not null references portal.support_categories (slug),
  created_at  timestamptz not null default now(),
  primary key (person_id, category)
);

-- EXPO-07: non-selected applicants stay in the pool only if they opt in.
alter table portal.people add column expo_opt_in boolean not null default true;

-- EXPO-08/09/10: one row per (person, matching-level provider, category).
create table portal.matches (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references portal.people (id) on delete cascade,
  provider_id uuid not null references portal.providers (id) on delete cascade,
  category    text not null references portal.support_categories (slug),
  status      portal.match_status not null default 'pending',
  decided_at  timestamptz,
  created_at  timestamptz not null default now(),
  unique (person_id, provider_id, category)
);
create index on portal.matches (person_id, status);
create index on portal.matches (provider_id, status);

-- EXPO-11: an approved match produces exactly one introduction (email sent, contact shared).
create table portal.introductions (
  match_id    uuid primary key references portal.matches (id) on delete cascade,
  sent_at     timestamptz not null default now(),
  email_id    text                         -- Resend message id
);

-- EXPO-13 (flexible)
create table portal.recommendations (
  id          uuid primary key default gen_random_uuid(),
  provider_id uuid not null references portal.providers (id) on delete cascade,
  author_id   uuid not null references portal.people (id) on delete cascade,
  service_used text not null,
  outcome     text not null,
  created_at  timestamptz not null default now(),
  unique (provider_id, author_id)
);

-- EXPO-14 (flexible, priority): outreach leads for organizers.
create table portal.provider_suggestions (
  id          uuid primary key default gen_random_uuid(),
  author_id   uuid references portal.people (id) on delete set null,
  provider_name text not null,
  contact     text,
  service_used text not null,
  outcome     text not null,
  created_at  timestamptz not null default now()
);

-- EXPO-01: organizers set the close date.
create table portal.settings (
  key         text primary key,
  value       jsonb not null
);
insert into portal.settings (key, value) values ('expo_match_close_at', 'null'::jsonb);

-- ---------------------------------------------------------------------------
-- Audit (ADM-02 "history of what each participant has received and done")
-- ---------------------------------------------------------------------------
create table portal.audit_log (
  id          bigint generated always as identity primary key,
  actor_id    uuid references portal.people (id),
  person_id   uuid references portal.people (id),
  action      text not null,
  detail      jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Matching engine (EXPO-08). Two triggers, same function body:
--   * person picks a category  -> match with every published matching-level provider in it
--   * provider adds a category -> match with everyone who has that category selected
-- Directory-level providers never match. Pending matches survive category removal (EXPO-09).
-- ---------------------------------------------------------------------------
create or replace function portal.expo_is_open() returns boolean
language sql stable as $$
  select coalesce((value #>> '{}')::timestamptz > now(), true)
  from portal.settings where key = 'expo_match_close_at';
$$;

create or replace function portal.match_person_category() returns trigger
language plpgsql security definer set search_path = portal as $$
begin
  if not portal.expo_is_open() then return new; end if;
  insert into portal.matches (person_id, provider_id, category)
  select new.person_id, p.id, new.category
  from portal.providers p
  join portal.provider_categories pc on pc.provider_id = p.id and pc.category = new.category
  join portal.people pe on pe.id = new.person_id
  where p.level = 'matching' and p.published_at is not null
    and pe.expo_opt_in and p.person_id <> new.person_id
  on conflict do nothing;
  return new;
end $$;

create trigger trg_match_person_category
after insert on portal.person_categories
for each row execute function portal.match_person_category();

create or replace function portal.match_provider_category() returns trigger
language plpgsql security definer set search_path = portal as $$
declare prov portal.providers;
begin
  select * into prov from portal.providers where id = new.provider_id;
  if prov.level <> 'matching' or prov.published_at is null or not portal.expo_is_open() then
    return new;
  end if;
  insert into portal.matches (person_id, provider_id, category)
  select pc.person_id, new.provider_id, new.category
  from portal.person_categories pc
  join portal.people pe on pe.id = pc.person_id
  where pc.category = new.category and pe.expo_opt_in and pe.id <> prov.person_id
  on conflict do nothing;
  return new;
end $$;

create trigger trg_match_provider_category
after insert on portal.provider_categories
for each row execute function portal.match_provider_category();

-- When a provider is published (or upgraded to matching), backfill its categories.
create or replace function portal.match_provider_publish() returns trigger
language plpgsql security definer set search_path = portal as $$
begin
  if new.level = 'matching' and new.published_at is not null
     and (old.published_at is null or old.level <> 'matching') then
    insert into portal.matches (person_id, provider_id, category)
    select pc.person_id, new.id, pcat.category
    from portal.provider_categories pcat
    join portal.person_categories pc on pc.category = pcat.category
    join portal.people pe on pe.id = pc.person_id
    where pcat.provider_id = new.id and pe.expo_opt_in and pe.id <> new.person_id
    on conflict do nothing;
  end if;
  return new;
end $$;

create trigger trg_match_provider_publish
after update on portal.providers
for each row execute function portal.match_provider_publish();

-- ---------------------------------------------------------------------------
-- Helpers for RLS
-- ---------------------------------------------------------------------------
create or replace function portal.current_person_id() returns uuid
language sql stable security definer set search_path = portal as $$
  select id from portal.people where auth_user_id = auth.uid();
$$;

create or replace function portal.has_role(r portal.role) returns boolean
language sql stable security definer set search_path = portal as $$
  select exists (
    select 1 from portal.entitlements e
    where e.person_id = portal.current_person_id() and e.role = r and e.revoked_at is null
  );
$$;

-- EXPO-03: who may browse the directory.
create or replace function portal.can_browse_directory() returns boolean
language sql stable as $$
  select portal.expo_is_open() and (
    portal.has_role('applicant') or portal.has_role('competing_founder')
    or portal.has_role('attendee') or portal.has_role('provider') or portal.has_role('admin')
  );
$$;

-- ---------------------------------------------------------------------------
-- Row-level security (minimum viable; tighten as admin roles are defined — ADM-01)
-- ---------------------------------------------------------------------------
alter table portal.people               enable row level security;
alter table portal.organizations        enable row level security;
alter table portal.memberships          enable row level security;
alter table portal.entitlements         enable row level security;
alter table portal.support_categories   enable row level security;
alter table portal.providers            enable row level security;
alter table portal.provider_categories  enable row level security;
alter table portal.person_categories    enable row level security;
alter table portal.matches              enable row level security;
alter table portal.introductions        enable row level security;
alter table portal.recommendations      enable row level security;
alter table portal.provider_suggestions enable row level security;
alter table portal.settings             enable row level security;
alter table portal.audit_log            enable row level security;

grant select, insert, update on all tables in schema portal to authenticated;
grant all on all tables in schema portal to service_role;
grant usage, select on all sequences in schema portal to authenticated;
-- Founders only decide on a match; they can't repoint it at another provider/category.
revoke update on portal.matches from authenticated;
grant update (status, decided_at) on portal.matches to authenticated;
-- Tables added by later migrations get the same baseline grants (RLS still applies).
alter default privileges in schema portal grant select, insert, update on tables to authenticated;
alter default privileges in schema portal grant all on tables to service_role;
alter default privileges in schema portal grant usage, select on sequences to authenticated;

create policy "self read/update"  on portal.people for select using (id = portal.current_person_id() or portal.has_role('admin'));
create policy "self update"       on portal.people for update using (id = portal.current_person_id()) with check (id = portal.current_person_id());

create policy "read categories"   on portal.support_categories for select using (true);

create policy "own entitlements"  on portal.entitlements for select using (person_id = portal.current_person_id() or portal.has_role('admin'));

create policy "own orgs"          on portal.organizations for select using (
  portal.has_role('admin')
  or exists (select 1 from portal.memberships m where m.org_id = organizations.id and m.person_id = portal.current_person_id())
  or exists (select 1 from portal.providers p where p.org_id = organizations.id and p.published_at is not null and portal.can_browse_directory())
);
create policy "own memberships"   on portal.memberships for select using (person_id = portal.current_person_id() or portal.has_role('admin'));

-- Directory: everyone eligible sees published providers; providers manage their own row.
create policy "directory read"    on portal.providers for select using (
  (published_at is not null and portal.can_browse_directory()) or person_id = portal.current_person_id() or portal.has_role('admin')
);
create policy "provider self"     on portal.providers for insert with check (person_id = portal.current_person_id());
create policy "provider self upd" on portal.providers for update using (person_id = portal.current_person_id() or portal.has_role('admin'));
create policy "provider cats read" on portal.provider_categories for select using (true);
create policy "provider cats self" on portal.provider_categories for all using (
  exists (select 1 from portal.providers p where p.id = provider_id and p.person_id = portal.current_person_id())
);

create policy "own categories"    on portal.person_categories for all using (person_id = portal.current_person_id()) with check (person_id = portal.current_person_id());

-- Matches: the founder sees theirs and decides; the provider only sees approved ones (EXPO-10).
create policy "founder matches"   on portal.matches for select using (person_id = portal.current_person_id() or portal.has_role('admin'));
create policy "founder decides"   on portal.matches for update using (person_id = portal.current_person_id()) with check (person_id = portal.current_person_id());
create policy "provider approved" on portal.matches for select using (
  status = 'approved' and exists (select 1 from portal.providers p where p.id = provider_id and p.person_id = portal.current_person_id())
);

create policy "intro read"        on portal.introductions for select using (
  exists (select 1 from portal.matches m where m.id = match_id and (m.person_id = portal.current_person_id()
    or exists (select 1 from portal.providers p where p.id = m.provider_id and p.person_id = portal.current_person_id())))
  or portal.has_role('admin')
);

create policy "recs read"         on portal.recommendations for select using (portal.can_browse_directory());
create policy "recs write"        on portal.recommendations for insert with check (author_id = portal.current_person_id());
create policy "suggest"           on portal.provider_suggestions for insert with check (author_id = portal.current_person_id());
create policy "suggest admin"     on portal.provider_suggestions for select using (portal.has_role('admin'));
create policy "settings read"     on portal.settings for select using (true);
create policy "audit admin"       on portal.audit_log for select using (portal.has_role('admin'));

-- updated_at
create or replace function portal.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;
create trigger trg_people_touch before update on portal.people for each row execute function portal.touch_updated_at();
create trigger trg_orgs_touch   before update on portal.organizations for each row execute function portal.touch_updated_at();
