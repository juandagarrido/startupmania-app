-- Nightly Airtable → portal reconcile: pg_cron calls the airtable-sync edge function (pg_net).
-- Onboards every application, including people who haven't signed in yet (sign-in does its own
-- lookup), and fills blanks later edited in Airtable. Free and in-DB, no external scheduler.
--
-- The URL and the shared secret come from Vault at run time, so neither is in git. Set them once
-- (dashboard SQL editor), using the same secret as the function's SYNC_SECRET:
--   select vault.create_secret('https://nypoyjirtyqrjfhdgbho.supabase.co/functions/v1/airtable-sync', 'airtable_sync_url');
--   select vault.create_secret('<SYNC_SECRET>', 'airtable_sync_secret');
-- Until they exist the job fails harmlessly (see cron.job_run_details).
--
-- 08:17 UTC = 3:17 Chicago (CDT) / 2:17 (CST).
-- Skipped on databases without pg_cron/pg_net (the local test stub).

do $outer$
begin
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron')
     or not exists (select 1 from pg_available_extensions where name = 'pg_net') then
    raise notice 'pg_cron/pg_net not available: skipping the airtable-sync schedule';
    return;
  end if;

  create extension if not exists pg_cron;
  create extension if not exists pg_net with schema extensions;

  perform cron.schedule('airtable-sync-nightly', '17 8 * * *', $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'airtable_sync_url'),
      headers := jsonb_build_object(
        'content-type', 'application/json',
        'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'airtable_sync_secret')),
      body := '{}'::jsonb,
      timeout_milliseconds := 120000)
  $job$);
end
$outer$;
