-- Security advisor (0014 extension_in_public): the schedule migration created pg_net in `public`.
-- pg_net can't be moved with SET SCHEMA, so recreate it in `extensions`. Its functions stay in the
-- `net` schema either way, so the nightly cron job (net.http_post) is unaffected.
-- No-op where pg_net isn't installed (the local test stub) or is already elsewhere.

do $$
begin
  if exists (select 1 from pg_extension e join pg_namespace n on n.oid = e.extnamespace
             where e.extname = 'pg_net' and n.nspname = 'public') then
    drop extension pg_net;
    create extension pg_net with schema extensions;
  end if;
end $$;
