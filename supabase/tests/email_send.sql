-- Tests for migration 20261215100000_email_send.sql: only active lists count (and only the ones
-- Resend has a segment for keep people waiting), organizers queue sends and tests, the function
-- claims each once, and the organizer-only views. Everything rolls back.
begin;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000c2101', 'boss@example.com'),      -- organizer + attendee
  ('00000000-0000-0000-0000-0000000c2102', 'founder@example.com'),   -- applicant + competing
  ('00000000-0000-0000-0000-0000000c2103', 'second@example.com');    -- applicant
insert into portal.entitlements (person_id, role, source, source_ref)
select id, r::portal.role, 'manual', 'test-' || r from portal.people, unnest('{admin,attendee}'::text[]) r
where email = 'boss@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, r::portal.role, 'manual', 'test-' || r from portal.people, unnest('{applicant,competing_founder}'::text[]) r
where email = 'founder@example.com';
insert into portal.entitlements (person_id, role, source, source_ref)
select id, 'applicant', 'manual', 'test-second' from portal.people where email = 'second@example.com';
update portal.people set first_name = 'Bo', last_name = 'Boss' where email = 'boss@example.com';

do $$ begin perform portal_private.reset_demo(); end $$;

-- ---------------------------------------------------------------------------
-- Three lists are on; the rest don't count
-- ---------------------------------------------------------------------------
do $$ begin
  assert (select array_agg(key order by position) from portal_private.email_lists where active)
         = '{applicants,attendees,providers}', 'three lists on';
  assert (select lists = '{applicants}' from portal_private.email_contacts_desired() where email = 'founder@example.com'),
         'the competing list is off';
  assert (select lists = '{attendees}' from portal_private.email_contacts_desired() where email = 'boss@example.com'),
         'the organizers list is off';

  -- No segment in Resend yet: nobody waits, but the schedule still runs to make the segments.
  assert not exists (select 1 from portal_private.email_contacts_pending(50)), 'no segment, nobody pending';
  assert portal_private.email_sync_due(), 'due: active lists without a segment';
  update portal_private.email_lists set failed_at = now(), error = 'plan limit' where active;
  assert not portal_private.email_sync_due(), 'a refused segment waits an hour';
  update portal_private.email_lists set failed_at = now() - interval '61 minutes' where key = 'providers';
  assert portal_private.email_sync_due(), 'and is tried again after it';
  update portal_private.email_lists set failed_at = now() where key = 'providers';

  -- Applicants gets its segment: its two people are pending, with that list only.
  update portal_private.email_lists set resend_id = 'seg_applicants', error = null, failed_at = null
  where key = 'applicants';
  assert (select count(*) = 2 and bool_and(lists = '{applicants}' and is_new)
          from portal_private.email_contacts_pending(50)), 'two applicants pending';
  assert portal_private.email_sync_due(), 'due: contacts pending';
  perform portal_private.email_contact_synced(p.email::text, 'r_' || p.email, p.first_name, p.last_name, p.lists)
  from portal_private.email_contacts_pending(50) p;
  assert not exists (select 1 from portal_private.email_contacts_pending(50)), 'synced';
  assert not portal_private.email_sync_due(), 'nothing to do';

  -- A list that was switched off but still has its segment: the function has to give it back.
  update portal_private.email_lists set resend_id = 'seg_old' where key = 'competing';
  assert portal_private.email_sync_due(), 'due: a switched-off list still has a segment';
  update portal_private.email_lists set resend_id = null where key = 'competing';
end $$;

-- ---------------------------------------------------------------------------
-- Sending: organizers only, real world only
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c2102';
do $$
declare stmt text;
begin
  foreach stmt in array array[
    $q$select portal.admin_send_email('applicants', 'Hi', 'Hello', true)$q$,
    $q$select * from portal.admin_email_sends()$q$
  ] loop
    begin
      execute stmt;
      assert false, 'non-organizer ran: ' || stmt;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c2101';
do $$
declare
  v_test uuid;
  v_send uuid;
  v_state text;
begin
  assert (select array_agg(key) from portal.admin_email_lists()) = '{applicants,attendees,providers}',
         'only the lists that are on';
  assert (select ready and error is null and people = 2 and in_resend = 2
          from portal.admin_email_lists() where key = 'applicants'), 'applicants ready, 2/2';
  assert (select not ready and error = 'plan limit' and people = 1 and in_resend = 0
          from portal.admin_email_lists() where key = 'attendees'), 'attendees: no segment, with the reason';

  -- Validation.
  foreach v_state in array array['|Hello', 'Hi|', '  |Hello', 'Hi| ' || E'\n'] loop
    begin
      perform portal.admin_send_email('applicants', split_part(v_state, '|', 1), split_part(v_state, '|', 2), true);
      assert false, 'empty subject or message accepted: ' || v_state;
    exception when invalid_parameter_value then null;
    end;
  end loop;
  begin
    perform portal.admin_send_email('applicants', repeat('x', 151), 'Hello', true);
    assert false, 'long subject accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform portal.admin_send_email('organizers', 'Hi', 'Hello', true);
    assert false, 'sent to a list that is off';
  exception when invalid_parameter_value then null;
  end;

  -- A list Resend doesn't have yet can be tested, not emailed.
  perform portal.admin_send_email('attendees', 'Hi', 'Hello', true);
  begin
    perform portal.admin_send_email('attendees', 'Hi', 'Hello', false);
    assert false, 'sent to a list without a segment';
  exception when object_not_in_prerequisite_state then
    assert sqlerrm like '%list_not_ready%', sqlerrm;
  end;

  v_test := portal.admin_send_email('applicants', '  Doors open  ', E'First line\n\nSecond', true);
  v_send := portal.admin_send_email('applicants', 'Doors open', E'First line\n\nSecond', false);
  begin
    perform portal.admin_send_email('applicants', 'Doors open', 'Again', false);
    assert false, 'the same email went to the same list twice';
  exception when unique_violation then
    assert sqlerrm like '%already_sent%', sqlerrm;
  end;
  perform portal.admin_send_email('applicants', 'Doors open', 'A second test is fine', true);

  assert (select count(*) = 4 and count(*) filter (where is_test) = 3 and bool_and(status = 'queued')
            and bool_and(sender = 'Bo Boss')
          from portal.admin_email_sends()), 'four sends listed, three tests';
  assert (select list_name = 'Applicants' and subject = 'Doors open' and recipients = 2 and not is_test
          from portal.admin_email_sends() where id = v_send), 'the list send, subject trimmed';
