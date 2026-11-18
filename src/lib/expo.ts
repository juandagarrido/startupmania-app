import { queryOptions } from "@tanstack/react-query";

import type { Role } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";

/** Roles that pick categories and get matched as founders (mirrors portal_private.expo_matchable). */
export const FOUNDER_ROLES: Role[] = ["applicant", "competing_founder"];
export const isFounder = (roles: Role[]) => roles.some((r) => FOUNDER_ROLES.includes(r));

/** Roles that may browse the directory (mirrors portal.can_browse_directory, minus the close date). */
export const DIRECTORY_ROLES: Role[] = [
  "applicant",
  "competing_founder",
  "attendee",
  "provider",
  "admin",
];
export const canSeeDirectory = (roles: Role[]) => roles.some((r) => DIRECTORY_ROLES.includes(r));

export type Category = { slug: string; label: string };

export const categoriesQuery = queryOptions({
  queryKey: ["support_categories"],
  staleTime: Infinity,
  queryFn: async (): Promise<Category[]> => {
    const { data, error } = await supabase
      .from("support_categories")
      .select("slug, label")
      .eq("active", true)
      .order("sort");
    if (error) throw error;
    return data;
  },
});

/** EXPO-01: open while expo_match_close_at is unset or in the future (the DB decides). */
export const expoOpenQuery = queryOptions({
  queryKey: ["expo_is_open"],
  staleTime: 5 * 60_000,
  queryFn: async (): Promise<boolean> => {
    const { data, error } = await supabase.rpc("expo_is_open");
    if (error) throw error;
    return data;
  },
});

export type ExpoPrefs = { categories: string[]; optIn: boolean };

export const expoPrefsQuery = (personId: string) =>
  queryOptions({
    queryKey: ["expo_prefs", personId],
    queryFn: async (): Promise<ExpoPrefs> => {
      const [cats, person] = await Promise.all([
        supabase.from("person_categories").select("category").eq("person_id", personId),
        supabase.from("people").select("expo_opt_in").eq("id", personId).single(),
      ]);
      if (cats.error) throw cats.error;
      if (person.error) throw person.error;
      return { categories: cats.data.map((c) => c.category), optIn: person.data.expo_opt_in };
    },
  });

export async function setCategory(personId: string, slug: string, selected: boolean) {
  const { error } = selected
    ? await supabase
        .from("person_categories")
        .upsert({ person_id: personId, category: slug }, { ignoreDuplicates: true })
    : await supabase
        .from("person_categories")
        .delete()
        .eq("person_id", personId)
        .eq("category", slug);
  if (error) throw error;
}

export async function setOptIn(personId: string, optIn: boolean) {
  const { error } = await supabase.from("people").update({ expo_opt_in: optIn }).eq("id", personId);
  if (error) throw error;
}

export type DirectoryProvider = {
  id: string;
  name: string;
  whatWeDo: string;
  whoWeServe: string;
  linkUrl: string | null;
  freeConsultation: string | null;
  proofPoints: string | null;
  categories: string[];
};

/** Only http(s) links are rendered; provider-entered URLs are untrusted. */
export function safeUrl(url: string | null | undefined): string | null {
  if (!url) return null;
  try {
    const u = new URL(url.includes("://") ? url : `https://${url}`);
    return u.protocol === "https:" || u.protocol === "http:" ? u.toString() : null;
  } catch {
    return null;
  }
}

/** Published providers (EXPO-03). RLS returns nothing when the directory is closed or the role is wrong. */
export const directoryQuery = queryOptions({
  queryKey: ["directory"],
  staleTime: 60_000,
  queryFn: async (): Promise<DirectoryProvider[]> => {
    const { data, error } = await supabase
      .from("providers")
      .select(
        "id, what_we_do, who_we_serve, link_url, offers_free_consultation, consultation_details, proof_points, organizations(name, website_url), provider_categories(category)",
      )
      .not("published_at", "is", null);
    if (error) throw error;
    return data
      .map((p) => ({
        id: p.id,
        name: p.organizations?.name ?? "",
        whatWeDo: p.what_we_do,
        whoWeServe: p.who_we_serve,
        linkUrl: safeUrl(p.link_url) ?? safeUrl(p.organizations?.website_url),
        freeConsultation: p.offers_free_consultation ? (p.consultation_details ?? "") : null,
        proofPoints: p.proof_points,
        categories: p.provider_categories.map((c) => c.category),
      }))
      .sort((a, b) => a.name.localeCompare(b.name));
  },
});
