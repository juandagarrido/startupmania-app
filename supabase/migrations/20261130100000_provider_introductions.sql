-- Provider side of the match flow: "founders who want to meet you" (step 6 follow-up).
--
-- When a founder approves a match, the provider gets an intro email (expo-intro-emails, still
-- off). This lets the provider see the same introductions in the app, on /home: founder name,
-- email, startup and the categories they matched on, newest first. Approved matches only:
-- pending and declined stay private to the founder (EXPO-10). Introductions stay visible after
-- the Expo closes or the listing is unpublished, like the founder's side.
--
-- Providers can already read their approved matches through RLS ("provider approved"), but not
-- the founder's person or startup, so this is a security definer in portal_private with an
-- invoker wrapper in portal. Worlds: a match never crosses worlds, so a demo provider only ever
-- sees demo founders.

create function portal_private.my_introductions()
returns table (
  match_id            uuid,
  approved_at         timestamptz,
  founder_first_name  text,
  founder_last_name   text,
  founder_email       text,
  startup_name        text,
  startup_description text,
  categories          text[]
)
language sql stable security definer set search_path = '' as $$
  select m.id, coalesce(m.decided_at, i.created_at),
         f.first_name, f.last_name, f.email::text,
         s.name, s.description,
         array(select c from unnest(m.categories) c
               join portal.support_categories sc on sc.slug = c order by sc.sort, c)
  from portal.matches m
  join portal.introductions i on i.match_id = m.id
  join portal.providers p on p.id = m.provider_id
  join portal.people f on f.id = m.person_id
  left join lateral (
    select o.name, o.description
    from portal.memberships ms join portal.organizations o on o.id = ms.org_id
    where ms.person_id = f.id and o.kind = 'startup'
    order by ms.is_primary desc, ms.created_at desc
    limit 1
  ) s on true
  where p.person_id = portal_private.current_person_id()
    and m.status = 'approved'
  order by 2 desc, f.last_name, f.first_name;
$$;
revoke execute on function portal_private.my_introductions() from public, anon;
grant execute on function portal_private.my_introductions() to authenticated;

create function portal.my_introductions()
returns table (
  match_id            uuid,
  approved_at         timestamptz,
  founder_first_name  text,
  founder_last_name   text,
  founder_email       text,
  startup_name        text,
  startup_description text,
  categories          text[]
)
language sql stable security invoker set search_path = '' as $$
  select * from portal_private.my_introductions();
$$;
revoke execute on function portal.my_introductions() from public, anon;
grant execute on function portal.my_introductions() to authenticated;
