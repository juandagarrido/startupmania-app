-- Tests for migration 20261116180000_expo_providers.sql: provider signup via RPC, locked-down
-- direct writes, organizer publish flow, approval → introduction, intro email queue.
-- Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000e101', 'founder@example.com'),   -- applicant, opted in
  ('00000000-0000-0000-0000-00000000e102', 'acme@example.com'),      -- signs up as provider
  ('00000000-0000-0000-0000-00000000e103', 'admin@example.com'),     -- organizer
  ('00000000-0000-0000-0000-00000000e104', 'other@example.com');     -- plain account

insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'airtable', 'recPROVTEST00001' from portal.people where email = 'founder@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'admin@example.com';
update portal.people set first_name = 'Fran', last_name = 'Founder' where email = 'founder@example.com';
insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-00000000d101', 'startup', 'Founder Startup');
insert into portal.memberships (person_id, org_id, is_primary)
select id, '00000000-0000-0000-0000-00000000d101', true from portal.people where email = 'founder@example.com';
insert into portal.person_categories (person_id, category)
select id, c from portal.people, unnest('{finance,gtm}'::text[]) c where email = 'founder@example.com';

-- Shorthand for the RPC (rolled back with everything else).
create function public.t_save(level portal.provider_level, cats text[], capacity boolean default true,
                              link text default 'acme.example', biz text default 'Acme Advisory')
returns uuid language sql as $$
  select portal.save_provider_profile('Ada', 'Acme', biz, level, 'Fractional CFO work',
    'Pre-seed and seed startups', link, true, '30 minutes, free', 'Helped 40 startups close rounds',
    capacity, cats);
$$;
grant execute on function public.t_save to authenticated;

set local role authenticated;

-- ---------------------------------------------------------------------------
-- Signup (plain account self-selects as provider)
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e102';
do $$
declare bad record;
begin
  for bad in select * from (values
    ('capacity', false, '{finance}'::text[], 'acme.example', 'Acme'),
    ('no categories', true, '{}'::text[], 'acme.example', 'Acme'),
    ('unknown category', true, '{finance,nope}'::text[], 'acme.example', 'Acme'),
    ('bad link', true, '{finance}'::text[], 'not a link', 'Acme'),
    ('no name', true, '{finance}'::text[], 'acme.example', '  ')) v(what, cap, cats, link, biz)
  loop
    begin
      perform public.t_save('matching', bad.cats, bad.cap, bad.link, bad.biz);
      assert false, 'signup accepted: ' || bad.what;
    exception when invalid_parameter_value then null;
    end;
  end loop;
end $$;

select public.t_save('matching', '{finance,legal}') as provider_id \gset
do $$ begin
  assert (select count(*) from portal.providers) = 1, 'provider sees own listing';
  assert (select published_at is null and level = 'matching' and link_url = 'https://acme.example'
            and capacity_confirmed and consultation_details = '30 minutes, free'
          from portal.providers), 'saved unpublished, link normalized';
  assert (select o.kind = 'service_business' and o.name = 'Acme Advisory' and m.is_primary
          from portal.providers p join portal.organizations o on o.id = p.org_id
          join portal.memberships m on m.org_id = o.id and m.person_id = p.person_id),
         'service_business org + membership created';
  assert (select array_agg(category order by category) from portal.provider_categories) = '{finance,legal}',
         'categories saved';
  assert (select first_name = 'Ada' and last_name = 'Acme' from portal.people), 'name saved';
  assert not exists (select 1 from portal.entitlements), 'no role before publishing';
  assert not portal.can_browse_directory(), 'unpublished provider: no directory';
end $$;

-- Direct writes are closed: no self-publishing, no category edits behind the RPC.
do $$ begin
  begin
    update portal.providers set published_at = now();
    assert false, 'provider published itself';
  exception when insufficient_privilege then null;
  end;
  begin
    update portal.providers set level = 'directory';
    assert false, 'provider changed level directly';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into portal.providers (person_id, org_id, level, what_we_do, who_we_serve, link_url,
                                  capacity_confirmed, published_at)
    select person_id, org_id, 'matching', 'x', 'y', 'https://x.example', true, now() from portal.providers;
    assert false, 'provider inserted a row directly';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into portal.provider_categories (provider_id, category)
    select id, 'hiring' from portal.providers;
    assert false, 'provider edited categories directly';
  exception when insufficient_privilege then null;
  end;
  begin
    perform portal.admin_set_provider_published((select id from portal.providers), true);
    assert false, 'non-admin published';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Editing before publishing: level can change, one listing per person (same row, same org).
