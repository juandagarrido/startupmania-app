-- One exception to "no email for demo people": the end-to-end test of the intro email.
--
-- A demo introduction is emailed only when BOTH the founder and the provider are demo people who
-- have signed in (auth_user_id set), i.e. the plus-address demo logins, whose inboxes we own.
-- Sample people (@example.com) never sign in, so they're never emailed, and onboarding emails
-- still skip demo people entirely. Approving Lakefront Legal as juanda+demo@ emails
-- juanda+demo-provider@ (Reply-To juanda+demo@). Same daily cap as real intros.
--
-- Same as 20261130000000_demo_world.sql otherwise.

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
  category_labels text[]
)
language sql stable security definer set search_path = '' as $$
  select i.match_id, pp.email::text, pp.first_name, po.name,
         fp.first_name, fp.last_name, fp.email::text,
         (select o.name from portal.memberships m join portal.organizations o on o.id = m.org_id
          where m.person_id = fp.id and o.kind = 'startup'
          order by m.is_primary desc, m.created_at desc limit 1),
         array(select sc.label from portal.support_categories sc
               where sc.slug = any (mt.categories) order by sc.sort, sc.slug)
  from portal.introductions i
  join portal.matches mt on mt.id = i.match_id
  join portal.providers pr on pr.id = mt.provider_id
  join portal.people pp on pp.id = pr.person_id
  join portal.organizations po on po.id = pr.org_id
  join portal.people fp on fp.id = mt.person_id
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
  limit greatest(0, least(max_rows, 60 - (
    select count(*) from portal_private.intro_emails s where s.sent_at > now() - interval '24 hours'
  )::int));
$$;
revoke execute on function portal_private.pending_intro_emails(int) from public, anon, authenticated;
grant execute on function portal_private.pending_intro_emails(int) to service_role;
