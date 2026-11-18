-- Build step 6: founder match inbox (EXPO-10/11).
--
-- Founders already decide through a direct UPDATE of portal.matches.status (column grant +
-- "founder decides" policy; step 5's triggers stamp decided_at, keep approvals final, require a
-- listed provider and create the introduction). This migration adds what the inbox needs to read
-- and one rule for when the match flow closes.
--
-- 1. Reading the inbox. Founders can only read provider rows through the "directory read" policy
--    (published AND the directory is open). That would blank out the providers a founder was
--    introduced to as soon as the Expo closes or the provider is unpublished. A policy on
--    providers that looks at matches would recurse (the matches policy looks at providers), so
--    the inbox reads through one security-definer function instead, scoped to the caller:
--      * approved matches ("introduced"): always, with the provider's current details — the
--        founder should keep seeing who they were introduced to;
--      * pending and declined matches: only while the provider is published and the Expo is
--        open, i.e. exactly what the directory would show them anyway. A pending match whose
--        provider is unpublished disappears and comes back if it's republished.
--    It returns nothing the founder couldn't already see, except provider details for their own
--    introductions.
-- 2. The match flow closes at expo_match_close_at ("one week after the event"). After that,
--    founders can't approve or decline (an organizer in the SQL editor still can: no auth.uid()).
--    Before this, a stale browser tab could approve after close and send an intro email.

-- ---------------------------------------------------------------------------
-- 1. Reading the inbox
-- ---------------------------------------------------------------------------
create or replace function portal_private.my_matches()
returns table (
  match_id                 uuid,
  status                   portal.match_status,
  category                 text,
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
  select m.id, m.status, m.category, m.created_at, m.decided_at,
         p.id, o.name, p.what_we_do, p.who_we_serve, p.link_url, o.website_url,
         p.offers_free_consultation, p.consultation_details, p.proof_points,
         p.published_at is not null
  from portal.matches m
  join portal.providers p on p.id = m.provider_id
  join portal.organizations o on o.id = p.org_id
  where m.person_id = portal_private.current_person_id()
    and (m.status = 'approved' or (p.published_at is not null and portal.expo_is_open()))
  order by case m.status when 'pending' then 0 when 'approved' then 1 else 2 end,
           coalesce(m.decided_at, m.created_at) desc, o.name;
$$;
revoke execute on function portal_private.my_matches() from public, anon;
grant execute on function portal_private.my_matches() to authenticated;

create or replace function portal.my_matches()
returns table (
  match_id                 uuid,
  status                   portal.match_status,
  category                 text,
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
-- 2. No decisions after the match flow closes
-- ---------------------------------------------------------------------------
-- Same as step 5's guard, plus the close check (SQLSTATE 55000, object_not_in_prerequisite_state,
-- so the app can tell it apart from "already approved" 42501 and "provider no longer listed" 22023).
create or replace function portal_private.match_status_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status is not distinct from old.status then
    new.decided_at := old.decided_at;
    return new;
  end if;
  if old.status = 'approved' then
    raise exception 'match %: an approved introduction can''t be undone', old.id using errcode = '42501';
  end if;
  if auth.uid() is not null and not portal.expo_is_open() then
    raise exception 'match %: the match flow has closed', old.id using errcode = '55000';
  end if;
  if new.status = 'approved' and not exists (
    select 1 from portal.providers p where p.id = new.provider_id and p.published_at is not null
  ) then
    raise exception 'match %: provider is no longer listed', old.id using errcode = '22023';
  end if;
  new.decided_at := case when new.status = 'pending' then null else now() end;
  return new;
end $$;
revoke execute on function portal_private.match_status_guard() from public, anon, authenticated;
