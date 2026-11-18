-- Tests for migration 20261118000000_expo_match_inbox.sql: the founder inbox read
-- (portal.my_matches), what stays visible after unpublishing / closing, and no decisions after
-- the match flow closes. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a6101', 'founder@example.com'),   -- applicant, opted in
  ('00000000-0000-0000-0000-0000000a6102', 'second@example.com'),    -- another applicant
  ('00000000-0000-0000-0000-0000000a6103', 'ledger@example.com'),    -- provider A
  ('00000000-0000-0000-0000-0000000a6104', 'growth@example.com');    -- provider B

insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recINBOX' || id from portal.people
where email in ('founder@example.com', 'second@example.com');
insert into portal.person_categories (person_id, category)
select id, c from portal.people, unnest('{finance,legal,gtm,hiring}'::text[]) c where email = 'founder@example.com';
insert into portal.person_categories (person_id, category)
select id, 'finance' from portal.people where email = 'second@example.com';

insert into portal.organizations (id, kind, name, website_url) values
  ('00000000-0000-0000-0000-0000000a6201', 'service_business', 'Ledger LLP', 'https://ledger.example'),
  ('00000000-0000-0000-0000-0000000a6202', 'service_business', 'Growth Co', null);
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url,
                              offers_free_consultation, consultation_details, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000a6301', id, '00000000-0000-0000-0000-0000000a6201', 'matching',
       'Books and taxes', 'Seed startups', 'https://ledger.example/startups', true, '30 min call', now(), true
from portal.people where email = 'ledger@example.com';
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000a6302', id, '00000000-0000-0000-0000-0000000a6202', 'matching',
       'Go-to-market', 'B2B SaaS', 'https://growth.example', now(), true
from portal.people where email = 'growth@example.com';
-- Matching triggers create: founder × (A finance, A legal, B gtm), second × A finance.
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-0000000a6301', 'finance'),
  ('00000000-0000-0000-0000-0000000a6301', 'legal'),
  ('00000000-0000-0000-0000-0000000a6302', 'gtm');

set local role authenticated;

-- ---------------------------------------------------------------------------
-- The founder's inbox
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6101';
do $$
declare r record;
begin
  assert (select count(*) from portal.my_matches()) = 3, 'founder sees their three matches';
  assert (select bool_and(status = 'pending' and provider_listed) from portal.my_matches()), 'all pending, listed';
  select * into r from portal.my_matches() where category = 'finance';
  assert r.business_name = 'Ledger LLP' and r.what_we_do = 'Books and taxes'
     and r.who_we_serve = 'Seed startups' and r.link_url = 'https://ledger.example/startups'
     and r.website_url = 'https://ledger.example' and r.offers_free_consultation
     and r.consultation_details = '30 min call',
     'inbox row carries the provider details: ' || row_to_json(r)::text;

  -- Decide through the existing column grant; step 5's triggers do the rest.
  update portal.matches set status = 'approved' where category = 'finance';
  update portal.matches set status = 'declined' where category = 'legal';
  assert (select array_agg(status::text || ':' || category) from portal.my_matches())
         = '{pending:gtm,approved:finance,declined:legal}', 'pending first, then introduced, then declined';
  assert (select decided_at is not null from portal.my_matches() where category = 'finance'), 'decided_at returned';
end $$;

-- Someone else's inbox is theirs alone.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6102';
do $$ begin
  assert (select array_agg(category) from portal.my_matches()) = '{finance}', 'second founder sees only their match';
end $$;
-- A provider has no founder matches of its own.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6103';
do $$ begin
  assert (select count(*) from portal.my_matches()) = 0, 'provider: empty inbox';
end $$;

-- ---------------------------------------------------------------------------
-- Provider unpublished: the introduction stays, the rest goes
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claim.sub = '';
do $$ begin perform portal_private.set_provider_published('00000000-0000-0000-0000-0000000a6301', false); end $$;
insert into portal.matches (person_id, provider_id, category)
select id, '00000000-0000-0000-0000-0000000a6301', 'hiring' from portal.people where email = 'founder@example.com';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6101';
do $$ begin
  assert not exists (select 1 from portal.providers where id = '00000000-0000-0000-0000-0000000a6301'),
         'directory no longer shows provider A (why the inbox needs its own read)';
  assert (select array_agg(status::text || ':' || category) from portal.my_matches())
         = '{pending:gtm,approved:finance}', 'unlisted provider: introduction kept, pending + declined hidden';
  assert (select business_name = 'Ledger LLP' and not provider_listed from portal.my_matches()
          where category = 'finance'), 'introduction keeps the provider name, flagged unlisted';
end $$;

-- ---------------------------------------------------------------------------
-- Match flow closed: introductions only, no decisions
-- ---------------------------------------------------------------------------
reset role;
update portal.settings set value = to_jsonb(now() - interval '1 day') where key = 'expo_match_close_at';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6101';
do $$ begin
  assert (select count(*) from portal.providers) = 0, 'directory closed';
  assert (select array_agg(category) from portal.my_matches()) = '{finance}', 'closed: only the introduction';
  begin
    update portal.matches set status = 'approved' where category = 'gtm';
    assert false, 'approved after the match flow closed';
  exception when object_not_in_prerequisite_state then null;
  end;
  begin
    update portal.matches set status = 'declined' where category = 'gtm';
    assert false, 'declined after the match flow closed';
  exception when object_not_in_prerequisite_state then null;
  end;
  begin
    update portal.matches set status = 'declined' where category = 'finance';
    assert false, 'undid an approval';
  exception when insufficient_privilege then null;  -- still "approvals are final" first
  end;
end $$;

-- Organizers (SQL editor: no auth.uid()) can still change a match after close.
reset role;
set local request.jwt.claim.sub = '';
update portal.matches set status = 'declined'
where category = 'gtm' and person_id = (select id from portal.people where email = 'founder@example.com');
do $$ begin
  assert (select status = 'declined' and decided_at is not null from portal.matches
          where category = 'gtm' and person_id = (select id from portal.people where email = 'founder@example.com')),
         'SQL editor can still decide after close';

  assert not has_function_privilege('anon', 'portal.my_matches()', 'execute')
     and not has_function_privilege('anon', 'portal_private.my_matches()', 'execute'),
     'inbox needs a login';
  assert (select not prosecdef from pg_proc where oid = 'portal.my_matches()'::regprocedure),
         'the exposed wrapper is security invoker';
end $$;

\echo 'expo_match_inbox: all assertions passed'
rollback;
