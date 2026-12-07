import { queryOptions } from "@tanstack/react-query";

import type { Role } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";

/** Roles a Bevy ticket can give (the DB accepts the same set). */
export const TICKET_ROLES: Role[] = ["attendee", "competing_founder", "guest", "judge", "investor"];

/** Tickets someone can say they bought (the DB accepts the same set). */
export const REQUEST_TICKETS: Role[] = ["attendee", "competing_founder", "guest"];

export type MyRequest = { id: string; status: "pending" | "approved" | "declined" };

/** The signed-in person's latest "I bought a ticket" request, if any. */
export const myRequestQuery = (personId: string) =>
  queryOptions({
    queryKey: ["my_access_request", personId],
    queryFn: async (): Promise<MyRequest | null> => {
      const { data, error } = await supabase
        .from("access_requests")
        .select("id, status")
        .eq("person_id", personId)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (error) throw error;
      return data as MyRequest | null;
    },
  });

/** Null on success; "duplicate" when one is already waiting. */
export async function requestAccess(
  personId: string,
  ticket: Role,
  orderEmail: string,
  note: string,
): Promise<"duplicate" | "other" | null> {
  const { error } = await supabase.from("access_requests").insert({
    person_id: personId,
    ticket,
    order_email: orderEmail.trim() || null,
    note: note.trim().slice(0, 500) || null,
  });
  if (!error) return null;
  console.error(error);
  return error.code === "23505" ? "duplicate" : "other";
}
