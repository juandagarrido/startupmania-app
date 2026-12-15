import { queryOptions } from "@tanstack/react-query";

import type { Role } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";

type Source = Database["portal"]["Enums"]["entitlement_source"];
type OrgKind = Database["portal"]["Enums"]["org_kind"];

/** Every read here relies on admin RLS; every write goes through a portal.admin_* RPC. */

export type AdminEntitlement = {
  id: string;
  role: Role;
  source: Source;
  sourceRef: string | null;
  grantedAt: string;
  revokedAt: string | null;
};
export type AdminOrg = { id: string; name: string; kind: OrgKind };
export type AdminPerson = {
  id: string;
  email: string;
  name: string;
  signedIn: boolean;
  createdAt: string;
  entitlements: AdminEntitlement[];
  orgs: (AdminOrg & { isPrimary: boolean })[];
};

const PAGE = 50;

/** PostgREST `or` filters treat , ( ) as syntax; keep the search to plain text. */
const clean = (q: string) => q.replace(/[,()*%\\]/g, " ").trim();

export const adminPeopleQuery = (search: string, role: Role | null) =>
  queryOptions({
    queryKey: ["admin_people", search, role],
    queryFn: async (): Promise<{ people: AdminPerson[]; total: number }> => {
      const select =
        "id, email, first_name, last_name, auth_user_id, created_at, " +
        "entitlements!entitlements_person_id_fkey(id, role, source, source_ref, granted_at, revoked_at), " +
        "memberships!memberships_person_id_fkey(is_primary, organizations(id, name, kind))" +
        (role ? ", has:entitlements!entitlements_person_id_fkey!inner(role)" : "");
      let q = supabase
        .from("people")
        .select(select, { count: "exact" })
        .order("created_at", { ascending: false })
        .limit(PAGE);
      const s = clean(search);
      if (s) q = q.or(`email.ilike.%${s}%,first_name.ilike.%${s}%,last_name.ilike.%${s}%`);
      if (role) q = q.eq("has.role", role).is("has.revoked_at", null);
      const { data, error, count } = await q;
      if (error) throw error;
      type Row = {
        id: string;
        email: string;
        first_name: string | null;
        last_name: string | null;
        auth_user_id: string | null;
        created_at: string;
        entitlements: {
          id: string;
          role: Role;
          source: Source;
          source_ref: string | null;
          granted_at: string;
          revoked_at: string | null;
        }[];
        memberships: { is_primary: boolean; organizations: AdminOrg | null }[];
      };
      const people = (data as unknown as Row[]).map((p) => ({
        id: p.id,
        email: p.email,
        name: [p.first_name, p.last_name].filter(Boolean).join(" "),
        signedIn: p.auth_user_id !== null,
        createdAt: p.created_at,
        entitlements: p.entitlements
          .map((e) => ({
            id: e.id,
            role: e.role,
            source: e.source,
            sourceRef: e.source_ref,
            grantedAt: e.granted_at,
            revokedAt: e.revoked_at,
          }))
          .sort((a, b) => Number(a.revokedAt !== null) - Number(b.revokedAt !== null)),
        orgs: p.memberships.flatMap((m) =>
          m.organizations ? [{ ...m.organizations, isPrimary: m.is_primary }] : [],
        ),
      }));
      return { people, total: count ?? people.length };
    },
  });

export const orgSearchQuery = (search: string) =>
  queryOptions({
    queryKey: ["admin_orgs", search],
    enabled: clean(search).length >= 2,
    queryFn: async (): Promise<AdminOrg[]> => {
      const { data, error } = await supabase
        .from("organizations")
        .select("id, name, kind")
        .ilike("name", `%${clean(search)}%`)
        .order("name")
        .limit(8);
      if (error) throw error;
      return data;
    },
  });

/** Problems worth their own message; anything else is a generic error. */
export type AdminProblem = "lastAdmin" | "provider" | "other";
function problem(error: { message: string } | null): AdminProblem | null {
  if (!error) return null;
  console.error(error);
  if (error.message.includes("last organizer")) return "lastAdmin";
  if (error.message.includes("listing instead")) return "provider";
  return "other";
}

