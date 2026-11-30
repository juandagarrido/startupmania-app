-- Tests for migration 20261130000000_demo_world.sql: the demo world never touches the real one.
-- Matching, every organizer/participant read, organizer actions, email queues, the seed itself.
-- Everything rolls back.
begin;

-- ---------------------------------------------------------------------------
-- Real world: an organizer, a founder, a matching provider, a pending access request
-- ---------------------------------------------------------------------------
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000de001', 'realboss@example.com'),
  ('00000000-0000-0000-0000-0000000de002', 'realfounder@example.com'),
  ('00000000-0000-0000-0000-0000000de003', 'realprovider@example.com'),
  ('00000000-0000-0000-0000-0000000de004', 'realwaiting@example.com'),
  -- The provider login signs in before the first seed: a bare real account the seed replaces.
  ('00000000-0000-0000-0000-0000000de012', 'demo.provider@test.example');

create function public.t_person(p_email text) returns uuid language sql stable security definer as $$
  select id from portal.people where email = p_email::extensions.citext;
$$;
grant execute on function public.t_person(text) to authenticated;

insert into portal.entitlements (person_id, role, source, source_ref) values
  (public.t_person('realboss@example.com'), 'admin', 'manual', 'demo-test-admin'),
  (public.t_person('realfounder@example.com'), 'applicant', 'airtable', 'recDEMOTEST00001');
insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000de101', 'service_business', 'Real Legal LLC'),
       ('00000000-0000-0000-0000-0000000de102', 'startup', 'Real Startup');
insert into portal.memberships (person_id, org_id, is_primary)
values (public.t_person('realfounder@example.com'), '00000000-0000-0000-0000-0000000de102', true);
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url,
                              capacity_confirmed, published_at)
values ('00000000-0000-0000-0000-0000000de201', public.t_person('realprovider@example.com'),
        '00000000-0000-0000-0000-0000000de101', 'matching', 'Legal', 'Founders',
        'https://example.com', true, now());
insert into portal.provider_categories values
  ('00000000-0000-0000-0000-0000000de201', 'legal'),
  ('00000000-0000-0000-0000-0000000de201', 'fundraising');
insert into portal.entitlements (person_id, role, source, source_ref)
values (public.t_person('realprovider@example.com'), 'provider', 'manual', 'provider:00000000-0000-0000-0000-0000000de201');
insert into portal.person_categories values (public.t_person('realfounder@example.com'), 'legal', now()),
                                            (public.t_person('realfounder@example.com'), 'fundraising', now());
insert into portal.access_requests (person_id, ticket)
values (public.t_person('realwaiting@example.com'), 'attendee');
insert into portal.provider_payments (email, source_ref) values ('realprovider@example.com', 'bevy-real-1');
update portal.settings set value = 'true' where key in ('intro_emails_enabled', 'onboarding_emails_enabled');

create temp table real_before as
select (select count(*) from portal.people) as people, (select count(*) from portal.matches) as matches,
       (select count(*) from portal.providers) as providers, (select count(*) from portal.entitlements) as ents,
       (select count(*) from portal.organizations) as orgs;
grant select on real_before to authenticated;

