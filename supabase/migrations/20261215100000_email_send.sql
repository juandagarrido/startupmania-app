-- Send an email to a list from /admin → Emails, and three lists for now (Juanda, Dec 15).
--
-- Until now organizers had to write and send in Resend's own site, and the nine lists never
-- loaded: Resend's free plan allows three segments, so the sync stopped at the third.
--
-- 1. Lists can be switched on or off (portal_private.email_lists.active). On for now: Applicants,
--    Attendees, Providers (live listing). The rest wait until they matter and the Resend plan is
--    upgraded: `update portal_private.email_lists set active = true where key = '...';`
--    Only active lists get a segment, show in /admin and count people. The sync function removes
--    the segment of a list that was switched off (the contacts stay in Resend) and, when Resend
--    refuses a new segment, records why on the list and carries on with the others.
-- 2. Organizers send from the app: portal.admin_send_email(list, subject, message, test).
--    A send is a row in portal_private.email_sends; the email-lists-sync function picks it up
--    (asked to run right away through pg_net; its 10-minute job is the safety net):
--      test  → one email to the organizer's own address
--      list  → a Resend broadcast to the list's segment (Resend adds the unsubscribe link and
--              skips anyone who unsubscribed)
--    One try per send: a failed one shows its error and the organizer sends again. Replies go to
--    the organizer who sent it. Real organizers only.

-- ---------------------------------------------------------------------------
-- 1. Active lists
-- ---------------------------------------------------------------------------
alter table portal_private.email_lists
  add column active    boolean not null default false,
  add column error     text,          -- why Resend has no segment for it yet
  add column failed_at timestamptz;
update portal_private.email_lists set active = key in ('applicants', 'attendees', 'providers');

-- Who should be on which list right now (active lists only).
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
  join portal_private.email_lists l on l.key = k.key and l.active
  where not pe.is_demo and pe.email is not null
  group by pe.id;
$$;

-- Contacts Resend doesn't match yet. Only lists that have their segment count: a list Resend
-- has no room for yet keeps nobody waiting.
create or replace function portal_private.email_contacts_pending(p_limit int default 50)
returns table (email extensions.citext, first_name text, last_name text, lists text[], is_new boolean)
language sql stable security definer set search_path = '' as $$
  with ready as (
    select coalesce(array_agg(key), '{}') as keys
    from portal_private.email_lists where active and resend_id is not null
  ),
  d as (
    select w.email, w.first_name, w.last_name, r.lists
    from portal_private.email_contacts_desired() w
    cross join lateral (
      select coalesce(array_agg(k order by k), '{}') as lists
      from unnest(w.lists) k where k = any ((select keys from ready)::text[])
    ) r
    where r.lists <> '{}'
  )
  select coalesce(d.email, s.email), d.first_name, d.last_name,
         coalesce(d.lists, '{}'), s.synced_at is null
  from d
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

-- ---------------------------------------------------------------------------
-- 2. Sends
-- ---------------------------------------------------------------------------
create table portal_private.email_sends (
  id          uuid primary key default gen_random_uuid(),
  list_key    text not null references portal_private.email_lists (key),
  subject     text not null check (length(subject) between 1 and 150),
  body        text not null check (length(body) between 1 and 10000),
  test_to     text,                    -- a test: the organizer's own address. null: the whole list
  reply_to    text not null,           -- the organizer who sent it
  created_by  uuid references portal.people (id) on delete set null,
  created_at  timestamptz not null default now(),
  status      text not null default 'queued' check (status in ('queued', 'sending', 'sent', 'failed')),
  started_at  timestamptz,
  finished_at timestamptz,
  recipients  int,                     -- people on the list when it was sent
  resend_id   text,                    -- broadcast id (or email id, for a test)
  error       text
);
create index on portal_private.email_sends (created_at desc);
alter table portal_private.email_sends enable row level security;
revoke all on portal_private.email_sends from public, anon, authenticated;
grant select, insert, update on portal_private.email_sends to service_role;

