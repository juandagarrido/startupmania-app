-- Tests for migration 20261029000000_pg_net_extensions_schema.sql. Trivially true where pg_net
-- isn't installed (the local stub); on the hosted project it checks the advisor fix held.

do $$
begin
  assert not exists (select 1 from pg_extension e join pg_namespace n on n.oid = e.extnamespace
                     where e.extname = 'pg_net' and n.nspname = 'public'), 'pg_net still in public';
end $$;

\echo pg_net_extensions_schema: all assertions passed