-- ---------------------------------------------------------------------------
-- Seed (SQL editor: no auth.uid()), twice: idempotent
-- ---------------------------------------------------------------------------
do $$
declare a jsonb; b jsonb;
begin
  a := portal_private.reset_demo('demo.founder@test.example', 'demo.provider@test.example');
  b := portal_private.reset_demo();   -- remembers the logins
  assert a = b, 'reset is repeatable: ' || a || ' vs ' || b;
  assert b ->> 'login' = 'demo.founder@test.example', 'login remembered';
  assert (a ->> 'providers')::int >= 9 and (a ->> 'matches')::int > 0, 'seeded: ' || a;

  -- Real rows untouched.
  assert (select count(*) from portal.people where not is_demo)
         = (select people from real_before) - 1, 'only the bare provider login left the real world';
  assert (select count(*) from portal.organizations where not is_demo) = (select orgs from real_before), 'real orgs';
  assert (select count(*) from portal.matches m join portal.people pe on pe.id = m.person_id where not pe.is_demo)
         = (select matches from real_before), 'real matches';

  -- The bare login was replaced and relinked; the founder login links at first sign-in.
  assert (select is_demo and auth_user_id = '00000000-0000-0000-0000-0000000de012'
          from portal.people where email = 'demo.provider@test.example'), 'provider login relinked';
  assert (select auth_user_id is null from portal.people where email = 'demo.founder@test.example'),
         'founder login not signed in yet';

  -- Matching never crosses worlds.
  assert not exists (
    select 1 from portal.matches m
    join portal.people f on f.id = m.person_id
    join portal.providers p on p.id = m.provider_id
    join portal.people o on o.id = p.person_id
    where f.is_demo <> o.is_demo), 'a match crosses worlds';
  -- Every demo org/person flagged; no demo listing owned by a real person.
  assert not exists (select 1 from portal.providers p join portal.people pe on pe.id = p.person_id
                     join portal.organizations o on o.id = p.org_id where pe.is_demo <> o.is_demo),
         'listing and its business in different worlds';

  -- No email is ever queued for demo people.
  assert not exists (select 1 from portal_private.pending_intro_emails(100) q
                     join portal.people pe on pe.email = q.provider_email::extensions.citext or pe.email = q.founder_email::extensions.citext
                     where pe.is_demo), 'demo intro email queued';
  assert exists (select 1 from portal.introductions i join portal.matches m on m.id = i.match_id
                 join portal.people pe on pe.id = m.person_id where pe.is_demo), 'seed has demo intros';
  assert not exists (select 1 from portal_private.pending_onboarding_emails(100) q
                     join portal.people pe on pe.id = q.person_id where pe.is_demo), 'demo onboarding email queued';
end $$;

-- The founder login signs in after the seed: linked by the auth trigger.
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000de011', 'Demo.Founder@test.example');

-- A real founder approving still queues a real intro email.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000de002';
update portal.matches set status = 'approved' where person_id = public.t_person('realfounder@example.com');
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select count(*) from portal_private.pending_intro_emails(100)) = 1, 'real intro queued';
end $$;

-- ---------------------------------------------------------------------------
-- Real organizer sees no demo row anywhere; demo actions refused
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000de001';
do $$
declare v_demo_person uuid; v_demo_ent uuid; v_demo_prov uuid; v_demo_org uuid; v_demo_req uuid;
begin
  assert not portal_private.viewer_is_demo(), 'real organizer';
  assert (select count(*) from portal.people) = (select people from real_before) - 1, 'people list is real only';
  assert not exists (select 1 from portal.people where is_demo), 'demo people visible';
  assert not exists (select 1 from portal.organizations where is_demo), 'demo orgs visible';
  assert (select count(*) from portal.providers) = (select providers from real_before), 'listings real only';
  assert (select count(*) from portal.provider_categories) = 2, 'provider categories real only';
  assert (select count(*) from portal.matches) = (select matches from real_before), 'match counts real only';
  assert (select count(*) from portal.introductions) = 1, 'intros real only';
  assert (select count(*) from portal.access_requests) = 1, 'requests real only';
  assert (select count(*) from portal.provider_payments) = 1, 'payments real only';
  assert not exists (select 1 from portal.provider_suggestions), 'demo suggestion visible';
  assert not exists (select 1 from portal.entitlements e where e.source_ref like 'demo:%'), 'demo roles visible';
  assert not exists (select 1 from portal.audit_log a where a.actor_id is not null
                     and a.actor_id not in (select id from portal.people)), 'demo audit visible';

  reset role;  -- look up demo ids as the owner
  select id into v_demo_person from portal.people where email = 'demo-founder-1@example.com';
  select id into v_demo_ent from portal.entitlements where person_id = v_demo_person limit 1;
  select p.id, p.org_id into v_demo_prov, v_demo_org from portal.providers p
    join portal.people pe on pe.id = p.person_id where pe.is_demo limit 1;
  select id into v_demo_req from portal.access_requests r
    where person_id in (select id from portal.people where is_demo) limit 1;
  set local role authenticated;

  begin perform portal.admin_grant_role(v_demo_person, 'attendee'); assert false, 'granted across worlds';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_revoke_entitlement(v_demo_ent); assert false, 'revoked across worlds';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_set_membership(public.t_person('realfounder@example.com'), v_demo_org, true);
    assert false, 'connected to a demo org';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_set_provider_published(v_demo_prov, false); assert false, 'unpublished a demo listing';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_decide_access_request(v_demo_req, true); assert false, 'decided a demo request';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_reset_demo(); assert false, 'real organizer reset the demo';
  exception when insufficient_privilege then null; end;

  -- The demo organizer doesn't count: the real one is still the last real organizer.
  begin
    perform portal.admin_revoke_entitlement(
      (select id from portal.entitlements where role = 'admin' and person_id = portal_private.current_person_id()));
    assert false, 'revoked the last real organizer';
  exception when invalid_parameter_value then null; end;
