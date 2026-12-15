-- Organizers get an email when a provider submits an Expo listing (Brittany, Dec 15: she needs to
-- know a listing came in so she can make its invoice in Bevy; until now the only signal was the
-- badge on /admin → Listings).
--
-- * A new portal.providers row (first submit; later edits don't count) queues one notice in
--   portal_private.listing_emails. Listings that existed before this migration get none.
-- * One email per listing, addressed to every real organizer (the people the Airtable sync alert
--   goes to: portal_private.sync_alert_recipients()). Copy: listingSubmittedEmail in
--   src/lib/copy.ts.
-- * Sent by the expo-intro-emails function, which already has the Resend key: asked to run right
--   away through pg_net (after the submit commits), with its 5-minute pg_cron job as the safety
--   net. The job now also runs when a notice is waiting. 5 tries, 10 minutes apart.
-- * No switch: it only ever goes to organizers. Not tied to intro_emails_enabled.
-- * Demo world: a sample provider's listing queues nothing (organizers never see demo rows).
-- * A failing pg_net, or missing Vault entries (local tests), never blocks the submit.

create table portal_private.listing_emails (
  provider_id     uuid primary key references portal.providers (id) on delete cascade,
  queued_at       timestamptz not null default now(),
  sent_at         timestamptz,
  email_id        text,                    -- Resend message id
  attempts        int not null default 0,
  last_error      text,
  last_attempt_at timestamptz
);
revoke all on portal_private.listing_emails from public, anon, authenticated;
grant select, insert, update on portal_private.listing_emails to service_role;

-- Notices waiting to go out, with everything the email shows.
create or replace function portal_private.pending_listing_emails(max_rows int default 10)
returns table (
  provider_id        uuid,
  recipients         text[],   -- every real organizer
  business_name      text,
  contact_first_name text,
  contact_last_name  text,
  contact_email      text,
  level              text,     -- directory | matching
  category_labels    text[],
  what_we_do         text,
  who_we_serve       text,
  link_url           text,
  consultation       text,     -- null: none offered; '' when offered without details
  proof_points       text,
  submitted_at       timestamptz
)
language sql stable security definer set search_path = '' as $$
  select pr.id, r.emails, o.name, pe.first_name, pe.last_name, pe.email::text, pr.level::text,
         array(select sc.label from portal.provider_categories pc
               join portal.support_categories sc on sc.slug = pc.category
               where pc.provider_id = pr.id order by sc.sort, sc.slug),
         pr.what_we_do, pr.who_we_serve, pr.link_url,
         case when pr.offers_free_consultation then coalesce(pr.consultation_details, '') end,
         pr.proof_points, pr.created_at
  from portal_private.listing_emails e
  join portal.providers pr on pr.id = e.provider_id
  join portal.people pe on pe.id = pr.person_id
  join portal.organizations o on o.id = pr.org_id
  cross join lateral (
    select array(select s.email from portal_private.sync_alert_recipients() s order by s.email) as emails
  ) r
  where not pe.is_demo
    and cardinality(r.emails) > 0
    and e.sent_at is null
    and e.attempts < 5
    and (e.last_attempt_at is null or e.last_attempt_at < now() - interval '10 minutes')
  order by e.queued_at
  limit greatest(0, max_rows);
$$;
revoke execute on function portal_private.pending_listing_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_listing_emails(int) to service_role;

-- The edge function reports each attempt: an email id on success, an error otherwise.
create or replace function portal_private.record_listing_email(p_provider uuid, p_email_id text, p_error text)
returns void
language sql security definer set search_path = '' as $$
  update portal_private.listing_emails e set
    sent_at = coalesce(e.sent_at, case when p_email_id is not null then now() end),
    email_id = coalesce(e.email_id, p_email_id),
    attempts = e.attempts + 1,
    last_error = case when p_email_id is null then left(p_error, 500) end,
    last_attempt_at = now()
  where e.provider_id = p_provider;
$$;
revoke execute on function portal_private.record_listing_email(uuid, text, text) from public, anon, authenticated;
grant execute on function portal_private.record_listing_email(uuid, text, text) to service_role;

-- A new listing: queue its notice and ask the function to run now.
create or replace function portal_private.queue_listing_email() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select is_demo from portal.people where id = new.person_id) then
    return new;
  end if;
  insert into portal_private.listing_emails (provider_id) values (new.id) on conflict do nothing;
  begin
    perform net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'expo_intro_emails_url'),
      headers := jsonb_build_object(
        'content-type', 'application/json',
        'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'airtable_sync_secret')),
      body := '{}'::jsonb,
      timeout_milliseconds := 60000);
  exception when others then
    -- Never block a submit over this; the 5-minute job sends it.
    raise warning 'queue_listing_email(%): % (%)', new.id, sqlerrm, sqlstate;
  end;
  return new;
end $$;
revoke execute on function portal_private.queue_listing_email() from public, anon, authenticated;

drop trigger if exists trg_queue_listing_email on portal.providers;
create trigger trg_queue_listing_email
after insert on portal.providers
for each row execute function portal_private.queue_listing_email();

-- The 5-minute job (same name, so this replaces it) also runs while a listing notice is waiting.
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
      and (exists (select 1 from portal_private.pending_intro_emails(1))
           or exists (select 1 from portal_private.pending_listing_emails(1)))
  $job$);
end
$outer$;