export async function grantRole(personId: string, role: Role) {
  const { error } = await supabase.rpc("admin_grant_role", { p_person: personId, p_role: role });
  return problem(error);
}

export async function revokeEntitlement(entitlementId: string) {
  const { error } = await supabase.rpc("admin_revoke_entitlement", {
    p_entitlement: entitlementId,
  });
  return problem(error);
}

export async function setMembership(personId: string, orgId: string, member: boolean) {
  const { error } = await supabase.rpc("admin_set_membership", {
    p_person: personId,
    p_org: orgId,
    p_member: member,
  });
  return problem(error);
}

// ---------------------------------------------------------------------------
// Expo settings
// ---------------------------------------------------------------------------
export const expoCloseQuery = queryOptions({
  queryKey: ["expo_close_at"],
  queryFn: async (): Promise<string | null> => {
    const { data, error } = await supabase
      .from("settings")
      .select("value")
      .eq("key", "expo_match_close_at")
      .maybeSingle();
    if (error) throw error;
    return typeof data?.value === "string" ? data.value : null;
  },
});

/** Demo organizers only (the DB checks): wipe and re-seed the demo world. */
export async function resetDemo() {
  const { error } = await supabase.rpc("admin_reset_demo");
  return problem(error);
}

export async function setExpoClose(at: string | null) {
  // The generated type says string; null clears the date (the function takes NULL).
  const { error } = await supabase.rpc("admin_set_expo_close", { p_at: at as string });
  return problem(error);
}

// ---------------------------------------------------------------------------
// Access requests ("I bought a ticket")
// ---------------------------------------------------------------------------
export type RequestStatus = "pending" | "approved" | "declined";
export type AdminRequest = {
  id: string;
  ticket: Role;
  orderEmail: string | null;
  note: string | null;
  status: RequestStatus;
  createdAt: string;
  decidedAt: string | null;
  person: { id: string; email: string; name: string };
};

export const adminRequestsQuery = queryOptions({
  queryKey: ["admin_requests"],
  queryFn: async (): Promise<AdminRequest[]> => {
    const { data, error } = await supabase
      .from("access_requests")
      .select(
        "id, ticket, order_email, note, status, created_at, decided_at, people!access_requests_person_id_fkey(id, email, first_name, last_name)",
      )
      .order("created_at", { ascending: false })
      .limit(100);
    if (error) throw error;
    return data.map((r) => ({
      id: r.id,
      ticket: r.ticket,
      orderEmail: r.order_email,
      note: r.note,
      status: r.status as RequestStatus,
      createdAt: r.created_at,
      decidedAt: r.decided_at,
      person: {
        id: r.people?.id ?? "",
        email: r.people?.email ?? "",
        name: [r.people?.first_name, r.people?.last_name].filter(Boolean).join(" "),
      },
    }));
  },
});

export async function decideRequest(requestId: string, approve: boolean, role: Role) {
  const { error } = await supabase.rpc("admin_decide_access_request", {
    p_request: requestId,
    p_approve: approve,
    p_role: role,
  });
  return problem(error);
}

// ---------------------------------------------------------------------------
// Bevy tickets (real organizers only). Bevy masks emails, so a scheduled task pulls the attendee
// list and the DB pairs each unclaimed ticket with logins whose email fits the mask.
// ---------------------------------------------------------------------------
/** A ticket role, "listing:directory" / "listing:matching" (Expo listing paid), or null (unknown type). */
export type BevyKind = Role | "listing:directory" | "listing:matching" | null;

export type BevyMatch = {
  attendeeId: string;
  ticketTitle: string;
  kind: BevyKind;
  /** Name on the ticket, as Bevy has it. */
  ticketName: string;
  maskedEmail: string;
  registeredAt: string | null;
  personId: string;
  personEmail: string;
  personName: string;
  /** Same first and last name as the account (accents and case ignored). */
  nameMatch: boolean;
  /**
   * Which email fits the mask: their sign-in email, the order email on their request, or the
   * email their listing says they paid with.
   */
  via: "email" | "order_email" | "payment_email";
  requestId: string | null;
  providerId: string | null;
};

