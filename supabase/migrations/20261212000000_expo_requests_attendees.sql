-- Brittany's Dec 8 requests + her Services Expo flow (Dec 12):
--
-- 1. "About you" (onboarding). Everyone who can match gives a one-line description of their
--    startup or the idea they're exploring, and a startup name unless they're just exploring.
--    people.one_liner + people.exploring_idea; a startup name is a `startup` organization with a
--    primary membership (founders already have theirs from Airtable, which they can't rename here).
--    Written only through portal.save_about_me.
-- 2. Attendees match (EXPO-06). Matchable = expo_opt_in AND (active applicant/competing_founder, OR
--    active attendee who has answered "about you"). Attendees can pick categories; answering
--    backfills their matches the way opting in does.
-- 3. Request an introduction from the directory. portal.request_intro(provider) approves the
--    founder–provider match (creating it if needed) through the same triggers as an inbox approval,
--    so the provider gets the same intro email. Any listed provider, either level: the directory
--    tier ($250) gets founders who find them and ask; the matching tier ($1,200/$2,000) is also
--    put in front of every founder who needs their category. One intro per pair, so a person's
--    requests are bounded by the number of listings.
-- 5. The daily intro email cap is a setting (intro_emails_daily_cap, default 60: Resend's free
--    100/day is shared with sign-in codes). Raise it once the Resend account is on Pro.
-- 4. The intro email gets what Brittany's template shows: the one-liner, where they stand at
--    Startup Mania, a LinkedIn or website link, and whether they asked for the intro.

-- ---------------------------------------------------------------------------
-- 1. About you
-- ---------------------------------------------------------------------------
alter table portal.people
  add column one_liner text check (length(one_liner) between 1 and 200),
  add column exploring_idea boolean not null default false;
-- Not in the self-update column grant: written through save_about_me only.

alter table portal.matches add column requested_at timestamptz;  -- set when the founder asked for it

create or replace function portal_private.save_about_me(
  p_startup_name text,  -- null/blank: just exploring an idea
  p_one_liner text,
  p_linkedin_url text   -- optional; null/blank clears it
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid := portal_private.current_person_id();
  v_name   text := nullif(btrim(p_startup_name), '');
  v_line   text := nullif(btrim(regexp_replace(p_one_liner, '\s+', ' ', 'g')), '');
  v_link   text := nullif(btrim(p_linkedin_url), '');
  v_org    portal.organizations;
begin
  if v_person is null then
    raise exception 'save_about_me: not signed in' using errcode = '42501';
  end if;
  if v_line is null then
    raise exception 'save_about_me: one-liner is required' using errcode = '22023';
  end if;
  if length(v_line) > 200 or length(coalesce(v_name, '')) > 120 or length(coalesce(v_link, '')) > 300 then
    raise exception 'save_about_me: field too long' using errcode = '22023';
  end if;
  if v_link is not null then
    if v_link !~* '^https?://' then v_link := 'https://' || v_link; end if;
    if v_link !~* '^https?://[^\s/]+\.[^\s/]+(/\S*)?$' then
      raise exception 'save_about_me: link is not a web address' using errcode = '22023';
    end if;
  end if;

  -- Their startup: the primary membership first, then the newest.
  select o.* into v_org
  from portal.memberships m join portal.organizations o on o.id = m.org_id
  where m.person_id = v_person and o.kind = 'startup'
  order by m.is_primary desc, m.created_at desc
  limit 1;

  if v_org.airtable_record_id is not null then
    v_name := v_org.name;  -- an applicant's startup: Airtable's name stands
  elsif v_name is not null and v_org.id is not null then
    update portal.organizations set name = v_name, updated_at = now() where id = v_org.id;
  elsif v_name is not null then
    insert into portal.organizations (kind, name) values ('startup', v_name) returning * into v_org;
    insert into portal.memberships (person_id, org_id, is_primary) values (v_person, v_org.id, true);
  elsif v_org.id is not null then
    -- Switched to "just exploring": drop the startup they made here (Airtable ones never get here).
    delete from portal.memberships where person_id = v_person and org_id = v_org.id;
    delete from portal.organizations o
    where o.id = v_org.id and not exists (select 1 from portal.memberships m where m.org_id = o.id)
      and not exists (select 1 from portal.providers p where p.org_id = o.id);
  end if;

  update portal.people
  set one_liner = v_line, exploring_idea = v_name is null, linkedin_url = v_link, updated_at = now()
  where id = v_person;

  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_person, v_person, 'person.about_saved',
          jsonb_build_object('startup', v_name, 'exploring', v_name is null));
end $$;
revoke execute on function portal_private.save_about_me(text, text, text) from public, anon;
grant execute on function portal_private.save_about_me(text, text, text) to authenticated;

create or replace function portal.save_about_me(p_startup_name text, p_one_liner text, p_linkedin_url text)
returns void
language sql security invoker set search_path = '' as $$
  select portal_private.save_about_me(p_startup_name, p_one_liner, p_linkedin_url);
$$;
revoke execute on function portal.save_about_me(text, text, text) from public, anon;
grant execute on function portal.save_about_me(text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Attendees match
-- ---------------------------------------------------------------------------
create or replace function portal_private.expo_matchable(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from portal.people pe
    where pe.id = p_person and pe.expo_opt_in
      and (exists (select 1 from portal.entitlements e
                   where e.person_id = pe.id and e.revoked_at is null
                     and e.role in ('applicant', 'competing_founder'))
           or (pe.one_liner is not null
               and exists (select 1 from portal.entitlements e
                           where e.person_id = pe.id and e.revoked_at is null
                             and e.role = 'attendee')))
  );
$$;
revoke execute on function portal_private.expo_matchable(uuid) from public, anon, authenticated;

drop policy "own categories add" on portal.person_categories;
create policy "own categories add" on portal.person_categories for insert
  with check (
    person_id = portal_private.current_person_id()
    and (portal_private.has_role('applicant') or portal_private.has_role('competing_founder')
         or portal_private.has_role('attendee'))
  );

-- Answering "about you" makes an attendee matchable: backfill like opting in does.
create trigger trg_match_person_about
after update of one_liner on portal.people
for each row when (old.one_liner is null and new.one_liner is not null)
execute function portal.match_person_opt_in();

-- ---------------------------------------------------------------------------
-- 3. Request an introduction from the directory
-- ---------------------------------------------------------------------------
create or replace function portal_private.request_intro(p_provider uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid := portal_private.current_person_id();
  v_prov   portal.providers;
  v_match  portal.matches;
  v_cats   text[];
begin
  if v_person is null then
    raise exception 'request_intro: not signed in' using errcode = '42501';
  end if;
  if not portal.expo_is_open() then
    raise exception 'request_intro: Expo matching is closed' using errcode = '55000';
  end if;
  if not portal_private.expo_matchable(v_person) then
    raise exception 'request_intro: not set up for matching' using errcode = '42501';
  end if;

  select * into v_prov from portal.providers where id = p_provider;
  if v_prov.id is null or v_prov.published_at is null
     or v_prov.person_id = v_person or not portal_private.in_my_world(v_prov.person_id) then
    raise exception 'request_intro: provider is not taking introductions' using errcode = '22023';
  end if;

  select * into v_match from portal.matches
  where person_id = v_person and provider_id = p_provider for update;
  if v_match.status = 'approved' then
    return v_match.id;  -- already introduced: nothing new to send
  end if;

  if v_match.id is null then
    -- What they're looking for: the categories they share; else theirs; else the provider's.
    select coalesce(
      nullif(array(select pc.category from portal.person_categories pc
                   join portal.provider_categories x on x.category = pc.category and x.provider_id = p_provider
                   where pc.person_id = v_person order by pc.category), '{}'),
      nullif(array(select category from portal.person_categories
                   where person_id = v_person order by category), '{}'),
      array(select category from portal.provider_categories
            where provider_id = p_provider order by category))
    into v_cats;
    if cardinality(v_cats) = 0 then
      raise exception 'request_intro: provider is not taking introductions' using errcode = '22023';
    end if;
    insert into portal.matches (person_id, provider_id, categories)
    values (v_person, p_provider, v_cats)
    returning * into v_match;
  end if;

  -- The same update an inbox approval makes: the guard stamps decided_at, the trigger creates the
  -- introduction, and the intro email goes out seconds later.
  update portal.matches set status = 'approved', requested_at = now() where id = v_match.id;
  return v_match.id;
end $$;
revoke execute on function portal_private.request_intro(uuid) from public, anon;
grant execute on function portal_private.request_intro(uuid) to authenticated;

create or replace function portal.request_intro(p_provider uuid) returns uuid
language sql security invoker set search_path = '' as $$
  select portal_private.request_intro(p_provider);
$$;
revoke execute on function portal.request_intro(uuid) from public, anon;
grant execute on function portal.request_intro(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Intro email: Brittany's template
-- ---------------------------------------------------------------------------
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
  category_labels text[],
  founder_one_liner text,  -- theirs; else the first 200 characters of their Airtable description
  founder_status text,     -- competing | applicant | exploring | attending
  founder_link text,       -- LinkedIn; else their startup's website
  requested boolean        -- they asked from the directory (vs approving a match)
)
language sql stable security definer set search_path = '' as $$
  select i.match_id, pp.email::text, pp.first_name, po.name,
         fp.first_name, fp.last_name, fp.email::text,
         so.name,
         array(select sc.label from portal.support_categories sc
               where sc.slug = any (mt.categories) order by sc.sort, sc.slug),
         coalesce(fp.one_liner,
                  nullif(left(btrim(regexp_replace(so.description, '\s+', ' ', 'g')), 200), '')),
         case
           when exists (select 1 from portal.entitlements e where e.person_id = fp.id
                        and e.revoked_at is null and e.role = 'competing_founder') then 'competing'
           when exists (select 1 from portal.entitlements e where e.person_id = fp.id
                        and e.revoked_at is null and e.role = 'applicant') then 'applicant'
           when fp.exploring_idea then 'exploring'
           else 'attending'
         end,
         coalesce(fp.linkedin_url, so.website_url),
         mt.requested_at is not null
  from portal.introductions i
  join portal.matches mt on mt.id = i.match_id
  join portal.providers pr on pr.id = mt.provider_id
  join portal.people pp on pp.id = pr.person_id
  join portal.organizations po on po.id = pr.org_id
  join portal.people fp on fp.id = mt.person_id
  left join lateral (
    select o.name, o.description, o.website_url
    from portal.memberships m join portal.organizations o on o.id = m.org_id
    where m.person_id = fp.id and o.kind = 'startup'
    order by m.is_primary desc, m.created_at desc limit 1
  ) so on true
  left join portal_private.intro_emails e on e.match_id = i.match_id
  where coalesce((select value = 'true'::jsonb from portal.settings
                  where key = 'intro_emails_enabled'), false)
    and ((not pp.is_demo and not fp.is_demo)
         or (pp.is_demo and fp.is_demo
             and pp.auth_user_id is not null and fp.auth_user_id is not null))
    and e.sent_at is null
    and coalesce(e.attempts, 0) < 5
    and (e.last_attempt_at is null or e.last_attempt_at < now() - interval '10 minutes')
  order by i.created_at
  limit greatest(0, least(max_rows,
    coalesce((select (value #>> '{}')::int from portal.settings where key = 'intro_emails_daily_cap'), 60)
    - (select count(*) from portal_private.intro_emails s
       where s.sent_at > now() - interval '24 hours')::int));
$$;
revoke execute on function portal_private.pending_intro_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_intro_emails(int) to service_role;

insert into portal.settings (key, value) values ('intro_emails_daily_cap', '60'::jsonb)
on conflict (key) do nothing;
