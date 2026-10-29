-- Build step 3: Airtable Applications → portal (person + startup org + applicant entitlement +
-- starting categories). The edge function `airtable-sync` fetches records from Airtable and hands
-- each one, raw, to portal_private.sync_applicant(); all mapping lives here so it's tested in SQL.
-- Two triggers: at sign-in, when a login has no roles yet (looks up that email — instant access
-- for new applicants; Airtable's free plan has no script automations), and a nightly reconcile.
--
-- Record shape: Airtable REST with returnFieldsByFieldId=true, i.e.
--   {"id": "rec…", "createdTime": "…", "fields": {"fldl4hLg3TTkDHTcv": "a@b.com", …}}
-- Selects arrive as option names, checkboxes as true or absent.
--
-- Field IDs (base appYLepmTBjd39JSF, table tblkU3R3Cihaq2y9H, read 2026-10-28):
--   fldm8rCP9nxrArM9w first name          fldKIeBxDFUK5Nu1T last name
--   fldl4hLg3TTkDHTcv email               fldqfJCvfloLTnLzq country code ("+1 (USA/Canada)")
--   fldeyqzPbv5eiaTTo cell/WhatsApp       fldIJMICTxvwc9NWS LinkedIn URL
--   fldawhtwvqzetl0H4 company name        fldbhp82TmEDwMAXW title
--   fldKth432mIj9GXAC company website     fld4HLkZ1GNeCNrBq startup stage
--   fldjjx3atcBH1T9q5 startup sector(s)   fldCijCmQR0qscHjV sector other (specify)
--   fldDoGZMlAFjHmW46 Business Description (INPUT-01)
--   fldr4ktROEq4KKh3Y Startup Differentiation (INPUT-02)
--   fldWC8PdcjHdUPKcB What types of outside support… (INPUT-03, → support_categories.airtable_label)
--   fldsx9NbWMgcSRLfP Partner Connections Consent (→ people.expo_opt_in)
--
-- Rules
--   * Idempotent: re-running a record (automation retry, nightly reconcile) changes nothing new.
--   * Airtable fills blanks only. Once a field has a value in the portal, the portal owns it
--     (applicants will edit their profile there). Email is never rewritten: the auth trigger owns it.
--   * The person is this record's person if one exists, else whoever has the email (same founder
--     applying twice, or a provider who later applies) — one person, many orgs and entitlements.
--   * Starting categories and expo_opt_in are applied once, when the record's applicant entitlement
--     is first created. Later edits in Airtable don't override choices made in the portal.
--     expo_opt_in = the consent checkbox; unchecked or absent (applications from before the field
--     existed) means no consent, so the person stays out of matching until they opt in.
--   * A revoked entitlement stays revoked (admin decision); the sync doesn't re-grant it.