export const isListingKind = (k: BevyKind) => typeof k === "string" && k.startsWith("listing:");

export const adminBevyMatchesQuery = queryOptions({
  queryKey: ["admin_bevy_matches"],
  queryFn: async (): Promise<BevyMatch[]> => {
    const { data, error } = await supabase.rpc("admin_bevy_matches");
    if (error) throw error;
    // The generator types nullable columns as non-null; treat them as possibly null.
    return data.map((m) => ({
      attendeeId: m.attendee_id,
      ticketTitle: m.ticket_title,
      kind: (m.kind ?? null) as BevyKind,
      ticketName: m.ticket_name ?? "",
      maskedEmail: m.masked_email,
      registeredAt: m.registered_at ?? null,
      personId: m.person_id,
      personEmail: m.person_email,
      personName: m.person_name ?? "",
      nameMatch: m.name_match,
      via: m.via as BevyMatch["via"],
      requestId: m.request_id ?? null,
      providerId: m.provider_id ?? null,
    }));
  },
});

export type UnmatchedListingTicket = {
  attendeeId: string;
  ticketName: string;
  maskedEmail: string;
  ticketTitle: string;
  kind: BevyKind;
  registeredAt: string | null;
};

/** Listing tickets paid in Bevy that no listing's email fits yet (paid before signing up, or another email). */
export const adminUnmatchedListingsQuery = queryOptions({
  queryKey: ["admin_bevy_unmatched_listings"],
  queryFn: async (): Promise<UnmatchedListingTicket[]> => {
    const { data, error } = await supabase.rpc("admin_bevy_unmatched_listings");
    if (error) throw error;
    return data.map((t) => ({
      attendeeId: t.attendee_id,
      ticketName: t.ticket_name ?? "",
      maskedEmail: t.masked_email ?? "",
      ticketTitle: t.ticket_title ?? "",
      kind: (t.kind ?? null) as BevyKind,
      registeredAt: t.registered_at ?? null,
    }));
  },
});

export type BevyTicket = {
  attendeeId: string;
  name: string;
  maskedEmail: string;
  ticketTitle: string;
  registeredAt: string | null;
};

/** Unclaimed tickets, for finding someone's ticket by name when their email doesn't fit. */
export const adminUnclaimedTicketsQuery = queryOptions({
  queryKey: ["admin_bevy_tickets"],
  queryFn: async (): Promise<BevyTicket[]> => {
    const { data, error } = await supabase
      .from("bevy_tickets")
      .select("attendee_id, first_name, last_name, masked_email, ticket_title, registered_at")
      .is("claimed_by", null)
      .is("gone_at", null)
      .not("ticket_title", "is", null)
      .order("last_name")
      .limit(2000);
    if (error) throw error;
    return data.map((t) => ({
      attendeeId: t.attendee_id,
      name: [t.first_name, t.last_name].filter(Boolean).join(" "),
      maskedEmail: t.masked_email ?? "",
      ticketTitle: t.ticket_title ?? "",
      registeredAt: t.registered_at,
    }));
  },
});

export type AutoClaim = {
  attendeeId: string;
  ticketTitle: string;
  ticketName: string;
  maskedEmail: string;
  claimedAt: string;
  person: { email: string; name: string };
};

