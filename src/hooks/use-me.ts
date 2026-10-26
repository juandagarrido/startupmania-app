import { queryOptions, useQuery } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";

export type Role = Database["portal"]["Enums"]["role"];

export type Me = {
  userId: string;
  /** The login's email (also shown when no person could be linked). */
  email: string;
  /** The portal.people row linked to this login (by the auth trigger). Null only if linking failed. */
  person: { id: string; email: string; firstName: string | null; lastName: string | null } | null;
  /** Active (unrevoked) entitlements. Access decisions read this, never the login method. */
  roles: Role[];
};

/** The signed-in person and their active roles; null when signed out. */
export const meQueryOptions = queryOptions({
  queryKey: ["me"],
  staleTime: 60_000,
  queryFn: async (): Promise<Me | null> => {
    const { data: auth } = await supabase.auth.getSession();
    const user = auth.session?.user;
    if (!user) return null;

    const { data, error } = await supabase
      .from("people")
      .select(
        "id, email, first_name, last_name, entitlements!entitlements_person_id_fkey(role, revoked_at)",
      )
      .eq("auth_user_id", user.id)
      .is("entitlements.revoked_at", null)
      .maybeSingle();
    if (error) throw error;
    if (!data) return { userId: user.id, email: user.email ?? "", person: null, roles: [] };

    return {
      userId: user.id,
      email: user.email ?? "",
      person: {
        id: data.id,
        email: data.email,
        firstName: data.first_name,
        lastName: data.last_name,
      },
      roles: [...new Set(data.entitlements.map((e) => e.role))],
    };
  },
});

export function useMe() {
  return useQuery(meQueryOptions);
}