select public.t_save('directory', '{finance,legal}') = :'provider_id' as same_row \gset
select public.t_save('matching', '{finance,legal}', true, 'https://acme.example/cfo') as _ \gset
do $$ begin
  assert (select count(*) from portal.providers) = 1 and (select count(*) from portal.organizations) = 1,
         'edit reuses the listing and org';
  assert (select level = 'matching' and link_url = 'https://acme.example/cfo' from portal.providers),
         'edit saved';
end $$;
\if :same_row
\else
  \echo 'FAIL: second save created a new provider'
  select 1/0;
\endif

-- Nobody else sees an unpublished listing.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e104';
do $$ begin
  assert (select count(*) from portal.providers) = 0, 'plain account: no providers';
  assert (select count(*) from portal.provider_categories) = 0, 'plain account: no provider categories';
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e101';
do $$ begin
  assert (select count(*) from portal.providers) = 0, 'founder: unpublished provider hidden';
  assert (select count(*) from portal.provider_categories) = 0, 'founder: its categories hidden';
end $$;

-- ---------------------------------------------------------------------------
-- Publish (organizer)
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e103';
do $$ begin
  assert (select count(*) from portal.providers where published_at is null) = 1, 'admin sees pending listing';
  assert portal.admin_set_provider_published((select id from portal.providers), true) is not null,
         'admin publishes';
end $$;

reset role;
do $$ begin
  assert (select count(*) from portal.entitlements e join portal.people p on p.id = e.person_id
          where p.email = 'acme@example.com' and e.role = 'provider' and e.source = 'manual'
            and e.revoked_at is null and e.granted_by is not null) = 1,
         'provider entitlement granted by the admin';
  assert (select count(*) from portal.matches) = 1 and (select categories from portal.matches) = '{finance}',
         'publishing backfills the founder''s finance match';
  assert exists (select 1 from portal.audit_log where action = 'provider.published'), 'audited';
end $$;
set local role authenticated;

-- Published: directory opens, level is locked, new categories match right away.
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e102';
do $$ begin
  assert portal.can_browse_directory(), 'published provider browses the directory';
  begin
    perform public.t_save('directory', '{finance,legal}');
    assert false, 'provider changed level after publishing';
  exception when insufficient_privilege then null;
  end;
  perform public.t_save('matching', '{finance,gtm}');  -- drops legal, adds gtm
  assert (select array_agg(category order by category) from portal.provider_categories) = '{finance,gtm}',
         'categories replaced';
end $$;

-- ---------------------------------------------------------------------------
-- Approval → introduction
-- ---------------------------------------------------------------------------
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e101';
do $$ begin
  -- The provider added gtm: it joins the existing match instead of making a second one.
  assert (select count(*) from portal.matches where status = 'pending') = 1
     and (select categories from portal.matches) = '{finance,gtm}', 'one match for the pair, both categories';
  update portal.matches set decided_at = now();
  assert (select decided_at is null from portal.matches), 'decided_at not settable by hand';

  update portal.matches set status = 'declined';
  assert (select decided_at is not null from portal.matches), 'decline stamped';
  assert (select count(*) from portal.introductions) = 0, 'decline: no introduction';
  update portal.matches set status = 'approved';  -- declines are reversible
  assert (select decided_at is not null from portal.matches), 'approval stamped';
  assert (select count(*) from portal.introductions) = 1, 'approval creates one introduction (founder sees it)';

  begin
    update portal.matches set status = 'declined';
    assert false, 'approved match was undone';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from portal_private.pending_intro_emails();
    assert false, 'founder read the email queue';
  exception when insufficient_privilege then null;
  end;
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e102';
do $$ begin
  assert (select count(*) from portal.matches where status = 'approved') = 1
     and (select count(*) from portal.matches) = 1, 'provider sees the approved match';
  assert (select count(*) from portal.introductions) = 1, 'provider sees the introduction';
