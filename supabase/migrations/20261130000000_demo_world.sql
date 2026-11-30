-- Demo data in prod, kept out of everything real.
--
-- A "demo world" lives in the same database as the real one. People and organizations carry an
-- `is_demo` flag; everything else (listings, matches, intros, entitlements, requests, audit rows)
-- belongs to the world of its person. The rule, enforced here and not in the app:
--
--   You only ever see, match with, or act on your own world.
--
-- * Real participants and real organizers never see demo rows (directory, inbox, admin lists and
--   counts), so nothing real is skewed. Demo logins never see real people or businesses, so demos
--   and screenshots can't leak anyone's details.
-- * Matching never pairs a founder and a provider from different worlds.
-- * No email is ever queued for a demo person (onboarding or intro).
-- * A demo organizer can use /admin on demo rows only. Global switches (Expo close date, Bevy
--   import) are refused for demo organizers.
-- * Only portal_private.reset_demo() writes `is_demo = true` (an org a demo person creates through
--   the provider form inherits it). People can't edit the flag; there is no admin UI for it.
--
-- Run the seed from the SQL editor (or the "Reset demo data" button a demo organizer sees):
--   select portal_private.reset_demo();
-- It wipes every demo row and recreates the sample data; real rows are never touched.
-- Ad-hoc analytics in the SQL editor bypass RLS: add `where not is_demo` (people/organizations),
-- or join through the person.

-- ---------------------------------------------------------------------------
-- 1. The flag
-- ---------------------------------------------------------------------------
alter table portal.people add column is_demo boolean not null default false;
alter table portal.organizations add column is_demo boolean not null default false;
-- people UPDATE is granted per column (profile fields only), so is_demo isn't self-editable.
-- organizations has no write policies for signed-in users.

-- ---------------------------------------------------------------------------
-- 2. World helpers (security definer: they must see across RLS to compare worlds)
-- ---------------------------------------------------------------------------
create or replace function portal_private.viewer_is_demo() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select is_demo from portal.people where auth_user_id = auth.uid()), false);
$$;

-- A person (or no person: system rows) is in my world. No person counts as the real world.
create or replace function portal_private.in_my_world(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select is_demo from portal.people where id = p_person), false)
         = portal_private.viewer_is_demo();
$$;

-- A paid-listing row (keyed by email) is demo when that email belongs to a demo person.
create or replace function portal_private.email_in_my_world(p_email extensions.citext) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from portal.people where email operator(extensions.=) p_email and is_demo)
         = portal_private.viewer_is_demo();
$$;

revoke execute on function portal_private.viewer_is_demo() from public, anon;
revoke execute on function portal_private.in_my_world(uuid) from public, anon;
revoke execute on function portal_private.email_in_my_world(extensions.citext) from public, anon;
grant execute on function portal_private.viewer_is_demo() to authenticated, service_role;
grant execute on function portal_private.in_my_world(uuid) to authenticated, service_role;
grant execute on function portal_private.email_in_my_world(extensions.citext) to authenticated, service_role;

-- An organization a demo person creates (provider form) is a demo organization.
create or replace function portal_private.org_inherit_demo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.is_demo := new.is_demo or portal_private.viewer_is_demo();
  return new;
end $$;
revoke execute on function portal_private.org_inherit_demo() from public, anon, authenticated;

create trigger trg_org_inherit_demo
before insert on portal.organizations
for each row execute function portal_private.org_inherit_demo();

-- ---------------------------------------------------------------------------
-- 3. Reads: every cross-person policy gets "in my world"
-- ---------------------------------------------------------------------------
drop policy "self read/update" on portal.people;
create policy "self read/update" on portal.people for select using (
  id = portal_private.current_person_id()
  or (portal_private.has_role('admin') and is_demo = portal_private.viewer_is_demo())
);

drop policy "own entitlements" on portal.entitlements;
create policy "own entitlements" on portal.entitlements for select using (
  person_id = portal_private.current_person_id()
  or (portal_private.has_role('admin') and portal_private.in_my_world(person_id))
);

drop policy "own memberships" on portal.memberships;
create policy "own memberships" on portal.memberships for select using (
  person_id = portal_private.current_person_id()
  or (portal_private.has_role('admin') and portal_private.in_my_world(person_id))
);

