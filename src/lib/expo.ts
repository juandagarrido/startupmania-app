import { queryOptions } from "@tanstack/react-query";

import type { Role } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";

/** Roles that pick categories and get matched as founders (mirrors portal_private.expo_matchable). */
export const FOUNDER_ROLES: Role[] = ["applicant", "competing_founder"];
export const isFounder = (roles: Role[]) => roles.some((r) => FOUNDER_ROLES.includes(r));

/**
 * Roles that can get matched and request introductions: founders, and attendees once they've
 * answered "about you" (mirrors portal_private.expo_matchable).
 */
export const MATCH_ROLES: Role[] = [...FOUNDER_ROLES, "attendee"];
export const canMatch = (roles: Role[]) => roles.some((r) => MATCH_ROLES.includes(r));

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

export type ExpoPrefs = {
  categories: string[];
  optIn: boolean;
  /** "About you": the line providers get in the intro email. Null until they've answered. */
  oneLiner: string | null;
  exploringIdea: boolean;
  linkedinUrl: string | null;
  /** Their startup's name, if they have one. */
  startupName: string | null;
  /** The startup came from their Airtable application: its name can't change here. */
  startupFromApplication: boolean;
};

export const expoPrefsQuery = (personId: string) =>
  queryOptions({
    queryKey: ["expo_prefs", personId],
    queryFn: async (): Promise<ExpoPrefs> => {
      const [cats, person, startups] = await Promise.all([
        supabase.from("person_categories").select("category").eq("person_id", personId),
        supabase
          .from("people")
          .select("expo_opt_in, one_liner, exploring_idea, linkedin_url")
          .eq("id", personId)
          .single(),
        supabase
          .from("memberships")
          .select("is_primary, created_at, organizations!inner(name, kind, airtable_record_id)")
          .eq("person_id", personId)
          .eq("organizations.kind", "startup"),
      ]);
      if (cats.error) throw cats.error;
      if (person.error) throw person.error;
      if (startups.error) throw startups.error;
      // Same pick as the database: the primary membership first, then the newest.
      const startup = [...startups.data].sort(
        (a, b) =>
          Number(b.is_primary) - Number(a.is_primary) || b.created_at.localeCompare(a.created_at),
      )[0]?.organizations;
      return {
        categories: cats.data.map((c) => c.category),
        optIn: person.data.expo_opt_in,
        oneLiner: person.data.one_liner ?? null,
        exploringIdea: person.data.exploring_idea,
        linkedinUrl: person.data.linkedin_url ?? null,
        startupName: startup?.name ?? null,
        startupFromApplication: Boolean(startup?.airtable_record_id),
      };
    },
  });

/** Save "about you". A null startup name means they're exploring an idea. */
export async function saveAboutMe(
  startupName: string | null,
  oneLiner: string,
  linkedinUrl: string | null,
) {
  const { error } = await supabase.rpc("save_about_me", {
    // The generator types these as non-null; the function treats null/blank as "none".
    p_startup_name: startupName as string,
    p_one_liner: oneLiner,
    p_linkedin_url: linkedinUrl as string,
  });
  if (error) {
    console.error(error);
    return error.code === "22023" && error.message.includes("web address") ? "badLink" : "other";
  }
  return null;
}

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
  /** Matching-level listings take introduction requests; directory-level ones show their link. */
  takesIntros: boolean;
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
        "id, level, what_we_do, who_we_serve, link_url, offers_free_consultation, consultation_details, proof_points, organizations(name, website_url), provider_categories(category)",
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
        takesIntros: p.level === "matching",
      }))
      .sort((a, b) => a.name.localeCompare(b.name));
  },
});

/** Why an introduction request was refused, when the DB says so in a way worth showing. */
export type RequestProblem = "notSetUp" | "unavailable" | "tooMany" | "closed" | "other";

/**
 * Ask for an introduction from the directory: the DB approves the founder–provider match (making
 * it if needed), so the provider gets the same intro email as an approved match.
 */
export async function requestIntro(providerId: string): Promise<RequestProblem | null> {
  const { error } = await supabase.rpc("request_intro", { p_provider: providerId });
  if (!error) return null;
  console.error(error);
  if (error.code === "42501") return "notSetUp";
  if (error.code === "22023") return "unavailable";
  if (error.code === "54000") return "tooMany";
  if (error.code === "55000") return "closed";
  return "other";
}
