-- Tests for portal_private.sync_applicant() and pending_onboarding_emails()
-- (migration 20261028000000_airtable_applicant_sync.sql). Everything rolls back.

begin;

-- A published matching-level provider in "legal", to check the opt-in gate on matching.
insert into portal.people (id, email) values ('00000000-0000-0000-0000-0000000000a1', 'lawyer@example.com');
insert into portal.organizations (id, kind, name) values ('00000000-0000-0000-0000-0000000000b1', 'service_business', 'Law Co');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
values ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1',
        '00000000-0000-0000-0000-0000000000b1', 'matching', 'law', 'startups', 'https://law.example', now(), true);
insert into portal.provider_categories (provider_id, category) values ('00000000-0000-0000-0000-0000000000c1', 'legal');

-- 1. New applicant with consent: person, org, membership, entitlement, categories, matches.
create temp table r as select portal_private.sync_applicant($j${
  "id": "recAAAAAAAAAAAAA1", "createdTime": "2026-10-27T16:03:40.000Z",
  "fields": {
    "fldm8rCP9nxrArM9w": " Ada ", "fldKIeBxDFUK5Nu1T": "Lovelace",
    "fldl4hLg3TTkDHTcv": "Ada@Example.com",
    "fldqfJCvfloLTnLzq": "+1 (USA/Canada)", "fldeyqzPbv5eiaTTo": "3125550100",
    "fldIJMICTxvwc9NWS": "https://linkedin.com/in/ada",
    "fldawhtwvqzetl0H4": "Engines Inc", "fldbhp82TmEDwMAXW": "Founder/Co-founder/CEO",
    "fldKth432mIj9GXAC": "https://engines.example", "fld4HLkZ1GNeCNrBq": "Seed",
    "fldjjx3atcBH1T9q5": ["AI", "B2B SaaS"], "fldCijCmQR0qscHjV": "Agriculture",
    "fldDoGZMlAFjHmW46": "We build engines", "fldr4ktROEq4KKh3Y": "Analytical",
    "fldWC8PdcjHdUPKcB": ["Legal", "Hiring / Talent", "Astrology"],
    "fldsx9NbWMgcSRLfP": true
  }}$j$::jsonb) as res;

do $$
declare res jsonb := (select res from r); p portal.people; o portal.organizations;
begin
  assert res ->> 'status' = 'created', 'new: created ' || res::text;
  assert res -> 'unknown_categories' = '["Astrology"]', 'new: unknown label reported';
  select * into p from portal.people where airtable_record_id = 'recAAAAAAAAAAAAA1';
  assert p.email = 'ada@example.com' and p.first_name = 'Ada' and p.last_name = 'Lovelace', 'new: person';
  assert p.phone = '+1 3125550100', 'new: phone with country code, got ' || coalesce(p.phone, 'null');
  assert p.expo_opt_in, 'new: consent → opt in';
  select * into o from portal.organizations where airtable_record_id = 'recAAAAAAAAAAAAA1';
  assert o.kind = 'startup' and o.name = 'Engines Inc' and o.stage = 'Seed', 'new: org';
  assert o.sectors = '{AI,"B2B SaaS",Agriculture}', 'new: sectors incl. other';
  assert o.description = 'We build engines' and o.differentiation = 'Analytical', 'new: INPUT-01/02';
  assert exists (select 1 from portal.memberships where person_id = p.id and org_id = o.id
                 and is_primary and title = 'Founder/Co-founder/CEO'), 'new: membership';
  assert (select count(*) from portal.entitlements where person_id = p.id and role = 'applicant'
          and source = 'airtable' and source_ref = 'recAAAAAAAAAAAAA1') = 1, 'new: entitlement';
  assert (select array_agg(category order by category) from portal.person_categories where person_id = p.id)
         = '{hiring,legal}', 'new: categories';
  assert (select count(*) from portal.matches where person_id = p.id) = 1, 'new: matched the legal provider';
  assert (select count(*) from portal.audit_log where person_id = p.id and action = 'airtable_sync.onboarded') = 1, 'new: audited';
end $$;

-- 2. Re-run after the founder edited things in the portal: idempotent, portal values win,
--    removed categories stay removed, Airtable fills only blanks.
update portal.people set first_name = 'Augusta', expo_opt_in = false where airtable_record_id = 'recAAAAAAAAAAAAA1';
update portal.people set linkedin_url = null where airtable_record_id = 'recAAAAAAAAAAAAA1';
delete from portal.person_categories where category = 'hiring';
update portal.organizations set name = 'Engines Ltd', website_url = null where airtable_record_id = 'recAAAAAAAAAAAAA1';

