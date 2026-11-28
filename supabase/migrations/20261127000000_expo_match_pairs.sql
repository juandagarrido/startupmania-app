-- One match per founder–provider pair, ranked by how many categories they share.
--
-- Until now a match was one row per (founder, provider, category). A founder who picked Fundraising
-- and GTM saw a provider that serves both twice, and approving both sent the provider two intro
-- emails about the same founder. Now:
--
-- 1. portal.matches has one row per (person_id, provider_id) and a `categories` array: every
--    category the match was made on. A newly shared category is added to the existing match
--    (pending, declined or approved; it never re-sends an intro). Removing a category still leaves
--    the match and its categories as they were (EXPO-09).
-- 2. All four matching triggers (founder adds a category, provider adds a category, listing goes
--    live at matching level, founder opts in) call one helper, portal_private.add_matches, so the
--    eligibility rules live in one place.
-- 3. The founder inbox (portal.my_matches) returns `categories` and lists pending matches with the
--    most shared categories first.
-- 4. The intro email queue returns every matched category label (in the categories' sort order).
--
-- Existing rows are merged per pair (live had none when this was written): the kept row is the
-- approved one if any, else pending, else declined; it gets the union of the pair's categories.

-- ---------------------------------------------------------------------------
-- 1. Table: one row per pair
-- ---------------------------------------------------------------------------
alter table portal.matches add column categories text[];

with ranked as (
  select id, person_id, provider_id,
         row_number() over (
           partition by person_id, provider_id
           order by case status when 'approved' then 0 when 'pending' then 1 else 2 end, created_at, id
         ) as rn,
         array_agg(category) over (partition by person_id, provider_id) as cats
  from portal.matches
)
update portal.matches m
set categories = (select array_agg(distinct c order by c) from unnest(r.cats) c)
from ranked r
where r.id = m.id and r.rn = 1;

delete from portal.matches where categories is null;  -- the merged duplicates

alter table portal.matches
  alter column categories set not null,
  add constraint matches_categories_not_empty check (cardinality(categories) > 0),
  drop constraint matches_person_id_provider_id_category_key,
  drop column category,
  add constraint matches_person_id_provider_id_key unique (person_id, provider_id);

-- ---------------------------------------------------------------------------
-- 2. Matching: one helper, four triggers
-- ---------------------------------------------------------------------------
-- Creates or extends the matches for every eligible (founder, provider, shared category), narrowed
-- by whichever arguments are given. Eligible: the Expo is open, the founder is matchable (opted in
-- + active applicant/competing_founder), the provider is published at matching level, and they
-- aren't the same person.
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
  where portal.expo_is_open()
    and p.level = 'matching' and p.published_at is not null
    and p.person_id <> pc.person_id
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

create or replace function portal.match_person_category() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.add_matches(p_person => new.person_id, p_category => new.category);
  return new;
end $$;

create or replace function portal.match_provider_category() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.add_matches(p_provider => new.provider_id, p_category => new.category);
  return new;
end $$;

create or replace function portal.match_provider_publish() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.level = 'matching' and new.published_at is not null
     and (old.published_at is null or old.level <> 'matching') then
    perform portal_private.add_matches(p_provider => new.id);
  end if;
  return new;
end $$;

create or replace function portal.match_person_opt_in() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.add_matches(p_person => new.id);
  return new;
end $$;

revoke execute on function portal.match_person_category() from public, anon, authenticated;
revoke execute on function portal.match_provider_category() from public, anon, authenticated;
revoke execute on function portal.match_provider_publish() from public, anon, authenticated;
revoke execute on function portal.match_person_opt_in() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Founder inbox: categories + ranking
-- ---------------------------------------------------------------------------
-- The return type changes (category → categories), so drop and recreate both functions.
drop function portal.my_matches();
drop function portal_private.my_matches();

create function portal_private.my_matches()
returns table (
  match_id                 uuid,
  status                   portal.match_status,
  categories               text[],
  created_at               timestamptz,
  decided_at               timestamptz,
  provider_id              uuid,
  business_name            text,
  what_we_do               text,
  who_we_serve             text,
  link_url                 text,
  website_url              text,
  offers_free_consultation boolean,
  consultation_details     text,
  proof_points             text,
  provider_listed          boolean
)
language sql stable security definer set search_path = '' as $$
  select m.id, m.status,
         array(select c from unnest(m.categories) c
               join portal.support_categories sc on sc.slug = c order by sc.sort, c),
         m.created_at, m.decided_at,
         p.id, o.name, p.what_we_do, p.who_we_serve, p.link_url, o.website_url,
         p.offers_free_consultation, p.consultation_details, p.proof_points,
         p.published_at is not null
  from portal.matches m
  join portal.providers p on p.id = m.provider_id
  join portal.organizations o on o.id = p.org_id
  where m.person_id = portal_private.current_person_id()
    and (m.status = 'approved' or (p.published_at is not null and portal.expo_is_open()))
  -- Pending first, best fit (most shared categories) first; then introduced, then declined.
  order by case m.status when 'pending' then 0 when 'approved' then 1 else 2 end,
           case when m.status = 'pending' then cardinality(m.categories) else 0 end desc,
           coalesce(m.decided_at, m.created_at) desc, o.name;
$$;
revoke execute on function portal_private.my_matches() from public, anon;
grant execute on function portal_private.my_matches() to authenticated;

create function portal.my_matches()
returns table (
  match_id                 uuid,
  status                   portal.match_status,
  categories               text[],
  created_at               timestamptz,
  decided_at               timestamptz,
  provider_id              uuid,
  business_name            text,
  what_we_do               text,
  who_we_serve             text,
  link_url                 text,
  website_url              text,
  offers_free_consultation boolean,
  consultation_details     text,
  proof_points             text,
  provider_listed          boolean
)
language sql stable security invoker set search_path = '' as $$
  select * from portal_private.my_matches();
$$;
revoke execute on function portal.my_matches() from public, anon;
grant execute on function portal.my_matches() to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Approval audit + intro email queue
-- ---------------------------------------------------------------------------
create or replace function portal_private.introduce_on_approval() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into portal.introductions (match_id) values (new.id) on conflict do nothing;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (portal_private.current_person_id(), new.person_id, 'match.approved',
          jsonb_build_object('match_id', new.id, 'provider_id', new.provider_id,
                             'categories', to_jsonb(new.categories)));
  return new;
end $$;
revoke execute on function portal_private.introduce_on_approval() from public, anon, authenticated;

drop function portal_private.pending_intro_emails(int);
create function portal_private.pending_intro_emails(max_rows int default 25)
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
