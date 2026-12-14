-- No daily cap on intro emails (Juanda, Dec 14: build as if Resend is on the paid plan).
--
-- The cap (portal.settings.intro_emails_daily_cap, 60 per 24 hours) existed because Resend's free
-- tier allows 100 emails a day, shared with sign-in codes. It goes: every waiting intro is sent,
-- 25 per run (the function's batch), as soon as it's approved. Everything else about the queue is
-- unchanged (the on/off switch, demo rule, 5 tries 10 minutes apart).
--
-- While the Resend account is still on the free plan, Resend's own 100/day is the limit: an intro
-- it refuses is retried like any other failure (5 tries), then needs a hand.

create or replace function portal_private.pending_intro_emails(max_rows int default 25)
returns table (
  match_id uuid,
  provider_email text,
  provider_first_name text,
  business_name text,
  founder_first_name text,
  founder_last_name text,
  founder_email text,
  startup_name text,
  category_labels text[],
  founder_one_liner text,  -- theirs; else the first 200 characters of their Airtable description
  founder_status text,     -- competing | applicant | exploring | attending
  founder_link text,       -- LinkedIn; else their startup's website
  requested boolean        -- they asked from the directory (vs approving a match)
)
language sql stable security definer set search_path = '' as $$
  select i.match_id, pp.email::text, pp.first_name, po.name,
         fp.first_name, fp.last_name, fp.email::text,
         so.name,
         array(select sc.label from portal.support_categories sc
               where sc.slug = any (mt.categories) order by sc.sort, sc.slug),
         coalesce(fp.one_liner,
                  nullif(left(btrim(regexp_replace(so.description, '\s+', ' ', 'g')), 200), '')),
         case
           when exists (select 1 from portal.entitlements e where e.person_id = fp.id
                        and e.revoked_at is null and e.role = 'competing_founder') then 'competing'
           when exists (select 1 from portal.entitlements e where e.person_id = fp.id
                        and e.revoked_at is null and e.role = 'applicant') then 'applicant'
           when fp.exploring_idea then 'exploring'
           else 'attending'
         end,
         coalesce(fp.linkedin_url, so.website_url),
         mt.requested_at is not null
  from portal.introductions i
  join portal.matches mt on mt.id = i.match_id
  join portal.providers pr on pr.id = mt.provider_id
  join portal.people pp on pp.id = pr.person_id
  join portal.organizations po on po.id = pr.org_id
  join portal.people fp on fp.id = mt.person_id
  left join lateral (
    select o.name, o.description, o.website_url
    from portal.memberships m join portal.organizations o on o.id = m.org_id
    where m.person_id = fp.id and o.kind = 'startup'
    order by m.is_primary desc, m.created_at desc limit 1
  ) so on true
  left join portal_private.intro_emails e on e.match_id = i.match_id
  where coalesce((select value = 'true'::jsonb from portal.settings
                  where key = 'intro_emails_enabled'), false)
    and ((not pp.is_demo and not fp.is_demo)
         or (pp.is_demo and fp.is_demo
             and pp.auth_user_id is not null and fp.auth_user_id is not null))
    and e.sent_at is null
    and coalesce(e.attempts, 0) < 5
    and (e.last_attempt_at is null or e.last_attempt_at < now() - interval '10 minutes')
  order by i.created_at
  limit greatest(0, max_rows);
$$;
revoke execute on function portal_private.pending_intro_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_intro_emails(int) to service_role;

delete from portal.settings where key = 'intro_emails_daily_cap';