end $$;

reset role;
do $$
declare
  v_send uuid;
begin
  assert (select count(*) from portal.audit_log where action = 'email.sent') = 1
     and (select count(*) from portal.audit_log where action = 'email.test_sent') = 3, 'audited';
  assert portal_private.email_sync_due(), 'due: sends waiting';

  -- The function takes tests first, each send once.
  assert (select count(*) = 3 and bool_and(test_to = 'boss@example.com' and reply_to = 'boss@example.com')
          from portal_private.email_sends_claim(true)), 'three tests claimed, to the organizer';
  assert not exists (select 1 from portal_private.email_sends_claim(true)), 'a test is claimed once';
  select id into strict v_send from portal_private.email_sends_claim(false)
  where test_to is null and segment_id = 'seg_applicants' and list_name = 'Applicants'
    and body = E'First line\n\nSecond';
  assert not exists (select 1 from portal_private.email_sends_claim(false)), 'a send is claimed once';
  assert not portal_private.email_sync_due(), 'nothing waiting';

  perform portal_private.email_send_finish(v_send, 'bc_1', null);
  perform portal_private.email_send_finish(s.id, null, 'Resend 403 validation_error: nope')
  from (select id from portal_private.email_sends where test_to is not null order by created_at limit 1) s;
  assert (select status = 'sent' and resend_id = 'bc_1' and finished_at is not null
          from portal_private.email_sends where id = v_send), 'sent';
  assert (select count(*) from portal_private.email_sends where status = 'failed' and error like 'Resend 403%') = 1,
         'a failure keeps its reason';

  -- Started and never reported back: shown as unknown after five minutes.
  update portal_private.email_sends set started_at = now() - interval '6 minutes' where status = 'sending';

  -- A failed send can be sent again; so can the same subject after ten minutes.
  update portal_private.email_sends set status = 'failed' where id = v_send;
end $$;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c2101';
do $$ begin
  assert (select count(*) from portal.admin_email_sends() where status = 'unknown') = 2, 'two never reported back';
  perform portal.admin_send_email('applicants', 'Doors open', 'After a failure', false);
end $$;

-- An empty list can't be emailed.
reset role;
update portal_private.email_lists set resend_id = 'seg_providers' where key = 'providers';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c2101';
do $$ begin
  perform portal.admin_send_email('providers', 'Hi', 'Hello', false);
  assert false, 'sent to an empty list';
exception when object_not_in_prerequisite_state then
  assert sqlerrm like '%list_empty%', sqlerrm;
end $$;

-- Switching a list off: its people stop counting and leave it at the next sync.
reset role;
update portal_private.email_lists set active = false where key = 'applicants';
do $$ begin
  assert (select count(*) = 2 and bool_and(lists = '{}' and not is_new)
          from portal_private.email_contacts_pending(50)), 'a switched-off list empties';
end $$;
update portal_private.email_lists set active = true where key = 'applicants';

-- Demo organizers: real world only.
do $$ begin
  insert into auth.users (id, email)
  select '00000000-0000-0000-0000-0000000c2199', founder::text from portal_private.demo_logins order by slot limit 1;
end $$;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-0000000c2199';
do $$
declare stmt text;
begin
  assert portal_private.viewer_is_demo() and portal_private.has_role('admin'), 'demo organizer';
  foreach stmt in array array[
    $q$select portal.admin_send_email('applicants', 'Hi', 'Hello', true)$q$,
    $q$select * from portal.admin_email_sends()$q$
  ] loop
    begin
      execute stmt;
      assert false, 'demo organizer ran: ' || stmt;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

reset role;
do $$ begin
  assert not has_function_privilege('authenticated', 'portal_private.email_sends_claim(boolean)', 'execute')
     and not has_function_privilege('authenticated', 'portal_private.email_send_finish(uuid, text, text)', 'execute'),
         'the send queue is for the function only';
  assert not has_function_privilege('anon', 'portal.admin_send_email(text, text, text, boolean)', 'execute')
     and not has_function_privilege('anon', 'portal.admin_email_sends()', 'execute'), 'anon can''t call';
  assert not has_table_privilege('authenticated', 'portal_private.email_sends', 'select'), 'sends are private';
end $$;

\echo 'email_send: all assertions passed'
rollback;