drop policy "own orgs" on portal.organizations;
create policy "own orgs" on portal.organizations for select using (
  (portal_private.has_role('admin') and is_demo = portal_private.viewer_is_demo())
  or exists (select 1 from portal.memberships m
             where m.org_id = organizations.id and m.person_id = portal_private.current_person_id())
  or (is_demo = portal_private.viewer_is_demo()
      and exists (select 1 from portal.providers p
                  where p.org_id = organizations.id and p.published_at is not null
                    and portal.can_browse_directory()))
);

drop policy "directory read" on portal.providers;
create policy "directory read" on portal.providers for select using (
  person_id = portal_private.current_person_id()
  or (((published_at is not null and portal.can_browse_directory()) or portal_private.has_role('admin'))
      and portal_private.in_my_world(person_id))
);
-- provider_categories reads through providers' RLS ("provider cats read"), so it follows.

drop policy "founder matches" on portal.matches;
create policy "founder matches" on portal.matches for select using (
  person_id = portal_private.current_person_id()
  or (portal_private.has_role('admin') and portal_private.in_my_world(person_id))
);

drop policy "intro read" on portal.introductions;
create policy "intro read" on portal.introductions for select using (
  exists (select 1 from portal.matches m where m.id = match_id and (m.person_id = portal_private.current_person_id()
    or exists (select 1 from portal.providers p where p.id = m.provider_id and p.person_id = portal_private.current_person_id())))
  or (portal_private.has_role('admin')
      and exists (select 1 from portal.matches m where m.id = match_id and portal_private.in_my_world(m.person_id)))
);

drop policy "recs read" on portal.recommendations;
create policy "recs read" on portal.recommendations for select using (
  portal.can_browse_directory() and portal_private.in_my_world(author_id)
);

drop policy "suggest admin" on portal.provider_suggestions;
create policy "suggest admin" on portal.provider_suggestions for select using (
  portal_private.has_role('admin') and portal_private.in_my_world(author_id)
);

drop policy "audit admin" on portal.audit_log;
create policy "audit admin" on portal.audit_log for select using (
  portal_private.has_role('admin') and portal_private.in_my_world(coalesce(person_id, actor_id))
);

drop policy "own requests read" on portal.access_requests;
create policy "own requests read" on portal.access_requests for select using (
  person_id = portal_private.current_person_id()
  or (portal_private.has_role('admin') and portal_private.in_my_world(person_id))
);

drop policy "payments admin read" on portal.provider_payments;
create policy "payments admin read" on portal.provider_payments for select using (
  portal_private.has_role('admin') and portal_private.email_in_my_world(email)
);

-- ---------------------------------------------------------------------------
-- 4. Matching never crosses worlds
-- ---------------------------------------------------------------------------
create or replace function portal_private.add_matches(
  p_person uuid default null,
  p_provider uuid default null,
  p_category text default null
) returns void
language sql security definer set search_path = '' as $$
  insert into portal.matches (person_id, provider_id, categories)
  select pc.person_id, p.id, array_agg(pc.category order by pc.category)
  from portal.person_categories pc
  join portal.provider_categories pcat on pcat.category = pc.category
  join portal.providers p on p.id = pcat.provider_id
  join portal.people founder on founder.id = pc.person_id
  join portal.people owner on owner.id = p.person_id
  where portal.expo_is_open()
    and p.level = 'matching' and p.published_at is not null
    and p.person_id <> pc.person_id
    and founder.is_demo = owner.is_demo
    and (p_person is null or pc.person_id = p_person)
    and (p_provider is null or p.id = p_provider)
    and (p_category is null or pc.category = p_category)
    and portal_private.expo_matchable(pc.person_id)
  group by pc.person_id, p.id
  on conflict (person_id, provider_id) do update
    set categories = array(select distinct c from unnest(portal.matches.categories || excluded.categories) c order by c)
    where not (excluded.categories <@ portal.matches.categories);