/** Tickets confirmed by the clear-case rule (newest first), so organizers can undo a wrong one. */
export const adminAutoClaimsQuery = queryOptions({
  queryKey: ["admin_bevy_auto_claims"],
  queryFn: async (): Promise<AutoClaim[]> => {
    const { data, error } = await supabase
      .from("bevy_tickets")
      .select(
        "attendee_id, ticket_title, first_name, last_name, masked_email, claimed_at, people!bevy_tickets_claimed_by_fkey(email, first_name, last_name)",
      )
      .eq("claimed_auto", true)
      .order("claimed_at", { ascending: false })
      .limit(50);
    if (error) throw error;
    return data.map((t) => ({
      attendeeId: t.attendee_id,
      ticketTitle: t.ticket_title ?? "",
      ticketName: [t.first_name, t.last_name].filter(Boolean).join(" "),
      maskedEmail: t.masked_email ?? "",
      claimedAt: t.claimed_at ?? "",
      person: {
        email: t.people?.email ?? "",
        name: [t.people?.first_name, t.people?.last_name].filter(Boolean).join(" "),
      },
    }));
  },
});

/** Undo a confirmed ticket: its role or payment goes; it never confirms itself again. */
export async function releaseBevyTicket(attendeeId: string) {
  const { error } = await supabase.rpc("admin_release_bevy_ticket", { p_ticket: attendeeId });
  if (error) {
    console.error(error);
    return "other" as const;
  }
  return null;
}

export type BevyStatus = {
  lastSuccessAt: string | null;
  lastRunAt: string | null;
  lastRunOk: boolean | null;
  lastError: string | null;
  tickets: number;
  unclaimed: number;
};

export const bevyStatusQuery = queryOptions({
  queryKey: ["admin_bevy_status"],
  queryFn: async (): Promise<BevyStatus> => {
    const { data, error } = await supabase.rpc("admin_bevy_status");
    if (error) throw error;
    const r = data[0];
    return {
      lastSuccessAt: r?.last_success_at ?? null,
      lastRunAt: r?.last_run_at ?? null,
      lastRunOk: r?.last_run_ok ?? null,
      lastError: r?.last_error ?? null,
      tickets: r?.tickets ?? 0,
      unclaimed: r?.unclaimed ?? 0,
    };
  },
});

export type ClaimProblem = "claimed" | "noListing" | "pickRole" | "other";

/**
 * Confirm a Bevy ticket for a person: grants the ticket's role (or `role`), or marks their Expo
 * listing paid (role "provider"). Approves their pending access request, if any.
 */
export async function claimBevyTicket(
  attendeeId: string,
  personId: string,
  role?: Role,
): Promise<ClaimProblem | null> {
  const { error } = await supabase.rpc("admin_claim_bevy_ticket", {
    p_ticket: attendeeId,
    p_person: personId,
    ...(role ? { p_role: role } : {}),
  });
  if (!error) return null;
  console.error(error);
  if (error.message.includes("already claimed")) return "claimed";
  if (error.message.includes("no Expo listing")) return "noListing";
  if (error.message.includes("pick a role")) return "pickRole";
  return "other";
}

/** Everything a confirmed ticket can change. */
export const BEVY_QUERY_KEYS = [
  ["admin_bevy_matches"],
  ["admin_bevy_unmatched_listings"],
  ["admin_bevy_auto_claims"],
  ["admin_bevy_tickets"],
  ["admin_bevy_status"],
  ["admin_requests"],
  ["admin_people"],
  ["admin_providers"],
  ["admin_provider_payments"],
];

// ---------------------------------------------------------------------------
// Airtable sync status (real organizers only; portal.admin_sync_status)
// ---------------------------------------------------------------------------
export type SyncStatus = {
  lastSuccessAt: string | null;
  lastRunAt: string | null;
  lastRunOk: boolean | null;
  lastError: string | null;
  failuresSinceSuccess: number;
  failedLookups24h: number;
};

export const syncStatusQuery = queryOptions({
  queryKey: ["admin_sync_status"],
  queryFn: async (): Promise<SyncStatus> => {
    const { data, error } = await supabase.rpc("admin_sync_status");
    if (error) throw error;
    const r = data[0];
    // The generator types nullable columns as non-null; treat them as possibly null.
    return {
      lastSuccessAt: r?.last_success_at ?? null,
      lastRunAt: r?.last_run_at ?? null,
      lastRunOk: r?.last_run_ok ?? null,
      lastError: r?.last_error ?? null,
      failuresSinceSuccess: r?.failures_since_success ?? 0,
      failedLookups24h: r?.failed_lookups_24h ?? 0,
    };
  },
});

