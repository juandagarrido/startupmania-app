import { queryOptions } from "@tanstack/react-query";

import type { Role } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";
import type { ImportRow } from "@/lib/csv";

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

export type Suggestion = {
  id: string;
  providerName: string;
  contact: string | null;
  serviceUsed: string;
  outcome: string;
  createdAt: string;
  author: string;
};

export const suggestionsQuery = queryOptions({
  queryKey: ["admin_suggestions"],
  queryFn: async (): Promise<Suggestion[]> => {
    const { data, error } = await supabase
      .from("provider_suggestions")
      .select(
        "id, provider_name, contact, service_used, outcome, created_at, people(email, first_name, last_name)",
      )
      .order("created_at", { ascending: false });
    if (error) throw error;
    return data.map((s) => ({
      id: s.id,
      providerName: s.provider_name,
      contact: s.contact,
      serviceUsed: s.service_used,
      outcome: s.outcome,
      createdAt: s.created_at,
      author:
        [s.people?.first_name, s.people?.last_name].filter(Boolean).join(" ") ||
        (s.people?.email ?? ""),
    }));
  },
});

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
// Bevy import
// ---------------------------------------------------------------------------
export type ImportResult = {
  granted: number;
  already: number;
  people: number;
  /** Expo listing tickets newly recorded as paid. */
  listingsPaid: number;
  skipped: { row: ImportRow; reason: string }[];
};

/** Sends rows in chunks (the DB takes at most 1000 per call) and adds up the results. */
export async function importBevy(rows: ImportRow[]): Promise<ImportResult> {
  const total: ImportResult = { granted: 0, already: 0, people: 0, listingsPaid: 0, skipped: [] };
  for (let i = 0; i < rows.length; i += 500) {
    const { data, error } = await supabase.rpc("admin_import_bevy", {
      p_rows: rows.slice(i, i + 500),
    });
    if (error) throw error;
    const r = data as {
      granted: number;
      already: number;
      people_created: number;
      listings_paid: number;
      skipped: { row: ImportRow; reason: string }[];
    };
    total.granted += r.granted;
    total.already += r.already;
    total.people += r.people_created;
    total.listingsPaid += r.listings_paid;
    total.skipped.push(...r.skipped);
  }
  return total;
}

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
