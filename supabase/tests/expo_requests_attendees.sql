-- Tests for migration 20261212000000_expo_requests_attendees.sql: "about you", attendees matching,
-- intro requests from the directory, and the richer intro email queue. Everything rolls back.
begin;

update portal.settings set value = 'true'::jsonb where key = 'intro_emails_enabled';

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000b7101', 'attendee@example.com'),   -- attendee, will name a startup
  ('00000000-0000-0000-0000-0000000b7102', 'founder@example.com'),    -- applicant, Airtable startup
  ('00000000-0000-0000-0000-0000000b7103', 'explorer@example.com'),   -- attendee, exploring an idea
  ('00000000-0000-0000-0000-0000000b7104', 'guest@example.com'),      -- guest
  ('00000000-0000-0000-0000-0000000b7105', 'matchy@example.com'),     -- provider, matching level
  ('00000000-0000-0000-0000-0000000b7106', 'listed@example.com');     -- provider, directory level

insert into portal.entitlements (person_id, role, source, source_ref)
select id, r::portal.role, 'bevy', 'REQ' || email
from portal.people, (values ('attendee@example.com', 'attendee'), ('explorer@example.com', 'attendee'),
                            ('guest@example.com', 'guest')) v(e, r)
where email = v.e;
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recREQ1' from portal.people where email = 'founder@example.com';

insert into portal.organizations (id, kind, name, website_url, description, airtable_record_id) values
  ('00000000-0000-0000-0000-0000000b7201', 'startup', 'Rocket Inc', 'https://rocket.example',
   'Rockets   for small teams. We also do a lot of other things.', 'recREQ1');
insert into portal.memberships (person_id, org_id, is_primary)
select id, '00000000-0000-0000-0000-0000000b7201', true from portal.people where email = 'founder@example.com';
insert into portal.person_categories (person_id, category)
select id, 'finance' from portal.people where email = 'founder@example.com';

insert into portal.organizations (id, kind, name) values
  ('00000000-0000-0000-0000-0000000b7202', 'service_business', 'Matchy LLC'),
  ('00000000-0000-0000-0000-0000000b7203', 'service_business', 'Listed Co');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000b7301', id, '00000000-0000-0000-0000-0000000b7202', 'matching',
       'Money', 'Founders', 'https://matchy.example', now(), true
from portal.people where email = 'matchy@example.com';
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select '00000000-0000-0000-0000-0000000b7302', id, '00000000-0000-0000-0000-0000000b7203', 'directory',
       'Law', 'Founders', 'https://listed.example', now(), true
from portal.people where email = 'listed@example.com';
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-0000000b7301', 'finance'),
  ('00000000-0000-0000-0000-0000000b7301', 'legal'),
  ('00000000-0000-0000-0000-0000000b7302', 'finance');

set local role authenticated;

-- ---------------------------------------------------------------------------
-- Attendees pick categories; they match once they've answered "about you"
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$
declare v_me uuid := portal_private.current_person_id();
begin
  insert into portal.person_categories (person_id, category) values (v_me, 'finance');
  assert not exists (select 1 from portal.matches where person_id = v_me), 'no matches before about-you';

  begin
    perform portal.save_about_me('Acme', '   ', null);
    assert false, 'saved without a one-liner';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform portal.save_about_me('Acme', repeat('x', 201), null);
    assert false, 'saved a 201-character one-liner';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform portal.save_about_me('Acme', 'Fine', 'not a link');
    assert false, 'saved a link that is not a web address';
  exception when invalid_parameter_value then null;
  end;

  perform portal.save_about_me('  Acme ', 'Payroll   for bakeries', 'linkedin.com/in/attendee');
  assert (select one_liner = 'Payroll for bakeries' and not exploring_idea
                 and linkedin_url = 'https://linkedin.com/in/attendee'
          from portal.people where id = v_me), 'about-you saved, whitespace squeezed, link normalized';
  assert (select o.name from portal.memberships m join portal.organizations o on o.id = m.org_id
          where m.person_id = v_me and m.is_primary and o.kind = 'startup') = 'Acme',
         'startup org created with a primary membership (readable by its member)';
  assert (select array_agg(p.level::text) from portal.matches m join portal.providers p on p.id = m.provider_id
          where m.person_id = v_me) = '{matching}',
         'about-you backfilled the matching-level match only';

  -- Renaming keeps the same org.
  perform portal.save_about_me('Acme Labs', 'Payroll for bakeries', 'https://linkedin.com/in/attendee');
  assert (select count(*) from portal.memberships where person_id = v_me) = 1, 'still one membership';
  assert (select o.name from portal.memberships m join portal.organizations o on o.id = m.org_id
          where m.person_id = v_me) = 'Acme Labs', 'renamed in place';