$$;
revoke execute on function portal_private.add_matches(uuid, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. No email for demo people
-- ---------------------------------------------------------------------------
create or replace function portal_private.pending_onboarding_emails(max_rows int default 50)
returns table (person_id uuid, email text, first_name text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.email::text, p.first_name
  from portal.people p
  where coalesce((select value = 'true'::jsonb from portal.settings
                  where key = 'onboarding_emails_enabled'), false)
    and not p.is_demo
    and exists (select 1 from portal.entitlements e
                where e.person_id = p.id and e.role = 'applicant' and e.revoked_at is null)
    and not exists (select 1 from portal_private.onboarding_emails o where o.person_id = p.id)
    and p.auth_user_id is null              -- already signed in: they've found the portal
  order by p.created_at
  limit max_rows;
$$;
revoke execute on function portal_private.pending_onboarding_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_onboarding_emails(int) to service_role;

-- Same as 20261127000000 plus `not is_demo` on both sides. The pg_cron job only calls the edge
-- function while this returns a row, so demo intros never wake it either.
create or replace function portal_private.pending_intro_emails(max_rows int default 25)
returns table (
  match_id uuid,
  provider_email text,
  provider_first_name text,
  business_name text,
  founder_first_name text,
  founder_last_name text,
  founder_email text,
  startup_name text,
  category_labels text[]
)
language sql stable security definer set search_path = '' as $$
  select i.match_id, pp.email::text, pp.first_name, po.name,
         fp.first_name, fp.last_name, fp.email::text,
         (select o.name from portal.memberships m join portal.organizations o on o.id = m.org_id
          where m.person_id = fp.id and o.kind = 'startup'
          order by m.is_primary desc, m.created_at desc limit 1),
         array(select sc.label from portal.support_categories sc
               where sc.slug = any (mt.categories) order by sc.sort, sc.slug)
  from portal.introductions i
  join portal.matches mt on mt.id = i.match_id
  join portal.providers pr on pr.id = mt.provider_id
  join portal.people pp on pp.id = pr.person_id
  join portal.organizations po on po.id = pr.org_id
  join portal.people fp on fp.id = mt.person_id
  left join portal_private.intro_emails e on e.match_id = i.match_id
  where coalesce((select value = 'true'::jsonb from portal.settings
                  where key = 'intro_emails_enabled'), false)
    and not pp.is_demo and not fp.is_demo
    and e.sent_at is null
    and coalesce(e.attempts, 0) < 5
    and (e.last_attempt_at is null or e.last_attempt_at < now() - interval '10 minutes')
  order by i.created_at
  limit greatest(0, least(max_rows, 60 - (
    select count(*) from portal_private.intro_emails s where s.sent_at > now() - interval '24 hours'
  )::int));
$$;
revoke execute on function portal_private.pending_intro_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_intro_emails(int) to service_role;

-- ---------------------------------------------------------------------------
-- 6. Organizer actions stay in the organizer's world
-- ---------------------------------------------------------------------------
-- The target row (by kind) must be in the caller's world. Missing rows pass: the action itself
-- reports "not found". No auth.uid() (SQL editor): always passes.
create or replace function portal_private.assert_my_world(p_what text, p_kind text, p_id uuid)
returns void
language plpgsql stable security definer set search_path = '' as $$
declare v_demo boolean;
begin
  if auth.uid() is null or p_id is null then return; end if;
  v_demo := case p_kind
    when 'person'         then (select is_demo from portal.people where id = p_id)
    when 'organization'   then (select is_demo from portal.organizations where id = p_id)
    when 'entitlement'    then (select pe.is_demo from portal.entitlements e
                                join portal.people pe on pe.id = e.person_id where e.id = p_id)
    when 'provider'       then (select pe.is_demo from portal.providers p
                                join portal.people pe on pe.id = p.person_id where p.id = p_id)
    when 'access_request' then (select pe.is_demo from portal.access_requests r
                                join portal.people pe on pe.id = r.person_id where r.id = p_id)
  end;
  if v_demo is not null and v_demo <> portal_private.viewer_is_demo() then
    raise exception '%: not available here', p_what using errcode = '42501';
  end if;
end $$;

-- Settings and imports act on the real world: demo organizers can't run them.
create or replace function portal_private.assert_not_demo(p_what text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if portal_private.viewer_is_demo() then
    raise exception '%: not available in the demo', p_what using errcode = '42501';
  end if;
end $$;

revoke execute on function portal_private.assert_my_world(text, text, uuid) from public, anon;
revoke execute on function portal_private.assert_not_demo(text) from public, anon;
grant execute on function portal_private.assert_my_world(text, text, uuid) to authenticated;
grant execute on function portal_private.assert_not_demo(text) to authenticated;

-- The portal.admin_* wrappers are the only way in from the Data API (portal_private isn't
-- exposed), so the world checks go there, before the action.
create or replace function portal.admin_grant_role(p_person uuid, p_role portal.role) returns uuid
language sql security invoker set search_path = '' as $$
  select portal_private.assert_my_world('admin_grant_role', 'person', p_person);
  select portal_private.admin_grant_role(p_person, p_role);
$$;
create or replace function portal.admin_revoke_entitlement(p_entitlement uuid) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_my_world('admin_revoke_entitlement', 'entitlement', p_entitlement);
  select portal_private.admin_revoke_entitlement(p_entitlement);
$$;
create or replace function portal.admin_set_membership(p_person uuid, p_org uuid, p_member boolean) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_my_world('admin_set_membership', 'person', p_person);
  select portal_private.assert_my_world('admin_set_membership', 'organization', p_org);
  select portal_private.admin_set_membership(p_person, p_org, p_member);
$$;
create or replace function portal.admin_set_provider_published(p_provider uuid, p_published boolean)
returns timestamptz
language sql security invoker set search_path = '' as $$
  select portal_private.assert_my_world('set_provider_published', 'provider', p_provider);
  select portal_private.set_provider_published(p_provider, p_published);
$$;
create or replace function portal.admin_decide_access_request(
  p_request uuid, p_approve boolean, p_role portal.role default null
) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_my_world('admin_decide_access_request', 'access_request', p_request);
  select portal_private.admin_decide_access_request(p_request, p_approve, p_role);
$$;
create or replace function portal.admin_set_expo_close(p_at timestamptz) returns void
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_set_expo_close');
  select portal_private.admin_set_expo_close(p_at);
$$;
create or replace function portal.admin_import_bevy(p_rows jsonb) returns jsonb
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_import_bevy');
  select portal_private.admin_import_bevy(p_rows);
$$;

-- "Last organizer" now means the last one in that person's world: a demo organizer never keeps a
-- real one revocable, and the demo world keeps its own.
create or replace function portal_private.admin_revoke_entitlement(p_entitlement uuid)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := portal_private.current_person_id();
  v_ent   portal.entitlements;
begin
  perform portal_private.assert_admin('admin_revoke_entitlement');
  select * into v_ent from portal.entitlements where id = p_entitlement for update;
  if v_ent.id is null then
    raise exception 'admin_revoke_entitlement: no entitlement %', p_entitlement using errcode = 'P0002';
  end if;
  if v_ent.revoked_at is not null then return; end if;
  if v_ent.role = 'provider' and v_ent.source_ref like 'provider:%' then
    raise exception 'admin_revoke_entitlement: unpublish the provider''s listing instead'
      using errcode = '22023';
  end if;
  if v_ent.role = 'admin' and not exists (
    select 1 from portal.entitlements e
    join portal.people pe on pe.id = e.person_id
    where e.role = 'admin' and e.revoked_at is null and e.person_id <> v_ent.person_id
      and pe.is_demo = (select is_demo from portal.people where id = v_ent.person_id)
  ) then
    raise exception 'admin_revoke_entitlement: that''s the last organizer' using errcode = '22023';
  end if;

  update portal.entitlements set revoked_at = now() where id = p_entitlement;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, v_ent.person_id, 'role.revoked',
          jsonb_build_object('role', v_ent.role, 'source', v_ent.source, 'source_ref', v_ent.source_ref));
end $$;
revoke execute on function portal_private.admin_revoke_entitlement(uuid) from public, anon;
grant execute on function portal_private.admin_revoke_entitlement(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. The seed: wipe the demo world and rebuild it
-- ---------------------------------------------------------------------------
-- p_login: founder + organizer persona. p_provider_login: owns a published listing.
-- Both are real inboxes (plus-addresses) that sign in with the emailed code. Left out, they stay
-- whatever the current demo world uses (first seed: Juanda's plus-addresses). If a login already
-- signed in before the first seed, its bare account (no roles, no data) is replaced; an account
-- with real data is never taken over.
create or replace function portal_private.reset_demo(
  p_login text default null,
  p_provider_login text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_logins   extensions.citext[];
  v_login    extensions.citext;
  v_bare     uuid;
  v_me       uuid;
  v_prov_me  uuid;
  v_person   uuid;
  v_org      uuid;
  v_provider uuid;
  r          record;
  v_ref      text;
begin
  if auth.uid() is not null and not (portal_private.has_role('admin') and portal_private.viewer_is_demo()) then
    raise exception 'reset_demo: demo organizers only' using errcode = '42501';
  end if;
  p_login := coalesce(nullif(btrim(p_login), ''),
    (select pe.email::text from portal.entitlements e join portal.people pe on pe.id = e.person_id
     where pe.is_demo and e.source_ref like 'demo:admin:%' limit 1),
    'juanda+demo@aldea.community');
  p_provider_login := coalesce(nullif(btrim(p_provider_login), ''),
    (select pe.email::text from portal.providers p join portal.people pe on pe.id = p.person_id
     where pe.is_demo and pe.email::text not like 'demo-%@example.com' limit 1),
    'juanda+demo-provider@aldea.community');
  if lower(p_login) = lower(p_provider_login) then
    raise exception 'reset_demo: the two demo logins must differ' using errcode = '22023';
  end if;
  v_logins := array[p_login, p_provider_login]::extensions.citext[];

  -- Wipe. Rows that reference demo people without cascading go first.
  delete from portal.provider_payments
  where source_ref like 'demo:%'
     or email in (select email from portal.people where is_demo);
  delete from portal.audit_log
  where actor_id in (select id from portal.people where is_demo)
     or person_id in (select id from portal.people where is_demo);
  delete from portal.provider_suggestions where author_id in (select id from portal.people where is_demo);
  delete from portal.people where is_demo;          -- cascades to everything person-owned
  delete from portal.organizations where is_demo;

  -- Logins that signed in before the seed have a bare real account: replace it.
  foreach v_login in array v_logins loop
    select id into v_bare from portal.people where email operator(extensions.=) v_login;
    if v_bare is null then continue; end if;
    if exists (select 1 from portal.entitlements where person_id = v_bare)
       or exists (select 1 from portal.memberships where person_id = v_bare)
       or exists (select 1 from portal.providers where person_id = v_bare)
       or exists (select 1 from portal.matches where person_id = v_bare)
       or exists (select 1 from portal.person_categories where person_id = v_bare)
       or exists (select 1 from portal.access_requests where person_id = v_bare)
       or exists (select 1 from portal.audit_log where actor_id = v_bare or person_id = v_bare) then
      raise exception 'reset_demo: % is a real account with data; pick another demo login', v_login
        using errcode = '22023';
    end if;
    delete from portal.people where id = v_bare;
  end loop;

  -- Providers (one person + business each). The provider login owns the first listing.
  for r in select * from (values
    (1, 'Maya',   'Okafor',   'Lakefront Legal',        'Startup formation, SAFEs and priced rounds, IP assignment, and employment basics.',                'Pre-seed to Series A founders in the Midwest',          'https://example.com/lakefront-legal',   true,  '30-minute call to review your cap table and docs', 'Closed 140+ financings for Chicago startups since 2015.', 'matching', array['legal','fundraising']),
    (2, 'Daniel', 'Reyes',    'Ledgerline CPAs',        'Bookkeeping, tax filings, R&D credits and a monthly close you can show investors.',                'Venture-backed and bootstrapped SaaS teams',             'https://example.com/ledgerline',        true,  'Free books health check',                           'Saved clients $2.1M in R&D credits last year.',           'matching', array['finance','operations']),
    (3, 'Priya',  'Natarajan','North Pier Capital Advisors','Fundraising strategy, data rooms, investor targeting and pitch rehearsal.',                      'Founders raising their first institutional round',       'https://example.com/north-pier',        true,  'One pitch review session',                          'Helped 35 founders raise $180M combined.',                'matching', array['fundraising']),
    (4, 'Sam',    'Whitfield','Signal & Co. Growth',    'Positioning, outbound playbooks and first sales hires for B2B startups.',                          'B2B founders finding their first 20 customers',          'https://example.com/signal-co',         false, null,                                                'Built GTM for four companies acquired since 2020.',       'matching', array['gtm','hiring']),
    (5, 'Lena',   'Kowalski', 'Brightloop Studio',      'Product discovery, UX and MVP builds with a senior product and engineering team.',                'Non-technical founders shipping a first version',        'https://example.com/brightloop',        true,  'Two-hour product scoping workshop',                 'Shipped 60+ MVPs; 12 went on to raise seed rounds.',      'matching', array['product']),
    (6, 'Omar',   'Haddad',   'Talent Forge Partners',  'Recruiting for first engineers, sales leads and executives, plus comp benchmarks.',                'Seed and Series A teams hiring their first ten',         'https://example.com/talent-forge',      false, null,                                                'Placed 300+ startup hires in Chicago and remote.',        'matching', array['hiring','operations']),
    (7, 'Grace',  'Liu',      'Wabash Ops Collective',  'Fractional COO support: processes, vendor setup, HR basics and board reporting.',                  'Founders drowning in operations after a raise',          'https://example.com/wabash-ops',        true,  'Free ops audit',                                    'Fractional COO for 25 venture-backed startups.',          'matching', array['operations','finance']),
    (8, 'Marcus', 'Bell',     'Riverbend Marketing',    'Brand, content and paid acquisition for consumer startups.',                                      'Consumer and marketplace founders',                      'https://example.com/riverbend',         false, null,                                                null,                                                      'directory', array['gtm']),
    (9, 'Ana',    'Ferreira', 'Prairie Cloud Credits',  'Cloud credits, architecture reviews and security questionnaires for enterprise deals.',           'Technical founders selling to enterprises',              'https://example.com/prairie-cloud',     true,  'Architecture review',                               'Unlocked $4M in cloud credits for portfolio companies.',  'directory', array['product','legal'])
  ) as t(n, first_name, last_name, business, what, who, link, consult, consult_details, proof, lvl, cats)
  loop
    insert into portal.people (email, first_name, last_name, is_demo, expo_opt_in)
    values (case when r.n = 1 then p_provider_login
                 else 'demo-provider-' || r.n || '@example.com' end,
            r.first_name, r.last_name, true, false)
    returning id into v_person;
    if r.n = 1 then v_prov_me := v_person; end if;
    insert into portal.organizations (kind, name, website_url, is_demo)
    values ('service_business', r.business, r.link, true) returning id into v_org;
    insert into portal.memberships (person_id, org_id, is_primary) values (v_person, v_org, true);
    insert into portal.providers
      (person_id, org_id, level, what_we_do, who_we_serve, link_url, offers_free_consultation,
       consultation_details, capacity_confirmed, proof_points, published_at)
    values (v_person, v_org, r.lvl::portal.provider_level, r.what, r.who, r.link, r.consult,
            r.consult_details, true, r.proof, now())
    returning id into v_provider;
    insert into portal.provider_categories (provider_id, category)
    select v_provider, c from unnest(r.cats) c;
    insert into portal.entitlements (person_id, role, source, source_ref)
    values (v_person, 'provider', 'manual', 'provider:' || v_provider);
  end loop;

  -- A listing waiting for review, already paid in "Bevy".
  insert into portal.people (email, first_name, last_name, is_demo, expo_opt_in)
  values ('demo-provider-10@example.com', 'Theo', 'Marsh', true, false) returning id into v_person;
  insert into portal.organizations (kind, name, website_url, is_demo)
  values ('service_business', 'Clearpath Insurance', 'https://example.com/clearpath', true) returning id into v_org;
  insert into portal.memberships (person_id, org_id, is_primary) values (v_person, v_org, true);
  insert into portal.providers
    (person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
  values (v_person, v_org, 'matching', 'D&O, cyber and general liability insurance sized for startups.',
          'Founders closing a round or signing enterprise customers', 'https://example.com/clearpath', true)
  returning id into v_provider;
  insert into portal.provider_categories (provider_id, category) values (v_provider, 'legal'), (v_provider, 'operations');
  insert into portal.provider_payments (email, first_name, last_name, source, source_ref, ticket)
  values ('demo-provider-10@example.com', 'Theo', 'Marsh', 'bevy', 'demo:pay:10', 'Expo Listing — Matching');

  -- Founders. The login first; categories go in after the providers so the triggers match them.
  for r in select * from (values
    (0, 'Jordan', 'Avery',   'Kinetic Health',    'Remote physical therapy with motion tracking from a phone camera.', 'applicant',         array['fundraising','legal','finance','gtm']),
    (1, 'Nina',   'Patel',   'Gridwise Energy',   'Software that lets apartment buildings sell stored solar back to the grid.', 'competing_founder', array['fundraising','product']),
    (2, 'Carlos', 'Mendez',  'Shelfsense',        'Computer vision that tells grocers what is out of stock, aisle by aisle.',   'applicant',         array['gtm','hiring']),
    (3, 'Aisha',  'Johnson', 'Tandem Tutors',     'Peer tutoring marketplace for community colleges.',                          'applicant',         array['operations','finance','legal']),
    (4, 'Ben',    'Okoro',   'Forkcast',          'Demand forecasting for independent restaurants.',                             'applicant',         array['product','fundraising'])
  ) as t(n, first_name, last_name, startup, descr, role, cats)
  loop
    insert into portal.people (email, first_name, last_name, is_demo, expo_opt_in)
    values (case when r.n = 0 then p_login else 'demo-founder-' || r.n || '@example.com' end,
            r.first_name, r.last_name, true, true)
    returning id into v_person;
    if r.n = 0 then v_me := v_person; end if;
    insert into portal.organizations (kind, name, description, is_demo)
    values ('startup', r.startup, r.descr, true) returning id into v_org;
    insert into portal.memberships (person_id, org_id, is_primary) values (v_person, v_org, true);
    v_ref := 'demo:' || r.role || ':' || v_person;
    insert into portal.entitlements (person_id, role, source, source_ref)
    values (v_person, r.role::portal.role, 'manual', v_ref);
    insert into portal.person_categories (person_id, category)
    select v_person, c from unnest(r.cats) c;   -- trg_match_person_category → matches
  end loop;

  -- The login is also the demo organizer.
  insert into portal.entitlements (person_id, role, source, source_ref)
  values (v_me, 'admin', 'manual', 'demo:admin:' || v_me);

  -- Give the login's inbox some history: one introduced, one declined, the rest pending.
  -- (Only while the Expo is open; after close nobody gets matched or decides, demo included.)
  if portal.expo_is_open() then
    update portal.matches set status = 'approved'
    where id = (select m.id from portal.matches m join portal.providers p on p.id = m.provider_id
                join portal.organizations o on o.id = p.org_id
                where m.person_id = v_me and o.name = 'North Pier Capital Advisors');
    update portal.matches set status = 'declined'
    where id = (select m.id from portal.matches m join portal.providers p on p.id = m.provider_id
                join portal.organizations o on o.id = p.org_id
                where m.person_id = v_me and o.name = 'Wabash Ops Collective');
    -- Other founders' history, so /admin shows a lived-in Listings tab.
    update portal.matches m set status = 'approved'
    from portal.people pe
    where pe.id = m.person_id and pe.email = 'demo-founder-1@example.com';
  end if;

  -- An attendee, someone waiting on an access request, and a provider suggestion.
  insert into portal.people (email, first_name, last_name, is_demo, expo_opt_in)
  values ('demo-attendee-1@example.com', 'Rosa', 'Kim', true, false) returning id into v_person;
  insert into portal.entitlements (person_id, role, source, source_ref)
  values (v_person, 'attendee', 'manual', 'demo:attendee:' || v_person);
  insert into portal.people (email, first_name, last_name, is_demo, expo_opt_in)
  values ('demo-request-1@example.com', 'Eli', 'Turner', true, false) returning id into v_person;
  insert into portal.access_requests (person_id, ticket, order_email, note)
  values (v_person, 'attendee', 'demo-request-1@example.com', 'Bought a Startup Pass last week.');
  insert into portal.provider_suggestions (author_id, provider_name, contact, service_used, outcome)
  select id, 'Halsted Patent Group', 'hello@example.com', 'Provisional patent filing',
         'Filed in two weeks, very clear on costs.'
  from portal.people where email = 'demo-founder-3@example.com';

  -- Link logins that already exist (link_auth_user only fires when a login is created).
  update portal.people p set auth_user_id = u.id
  from auth.users u
  where p.is_demo and p.auth_user_id is null
    and p.email operator(extensions.=) nullif(btrim(u.email), '')::extensions.citext
    and not exists (select 1 from portal.people q where q.auth_user_id = u.id);

  return jsonb_build_object(
    'people', (select count(*) from portal.people where is_demo),
    'providers', (select count(*) from portal.providers p join portal.people pe on pe.id = p.person_id where pe.is_demo),
    'matches', (select count(*) from portal.matches m join portal.people pe on pe.id = m.person_id where pe.is_demo),
    'login', p_login,
    'provider_login', p_provider_login);
end $$;
revoke execute on function portal_private.reset_demo(text, text) from public, anon;
grant execute on function portal_private.reset_demo(text, text) to authenticated;

-- The "Reset demo data" button (demo organizers only; the function checks).
create or replace function portal.admin_reset_demo() returns jsonb
language sql security invoker set search_path = '' as $$
  select portal_private.reset_demo();
$$;
revoke execute on function portal.admin_reset_demo() from public, anon;
grant execute on function portal.admin_reset_demo() to authenticated;