end $$;

-- Real founder: directory and inbox are real only.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000de002';
do $$ begin
  assert (select count(*) from portal.providers) = 1, 'directory shows demo listings';
  assert not exists (select 1 from portal.organizations where is_demo), 'demo businesses visible';
  assert (select count(*) from portal.my_matches()) = 1, 'inbox real only';
end $$;

-- ---------------------------------------------------------------------------
-- Demo organizer + founder (the login): demo only, and no reach into the real world
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000de011';
do $$
declare v_ent uuid; v_n int;
begin
  assert portal_private.viewer_is_demo(), 'login linked to its demo person';
  assert not exists (select 1 from portal.people where not is_demo), 'real people visible to demo organizer';
  assert not exists (select 1 from portal.organizations where not is_demo), 'real orgs visible';
  assert not exists (select 1 from portal.providers p where p.id = '00000000-0000-0000-0000-0000000de201'),
         'real listing visible';
  assert (select count(*) from portal.providers where published_at is not null) = 9, 'demo directory';
  assert not exists (select 1 from portal.access_requests r where r.person_id = public.t_person('realwaiting@example.com')),
         'real request visible';
  assert (select count(*) from portal.access_requests) = 1, 'demo request visible';
  assert (select count(*) from portal.provider_payments) = 1
         and not exists (select 1 from portal.provider_payments where email = 'realprovider@example.com'),
         'payments demo only';
  assert not exists (select 1 from portal.entitlements where source_ref = 'demo-test-admin'), 'real roles visible';
  assert not exists (select 1 from portal.matches m where m.person_id = public.t_person('realfounder@example.com')),
         'real matches visible';
  assert (select count(*) from portal.introductions) >= 1
         and not exists (select 1 from portal.introductions i join portal.matches m on m.id = i.match_id
                         where m.provider_id = '00000000-0000-0000-0000-0000000de201'), 'intros demo only';

  -- Inbox: pending, introduced and declined, all demo.
  assert (select count(*) filter (where status = 'pending') > 0 and count(*) filter (where status = 'approved') = 1
                 and count(*) filter (where status = 'declined') = 1 from portal.my_matches()), 'inbox history';

  -- Cross-world and global actions refused.
  begin perform portal.admin_grant_role(public.t_person('realfounder@example.com'), 'competing_founder');
    assert false, 'demo granted a real person';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_revoke_entitlement(
      (select e.id from portal.entitlements e where e.source_ref = 'recDEMOTEST00001'));
    -- invisible through RLS → null → the action reports not found; either way nothing is revoked
  exception when insufficient_privilege or no_data_found then null; end;
  begin perform portal.admin_set_provider_published('00000000-0000-0000-0000-0000000de201', false);
    assert false, 'demo unpublished a real listing';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_set_membership(public.t_person('realfounder@example.com'), '00000000-0000-0000-0000-0000000de101', true);
    assert false, 'demo connected real person';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_set_expo_close(now()); assert false, 'demo closed the real Expo';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_bevy_matches(); assert false, 'demo read Bevy matches';
  exception when insufficient_privilege then null; end;
  begin perform portal.admin_claim_bevy_ticket('1', public.t_person('demo-attendee-1@example.com'));
    assert false, 'demo claimed a Bevy ticket';
  exception when insufficient_privilege then null; end;

  -- Inside the demo world the organizer works normally.
  v_ent := portal.admin_grant_role(public.t_person('demo-attendee-1@example.com'), 'guest');
  perform portal.admin_revoke_entitlement(v_ent);

  -- Can't flip their own flag.
  begin update portal.people set is_demo = false where id = portal_private.current_person_id();
    assert false, 'changed is_demo';
  exception when insufficient_privilege then null; end;