do $$
declare res jsonb; p portal.people; o portal.organizations;
begin
  res := portal_private.sync_applicant($j${"id": "recAAAAAAAAAAAAA1", "fields": {
    "fldm8rCP9nxrArM9w": "Ada", "fldl4hLg3TTkDHTcv": "ada@example.com",
    "fldIJMICTxvwc9NWS": "https://linkedin.com/in/ada2", "fldawhtwvqzetl0H4": "Engines Inc",
    "fldKth432mIj9GXAC": "https://engines.example", "fldWC8PdcjHdUPKcB": ["Legal", "Hiring / Talent"],
    "fldsx9NbWMgcSRLfP": true}}$j$::jsonb);
  assert res ->> 'status' = 'updated', 'rerun: updated';
  select * into p from portal.people where airtable_record_id = 'recAAAAAAAAAAAAA1';
  assert p.first_name = 'Augusta', 'rerun: portal name kept';
  assert p.linkedin_url = 'https://linkedin.com/in/ada2', 'rerun: blank filled';
  assert not p.expo_opt_in, 'rerun: opt-out kept';
  assert (select array_agg(category) from portal.person_categories where person_id = p.id) = '{legal}', 'rerun: categories untouched';
  select * into o from portal.organizations where airtable_record_id = 'recAAAAAAAAAAAAA1';
  assert o.name = 'Engines Ltd' and o.website_url = 'https://engines.example', 'rerun: org name kept, blank filled';
  assert (select count(*) from portal.people) = 2 and (select count(*) from portal.organizations) = 2, 'rerun: no new rows';
  assert (select count(*) from portal.entitlements) = 1, 'rerun: no new entitlement';
  assert (select count(*) from portal.audit_log where action = 'airtable_sync.onboarded') = 1, 'rerun: not re-audited';
end $$;

-- 3. No consent (or an application from before the checkbox existed): onboarded, not matched.
do $$
declare res jsonb; pid uuid;
begin
  res := portal_private.sync_applicant($j${"id": "recBBBBBBBBBBBBB2", "fields": {
    "fldl4hLg3TTkDHTcv": "grace@example.com", "fldawhtwvqzetl0H4": "Cobol Co",
    "fldWC8PdcjHdUPKcB": ["Legal"]}}$j$::jsonb);
  pid := (res ->> 'person_id')::uuid;
  assert res ->> 'status' = 'created', 'no consent: created';
  assert not (select expo_opt_in from portal.people where id = pid), 'no consent: opted out';
  assert exists (select 1 from portal.person_categories where person_id = pid and category = 'legal'), 'no consent: categories kept';
  assert not exists (select 1 from portal.matches where person_id = pid), 'no consent: no matches';
  assert (select phone from portal.people where id = pid) is null, 'no consent: no phone';
end $$;

-- 4. Person who already exists (signed in first, or a provider) gets attached, not duplicated.
--    Same founder applying with a second startup: same person, second org, second entitlement,
--    opt-in from the first application kept.
insert into portal.people (id, email, auth_user_id) values ('00000000-0000-0000-0000-0000000000a4', 'linus@example.com', null);
do $$
declare res jsonb;
begin
  res := portal_private.sync_applicant($j${"id": "recCCCCCCCCCCCCC3", "fields": {
    "fldl4hLg3TTkDHTcv": "LINUS@example.com", "fldm8rCP9nxrArM9w": "Linus",
    "fldawhtwvqzetl0H4": "Kernel Co", "fldsx9NbWMgcSRLfP": true}}$j$::jsonb);
  assert (res ->> 'person_id')::uuid = '00000000-0000-0000-0000-0000000000a4', 'existing: same person';
  assert (select airtable_record_id from portal.people where id = '00000000-0000-0000-0000-0000000000a4') = 'recCCCCCCCCCCCCC3', 'existing: record linked';
  assert (select first_name from portal.people where id = '00000000-0000-0000-0000-0000000000a4') = 'Linus', 'existing: blank filled';

  res := portal_private.sync_applicant($j${"id": "recDDDDDDDDDDDDD4", "fields": {
    "fldl4hLg3TTkDHTcv": "linus@example.com", "fldawhtwvqzetl0H4": "Git Co",
    "fldWC8PdcjHdUPKcB": ["Operations"]}}$j$::jsonb);
  assert res ->> 'status' = 'created', 'second app: created';
  assert (res ->> 'person_id')::uuid = '00000000-0000-0000-0000-0000000000a4', 'second app: same person';
  assert (select airtable_record_id from portal.people where id = '00000000-0000-0000-0000-0000000000a4') = 'recCCCCCCCCCCCCC3', 'second app: first record kept';
  assert (select count(*) from portal.memberships where person_id = '00000000-0000-0000-0000-0000000000a4') = 2, 'second app: two orgs';
  assert (select count(*) from portal.entitlements where person_id = '00000000-0000-0000-0000-0000000000a4') = 2, 'second app: two entitlements';
  assert (select expo_opt_in from portal.people where id = '00000000-0000-0000-0000-0000000000a4'), 'second app: first consent kept';
  assert exists (select 1 from portal.person_categories where person_id = '00000000-0000-0000-0000-0000000000a4' and category = 'operations'), 'second app: categories added';
