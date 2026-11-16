-- Build step 5: provider signup/profile, organizer publish flow, intro email on approval.
--
-- 1. Providers write through one RPC. Before this, a provider could insert/update its own row
--    directly, including published_at and level, and so publish itself into the directory and
--    into matching. Now direct writes to providers / provider_categories are closed; the profile
--    is saved by portal.save_provider_profile(), which validates it and creates the provider's
--    service_business organization + membership on first save. Rows start unpublished.
--    Anyone signed in may save one (providers self-select, agreed Oct 29); nothing is visible to
--    anyone else, and no role is granted, until an organizer publishes it.
--    Once published, the level (directory vs matching) is organizer-controlled.
-- 2. Publishing is an organizer action: portal.admin_set_provider_published() sets published_at
--    and grants the `provider` entitlement (source manual); unpublishing clears both. Payment
--    (Bevy / Stripe / invoice) is still open, so this works for any of them: an organizer
--    publishes once they're satisfied. Publishing a matching-level provider backfills matches
--    (trg_match_provider_publish). From the SQL editor:
--      select portal_private.set_provider_published('<provider id>', true);
-- 3. Approving a match (EXPO-10/11) inserts the introductions row; an email to the provider with
--    the founder's name + email goes out through the `expo-intro-emails` edge function, which a
--    pg_cron job calls every 5 minutes only while intros are waiting and organizers have switched
--    `intro_emails_enabled` on (default off). Approved matches are final: contact was shared.
--
-- Security-definer functions live in portal_private (not exposed by the Data API). The two
-- client-callable ones get a thin SECURITY INVOKER wrapper in `portal`, so the Data API can reach
-- them; `authenticated` keeps EXECUTE on the private function for that reason only.

-- ---------------------------------------------------------------------------
-- 1. Provider profile
-- ---------------------------------------------------------------------------
-- The capacity checkbox is required (EXPO-02). No provider rows exist yet.
alter table portal.providers add constraint providers_capacity_confirmed check (capacity_confirmed);
-- v1: one provider listing per person (the RPC edits "my listing").
create unique index providers_one_per_person on portal.providers (person_id);

revoke insert, update, delete on portal.providers from authenticated;
revoke insert, update, delete on portal.provider_categories from authenticated;
drop policy if exists "provider self" on portal.providers;
drop policy if exists "provider self upd" on portal.providers;
drop policy if exists "provider cats self" on portal.provider_categories;
-- Categories of unpublished providers were readable by anyone; now they follow the provider row.
drop policy if exists "provider cats read" on portal.provider_categories;
create policy "provider cats read" on portal.provider_categories for select using (
  exists (select 1 from portal.providers p where p.id = provider_id)  -- providers' RLS applies
);