end $$;

-- ---------------------------------------------------------------------------
-- Intro email queue (what the edge function reads and writes)
-- ---------------------------------------------------------------------------
reset role;
set local request.jwt.claim.sub = '';
do $$
declare r record; m uuid;
begin
  assert (select count(*) from portal_private.pending_intro_emails()) = 0, 'switch off: nothing to send';
  update portal.settings set value = 'true' where key = 'intro_emails_enabled';

  select * into r from portal_private.pending_intro_emails();
  assert r.founder_email = 'founder@example.com' and r.founder_first_name = 'Fran'
     and r.founder_last_name = 'Founder' and r.startup_name = 'Founder Startup'
     and r.provider_email = 'acme@example.com' and r.provider_first_name = 'Ada'
     and r.business_name = 'Acme Advisory'
     and r.category_labels = array(select label from portal.support_categories
                                   where slug in ('finance', 'gtm') order by sort),
     'queue row has the founder''s contact: ' || row_to_json(r)::text;
  m := r.match_id;

  perform portal_private.record_intro_email(m, null, 'Resend 500');
  assert (select count(*) from portal_private.pending_intro_emails()) = 0, 'failed: backs off';
  update portal_private.intro_emails set last_attempt_at = now() - interval '11 minutes';
  assert (select count(*) from portal_private.pending_intro_emails()) = 1, 'retried after backoff';
  perform portal_private.record_intro_email(m, 're_123', null);
  assert (select count(*) from portal_private.pending_intro_emails()) = 0, 'sent: done';
  assert (select attempts = 2 and email_id = 're_123' and sent_at is not null and last_error is null
          from portal_private.intro_emails), 'delivery recorded';

  assert not has_function_privilege('authenticated', 'portal_private.pending_intro_emails(int)', 'execute')
     and not has_function_privilege('authenticated', 'portal_private.record_intro_email(uuid,text,text)', 'execute')
     and not has_table_privilege('authenticated', 'portal_private.intro_emails', 'select'),
     'email queue is service-only';
  assert not has_function_privilege('anon', 'portal.save_provider_profile(text,text,text,portal.provider_level,text,text,text,boolean,text,text,boolean,text[])', 'execute')
     and not has_function_privilege('anon', 'portal.admin_set_provider_published(uuid,boolean)', 'execute'),
     'RPCs need a login';
end $$;

-- ---------------------------------------------------------------------------
-- Unpublish / republish (SQL editor path: no auth.uid()), approvals need a listed provider
-- ---------------------------------------------------------------------------
do $$ begin
  assert portal_private.set_provider_published((select id from portal.providers), false) is null, 'unpublished';
  assert (select revoked_at is not null from portal.entitlements where role = 'provider'), 'entitlement revoked';
end $$;
insert into portal.people (email) values ('second@example.com');
insert into portal.matches (person_id, provider_id, categories)
select pe.id, p.id, '{legal}' from portal.people pe, portal.providers p where pe.email = 'second@example.com';
do $$ begin
  begin
    update portal.matches set status = 'approved'
    where person_id = (select id from portal.people where email = 'second@example.com');
    assert false, 'approved a match with an unlisted provider';
  exception when invalid_parameter_value then null;
  end;
end $$;
do $$ begin
  perform portal_private.set_provider_published((select id from portal.providers), true);
  assert (select count(*) from portal.entitlements where role = 'provider' and revoked_at is null) = 1,
         'republish restores the same entitlement';
  assert (select count(*) from portal.entitlements where role = 'provider') = 1, 'no duplicate entitlement';
end $$;

-- Expo closed: no new signups.
update portal.settings set value = to_jsonb(now() - interval '1 day') where key = 'expo_match_close_at';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000e104';
do $$ begin
  begin
    perform public.t_save('directory', '{legal}');
    assert false, 'signed up after the Expo closed';
  exception when invalid_parameter_value then null;
  end;
end $$;

\echo 'expo_providers: all assertions passed'
rollback;
