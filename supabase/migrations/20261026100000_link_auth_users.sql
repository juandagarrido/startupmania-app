-- Build step 2: link each login (auth.users) to its portal.people row.
--
-- A person is matched by email, case-insensitively (people.email is citext). Applicants usually
-- exist before they first sign in (Airtable sync), so the login just gets attached; anyone else
-- gets a bare people row. Access is still decided by portal.entitlements only — a login with a
-- person and no entitlements sees the "no access yet" screen.
--
-- Supabase links Google and email-code sign-ins for the same verified address to ONE auth user
-- (automatic identity linking), so this normally fires once per address. If two auth users ever
-- carry the same email (e.g. an unverified OAuth email), the second never takes over a person
-- already linked to the first; an admin sorts that out.

create or replace function portal.link_auth_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_email   extensions.citext := nullif(btrim(new.email), '')::extensions.citext;
  v_current uuid;  -- person already linked to this login (email change, re-run)
  v_target  uuid;  -- person whose email matches the login's email
  v_owner   uuid;  -- login already linked to v_target, if any
begin
  if v_email is null then return new; end if;  -- phone-only / anonymous logins: nothing to link

  select id into v_current from portal.people where auth_user_id = new.id;
  -- operator(extensions.=) keeps the comparison citext even with an empty search_path.
  select id, auth_user_id into v_target, v_owner
  from portal.people where email operator(extensions.=) v_email;

  if v_target is not null then
    if v_owner is null then
      -- Email moved to an address that already has a person: the login follows the address.
      if v_current is not null then
        update portal.people set auth_user_id = null where id = v_current;
      end if;
      update portal.people set auth_user_id = new.id where id = v_target and auth_user_id is null;
    end if;
    -- v_owner = new.id: already linked. Any other owner: leave both alone.
  elsif v_current is not null then
    -- Email changed to an address no person has: keep the same person, update their email.
    update portal.people set email = v_email where id = v_current;
  else
    insert into portal.people (email, auth_user_id) values (v_email, new.id)
    on conflict (email) do update set auth_user_id = excluded.auth_user_id
      where portal.people.auth_user_id is null;
  end if;
  return new;
exception when others then
  -- Never block a sign-in over this; /app shows "no access" and the warning lands in the logs.
  raise warning 'portal.link_auth_user(%): % (%)', new.id, sqlerrm, sqlstate;
  return new;
end $$;

revoke execute on function portal.link_auth_user() from public, anon, authenticated;

drop trigger if exists trg_portal_link_auth_user on auth.users;
create trigger trg_portal_link_auth_user
after insert or update of email on auth.users
for each row
when (new.email is not null)
execute function portal.link_auth_user();

-- The link is owned by the trigger (and later the admin), not the user: people may only edit
-- their own profile fields, not email / auth_user_id / airtable_record_id.
revoke update on portal.people from authenticated;
grant update (first_name, last_name, phone, linkedin_url, expo_opt_in) on portal.people to authenticated;

-- Link logins that already exist (e.g. created by hand before this migration).
update portal.people p set auth_user_id = u.id
from auth.users u
where p.auth_user_id is null
  and p.email operator(extensions.=) nullif(btrim(u.email), '')::extensions.citext
  and not exists (select 1 from portal.people q where q.auth_user_id = u.id);

insert into portal.people (email, auth_user_id)
select nullif(btrim(u.email), '')::extensions.citext, u.id
from auth.users u
where nullif(btrim(u.email), '') is not null
  and not exists (select 1 from portal.people q where q.auth_user_id = u.id)
on conflict (email) do nothing;