end $$;

-- Guests don't pick categories.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7104';
do $$ begin
  begin
    insert into portal.person_categories (person_id, category) values (portal_private.current_person_id(), 'finance');
    assert false, 'guest added a category';
  exception when insufficient_privilege then null;
  end;
end $$;

-- The one-liner is not directly writable.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$ begin
  begin
    update portal.people set one_liner = 'sneaky' where id = portal_private.current_person_id();
    assert false, 'wrote one_liner directly';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ---------------------------------------------------------------------------
-- Requesting an introduction
-- ---------------------------------------------------------------------------
do $$
declare v_me uuid := portal_private.current_person_id(); v_id uuid; r record;
begin
  begin
    perform portal.request_intro('00000000-0000-0000-0000-0000000b7302');
    assert false, 'requested a directory-level provider';
  exception when invalid_parameter_value then null;
  end;

  v_id := portal.request_intro('00000000-0000-0000-0000-0000000b7301');
  select * into r from portal.matches where id = v_id;
  assert r.person_id = v_me and r.status = 'approved' and r.requested_at is not null
     and r.decided_at is not null and r.categories = '{finance}',
     'the existing pending match is approved as a request: ' || row_to_json(r)::text;
  assert exists (select 1 from portal.introductions where match_id = v_id), 'introduction created';
  assert portal.request_intro('00000000-0000-0000-0000-0000000b7301') = v_id, 'asking again is a no-op';
  assert (select count(*) from portal.introductions where match_id = v_id) = 1, 'still one introduction';
  assert (select status from portal.my_matches() where match_id = v_id) = 'approved', 'shows as introduced';
end $$;

-- Exploring an idea, with no categories: the request falls back to the provider's categories.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7103';
do $$
declare v_id uuid;
begin
  begin
    perform portal.request_intro('00000000-0000-0000-0000-0000000b7301');
    assert false, 'requested before about-you';
  exception when insufficient_privilege then null;
  end;
  perform portal.save_about_me(null, 'Thinking about compost logistics', null);
  assert (select exploring_idea from portal.people where id = portal_private.current_person_id()), 'exploring';
  assert not exists (select 1 from portal.memberships where person_id = portal_private.current_person_id()),
         'no startup org when exploring';
  v_id := portal.request_intro('00000000-0000-0000-0000-0000000b7301');
  assert (select categories from portal.matches where id = v_id) = '{finance,legal}', 'provider categories';
end $$;

-- Opted out: no requests.
reset role;
update portal.people set expo_opt_in = false where email = 'explorer@example.com';
set local role authenticated;
do $$ begin
  begin
    perform portal.request_intro('00000000-0000-0000-0000-0000000b7302');
    assert false, 'opted-out person requested';
  exception when insufficient_privilege then null;
  end;
end $$;

-- An applicant can't rename their Airtable startup here, and switching to "exploring" doesn't drop it.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7102';
do $$ begin
  perform portal.save_about_me('Other Name', 'Rockets for small teams', null);
  assert (select name from portal.organizations where id = '00000000-0000-0000-0000-0000000b7201') = 'Rocket Inc',
         'Airtable name kept';
  perform portal.save_about_me(null, 'Rockets for small teams', null);
  assert exists (select 1 from portal.memberships where org_id = '00000000-0000-0000-0000-0000000b7201'),
         'Airtable startup kept';
  assert not (select exploring_idea from portal.people where id = portal_private.current_person_id()),
         'a founder with a startup is not exploring';
