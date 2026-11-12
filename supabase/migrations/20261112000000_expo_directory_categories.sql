-- Build step 4: Services Expo directory, category editing for applicants, Expo matching opt-in.
--
-- 1. Category editing. person_categories had no DELETE grant, so founders couldn't remove a
--    category. Only people who can be matched as founders (applicant / competing_founder) may add
--    categories; anyone can still remove their own. Removing leaves pending matches (EXPO-09).
-- 2. Who gets matched. A person is matchable when expo_opt_in is on AND they hold an active
--    applicant or competing_founder entitlement. Before, any login (expo_opt_in defaults to true)
--    could have been matched; now a plain account, or a revoked applicant, never is.
--    Attendee opt-in (EXPO-06) is deferred until Bevy; extend portal_private.expo_matchable then.
-- 3. Opting in later. Turning expo_opt_in on backfills matches for the categories already picked
--    (people who didn't tick consent in Airtable can join from the app). Turning it off stops new
--    matches; pending ones stay for the founder to decline, like removed categories.

-- ---------------------------------------------------------------------------
-- 1. Category editing
-- ---------------------------------------------------------------------------
grant delete on portal.person_categories to authenticated;
revoke update on portal.person_categories from authenticated;  -- nothing to update in a (person, category) pair

drop policy if exists "own categories" on portal.person_categories;
create policy "own categories read" on portal.person_categories for select
  using (person_id = portal_private.current_person_id());
create policy "own categories remove" on portal.person_categories for delete
  using (person_id = portal_private.current_person_id());
create policy "own categories add" on portal.person_categories for insert
  with check (
    person_id = portal_private.current_person_id()
    and (portal_private.has_role('applicant') or portal_private.has_role('competing_founder'))
  );

-- ---------------------------------------------------------------------------
-- 2. Who gets matched
-- ---------------------------------------------------------------------------
create or replace function portal_private.expo_matchable(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from portal.people pe
    where pe.id = p_person and pe.expo_opt_in
      and exists (select 1 from portal.entitlements e
                  where e.person_id = pe.id and e.revoked_at is null
                    and e.role in ('applicant', 'competing_founder'))
  );
$$;
-- Only the (security-definer) matching triggers call it.
revoke execute on function portal_private.expo_matchable(uuid) from public, anon, authenticated;

create or replace function portal.match_person_category() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not portal.expo_is_open() or not portal_private.expo_matchable(new.person_id) then
    return new;
  end if;
  insert into portal.matches (person_id, provider_id, category)
  select new.person_id, p.id, new.category
  from portal.providers p
  join portal.provider_categories pc on pc.provider_id = p.id and pc.category = new.category
  where p.level = 'matching' and p.published_at is not null and p.person_id <> new.person_id
  on conflict do nothing;
  return new;
end $$;

create or replace function portal.match_provider_category() returns trigger
language plpgsql security definer set search_path = '' as $$
declare prov portal.providers;
begin
  select * into prov from portal.providers where id = new.provider_id;
  if prov.level <> 'matching' or prov.published_at is null or not portal.expo_is_open() then
    return new;
  end if;
  insert into portal.matches (person_id, provider_id, category)
  select pc.person_id, new.provider_id, new.category
  from portal.person_categories pc
  where pc.category = new.category and pc.person_id <> prov.person_id
    and portal_private.expo_matchable(pc.person_id)
  on conflict do nothing;
  return new;
end $$;

create or replace function portal.match_provider_publish() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.level = 'matching' and new.published_at is not null
     and (old.published_at is null or old.level <> 'matching')
     and portal.expo_is_open() then
    insert into portal.matches (person_id, provider_id, category)
    select pc.person_id, new.id, pcat.category
    from portal.provider_categories pcat
    join portal.person_categories pc on pc.category = pcat.category
    where pcat.provider_id = new.id and pc.person_id <> new.person_id
      and portal_private.expo_matchable(pc.person_id)
    on conflict do nothing;
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Opting in later
-- ---------------------------------------------------------------------------
create or replace function portal.match_person_opt_in() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not portal.expo_is_open() or not portal_private.expo_matchable(new.id) then
    return new;
  end if;
  insert into portal.matches (person_id, provider_id, category)
  select new.id, p.id, pc.category
  from portal.person_categories pc
  join portal.provider_categories pcat on pcat.category = pc.category
  join portal.providers p on p.id = pcat.provider_id
  where pc.person_id = new.id and p.level = 'matching' and p.published_at is not null
    and p.person_id <> new.id
  on conflict do nothing;
  return new;
end $$;
revoke execute on function portal.match_person_opt_in() from public, anon, authenticated;

drop trigger if exists trg_match_person_opt_in on portal.people;
create trigger trg_match_person_opt_in
after update of expo_opt_in on portal.people
for each row when (new.expo_opt_in and not old.expo_opt_in)
execute function portal.match_person_opt_in();
