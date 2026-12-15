-- Tests for migration 20261214000000_email_lists.sql: who belongs on which Resend list, what's
-- pending against what was last pushed, failures backing off, and the organizer-only views.
-- Everything rolls back.
begin;

-- Since 20261215100000_email_send only active lists that have their Resend segment count. Here
-- all nine are on; switching lists off is tested in email_send.sql.
update portal_private.email_lists set active = true, resend_id = 'seg_' || key;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000c1101', 'boss@example.com'),      -- organizer
  ('00000000-0000-0000-0000-0000000c1102', 'founder@example.com'),   -- applicant + competing
  ('00000000-0000-0000-0000-0000000c1103', 'acme@example.com'),      -- listing, not live
  ('00000000-0000-0000-0000-0000000c1104', 'plain@example.com'),     -- no role: on no list
  ('00000000-0000-0000-0000-0000000c1105', 'gone@example.com');      -- revoked attendee
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'admin', 'manual', 'test-admin' from portal.people where email = 'boss@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, r::portal.role, 'manual', 'test-' || r from portal.people, unnest('{applicant,competing_founder}'::text[]) r
where email = 'founder@example.com';
insert into portal.entitlements (person_id, role, source, source_ref, revoked_at)
select id, 'attendee', 'bevy', 'test-gone', now() from portal.people where email = 'gone@example.com';
update portal.people set first_name = ' Fran ', last_name = 'Founder' where email = 'founder@example.com';

insert into portal.organizations (id, kind, name)
values ('00000000-0000-0000-0000-0000000c1201', 'service_business', 'Acme Advisory');
insert into portal.providers (id, person_id, org_id, level, what_we_do, who_we_serve, link_url, capacity_confirmed)
select '00000000-0000-0000-0000-0000000c1301', id, '00000000-0000-0000-0000-0000000c1201',
       'matching', 'Fractional CFO work', 'Seed startups', 'acme.example', true
from portal.people where email = 'acme@example.com';

do $$ begin perform portal_private.reset_demo(); end $$;  -- demo people must stay out

-- ---------------------------------------------------------------------------
-- Who is on which list
-- ---------------------------------------------------------------------------
do $$ begin
  assert (select count(*) from portal_private.email_contacts_desired()) = 3, 'three real people have a list';
  assert (select lists = '{organizers}' from portal_private.email_contacts_desired() where email = 'boss@example.com'),
         'organizer';
  assert (select lists = '{applicants,competing}' and first_name = 'Fran'
          from portal_private.email_contacts_desired() where email = 'founder@example.com'),
         'one person, two lists, name trimmed';
  assert (select lists = '{listing_pending}' from portal_private.email_contacts_desired() where email = 'acme@example.com'),
         'a listing that isn''t live yet has its own list';
  assert not exists (select 1 from portal_private.email_contacts_desired() d
                     join portal.people pe on pe.email = d.email where pe.is_demo), 'demo people on a list';
  assert (select count(*) from portal_private.email_lists) = 9
     and not exists (select 1 from portal_private.email_contacts_desired() d, unnest(d.lists) l
                     where l not in (select key from portal_private.email_lists)), 'every list key is a list';
end $$;

-- ---------------------------------------------------------------------------
-- Pending → synced → changes
-- ---------------------------------------------------------------------------
do $$ begin
  assert (select count(*) = 3 and bool_and(is_new) from portal_private.email_contacts_pending(50)), 'all new at first';
  assert (select count(*) from portal_private.email_contacts_pending(2)) = 2, 'limit';

  perform portal_private.email_contact_synced(d.email::text, 'r_' || d.email, d.first_name, d.last_name, d.lists)
  from portal_private.email_contacts_desired() d;
  assert not exists (select 1 from portal_private.email_contacts_pending(50)), 'nothing pending once synced';

  -- Publishing the listing: listing_pending → providers.
  perform portal_private.set_provider_published('00000000-0000-0000-0000-0000000c1301', true);
  assert (select lists = '{providers}' and not is_new from portal_private.email_contacts_pending(50)
          where email = 'acme@example.com'), 'publishing moves the provider to the live list';
  perform portal_private.email_contact_synced('ACME@example.com', null, null, null, '{providers}');
  assert (select resend_id = 'r_acme@example.com' from portal_private.email_contacts where email = 'acme@example.com'),
         'a later sync keeps the Resend id (email matched case-insensitively)';

  -- A rename is pending too.
  update portal.people set first_name = 'Frances' where email = 'founder@example.com';
  assert (select count(*) = 1 and bool_and(first_name = 'Frances') from portal_private.email_contacts_pending(50)),
         'rename pending';
  perform portal_private.email_contact_synced('founder@example.com', null, 'Frances', 'Founder', '{competing,applicants}');
  assert not exists (select 1 from portal_private.email_contacts_pending(50)), 'list order doesn''t matter';

  -- Losing every role: leaves the lists, the contact row stays.
  update portal.entitlements set revoked_at = now()
  where person_id = (select id from portal.people where email = 'founder@example.com');
  assert (select lists = '{}' and not is_new from portal_private.email_contacts_pending(50)
          where email = 'founder@example.com'), 'no roles left: pending with no lists';
  perform portal_private.email_contact_synced('founder@example.com', null, null, null, '{}');
  assert not exists (select 1 from portal_private.email_contacts_pending(50)), 'removed, nothing pending';
  assert exists (select 1 from portal_private.email_contacts where email = 'founder@example.com'), 'contact row kept';

  -- A changed email: the old address leaves its lists, the new one is new.
  update portal.people set email = 'boss2@example.com' where email = 'boss@example.com';
  assert (select count(*) from portal_private.email_contacts_pending(50)) = 2
     and (select lists = '{}' and not is_new from portal_private.email_contacts_pending(50) where email = 'boss@example.com')
     and (select lists = '{organizers}' and is_new from portal_private.email_contacts_pending(50) where email = 'boss2@example.com'),
         'email change: old leaves, new joins';
  update portal.people set email = 'boss@example.com' where email = 'boss2@example.com';