end $$;

-- The attendee switching to "just exploring" drops the startup they made here.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$ begin
  perform portal.save_about_me(null, 'Payroll for bakeries', null);
  assert not exists (select 1 from portal.organizations where name = 'Acme Labs'), 'self-made startup removed';
end $$;

-- ---------------------------------------------------------------------------
-- The intro email queue
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claim.sub = '';
-- The founder approves their match from the inbox (not a request); one-liner falls back to Airtable.
update portal.people set one_liner = null where email = 'founder@example.com';
update portal.matches set status = 'approved'
where person_id = (select id from portal.people where email = 'founder@example.com');
do $$
declare r record;
begin
  select * into r from portal_private.pending_intro_emails(100) where founder_email = 'attendee@example.com';
  assert r.requested and r.founder_status = 'exploring' and r.founder_one_liner = 'Payroll for bakeries'
     and r.startup_name is null and r.founder_link is null and r.business_name = 'Matchy LLC'
     and cardinality(r.category_labels) = 1,
     'attendee request row: ' || row_to_json(r)::text;
  select * into r from portal_private.pending_intro_emails(100) where founder_email = 'founder@example.com';
  assert not r.requested and r.founder_status = 'applicant' and r.startup_name = 'Rocket Inc'
     and r.founder_one_liner = 'Rockets for small teams. We also do a lot of other things.'
     and r.founder_link = 'https://rocket.example',
     'applicant approval row: ' || row_to_json(r)::text;
end $$;

-- Competing founders say so.
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'competing_founder', 'manual', 'REQcf' from portal.people where email = 'founder@example.com';
do $$ begin
  assert (select founder_status from portal_private.pending_intro_emails(100)
          where founder_email = 'founder@example.com') = 'competing', 'competing status';
end $$;

-- ---------------------------------------------------------------------------
-- At most 5 requests a day
-- ---------------------------------------------------------------------------
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000b74' || lpad(i::text, 2, '0'))::uuid, 'p' || i || '@example.com'
from generate_series(1, 6) i;
insert into portal.organizations (id, kind, name)
select ('00000000-0000-0000-0000-0000000b75' || lpad(i::text, 2, '0'))::uuid, 'service_business', 'P' || i
from generate_series(1, 6) i;
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, published_at, capacity_confirmed)
select ('00000000-0000-0000-0000-0000000b76' || lpad(i::text, 2, '0'))::uuid, p.id,
       ('00000000-0000-0000-0000-0000000b75' || lpad(i::text, 2, '0'))::uuid, 'matching', 'x', 'y', 'https://p.example', now(), true
from generate_series(1, 6) i join portal.people p on p.email = 'p' || i || '@example.com';
insert into portal.provider_categories
select ('00000000-0000-0000-0000-0000000b76' || lpad(i::text, 2, '0'))::uuid, 'gtm' from generate_series(1, 6) i;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7101';
do $$ begin
  -- One request already today (Matchy); four more are fine, the sixth is not.
  for i in 1..4 loop
    perform portal.request_intro(('00000000-0000-0000-0000-0000000b76' || lpad(i::text, 2, '0'))::uuid);
  end loop;
  begin
    perform portal.request_intro('00000000-0000-0000-0000-0000000b7605');
    assert false, 'sixth request in a day';
  exception when program_limit_exceeded then null;
  end;
end $$;

-- ---------------------------------------------------------------------------
-- Closed: no requests
-- ---------------------------------------------------------------------------
reset role;
update portal.settings set value = to_jsonb(now() - interval '1 day') where key = 'expo_match_close_at';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000b7102';
do $$ begin
  begin
    perform portal.request_intro('00000000-0000-0000-0000-0000000b7606');
    assert false, 'requested after close';
  exception when object_not_in_prerequisite_state then null;
  end;
end $$;

\echo 'expo_requests_attendees: all assertions passed'
rollback;