create or replace function portal_private.sync_applicant(rec jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  f          jsonb := coalesce(rec -> 'fields', '{}'::jsonb);
  v_rec      text := rec ->> 'id';
  v_email    extensions.citext := nullif(btrim(f ->> 'fldl4hLg3TTkDHTcv'), '')::extensions.citext;
  v_first    text := nullif(btrim(f ->> 'fldm8rCP9nxrArM9w'), '');
  v_last     text := nullif(btrim(f ->> 'fldKIeBxDFUK5Nu1T'), '');
  v_linkedin text := nullif(btrim(f ->> 'fldIJMICTxvwc9NWS'), '');
  v_phone    text := nullif(btrim(f ->> 'fldeyqzPbv5eiaTTo'), '');
  v_cc       text := substring(f ->> 'fldqfJCvfloLTnLzq' from '^\+\d+');
  v_company  text := coalesce(nullif(btrim(f ->> 'fldawhtwvqzetl0H4'), ''), '(no company name)');
  v_website  text := nullif(btrim(f ->> 'fldKth432mIj9GXAC'), '');
  v_desc     text := nullif(btrim(f ->> 'fldDoGZMlAFjHmW46'), '');
  v_diff     text := nullif(btrim(f ->> 'fldr4ktROEq4KKh3Y'), '');
  v_stage    text := nullif(btrim(f ->> 'fld4HLkZ1GNeCNrBq'), '');
  v_title    text := nullif(btrim(f ->> 'fldbhp82TmEDwMAXW'), '');
  v_consent  boolean := coalesce((f ->> 'fldsx9NbWMgcSRLfP')::boolean, false);
  v_sectors  text[];
  v_labels   text[];
  v_unknown  text[];
  v_person   uuid;
  v_org      uuid;
  v_ent      uuid;
  v_first_app boolean;
begin
  if v_rec is null or v_rec !~ '^rec[A-Za-z0-9]{14}$' then
    raise exception 'sync_applicant: not an Airtable record id: %', coalesce(v_rec, '(null)');
  end if;
  if v_email is null then
    return jsonb_build_object('record_id', v_rec, 'status', 'skipped', 'reason', 'no email');
  end if;
  if v_phone is not null and v_phone !~ '^\+' and v_cc is not null then
    v_phone := v_cc || ' ' || v_phone;
  end if;

  select coalesce(array_agg(btrim(s)) filter (where btrim(s) <> ''), '{}') into v_sectors
  from jsonb_array_elements_text(coalesce(f -> 'fldjjx3atcBH1T9q5', '[]'::jsonb)) s;
  if nullif(btrim(f ->> 'fldCijCmQR0qscHjV'), '') is not null then
    v_sectors := v_sectors || btrim(f ->> 'fldCijCmQR0qscHjV');
  end if;
  select coalesce(array_agg(s), '{}') into v_labels
  from jsonb_array_elements_text(coalesce(f -> 'fldWC8PdcjHdUPKcB', '[]'::jsonb)) s;

  -- Person
  select id into v_person from portal.people where airtable_record_id = v_rec;
  if v_person is null then
    select id into v_person from portal.people where email operator(extensions.=) v_email;
  end if;
  if v_person is null then
    insert into portal.people (email, first_name, last_name, phone, linkedin_url, airtable_record_id)
    values (v_email, v_first, v_last, v_phone, v_linkedin, v_rec)
    returning id into v_person;
  else
    update portal.people p set
      first_name   = coalesce(p.first_name, v_first),
      last_name    = coalesce(p.last_name, v_last),
      phone        = coalesce(p.phone, v_phone),
      linkedin_url = coalesce(p.linkedin_url, v_linkedin),
      airtable_record_id = coalesce(p.airtable_record_id, v_rec)
    where p.id = v_person;
  end if;

  -- Startup org (one per application)
  select id into v_org from portal.organizations where airtable_record_id = v_rec;
  if v_org is null then
    insert into portal.organizations
      (kind, name, website_url, description, differentiation, stage, sectors, airtable_record_id)
    values ('startup', v_company, v_website, v_desc, v_diff, v_stage, v_sectors, v_rec)
    returning id into v_org;
  else
    update portal.organizations o set
      website_url     = coalesce(o.website_url, v_website),
      description     = coalesce(o.description, v_desc),
      differentiation = coalesce(o.differentiation, v_diff),
      stage           = coalesce(o.stage, v_stage),
      sectors         = case when cardinality(o.sectors) = 0 then v_sectors else o.sectors end
    where o.id = v_org;
  end if;

  insert into portal.memberships (person_id, org_id, title, is_primary)
  values (v_person, v_org, v_title, true)
  on conflict (person_id, org_id) do nothing;

  -- Applicant entitlement; its creation is the "onboarding" moment.
  v_first_app := not exists (
    select 1 from portal.entitlements
    where person_id = v_person and role = 'applicant' and source = 'airtable'
  );
  insert into portal.entitlements (person_id, role, source, source_ref)
  values (v_person, 'applicant', 'airtable', v_rec)
  on conflict (source, source_ref, role) do nothing
  returning id into v_ent;

  select coalesce(array_agg(l), '{}') into v_unknown
  from unnest(v_labels) l
  where not exists (select 1 from portal.support_categories c where c.airtable_label = l);

  if v_ent is not null then
    -- Opt-in before categories: the matching trigger on person_categories reads it.
    if v_first_app then
      update portal.people set expo_opt_in = v_consent where id = v_person;
    end if;
    insert into portal.person_categories (person_id, category)
    select v_person, c.slug from portal.support_categories c
    where c.airtable_label = any (v_labels) and c.active
    on conflict do nothing;

    insert into portal.audit_log (person_id, action, detail)
    values (v_person, 'airtable_sync.onboarded',
            jsonb_build_object('record_id', v_rec, 'org_id', v_org, 'categories', to_jsonb(v_labels),
                               'consent', v_consent));
  end if;

  return jsonb_strip_nulls(jsonb_build_object(
    'record_id', v_rec,
    'status', case when v_ent is not null then 'created' else 'updated' end,
    'person_id', v_person,
    'org_id', v_org,
    'unknown_categories', case when cardinality(v_unknown) > 0 then to_jsonb(v_unknown) end
  ));
end $$;

revoke execute on function portal_private.sync_applicant(jsonb) from public, anon, authenticated;
grant execute on function portal_private.sync_applicant(jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Onboarding email ("your portal is ready", with the link). Sent by the same edge function,
-- once per person who hasn't signed in yet, only while the organizer switch is on — so turning
-- it on at launch sends the backlog to everyone who applied before, and nobody gets an email for
-- a portal that isn't open.
-- ---------------------------------------------------------------------------
insert into portal.settings (key, value) values ('onboarding_emails_enabled', 'false'::jsonb)
on conflict (key) do nothing;

create table portal_private.onboarding_emails (
  person_id uuid primary key references portal.people (id) on delete cascade,
  sent_at   timestamptz not null default now(),
  email_id  text                                  -- Resend message id
);
revoke all on portal_private.onboarding_emails from public, anon, authenticated;
grant select, insert on portal_private.onboarding_emails to service_role;

create or replace function portal_private.pending_onboarding_emails(max_rows int default 50)
returns table (person_id uuid, email text, first_name text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.email::text, p.first_name
  from portal.people p
  where coalesce((select value = 'true'::jsonb from portal.settings
                  where key = 'onboarding_emails_enabled'), false)
    and exists (select 1 from portal.entitlements e
                where e.person_id = p.id and e.role = 'applicant' and e.revoked_at is null)
    and not exists (select 1 from portal_private.onboarding_emails o where o.person_id = p.id)
    and p.auth_user_id is null              -- already signed in: they've found the portal
  order by p.created_at
  limit max_rows;
$$;

revoke execute on function portal_private.pending_onboarding_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_onboarding_emails(int) to service_role;

-- ---------------------------------------------------------------------------
-- Sign-in lookup throttle. A login with no roles asks the edge function to look its email up in
-- Airtable; this decides whether that costs an Airtable call (free plan: 1,000 a month). No if the
-- person is already an Airtable applicant (the nightly run keeps them current) or was looked up
-- in the last minute.
-- ---------------------------------------------------------------------------
create table portal_private.airtable_lookups (
  email        extensions.citext primary key,
  looked_up_at timestamptz not null default now()
);
revoke all on portal_private.airtable_lookups from public, anon, authenticated;

create or replace function portal_private.claim_airtable_lookup(p_email text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_email extensions.citext := nullif(btrim(p_email), '')::extensions.citext;
begin
  if v_email is null then return false; end if;
  if exists (
    select 1 from portal.people p
    join portal.entitlements e on e.person_id = p.id
    where p.email operator(extensions.=) v_email and e.role = 'applicant' and e.source = 'airtable'
  ) then
    return false;
  end if;
  insert into portal_private.airtable_lookups as l (email) values (v_email)
  on conflict (email) do update set looked_up_at = now()
    where l.looked_up_at < now() - interval '1 minute';
  return found;
end $$;

revoke execute on function portal_private.claim_airtable_lookup(text) from public, anon, authenticated;
grant execute on function portal_private.claim_airtable_lookup(text) to service_role;
