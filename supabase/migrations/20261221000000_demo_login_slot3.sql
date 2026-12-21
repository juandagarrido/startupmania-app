-- A third demo login pair, for Rob (Dec 21). Same as Brittany's slot 2 (20261208000000_demo_login_pairs):
--   slot 3: Carlos Mendez (applicant + demo organizer) / Sam Whitfield, Signal & Co. Growth
-- Sam's listing, not North Pier's: the seed approves every founder login's North Pier match, so
-- a login there would get intro emails at every reset. Carlos gains Fundraising and Operations,
-- so his inbox has one introduced (North Pier) + one declined (Wabash), like the other slots.
--
-- The login emails go in from the SQL editor (the repo is public), then reseed:
--   insert into portal_private.demo_logins (slot, founder, provider)
--   values (3, 'someone+demo@example.org', 'someone+demo-provider@example.org')
--   on conflict (slot) do update set founder = excluded.founder, provider = excluded.provider;
--   select portal_private.reset_demo();

alter table portal_private.demo_logins drop constraint demo_logins_slot_check;
alter table portal_private.demo_logins add constraint demo_logins_slot_check check (slot between 1 and 3);

create or replace function portal_private.reset_demo(
  p_login text default null,
  p_provider_login text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_logins   extensions.citext[];
  v_login    extensions.citext;
  v_bare     uuid;
  v_founders extensions.citext[];   -- v_founders[k] = slot k's founder login (or null)
  v_provs    extensions.citext[];   -- v_provs[k] = slot k's provider login (or null)
  v_me       uuid;
  v_person   uuid;
  v_org      uuid;
  v_provider uuid;
  r          record;
  v_ref      text;
begin
  if auth.uid() is not null and not (portal_private.has_role('admin') and portal_private.viewer_is_demo()) then
    raise exception 'reset_demo: demo organizers only' using errcode = '42501';
  end if;
  -- Slot 1 is the login pair the arguments name; left out, the stored one stays.
  p_login := nullif(btrim(p_login), '');
  p_provider_login := nullif(btrim(p_provider_login), '');
  if p_login is not null or p_provider_login is not null then
    insert into portal_private.demo_logins (slot, founder, provider)
    values (1, coalesce(p_login, 'juanda+demo@aldea.community'),
               coalesce(p_provider_login, 'juanda+demo-provider@aldea.community'))
    on conflict (slot) do update
      set founder = coalesce(p_login::extensions.citext, portal_private.demo_logins.founder),
          provider = coalesce(p_provider_login::extensions.citext, portal_private.demo_logins.provider);
  end if;
  if not exists (select 1 from portal_private.demo_logins where slot = 1) then
    raise exception 'reset_demo: no slot-1 demo logins' using errcode = '22023';
  end if;
  v_logins := array(select founder from portal_private.demo_logins
                    union all select provider from portal_private.demo_logins);
  if (select count(distinct x) from unnest(v_logins) x) <> cardinality(v_logins) then
    raise exception 'reset_demo: every demo login must be a different email' using errcode = '22023';
  end if;
  v_founders := array(select (select founder from portal_private.demo_logins d where d.slot = s)
                      from generate_series(1, 3) s order by s);
  v_provs := array(select (select provider from portal_private.demo_logins d where d.slot = s)
                   from generate_series(1, 3) s order by s);
  p_login := v_founders[1];
  p_provider_login := v_provs[1];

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

  -- Providers (one person + business each). Slot 1's provider login owns Lakefront Legal, slot 2's
  -- Ledgerline CPAs, slot 3's Signal & Co. Growth (listing 4: North Pier is the seeded history).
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
    values (coalesce(case when r.n <= 2 then v_provs[r.n] when r.n = 4 then v_provs[3] end,
                     'demo-provider-' || r.n || '@example.com'),
            r.first_name, r.last_name, true, false)
    returning id into v_person;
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

  -- Founders. Slot k's founder login is founder k-1 (slot 1: Jordan, 2: Nina, 3: Carlos); each matches
  -- its own slot's provider listing, so approving it emails that provider login.
  -- Categories go in after the providers so the triggers match them.
  for r in select * from (values
    (0, 'Jordan', 'Avery',   'Kinetic Health',    'Remote physical therapy with motion tracking from a phone camera.', 'applicant',         array['fundraising','legal','finance','gtm']),
    (1, 'Nina',   'Patel',   'Gridwise Energy',   'Software that lets apartment buildings sell stored solar back to the grid.', 'competing_founder', array['fundraising','product','finance']),
    (2, 'Carlos', 'Mendez',  'Shelfsense',        'Computer vision that tells grocers what is out of stock, aisle by aisle.',   'applicant',         array['gtm','hiring','fundraising','operations']),
    (3, 'Aisha',  'Johnson', 'Tandem Tutors',     'Peer tutoring marketplace for community colleges.',                          'applicant',         array['operations','finance','legal']),
    (4, 'Ben',    'Okoro',   'Forkcast',          'Demand forecasting for independent restaurants.',                             'applicant',         array['product','fundraising'])
  ) as t(n, first_name, last_name, startup, descr, role, cats)
  loop
    insert into portal.people (email, first_name, last_name, is_demo, expo_opt_in)
    values (coalesce(case when r.n <= 2 then v_founders[r.n + 1] end,
                     'demo-founder-' || r.n || '@example.com'),
            r.first_name, r.last_name, true, true)
    returning id into v_person;
    insert into portal.organizations (kind, name, description, is_demo)
    values ('startup', r.startup, r.descr, true) returning id into v_org;
    insert into portal.memberships (person_id, org_id, is_primary) values (v_person, v_org, true);
    v_ref := 'demo:' || r.role || ':' || v_person;
    insert into portal.entitlements (person_id, role, source, source_ref)
    values (v_person, r.role::portal.role, 'manual', v_ref);
    insert into portal.person_categories (person_id, category)
    select v_person, c from unnest(r.cats) c;   -- trg_match_person_category → matches
  end loop;

  -- Each founder login is also a demo organizer, and its inbox gets some history: one
  -- introduced, one declined, the rest pending. (Only while the Expo is open; after close nobody
  -- gets matched or decides, demo included.) Neither of those providers is ever a login, so the
  -- seed queues no email.
  foreach v_login in array v_founders loop
    continue when v_login is null;
    select id into v_me from portal.people where email operator(extensions.=) v_login;
    insert into portal.entitlements (person_id, role, source, source_ref)
    values (v_me, 'admin', 'manual', 'demo:admin:' || v_me);
    if portal.expo_is_open() then
      update portal.matches set status = 'approved'
      where id = (select m.id from portal.matches m join portal.providers p on p.id = m.provider_id
                  join portal.organizations o on o.id = p.org_id
                  where m.person_id = v_me and o.name = 'North Pier Capital Advisors');
      update portal.matches set status = 'declined'
      where id = (select m.id from portal.matches m join portal.providers p on p.id = m.provider_id
                  join portal.organizations o on o.id = p.org_id
                  where m.person_id = v_me and o.name = 'Wabash Ops Collective');
    end if;
  end loop;
  -- Another founder's history, so /admin shows a lived-in Listings tab (never a login).
  if portal.expo_is_open() then
    update portal.matches m set status = 'approved'
    from portal.people pe
    where pe.id = m.person_id and pe.email = 'demo-founder-4@example.com';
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
    'provider_login', p_provider_login,
    'logins', (select jsonb_agg(jsonb_build_object('slot', slot, 'founder', founder, 'provider', provider)
                                order by slot) from portal_private.demo_logins));
end $$;
revoke execute on function portal_private.reset_demo(text, text) from public, anon;
grant execute on function portal_private.reset_demo(text, text) to authenticated;

