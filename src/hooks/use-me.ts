import { queryOptions, useQuery } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";

export type Role = Database["portal"]["Enums"]["role"];

export type Me = {
  userId: string;
  /** The login's email (also shown when no person could be linked). */
  email: string;
  /** The portal.people row linked to this login (by the auth trigger). Null only if linking failed. */
  person: {
    id: string;
    email: string;
    firstName: string | null;
    lastName: string | null;
    /** Demo login: the database only ever shows it demo data (portal.people.is_demo). */
    isDemo: boolean;
  } | null;
  /** Active (unrevoked) entitlements. Access decisions read this, never the login method. */
  roles: Role[];
};

async function loadPerson(userId: string, email: string): Promise<Me> {
  const { data, error } = await supabase
    .from("people")
    .select(
      "id, email, first_name, last_name, is_demo, entitlements!entitlements_person_id_fkey(role, revoked_at)",
    )
    .eq("auth_user_id", userId)
    .is("entitlements.revoked_at", null)
    .maybeSingle();
  if (error) throw error;
  if (!data) return { userId, email, person: null, roles: [] };

  return {
    userId,
    email,
    person: {
      id: data.id,
      email: data.email,
      firstName: data.first_name,
      lastName: data.last_name,
      isDemo: data.is_demo,
    },
    roles: [...new Set(data.entitlements.map((e) => e.role))],
  };
}

/**
 * No roles yet: ask the airtable-sync function to look this login's email up in Airtable, so
 * someone who applied minutes ago gets in now instead of after the nightly sync. True if it
 * onboarded anything. Failures just leave the "no access yet" screen up.
 */
async function lookUpApplication(): Promise<boolean> {
  const { data, error } = await supabase.functions.invoke<{ synced?: number }>("airtable-sync", {
    body: {},
  });
  if (error) {
    console.warn("Airtable lookup failed", error);
    return false;
  }
  return (data?.synced ?? 0) > 0;
}

/**
 * A Bevy ticket already pulled into the app whose masked email clearly fits this login
 * (portal.claim_my_bevy_ticket: same rule as the daily run). True if it gave a role.
 */
async function claimBevyTicket(): Promise<boolean> {
  const { data, error } = await supabase.rpc("claim_my_bevy_ticket");
  if (error) {
    console.warn("Bevy ticket check failed", error);
    return false;
  }
  return (data ?? 0) > 0;
}

/** No roles yet: an application in Airtable, else a Bevy ticket. */
async function findAccess(): Promise<boolean> {
  return (await lookUpApplication()) || (await claimBevyTicket());
}

/** The signed-in person and their active roles; null when signed out. */
export const meQueryOptions = queryOptions({
  queryKey: ["me"],
  staleTime: 60_000,
  queryFn: async (): Promise<Me | null> => {
    const { data: auth } = await supabase.auth.getSession();
    const user = auth.session?.user;
    if (!user) return null;

    const me = await loadPerson(user.id, user.email ?? "");
    if (me.person && me.roles.length === 0 && (await findAccess())) {
      return loadPerson(user.id, user.email ?? "");
    }
    return me;
  },
});

export function useMe() {
  return useQuery(meQueryOptions);
}
