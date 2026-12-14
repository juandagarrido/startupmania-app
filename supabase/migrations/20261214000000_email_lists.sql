-- Email lists by role, kept in Resend (Brittany, Dec 13: Resend instead of Mailchimp).
--
-- Organizers write and send newsletters in Resend's own editor (broadcasts: HTML, scheduling,
-- unsubscribe links). What Resend lacks is who is who, so the app keeps one Resend segment per
-- list below, filled from roles (and one for providers whose listing isn't live yet, who have no
-- role). Real people only, never the demo world.
--
-- How it runs (same shape as the intro emails):
--   portal_private.email_contacts_pending()  what Resend doesn't have yet: the lists each person
--                                            should be on (portal_private.email_contacts_desired)
--                                            against what was last pushed (email_contacts)
--   edge function email-lists-sync           pushes a batch to Resend, reports each contact back
--                                            (email_contact_synced / email_contact_failed)
--   pg_cron, every 10 minutes                calls the function only while something is pending
--   /admin → Emails                          lists with counts, sync state, "Sync now"
--
-- Rules:
-- * A contact is never deleted in Resend and its "unsubscribed" flag is never written: someone who
--   unsubscribed stays unsubscribed. A person who loses every role just leaves the segments.
-- * State is per email address. If someone's email changes, the old address leaves its segments
--   and the new one is added as a new contact.
-- * A contact that fails waits an hour before the next try, so one bad address can't block the rest.
-- * Lists are rows: add one here (and to email_contacts_desired) to get another segment.

create table portal_private.email_lists (
  key       text primary key,
  name      text not null unique,       -- the segment's name in Resend
  position  int  not null,
  resend_id text                        -- filled in by the function (found by name, or created)
);
insert into portal_private.email_lists (key, name, position) values
  ('applicants',      'Applicants',                      1),
  ('competing',       'Competing startups',              2),
  ('guests',          'Startup teammates (guest pass)',  3),
  ('attendees',       'Attendees',                       4),
  ('providers',       'Providers (live listing)',        5),
  ('listing_pending', 'Providers (listing not live)',    6),
  ('investors',       'Investors',                       7),
  ('judges',          'Judges',                          8),
  ('organizers',      'Organizers',                      9);

-- What was last pushed to Resend, per email address.
create table portal_private.email_contacts (
  email      extensions.citext primary key,
  first_name text,
  last_name  text,
  lists      text[] not null default '{}',
  resend_id  text,
  synced_at  timestamptz,               -- null: never made it to Resend
  error      text,
  failed_at  timestamptz
);

create table portal_private.email_sync_runs (
  id         bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  ok         boolean not null,
  synced     int not null default 0,
  failed     int not null default 0,
  error      text
);

alter table portal_private.email_lists enable row level security;
alter table portal_private.email_contacts enable row level security;
alter table portal_private.email_sync_runs enable row level security;
revoke all on portal_private.email_lists, portal_private.email_contacts, portal_private.email_sync_runs
  from public, anon, authenticated;

-- Who should be on which list right now.
create or replace function portal_private.email_contacts_desired()
returns table (email extensions.citext, first_name text, last_name text, lists text[])
language sql stable security definer set search_path = '' as $$
  select pe.email, nullif(btrim(pe.first_name), ''), nullif(btrim(pe.last_name), ''),
         array_agg(distinct k.key order by k.key)
  from portal.people pe
  join lateral (
    select case e.role
             when 'applicant'         then 'applicants'
             when 'competing_founder' then 'competing'
             when 'guest'             then 'guests'
             when 'attendee'          then 'attendees'
             when 'provider'          then 'providers'
             when 'investor'          then 'investors'
             when 'judge'             then 'judges'
             when 'admin'             then 'organizers'
           end as key
    from portal.entitlements e
    where e.person_id = pe.id and e.revoked_at is null
    union
    select 'listing_pending' from portal.providers p
    where p.person_id = pe.id and p.published_at is null
  ) k on k.key is not null
  where not pe.is_demo and pe.email is not null
  group by pe.id;
$$;

-- Contacts Resend doesn't match yet: new, renamed, on different lists, or gone from every list.
create or replace function portal_private.email_contacts_pending(p_limit int default 50)
returns table (email extensions.citext, first_name text, last_name text, lists text[], is_new boolean)
language sql stable security definer set search_path = '' as $$
  select coalesce(d.email, s.email), d.first_name, d.last_name,
         coalesce(d.lists, '{}'), s.synced_at is null
  from portal_private.email_contacts_desired() d
  full join portal_private.email_contacts s on s.email operator(extensions.=) d.email
  where (s.failed_at is null or s.failed_at < now() - interval '1 hour')
    and case
          when d.email is null then s.synced_at is not null and s.lists <> '{}'
          when s.synced_at is null then true
          else s.lists <> d.lists
            or s.first_name is distinct from d.first_name
            or s.last_name is distinct from d.last_name
        end
  order by s.failed_at nulls first, coalesce(d.email, s.email)
  limit greatest(coalesce(p_limit, 50), 0);
$$;

create or replace function portal_private.email_contact_synced(
  p_email text, p_resend_id text, p_first_name text, p_last_name text, p_lists text[]
) returns void
language sql security definer set search_path = '' as $$
  insert into portal_private.email_contacts (email, resend_id, first_name, last_name, lists, synced_at)
  values (p_email, p_resend_id, p_first_name, p_last_name,
          (select coalesce(array_agg(l order by l), '{}') from unnest(p_lists) l), now())
  on conflict (email) do update
    set resend_id = coalesce(excluded.resend_id, portal_private.email_contacts.resend_id),
        first_name = excluded.first_name, last_name = excluded.last_name, lists = excluded.lists,
        synced_at = now(), error = null, failed_at = null;