// ---------------------------------------------------------------------------
// Email lists (real organizers only). One Resend segment per active list, filled from roles by
// the email-lists-sync function, which also sends what organizers write in /admin → Emails.
// ---------------------------------------------------------------------------
export type EmailList = {
  key: string;
  name: string;
  /** People who belong on the list right now. */
  people: number;
  /** How many of them Resend has so far. */
  inResend: number;
  /** Resend has this list (it can be emailed). */
  ready: boolean;
  /** Why Resend doesn't have it yet, if it said. */
  error: string | null;
};

export const adminEmailListsQuery = queryOptions({
  queryKey: ["admin_email_lists"],
  queryFn: async (): Promise<EmailList[]> => {
    const { data, error } = await supabase.rpc("admin_email_lists");
    if (error) throw error;
    return data.map((l) => ({
      key: l.key,
      name: l.name,
      people: l.people,
      inResend: l.in_resend,
      ready: l.ready,
      // The generator types nullable columns as non-null.
      error: (l.error as string | null) ?? null,
    }));
  },
});

export type EmailSend = {
  id: string;
  listName: string;
  subject: string;
  isTest: boolean;
  /** queued | sending | sent | failed | unknown (started, never reported back) */
  status: string;
  createdAt: string;
  recipients: number | null;
  error: string | null;
  sender: string | null;
};

export const adminEmailSendsQuery = queryOptions({
  queryKey: ["admin_email_sends"],
  queryFn: async (): Promise<EmailSend[]> => {
    const { data, error } = await supabase.rpc("admin_email_sends");
    if (error) throw error;
    return data.map((s) => ({
      id: s.id,
      listName: s.list_name,
      subject: s.subject,
      isTest: s.is_test,
      status: s.status,
      createdAt: s.created_at,
      recipients: (s.recipients as number | null) ?? null,
      error: (s.error as string | null) ?? null,
      sender: (s.sender as string | null) ?? null,
    }));
  },
});

/** Queue an email to a list (or a test to the organizer). Returns what went wrong, if anything. */
export async function sendEmail(list: string, subject: string, body: string, test: boolean) {
  const { error } = await supabase.rpc("admin_send_email", {
    p_list: list,
    p_subject: subject,
    p_body: body,
    p_test: test,
  });
  if (!error) return null;
  console.error(error);
  if (error.message.includes("list_not_ready")) return "notReady" as const;
  if (error.message.includes("list_empty")) return "empty" as const;
  if (error.message.includes("already_sent")) return "duplicate" as const;
  return "other" as const;
}

export type EmailSyncStatus = {
  /** People whose lists in Resend are out of date. */
  pending: number;
  /** Addresses Resend rejected (retried hourly). */
  failing: number;
  lastRunAt: string | null;
  lastRunOk: boolean | null;
  lastError: string | null;
  lastSuccessAt: string | null;
};

export const adminEmailSyncStatusQuery = queryOptions({
  queryKey: ["admin_email_sync_status"],
  queryFn: async (): Promise<EmailSyncStatus> => {
    const { data, error } = await supabase.rpc("admin_email_sync_status");
    if (error) throw error;
    const r = data[0];
    // The generator types nullable columns as non-null; treat them as possibly null.
    return {
      pending: r?.pending ?? 0,
      failing: r?.failing ?? 0,
      lastRunAt: r?.last_run_at ?? null,
      lastRunOk: r?.last_run_ok ?? null,
      lastError: r?.last_error ?? null,
      lastSuccessAt: r?.last_success_at ?? null,
    };
  },
});

/** "Sync now": retries rejected addresses too. False when the sync couldn't be started. */
export async function syncEmailLists(): Promise<boolean> {
  const { data, error } = await supabase.rpc("admin_sync_email_lists");
  if (error) throw error;
  return Boolean(data);
}
