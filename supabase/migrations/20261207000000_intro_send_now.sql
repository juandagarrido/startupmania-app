-- Intro emails go out seconds after a founder approves, instead of on the next 5-minute run.
--
-- When an introduction is created (founder approved), this trigger asks the expo-intro-emails
-- function to run now, through pg_net. Nothing else changes:
-- * The approval never waits on Resend: pg_net only queues the request, and its background worker
--   sends it after the approval commits (a rolled-back approval sends nothing).
-- * Same rules: it only fires when portal_private.pending_intro_emails() would send this intro
--   (switch on, not a sample person, under the daily cap). The function applies them again.
-- * The 5-minute pg_cron job stays as the safety net: if this request fails, the next run sends it.
-- * Two approvals in the same second can run the function twice at once; Resend's per-match
--   Idempotency-Key (intro-<match_id>) stops a second email.
-- * If pg_net or the Vault entries are missing (local tests), the approval still succeeds.

create or replace function portal_private.send_intro_now() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from portal_private.pending_intro_emails(60) q where q.match_id = new.match_id) then
    return new;
  end if;
  begin
    perform net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'expo_intro_emails_url'),
      headers := jsonb_build_object(
        'content-type', 'application/json',
        'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'airtable_sync_secret')),
      body := '{}'::jsonb,
      timeout_milliseconds := 60000);
  exception when others then
    -- Never block an approval over this; the 5-minute job sends it.
    raise warning 'send_intro_now(%): % (%)', new.match_id, sqlerrm, sqlstate;
  end;
  return new;
end $$;
revoke execute on function portal_private.send_intro_now() from public, anon, authenticated;

drop trigger if exists trg_send_intro_now on portal.introductions;
create trigger trg_send_intro_now
after insert on portal.introductions
for each row execute function portal_private.send_intro_now();