$$;

create or replace function portal_private.email_contact_failed(p_email text, p_error text) returns void
language sql security definer set search_path = '' as $$
  insert into portal_private.email_contacts (email, error, failed_at)
  values (p_email, left(p_error, 500), now())
  on conflict (email) do update set error = excluded.error, failed_at = now();
$$;

create or replace function portal_private.email_sync_finish(
  p_ok boolean, p_synced int, p_failed int, p_error text default null
) returns void
language sql security definer set search_path = '' as $$
  insert into portal_private.email_sync_runs (ok, synced, failed, error)
  values (p_ok, coalesce(p_synced, 0), coalesce(p_failed, 0), left(p_error, 500));
$$;

-- Ask the email-lists-sync function to run now (pg_net; returns whether a request was queued).
-- Its URL is the Vault entry email_lists_sync_url, or else the intro-email function's URL with the
-- function name swapped, so no new Vault entry is needed.
create or replace function portal_private.kick_email_sync() returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_url    text;
  v_secret text;
begin
  select coalesce(
           (select decrypted_secret from vault.decrypted_secrets where name = 'email_lists_sync_url'),
           (select regexp_replace(decrypted_secret, '/[^/]+/?$', '/email-lists-sync')
            from vault.decrypted_secrets where name = 'expo_intro_emails_url')),
         (select decrypted_secret from vault.decrypted_secrets where name = 'airtable_sync_secret')
    into v_url, v_secret;
  if v_url is null or v_secret is null then return false; end if;
  perform net.http_post(
    url := v_url,
    headers := jsonb_build_object('content-type', 'application/json', 'x-sync-secret', v_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 150000);
  return true;
exception when others then
  raise warning 'kick_email_sync: % (%)', sqlerrm, sqlstate;
  return false;
end $$;

revoke execute on function portal_private.email_contacts_desired() from public, anon, authenticated;
revoke execute on function portal_private.email_contacts_pending(int) from public, anon, authenticated;
revoke execute on function portal_private.email_contact_synced(text, text, text, text, text[]) from public, anon, authenticated;
revoke execute on function portal_private.email_contact_failed(text, text) from public, anon, authenticated;
revoke execute on function portal_private.email_sync_finish(boolean, int, int, text) from public, anon, authenticated;
revoke execute on function portal_private.kick_email_sync() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- /admin → Emails (real organizers only)
-- ---------------------------------------------------------------------------
create or replace function portal_private.admin_email_lists()
returns table (key text, name text, people int, in_resend int)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_email_lists');
  return query
    select l.key, l.name,
           (select count(*)::int from portal_private.email_contacts_desired() d where l.key = any (d.lists)),
           (select count(*)::int from portal_private.email_contacts s
            where s.synced_at is not null and l.key = any (s.lists))
    from portal_private.email_lists l
    order by l.position;
end $$;

create or replace function portal_private.admin_email_sync_status()
returns table (pending int, failing int, last_run_at timestamptz, last_run_ok boolean,
               last_error text, last_success_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_email_sync_status');
  return query
    select (select count(*)::int from portal_private.email_contacts_pending(100000)),
           (select count(*)::int from portal_private.email_contacts where failed_at is not null),
           r.created_at, r.ok, r.error,
           (select max(created_at) from portal_private.email_sync_runs where ok)
    from (select null) seed
    left join lateral (
      select created_at, ok, error from portal_private.email_sync_runs order by created_at desc, id desc limit 1
    ) r on true;
end $$;

-- "Sync now": failed contacts get another try right away.
create or replace function portal_private.admin_sync_email_lists() returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_sync_email_lists');
  update portal_private.email_contacts set failed_at = null where failed_at is not null;
  insert into portal.audit_log (actor_id, action)
  values (portal_private.current_person_id(), 'email_lists.sync_requested');
  return portal_private.kick_email_sync();
end $$;

revoke execute on function portal_private.admin_email_lists() from public, anon;
revoke execute on function portal_private.admin_email_sync_status() from public, anon;
revoke execute on function portal_private.admin_sync_email_lists() from public, anon;
grant execute on function portal_private.admin_email_lists() to authenticated;
grant execute on function portal_private.admin_email_sync_status() to authenticated;
grant execute on function portal_private.admin_sync_email_lists() to authenticated;

create or replace function portal.admin_email_lists()
returns table (key text, name text, people int, in_resend int)
language sql stable security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_email_lists');
  select * from portal_private.admin_email_lists();
$$;
create or replace function portal.admin_email_sync_status()
returns table (pending int, failing int, last_run_at timestamptz, last_run_ok boolean,
               last_error text, last_success_at timestamptz)
language sql stable security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_email_sync_status');
  select * from portal_private.admin_email_sync_status();
$$;
create or replace function portal.admin_sync_email_lists() returns boolean
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_sync_email_lists');
  select portal_private.admin_sync_email_lists();
$$;
revoke execute on function portal.admin_email_lists() from public, anon;
revoke execute on function portal.admin_email_sync_status() from public, anon;
revoke execute on function portal.admin_sync_email_lists() from public, anon;
grant execute on function portal.admin_email_lists() to authenticated;
grant execute on function portal.admin_email_sync_status() to authenticated;
grant execute on function portal.admin_sync_email_lists() to authenticated;

-- ---------------------------------------------------------------------------
-- Schedule: every 10 minutes, only while something is pending
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron')
     or not exists (select 1 from pg_extension where extname = 'pg_net') then
    raise notice 'pg_cron/pg_net not installed: skipping the email-lists-sync schedule';
    return;
  end if;
  perform cron.schedule('email-lists-sync', '*/10 * * * *', $job$
    select portal_private.kick_email_sync()
    where exists (select 1 from portal_private.email_contacts_pending(1))
  $job$);
end $$;