end $$;

-- 5. Revoked stays revoked; email changed in Airtable doesn't rewrite the person's email.
update portal.entitlements set revoked_at = now() where source_ref = 'recBBBBBBBBBBBBB2';
do $$
declare res jsonb;
begin
  res := portal_private.sync_applicant($j${"id": "recBBBBBBBBBBBBB2", "fields": {
    "fldl4hLg3TTkDHTcv": "grace.new@example.com"}}$j$::jsonb);
  assert res ->> 'status' = 'updated', 'revoked: not re-created';
  assert (select revoked_at from portal.entitlements where source_ref = 'recBBBBBBBBBBBBB2') is not null, 'revoked: still revoked';
  assert (select email from portal.people where airtable_record_id = 'recBBBBBBBBBBBBB2') = 'grace@example.com', 'email: not rewritten';
end $$;

-- 6. Bad input.
do $$
begin
  assert portal_private.sync_applicant('{"id": "recEEEEEEEEEEEEE5", "fields": {}}') ->> 'status' = 'skipped', 'no email: skipped';
  begin
    perform portal_private.sync_applicant('{"id": "nope", "fields": {}}');
    assert false, 'bad id: should raise';
  exception when raise_exception then null;
  end;
end $$;

-- 7. Onboarding emails: nothing while the switch is off; then each active applicant once.
do $$
begin
  assert (select count(*) from portal_private.pending_onboarding_emails()) = 0, 'emails: off by default';
  update portal.settings set value = 'true' where key = 'onboarding_emails_enabled';
  -- Ada + Linus; Grace's entitlement is revoked, the lawyer isn't an applicant.
  assert (select array_agg(lower(email) order by lower(email)) from portal_private.pending_onboarding_emails())
         = '{ada@example.com,linus@example.com}', 'emails: pending applicants';
  insert into portal_private.onboarding_emails (person_id)
  select person_id from portal_private.pending_onboarding_emails() where lower(email) = 'ada@example.com';
  assert (select array_agg(email) from portal_private.pending_onboarding_emails()) = '{linus@example.com}', 'emails: sent once';
  assert (select count(*) from portal_private.pending_onboarding_emails(0)) = 0, 'emails: limit';
  -- Linus signs in before the email goes out: no "your portal is ready" email.
  insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000d4', 'linus@example.com');
  assert (select count(*) from portal_private.pending_onboarding_emails()) = 0, 'emails: signed-in skipped';
end $$;

-- 7b. Sign-in lookup throttle.
do $$
begin
  assert not portal_private.claim_airtable_lookup('ADA@example.com'), 'lookup: known applicant → no call';
  assert not portal_private.claim_airtable_lookup('Grace@example.com'), 'lookup: revoked applicant → no call';
  assert not portal_private.claim_airtable_lookup(' '), 'lookup: blank → no call';
  assert portal_private.claim_airtable_lookup('stranger@example.com'), 'lookup: unknown → call';
  assert not portal_private.claim_airtable_lookup('Stranger@Example.com'), 'lookup: again within a minute → no call';
  update portal_private.airtable_lookups set looked_up_at = now() - interval '2 minutes';
  assert portal_private.claim_airtable_lookup('stranger@example.com'), 'lookup: after a minute → call';
end $$;

-- 8. Not callable by signed-in users or anon.
do $$
begin
  assert not has_function_privilege('authenticated', 'portal_private.sync_applicant(jsonb)', 'execute'), 'grant: authenticated';
  assert not has_function_privilege('anon', 'portal_private.sync_applicant(jsonb)', 'execute'), 'grant: anon';
  assert not has_function_privilege('authenticated', 'portal_private.pending_onboarding_emails(int)', 'execute'), 'grant: emails';
  assert not has_table_privilege('authenticated', 'portal_private.onboarding_emails', 'select'), 'grant: table';
  assert not has_function_privilege('authenticated', 'portal_private.claim_airtable_lookup(text)', 'execute'), 'grant: lookup';
end $$;

\echo airtable_sync: all assertions passed
rollback;
