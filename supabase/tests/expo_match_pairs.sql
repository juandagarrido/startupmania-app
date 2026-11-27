-- Tests for migration 20261127000000_expo_match_pairs.sql: one match per founder–provider pair,
-- shared categories collected on it, no second introduction. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000a9101', 'founder@example.com'),
  ('00000000-0000-0000-0000-0000000a9102', 'acme@example.com');
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recPAIRS00000001' from portal.people where email = 'founder@example.com';
insert into portal.person_categories (person_id, category)
select id, c from portal.people, unnest('{finance,gtm,legal}'::text[]) c where email = 'founder@example.com';
insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000a9201', 'service_business', 'Acme Advisory');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000a9301', id, '00000000-0000-0000-0000-0000000a9201', 'directory',
       'CFO work', 'Seed startups', 'https://acme.example', now(), true
from portal.people where email = 'acme@example.com';
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-0000000a9301', 'finance'),
  ('00000000-0000-0000-0000-0000000a9301', 'gtm');

do $$ begin
  assert (select count(*) from portal.matches) = 0, 'directory level: no matches';
end $$;

-- Going live at matching level: both shared categories land on one match.
update portal.providers set level = 'matching' where id = '00000000-0000-0000-0000-0000000a9301';
do $$ begin
  assert (select count(*) from portal.matches) = 1, 'one match for the pair';
  assert (select categories from portal.matches) = '{finance,gtm}', 'both shared categories on it';
end $$;

-- Approve it, then share another category: it joins the match, no second introduction.
update portal.matches set status = 'approved';
insert into portal.provider_categories values ('00000000-0000-0000-0000-0000000a9301', 'legal');
do $$ begin
  assert (select count(*) from portal.matches) = 1
     and (select categories from portal.matches) = '{finance,gtm,legal}', 'legal joined the approved match';
  assert (select count(*) from portal.introductions) = 1, 'still one introduction';
  assert (select status = 'approved' from portal.matches), 'still approved';
end $$;

-- The pair is unique; the helper is internal.
do $$ begin
  begin
    insert into portal.matches (person_id, provider_id, categories)
    select person_id, provider_id, '{hiring}' from portal.matches;
    assert false, 'second match for the same pair';
  exception when unique_violation then null;
  end;
  begin
    insert into portal.matches (person_id, provider_id, categories)
    select id, '00000000-0000-0000-0000-0000000a9301', '{}' from portal.people where email = 'acme@example.com';
    assert false, 'match with no categories';
  exception when check_violation then null;
  end;
  assert not has_function_privilege('authenticated', 'portal_private.add_matches(uuid,uuid,text)', 'execute'),
         'add_matches not callable by API roles';
end $$;

\echo 'expo_match_pairs: all assertions passed'
rollback;
