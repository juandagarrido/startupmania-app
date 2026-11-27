-- Tests for migration 20261118000000_expo_match_inbox.sql: the founder inbox read
-- (portal.my_matches), what stays visible after unpublishing / closing, and no decisions after
-- the match flow closes. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a6101', 'founder@example.com'),   -- applicant, opted in
  ('00000000-0000-0000-0000-0000000a6102', 'second@example.com'),    -- another applicant
  ('00000000-0000-0000-0000-0000000a6103', 'ledger@example.com'),    -- provider A
  ('00000000-0000-0000-0000-0000000a6104', 'growth@example.com'),    -- provider B
  ('00000000-0000-0000-0000-0000000a6105', 'hire@example.com');      -- provider C

insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recINBOX' || id from portal.people
where email in ('founder@example.com', 'second@example.com');
insert into portal.person_categories (person_id, category)
select id, c from portal.people, unnest('{finance,legal,gtm,hiring}'::text[]) c where email = 'founder@example.com';
insert into portal.person_categories (person_id, category)
select id, 'finance' from portal.people where email = 'second@example.com';

insert into portal.organizations (id, kind, name, website_url) values
  ('00000000-0000-0000-0000-0000000a6201', 'service_business', 'Ledger LLP', 'https://ledger.example'),
  ('00000000-0000-0000-0000-0000000a6202', 'service_business', 'Growth Co', null),
  ('00000000-0000-0000-0000-0000000a6203', 'service_business', 'Hire Co', null);
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url,
                              offers_free_consultation, consultation_details, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000a6301', id, '00000000-0000-0000-0000-0000000a6201', 'matching',
       'Books and taxes', 'Seed startups', 'https://ledger.example/startups', true, '30 min call', now(), true
from portal.people where email = 'ledger@example.com';
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000a6302', id, '00000000-0000-0000-0000-0000000a6202', 'matching',
       'Go-to-market', 'B2B SaaS', 'https://growth.example', now(), true
from portal.people where email = 'growth@example.com';
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000a6303', id, '00000000-0000-0000-0000-0000000a6203', 'matching',
       'Recruiting', 'Seed startups', 'https://hire.example', now(), true
from portal.people where email = 'hire@example.com';
-- Matching triggers create one match per pair: founder × A {finance, legal}, founder × B {gtm},
-- founder × C {hiring}, second × A {finance}.
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-0000000a6301', 'finance'),
  ('00000000-0000-0000-0000-0000000a6301', 'legal'),
  ('00000000-0000-0000-0000-0000000a6302', 'gtm'),
  ('00000000-0000-0000-0000-0000000a6303', 'hiring');

set local role authenticated;

-- ---------------------------------------------------------------------------
-- The founder's inbox
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6101';
do $$
declare r record;
begin
  assert (select count(*) from portal.my_matches()) = 3, 'founder sees one match per provider';
  assert (select bool_and(status = 'pending' and provider_listed) from portal.my_matches()), 'all pending, listed';
  assert (select array_agg(business_name) from portal.my_matches()) = '{Ledger LLP,Growth Co,Hire Co}',
         'most shared categories first, then by name';
  select * into r from portal.my_matches() where business_name = 'Ledger LLP';
  assert r.categories = '{finance,legal}' and r.what_we_do = 'Books and taxes'
     and r.who_we_serve = 'Seed startups' and r.link_url = 'https://ledger.example/startups'
     and r.website_url = 'https://ledger.example' and r.offers_free_consultation
     and r.consultation_details = '30 min call',
     'inbox row carries the shared categories and provider details: ' || row_to_json(r)::text;

  -- Decide through the existing column grant; step 5's triggers do the rest.
  update portal.matches set status = 'approved' where provider_id = '00000000-0000-0000-0000-0000000a6301';
  update portal.matches set status = 'declined' where provider_id = '00000000-0000-0000-0000-0000000a6303';
  assert (select array_agg(status::text || ':' || business_name) from portal.my_matches())
         = '{pending:Growth Co,approved:Ledger LLP,declined:Hire Co}', 'pending first, then introduced, then declined';
  assert (select decided_at is not null from portal.my_matches() where business_name = 'Ledger LLP'), 'decided_at returned';
end $$;

-- Someone else's inbox is theirs alone.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6102';
do $$ begin
  assert (select array_agg(business_name || ':' || array_to_string(categories, ',')) from portal.my_matches())
         = '{Ledger LLP:finance}', 'second founder sees only their match';
end $$;
-- A provider has no founder matches of its own.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6103';
do $$ begin
  assert (select count(*) from portal.my_matches()) = 0, 'provider: empty inbox';
end $$;

-- ---------------------------------------------------------------------------
-- Providers unpublished: the introduction stays, the rest goes
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  perform portal_private.set_provider_published('00000000-0000-0000-0000-0000000a6301', false);
  perform portal_private.set_provider_published('00000000-0000-0000-0000-0000000a6303', false);
end $$;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6101';
do $$ begin
  assert not exists (select 1 from portal.providers where id = '00000000-0000-0000-0000-0000000a6301'),
         'directory no longer shows provider A (why the inbox needs its own read)';
  assert (select array_agg(status::text || ':' || business_name) from portal.my_matches())
         = '{pending:Growth Co,approved:Ledger LLP}', 'unlisted providers: introduction kept, declined hidden';
  assert (select not provider_listed from portal.my_matches() where business_name = 'Ledger LLP'),
         'introduction keeps the provider name, flagged unlisted';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a6102';
do $$ begin
  assert (select count(*) from portal.my_matches()) = 0, 'unlisted provider: pending match hidden';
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
  assert (select array_agg(business_name) from portal.my_matches()) = '{Ledger LLP}', 'closed: only the introduction';
  begin
    update portal.matches set status = 'approved' where provider_id = '00000000-0000-0000-0000-0000000a6302';
    assert false, 'approved after the match flow closed';
  exception when object_not_in_prerequisite_state then null;
  end;
  begin
    update portal.matches set status = 'declined' where provider_id = '00000000-0000-0000-0000-0000000a6302';
    assert false, 'declined after the match flow closed';
  exception when object_not_in_prerequisite_state then null;
  end;
  begin
    update portal.matches set status = 'declined' where provider_id = '00000000-0000-0000-0000-0000000a6301';
    assert false, 'undid an approval';
  exception when insufficient_privilege then null;  -- still "approvals are final" first
  end;
end $$;

-- Organizers (SQL editor: no auth.uid()) can still change a match after close.
reset role;
set local request.jwt.claim.sub = '';
update portal.matches set status = 'declined'
where provider_id = '00000000-0000-0000-0000-0000000a6302'
  and person_id = (select id from portal.people where email = 'founder@example.com');
do $$ begin
  assert (select status = 'declined' and decided_at is not null from portal.matches
          where provider_id = '00000000-0000-0000-0000-0000000a6302'
            and person_id = (select id from portal.people where email = 'founder@example.com')),
         'SQL editor can still decide after close';

  assert not has_function_privilege('anon', 'portal.my_matches()', 'execute')
     and not has_function_privilege('anon', 'portal_private.my_matches()', 'execute'),
     'inbox needs a login';
  assert (select not prosecdef from pg_proc where oid = 'portal.my_matches()'::regprocedure),
         'the exposed wrapper is security invoker';
end $$;

\echo 'expo_match_inbox: all assertions passed'
rollback;