create or replace function portal_private.save_provider_profile(
  p_first_name text,
  p_last_name text,
  p_business_name text,
  p_level portal.provider_level,
  p_what_we_do text,
  p_who_we_serve text,
  p_link_url text,
  p_offers_free_consultation boolean,
  p_consultation_details text,
  p_proof_points text,
  p_capacity_confirmed boolean,
  p_categories text[]
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person   uuid := portal_private.current_person_id();
  v_first    text := nullif(btrim(p_first_name), '');
  v_last     text := nullif(btrim(p_last_name), '');
  v_name     text := nullif(btrim(p_business_name), '');
  v_what     text := nullif(btrim(p_what_we_do), '');
  v_who      text := nullif(btrim(p_who_we_serve), '');
  v_link     text := nullif(btrim(p_link_url), '');
  v_consult  boolean := coalesce(p_offers_free_consultation, false);
  v_details  text := nullif(btrim(p_consultation_details), '');
  v_proof    text := nullif(btrim(p_proof_points), '');
  v_cats     text[] := array(select distinct c from unnest(coalesce(p_categories, '{}')) c);
  v_prov     portal.providers;
  v_org      uuid;
begin
  if v_person is null then
    raise exception 'save_provider_profile: not signed in' using errcode = '42501';
  end if;
  if v_first is null or v_last is null or v_name is null or v_what is null or v_who is null
     or v_link is null or p_level is null then
    raise exception 'save_provider_profile: missing required field' using errcode = '22023';
  end if;
  if length(v_name) > 120 or length(v_what) > 1000 or length(v_who) > 500
     or length(coalesce(v_details, '')) > 500 or length(coalesce(v_proof, '')) > 1000
     or length(v_link) > 300 or length(v_first) > 80 or length(v_last) > 80 then
    raise exception 'save_provider_profile: field too long' using errcode = '22023';
  end if;
  if v_link !~* '^https?://' then v_link := 'https://' || v_link; end if;
  if v_link !~* '^https?://[^\s/]+\.[^\s/]+(/\S*)?$' then
    raise exception 'save_provider_profile: link is not a web address' using errcode = '22023';
  end if;
  if not coalesce(p_capacity_confirmed, false) then
    raise exception 'save_provider_profile: capacity must be confirmed' using errcode = '22023';
  end if;
  if cardinality(v_cats) = 0 or exists (
    select 1 from unnest(v_cats) c
    where not exists (select 1 from portal.support_categories s where s.slug = c and s.active)
  ) then
    raise exception 'save_provider_profile: pick at least one valid category' using errcode = '22023';
  end if;
  if not v_consult then v_details := null; end if;

  select * into v_prov from portal.providers where person_id = v_person for update;

  if v_prov.id is null then
    if not portal.expo_is_open() then
      raise exception 'save_provider_profile: the Expo is closed' using errcode = '22023';
    end if;
    insert into portal.organizations (kind, name, website_url)
    values ('service_business', v_name, v_link)
    returning id into v_org;
    insert into portal.memberships (person_id, org_id, is_primary) values (v_person, v_org, true);
    insert into portal.providers
      (person_id, org_id, level, what_we_do, who_we_serve, link_url, offers_free_consultation,
       consultation_details, capacity_confirmed, proof_points)
    values
      (v_person, v_org, p_level, v_what, v_who, v_link, v_consult, v_details, true, v_proof)
    returning * into v_prov;
    insert into portal.audit_log (actor_id, person_id, action, detail)
    values (v_person, v_person, 'provider.signed_up',
            jsonb_build_object('provider_id', v_prov.id, 'org_id', v_org, 'level', p_level));
  else
    if v_prov.published_at is not null and p_level <> v_prov.level then
      raise exception 'save_provider_profile: level is set by organizers once published'
        using errcode = '42501';
    end if;
    update portal.organizations set name = v_name, website_url = v_link where id = v_prov.org_id;
    update portal.providers set
      level = p_level, what_we_do = v_what, who_we_serve = v_who, link_url = v_link,
      offers_free_consultation = v_consult, consultation_details = v_details,
      capacity_confirmed = true, proof_points = v_proof
    where id = v_prov.id;
  end if;

  -- Removing a category leaves pending matches in place (EXPO-09); adding one matches right away
  -- if the listing is published at matching level (trg_match_provider_category).
  delete from portal.provider_categories where provider_id = v_prov.id and category <> all (v_cats);
  insert into portal.provider_categories (provider_id, category)
  select v_prov.id, c from unnest(v_cats) c
  on conflict do nothing;

  update portal.people set first_name = v_first, last_name = v_last where id = v_person;
  return v_prov.id;
end $$;

revoke execute on function portal_private.save_provider_profile(text, text, text, portal.provider_level, text, text, text, boolean, text, text, boolean, text[]) from public, anon;
grant execute on function portal_private.save_provider_profile(text, text, text, portal.provider_level, text, text, text, boolean, text, text, boolean, text[]) to authenticated;

create or replace function portal.save_provider_profile(
  p_first_name text,
  p_last_name text,
  p_business_name text,
  p_level portal.provider_level,
  p_what_we_do text,
  p_who_we_serve text,
  p_link_url text,
  p_offers_free_consultation boolean,
  p_consultation_details text,
  p_proof_points text,
  p_capacity_confirmed boolean,
  p_categories text[]
) returns uuid
language sql security invoker set search_path = '' as $$
  select portal_private.save_provider_profile(
    p_first_name, p_last_name, p_business_name, p_level, p_what_we_do, p_who_we_serve, p_link_url,
    p_offers_free_consultation, p_consultation_details, p_proof_points, p_capacity_confirmed,
    p_categories);
$$;
revoke execute on function portal.save_provider_profile(text, text, text, portal.provider_level, text, text, text, boolean, text, text, boolean, text[]) from public, anon;
grant execute on function portal.save_provider_profile(text, text, text, portal.provider_level, text, text, text, boolean, text, text, boolean, text[]) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Publish flow (organizers)
-- ---------------------------------------------------------------------------
-- Allowed for admins (from the app) and for direct database sessions (SQL editor, service role:
-- no auth.uid()). Every app request carries a user id, so non-admins can't get through.
create or replace function portal_private.set_provider_published(p_provider uuid, p_published boolean)
returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare
  v_actor uuid := portal_private.current_person_id();
  v_prov  portal.providers;
  v_ref   text := 'provider:' || p_provider;
begin
  if auth.uid() is not null and not portal_private.has_role('admin') then
    raise exception 'set_provider_published: organizers only' using errcode = '42501';
  end if;
  select * into v_prov from portal.providers where id = p_provider for update;
  if v_prov.id is null then
    raise exception 'set_provider_published: no provider %', p_provider using errcode = 'P0002';
  end if;

  if p_published then
    update portal.providers set published_at = coalesce(published_at, now())
    where id = p_provider returning * into v_prov;
    insert into portal.entitlements (person_id, role, source, source_ref, granted_by)
    values (v_prov.person_id, 'provider', 'manual', v_ref, v_actor)
    on conflict (source, source_ref, role) do update
      set revoked_at = null, granted_at = now(), granted_by = excluded.granted_by,
          person_id = excluded.person_id
      where portal.entitlements.revoked_at is not null;
  else
    update portal.providers set published_at = null where id = p_provider returning * into v_prov;
    update portal.entitlements set revoked_at = now()
    where source = 'manual' and source_ref = v_ref and role = 'provider' and revoked_at is null;
  end if;

  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (v_actor, v_prov.person_id,
          case when p_published then 'provider.published' else 'provider.unpublished' end,
          jsonb_build_object('provider_id', p_provider, 'level', v_prov.level));
  return v_prov.published_at;
end $$;

revoke execute on function portal_private.set_provider_published(uuid, boolean) from public, anon;
grant execute on function portal_private.set_provider_published(uuid, boolean) to authenticated;

create or replace function portal.admin_set_provider_published(p_provider uuid, p_published boolean)
returns timestamptz
language sql security invoker set search_path = '' as $$
  select portal_private.set_provider_published(p_provider, p_published);
$$;
revoke execute on function portal.admin_set_provider_published(uuid, boolean) from public, anon;
grant execute on function portal.admin_set_provider_published(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Approval → introduction → email
-- ---------------------------------------------------------------------------
-- introductions = "contact was shared" (one per approved match, visible to both sides).
-- Email delivery bookkeeping is private (portal_private.intro_emails).
alter table portal.introductions rename column sent_at to created_at;
alter table portal.introductions drop column email_id;

create table portal_private.intro_emails (
  match_id        uuid primary key references portal.introductions (match_id) on delete cascade,
  sent_at         timestamptz,
  email_id        text,                    -- Resend message id
  attempts        int not null default 0,
  last_error      text,
  last_attempt_at timestamptz
);
revoke all on portal_private.intro_emails from public, anon, authenticated;
grant select, insert, update on portal_private.intro_emails to service_role;

insert into portal.settings (key, value) values ('intro_emails_enabled', 'false'::jsonb)
on conflict (key) do nothing;

-- Founders change status (step 6); this stamps decided_at, keeps approvals final and only lets a
-- match be approved while its provider is published.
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
  if new.status = 'approved' and not exists (
    select 1 from portal.providers p where p.id = new.provider_id and p.published_at is not null
  ) then
    raise exception 'match %: provider is no longer listed', old.id using errcode = '22023';
  end if;
  new.decided_at := case when new.status = 'pending' then null else now() end;
  return new;
end $$;
revoke execute on function portal_private.match_status_guard() from public, anon, authenticated;

create trigger trg_match_status_guard
before update on portal.matches
for each row execute function portal_private.match_status_guard();

create or replace function portal_private.introduce_on_approval() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into portal.introductions (match_id) values (new.id) on conflict do nothing;
  insert into portal.audit_log (actor_id, person_id, action, detail)
  values (portal_private.current_person_id(), new.person_id, 'match.approved',
          jsonb_build_object('match_id', new.id, 'provider_id', new.provider_id,
                             'category', new.category));
  return new;
end $$;
revoke execute on function portal_private.introduce_on_approval() from public, anon, authenticated;

create trigger trg_introduce_on_approval
after update of status on portal.matches
for each row when (new.status = 'approved' and old.status is distinct from 'approved')
execute function portal_private.introduce_on_approval();

-- Intro emails waiting to go out: switch on, not yet sent, fewer than 5 failed attempts (10 min
-- apart), and at most 60 in any 24 hours (Resend free tier is 100/day, shared with sign-in codes).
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
  category_label text
)
language sql stable security definer set search_path = '' as $$
  select i.match_id, pp.email::text, pp.first_name, po.name,
         fp.first_name, fp.last_name, fp.email::text,
         (select o.name from portal.memberships m join portal.organizations o on o.id = m.org_id
          where m.person_id = fp.id and o.kind = 'startup'
          order by m.is_primary desc, m.created_at desc limit 1),
         c.label
  from portal.introductions i
  join portal.matches mt on mt.id = i.match_id
  join portal.providers pr on pr.id = mt.provider_id
  join portal.people pp on pp.id = pr.person_id
  join portal.organizations po on po.id = pr.org_id
  join portal.people fp on fp.id = mt.person_id
  join portal.support_categories c on c.slug = mt.category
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

-- The edge function reports each attempt: an email id on success, an error otherwise.
create or replace function portal_private.record_intro_email(p_match uuid, p_email_id text, p_error text)
returns void
language sql security definer set search_path = '' as $$
  insert into portal_private.intro_emails as e
    (match_id, sent_at, email_id, attempts, last_error, last_attempt_at)
  values (p_match, case when p_email_id is not null then now() end, p_email_id, 1,
          case when p_email_id is null then left(p_error, 500) end, now())
  on conflict (match_id) do update set
    sent_at = coalesce(e.sent_at, excluded.sent_at),
    email_id = coalesce(e.email_id, excluded.email_id),
    attempts = e.attempts + 1,
    last_error = excluded.last_error,
    last_attempt_at = now();
$$;
revoke execute on function portal_private.record_intro_email(uuid, text, text) from public, anon, authenticated;
grant execute on function portal_private.record_intro_email(uuid, text, text) to service_role;

-- Every 5 minutes, call the edge function only if an intro email is waiting (and the switch is
-- on — pending_intro_emails checks it), so the job costs nothing while idle. Needs one more Vault
-- entry (the shared secret is the one airtable-sync already uses, SYNC_SECRET):
--   select vault.create_secret('https://nypoyjirtyqrjfhdgbho.supabase.co/functions/v1/expo-intro-emails', 'expo_intro_emails_url');
-- Skipped on databases without pg_cron/pg_net (the local test stub).
do $outer$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron')
     or not exists (select 1 from pg_extension where extname = 'pg_net') then
    raise notice 'pg_cron/pg_net not installed: skipping the expo-intro-emails schedule';
    return;
  end if;

  perform cron.schedule('expo-intro-emails', '*/5 * * * *', $job$
    select net.http_post(
      url := u.decrypted_secret,
      headers := jsonb_build_object(
        'content-type', 'application/json',
        'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'airtable_sync_secret')),
      body := '{}'::jsonb,
      timeout_milliseconds := 60000)
    from vault.decrypted_secrets u
    where u.name = 'expo_intro_emails_url'
      and exists (select 1 from portal_private.pending_intro_emails(1))
  $job$);
end
$outer$;