end $$;

-- ---------------------------------------------------------------------------
-- Failures wait an hour; "Sync now" retries them
-- ---------------------------------------------------------------------------
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'attendee', 'manual', 'test-plain' from portal.people where email = 'plain@example.com';
do $$ begin
  assert (select is_new from portal_private.email_contacts_pending(50) where email = 'plain@example.com'), 'new attendee';
  perform portal_private.email_contact_failed('plain@example.com', 'validation_error: bad address');
  assert not exists (select 1 from portal_private.email_contacts_pending(50)), 'a failed contact waits';
  update portal_private.email_contacts set failed_at = now() - interval '61 minutes' where email = 'plain@example.com';
  assert (select is_new from portal_private.email_contacts_pending(50) where email = 'plain@example.com'),
         'retried after an hour, still as new';
  perform portal_private.email_contact_failed('plain@example.com', 'again');
  perform portal_private.email_sync_finish(false, 0, 1, 'restricted_api_key');
  perform portal_private.email_sync_finish(true, 3, 0);
end $$;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c1102';
do $$
declare stmt text;
begin
  foreach stmt in array array[
    'select * from portal.admin_email_lists()',
    'select * from portal.admin_email_sync_status()',
    'select portal.admin_sync_email_lists()'
  ] loop
    begin
      execute stmt;
      assert false, 'non-organizer ran: ' || stmt;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c1101';
do $$ begin
  assert (select count(*) from portal.admin_email_lists()) = 9, 'nine lists, in order';
  assert (select people = 1 and in_resend = 1 from portal.admin_email_lists() where key = 'organizers'), 'organizers 1/1';
  assert (select people = 1 and in_resend = 0 from portal.admin_email_lists() where key = 'attendees'), 'attendee not in Resend yet';
  assert (select people = 0 and in_resend = 0 from portal.admin_email_lists() where key = 'applicants'), 'applicants emptied';
  assert (select pending = 0 and failing = 1 and last_run_ok and last_error is null and last_success_at is not null
          from portal.admin_email_sync_status()), 'status: one failing, last run ok';
  assert portal.admin_sync_email_lists() = false, 'no Vault / pg_net locally: nothing queued, no error';
  assert (select pending = 1 and failing = 0 from portal.admin_email_sync_status()), '"Sync now" retries failures';
end $$;

-- Demo organizers: real world only.
reset role;
do $$ begin
  insert into auth.users (id, email)
  select '00000000-0000-0000-0000-0000000c1199', founder::text from portal_private.demo_logins order by slot limit 1;
end $$;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c1199';
do $$ begin
  assert portal_private.viewer_is_demo() and portal_private.has_role('admin'), 'demo organizer';
  begin
    perform * from portal.admin_email_lists();
    assert false, 'demo organizer read the email lists';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
do $$ begin
  assert not has_function_privilege('authenticated', 'portal_private.email_contacts_pending(int)', 'execute')
     and not has_function_privilege('authenticated', 'portal_private.email_contact_synced(text, text, text, text, text[])', 'execute')
     and not has_function_privilege('authenticated', 'portal_private.kick_email_sync()', 'execute'),
         'sync internals are for the function only';
  assert not has_function_privilege('anon', 'portal.admin_email_lists()', 'execute'), 'anon can''t call';
  assert not has_table_privilege('authenticated', 'portal_private.email_contacts', 'select'), 'state is private';
end $$;

\echo 'email_lists: all assertions passed'
rollback;