create or replace function portal_private.admin_send_email(
  p_list text, p_subject text, p_body text, p_test boolean
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_actor   uuid := portal_private.current_person_id();
  v_email   text;
  v_subject text := nullif(btrim(p_subject), '');
  v_body    text := nullif(btrim(p_body, E' \t\n\r'), '');
  v_list    portal_private.email_lists;
  v_people  int;
  v_id      uuid;
begin
  perform portal_private.assert_admin('admin_send_email');
  select email::text into v_email from portal.people where id = v_actor;
  if v_email is null then
    raise exception 'admin_send_email: sign in to send' using errcode = '42501';
  end if;
  if v_subject is null or v_body is null or length(v_subject) > 150 or length(v_body) > 10000 then
    raise exception 'admin_send_email: subject and message are required (150 / 10,000 characters)'
      using errcode = '22023';
  end if;
  select * into v_list from portal_private.email_lists where key = p_list and active;
  if v_list.key is null then
    raise exception 'admin_send_email: no such list' using errcode = '22023';
  end if;

  if not coalesce(p_test, false) then
    if v_list.resend_id is null then
      raise exception 'admin_send_email: list_not_ready' using errcode = '55000';
    end if;
    select count(*) into v_people from portal_private.email_contacts_desired() d where p_list = any (d.lists);
    if v_people = 0 then
      raise exception 'admin_send_email: list_empty' using errcode = '55000';
    end if;
    -- A double click, or a second organizer sending the same thing.
    if exists (select 1 from portal_private.email_sends s
               where s.list_key = p_list and s.test_to is null and s.subject = v_subject
                 and s.status <> 'failed' and s.created_at > now() - interval '10 minutes') then
      raise exception 'admin_send_email: already_sent' using errcode = '23505';
    end if;
  end if;

  insert into portal_private.email_sends (list_key, subject, body, test_to, reply_to, created_by, recipients)
  values (p_list, v_subject, v_body, case when coalesce(p_test, false) then v_email end, v_email, v_actor,
          case when coalesce(p_test, false) then 1 else v_people end)
  returning id into v_id;
  insert into portal.audit_log (actor_id, action, detail)
  values (v_actor, case when coalesce(p_test, false) then 'email.test_sent' else 'email.sent' end,
          jsonb_build_object('send_id', v_id, 'list', p_list, 'subject', v_subject, 'recipients', v_people));
  perform portal_private.kick_email_sync();
  return v_id;
end $$;

-- Recent sends, newest first. A send that started more than five minutes ago and never
-- reported back is "unknown": it may or may not have gone out.
create or replace function portal_private.admin_email_sends()
returns table (id uuid, list_name text, subject text, is_test boolean, status text,
               created_at timestamptz, recipients int, error text, sender text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_email_sends');
  return query
    select s.id, l.name, s.subject, s.test_to is not null,
           case when s.status = 'sending' and s.started_at < now() - interval '5 minutes'
                then 'unknown' else s.status end,
           s.created_at, s.recipients, s.error,
           coalesce(nullif(btrim(concat_ws(' ', pe.first_name, pe.last_name)), ''), pe.email::text)
    from portal_private.email_sends s
    join portal_private.email_lists l on l.key = s.list_key
    left join portal.people pe on pe.id = s.created_by
    order by s.created_at desc
    limit 20;
end $$;

-- The function takes the waiting sends (tests, or list sends) and marks them as started, so a
-- second run never sends one twice.
create or replace function portal_private.email_sends_claim(p_tests boolean)
returns table (id uuid, subject text, body text, test_to text, reply_to text,
               list_name text, segment_id text)
language sql security definer set search_path = '' as $$
  with claimed as (
    update portal_private.email_sends s set status = 'sending', started_at = now()
    where s.status = 'queued' and (s.test_to is not null) = p_tests
    returning s.*
  )
  select c.id, c.subject, c.body, c.test_to, c.reply_to, l.name, l.resend_id
  from claimed c join portal_private.email_lists l on l.key = c.list_key
  order by c.created_at;
$$;

create or replace function portal_private.email_send_finish(p_id uuid, p_resend_id text, p_error text)
returns void
language sql security definer set search_path = '' as $$
  update portal_private.email_sends set
    status = case when p_error is null then 'sent' else 'failed' end,
    resend_id = p_resend_id, error = left(p_error, 500), finished_at = now()
  where id = p_id;
$$;

revoke execute on function portal_private.admin_send_email(text, text, text, boolean) from public, anon;
revoke execute on function portal_private.admin_email_sends() from public, anon;
grant execute on function portal_private.admin_send_email(text, text, text, boolean) to authenticated;
grant execute on function portal_private.admin_email_sends() to authenticated;
revoke execute on function portal_private.email_sends_claim(boolean) from public, anon, authenticated;
revoke execute on function portal_private.email_send_finish(uuid, text, text) from public, anon, authenticated;
grant execute on function portal_private.email_sends_claim(boolean) to service_role;
grant execute on function portal_private.email_send_finish(uuid, text, text) to service_role;

create or replace function portal.admin_send_email(p_list text, p_subject text, p_body text, p_test boolean)
returns uuid
language sql security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_send_email');
  select portal_private.admin_send_email(p_list, p_subject, p_body, p_test);
$$;
create or replace function portal.admin_email_sends()
returns table (id uuid, list_name text, subject text, is_test boolean, status text,
               created_at timestamptz, recipients int, error text, sender text)
language sql stable security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_email_sends');
  select * from portal_private.admin_email_sends();
$$;
revoke execute on function portal.admin_send_email(text, text, text, boolean) from public, anon;
revoke execute on function portal.admin_email_sends() from public, anon;
grant execute on function portal.admin_send_email(text, text, text, boolean) to authenticated;
grant execute on function portal.admin_email_sends() to authenticated;

-- ---------------------------------------------------------------------------
-- /admin → Emails: active lists only, and whether Resend has each one
-- ---------------------------------------------------------------------------
drop function portal.admin_email_lists();
drop function portal_private.admin_email_lists();

create function portal_private.admin_email_lists()
returns table (key text, name text, people int, in_resend int, ready boolean, error text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform portal_private.assert_admin('admin_email_lists');
  return query
    select l.key, l.name,
           (select count(*)::int from portal_private.email_contacts_desired() d where l.key = any (d.lists)),
           (select count(*)::int from portal_private.email_contacts s
            where s.synced_at is not null and l.key = any (s.lists)),
           l.resend_id is not null,
           case when l.resend_id is null then l.error end
    from portal_private.email_lists l
    where l.active
    order by l.position;
end $$;
revoke execute on function portal_private.admin_email_lists() from public, anon;
grant execute on function portal_private.admin_email_lists() to authenticated;

create function portal.admin_email_lists()
returns table (key text, name text, people int, in_resend int, ready boolean, error text)
language sql stable security invoker set search_path = '' as $$
  select portal_private.assert_not_demo('admin_email_lists');
  select * from portal_private.admin_email_lists();
$$;
revoke execute on function portal.admin_email_lists() from public, anon;
grant execute on function portal.admin_email_lists() to authenticated;

-- ---------------------------------------------------------------------------
-- Schedule: every 10 minutes while contacts are out of date, a send is waiting, a list was
-- switched off but still has its segment, or an active list has no segment yet (that one is
-- tried once an hour, not every 10 minutes).
-- ---------------------------------------------------------------------------
create or replace function portal_private.email_sync_due() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from portal_private.email_contacts_pending(1))
      or exists (select 1 from portal_private.email_sends where status = 'queued')
      or exists (select 1 from portal_private.email_lists
                 where (not active and resend_id is not null)
                    or (active and resend_id is null
                        and (failed_at is null or failed_at < now() - interval '1 hour')));
$$;
revoke execute on function portal_private.email_sync_due() from public, anon, authenticated;

do $$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron')
     or not exists (select 1 from pg_extension where extname = 'pg_net') then
    raise notice 'pg_cron/pg_net not installed: skipping the email-lists-sync schedule';
    return;
  end if;
  perform cron.schedule('email-lists-sync', '*/10 * * * *', $job$
    select portal_private.kick_email_sync() where portal_private.email_sync_due()
  $job$);
end $$;
