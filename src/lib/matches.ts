import { queryOptions } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";
import { safeUrl } from "@/lib/expo";

export type MatchStatus = Database["portal"]["Enums"]["match_status"];

export type InboxMatch = {
  id: string;
  status: MatchStatus;
  /** Every category this match was made on (slugs, in the categories' display order). */
  categories: string[];
  createdAt: string;
  decidedAt: string | null;
  providerId: string;
  providerName: string;
  whatWeDo: string;
  whoWeServe: string;
  linkUrl: string | null;
  /** Details text when the provider offers a free consultation ("" if none given), else null. */
  freeConsultation: string | null;
  proofPoints: string | null;
  /** False once an organizer unpublishes the provider (only introductions are still returned then). */
  providerListed: boolean;
};

/**
 * The founder's matches (EXPO-10), through portal.my_matches(): introductions always; pending and
 * declined only while the provider is listed and the Expo is open. Sorted pending → approved →
 * declined; pending ones with the most shared categories first.
 */
export const myMatchesQuery = (personId: string) =>
  queryOptions({
    queryKey: ["my_matches", personId],
    queryFn: async (): Promise<InboxMatch[]> => {
      const { data, error } = await supabase.rpc("my_matches");
      if (error) throw error;
      // The generator types nullable columns as non-null; treat them as possibly null.
      return data.map((m) => ({
        id: m.match_id,
        status: m.status,
        categories: m.categories,
        createdAt: m.created_at,
        decidedAt: m.decided_at ?? null,
        providerId: m.provider_id,
        providerName: m.business_name,
        whatWeDo: m.what_we_do,
        whoWeServe: m.who_we_serve,
        linkUrl: safeUrl(m.link_url) ?? safeUrl(m.website_url),
        freeConsultation: m.offers_free_consultation ? (m.consultation_details ?? "") : null,
        proofPoints: m.proof_points ?? null,
        providerListed: m.provider_listed,
      }));
    },
  });

/** Why a decision was refused, when the DB says so in a way worth showing. */
export type DecideProblem = "alreadyApproved" | "unlisted" | "closed" | "other";

/**
 * Approve or decline one match. Step 5's triggers stamp decided_at, keep approvals final, require a
 * listed provider, refuse after the match flow closes, and (on approval) create the introduction
 * that queues the email to the provider.
 */
export async function decideMatch(
  matchId: string,
  status: Exclude<MatchStatus, "pending">,
): Promise<DecideProblem | null> {
  const { data, error } = await supabase
    .from("matches")
    .update({ status })
    .eq("id", matchId)
    .select("id");
  if (!error) return data.length === 1 ? null : "other"; // 0 rows: not this founder's match
  console.error(error);
  if (error.code === "42501" && error.message.includes("can't be undone")) return "alreadyApproved";
  if (error.code === "22023" && error.message.includes("no longer listed")) return "unlisted";
  if (error.code === "55000") return "closed";
  return "other";
}