end $$;

reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select count(*) from portal.entitlements where source_ref = 'recDEMOTEST00001' and revoked_at is null) = 1,
         'real applicant role still active';
  assert (select value = 'true'::jsonb from portal.settings where key = 'intro_emails_enabled'), 'settings untouched';
  assert (select value = 'null'::jsonb from portal.settings where key = 'expo_match_close_at'), 'close date untouched';
end $$;

-- A demo person's new listing creates a demo business, and only demo founders get matched.
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000de011';
do $$
declare v_prov uuid;
begin
  -- The login already has a founder profile but no listing.
  v_prov := portal.save_provider_profile('Jordan', 'Avery', 'Demo Side Gig', 'matching', 'Advice', 'Founders',
                                         'example.com', false, null, null, true, array['legal']);
  assert (select o.is_demo from portal.providers p join portal.organizations o on o.id = p.org_id where p.id = v_prov),
         'new business inherits the demo flag';
end $$;

-- Demo organizer resets from the button: back to the seed, real world still untouched.
do $$
declare r jsonb;
begin
  r := portal.admin_reset_demo();
  assert r ->> 'login' = 'demo.founder@test.example', 'button keeps the logins';
end $$;
reset role;
set local request.jwt.claim.sub = '';
do $$ begin
  assert (select is_demo and auth_user_id = '00000000-0000-0000-0000-0000000de011'
          from portal.people where email = 'demo.founder@test.example'), 'login relinked after reset';
  assert not exists (select 1 from portal.organizations where name = 'Demo Side Gig'), 'demo changes wiped';
  assert (select count(*) from portal.people where not is_demo) = (select people from real_before) - 1, 'real people';
  assert (select count(*) from portal.entitlements e join portal.people pe on pe.id = e.person_id where not pe.is_demo)
         = (select ents from real_before) - 0, 'real roles';
end $$;

-- The seed never takes over a real account with data.
do $$ begin
  perform portal_private.reset_demo('realfounder@example.com', 'demo.provider@test.example');
  assert false, 'seed took over a real account';
exception when invalid_parameter_value then null;
end $$;
do $$ begin
  assert (select not is_demo from portal.people where email = 'realfounder@example.com'), 'real founder still real';
end $$;

-- Privileges: helpers aren't public RPCs; wrappers are invokers.
do $$
declare f text;
begin
  foreach f in array array['portal_private.reset_demo(text, text)', 'portal.admin_reset_demo()',
                           'portal_private.viewer_is_demo()', 'portal_private.in_my_world(uuid)',
                           'portal_private.assert_my_world(text, text, uuid)'] loop
    assert not has_function_privilege('anon', f, 'execute'), 'anon can run ' || f;
  end loop;
  assert (select not prosecdef from pg_proc where oid = 'portal.admin_reset_demo()'::regprocedure),
         'portal.admin_reset_demo must be security invoker';
  assert not has_column_privilege('authenticated', 'portal.people', 'is_demo', 'update'), 'is_demo editable';
end $$;

\echo 'demo_world: all assertions passed'
rollback;
