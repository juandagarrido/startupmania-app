-- Tests for migration 20261214100000_intro_emails_no_cap.sql: no daily cap on intro emails. With
-- more than the old cap (60) already sent in the last 24 hours, and the old setting put back,
-- every waiting intro is still handed out, up to the batch size asked for. Everything rolls back.
begin;

insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000d1102', 'acme@example.com');
insert into auth.users (id, email)
select gen_random_uuid(), 'founder' || g || '@example.com' from generate_series(1, 70) g;
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recNOCAP' || email from portal.people where email::text like 'founder%';

insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000d1201', 'service_business', 'Acme Advisory');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed, published_at)
select '00000000-0000-0000-0000-0000000d1301', id, '00000000-0000-0000-0000-0000000d1201',
       'directory', 'Fractional CFO work', 'Seed startups', 'acme.example', true, now()
from portal.people where email = 'acme@example.com';

insert into portal.matches (person_id, provider_id, categories)
select id, '00000000-0000-0000-0000-0000000d1301', '{finance}' from portal.people where email::text like 'founder%';
update portal.matches set status = 'approved' where provider_id = '00000000-0000-0000-0000-0000000d1301';
update portal.settings set value = 'true'::jsonb where key = 'intro_emails_enabled';

do $$ begin
  assert not exists (select 1 from portal.settings where key = 'intro_emails_daily_cap'), 'cap setting removed';
  assert (select count(*) from portal.introductions) = 70, 'seventy approvals, seventy introductions';
  assert (select count(*) from portal_private.pending_intro_emails(100)) = 70, 'all seventy waiting (old cap: 60)';
  assert (select count(*) from portal_private.pending_intro_emails(25)) = 25, 'a run takes its batch';
  assert (select count(*) from portal_private.pending_intro_emails()) = 25, 'default batch is 25';
end $$;

-- 65 went out today; the rest still go, even with the old setting back.
insert into portal_private.intro_emails (match_id, sent_at, email_id, attempts, last_attempt_at)
select match_id, now(), 'em_' || match_id, 1, now() from portal.introductions order by match_id limit 65;
insert into portal.settings (key, value) values ('intro_emails_daily_cap', '1'::jsonb);
do $$ begin
  assert (select count(*) from portal_private.pending_intro_emails(100)) = 5, 'the last five still go out';
  assert (select count(*) from portal_private.pending_intro_emails(0)) = 0, 'a batch of zero is zero';
end $$;

\echo 'intro_emails_no_cap: all assertions passed'
rollback;
