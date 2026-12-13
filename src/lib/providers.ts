import { queryOptions } from "@tanstack/react-query";

import { supabase } from "@/integrations/supabase/client";
import type { Database } from "@/integrations/supabase/types";

export type ProviderLevel = Database["portal"]["Enums"]["provider_level"];

export type ProviderProfile = {
  id: string;
  businessName: string;
  level: ProviderLevel;
  whatWeDo: string;
  whoWeServe: string;
  linkUrl: string;
  offersFreeConsultation: boolean;
  consultationDetails: string;
  proofPoints: string;
  categories: string[];
  publishedAt: string | null;
};

export type ProviderForm = Omit<ProviderProfile, "id" | "publishedAt"> & {
  firstName: string;
  lastName: string;
  capacityConfirmed: boolean;
};

/** The signed-in person's own listing (EXPO-02), or null before they've submitted one. */
export const myProviderQuery = (personId: string) =>
  queryOptions({
    queryKey: ["my_provider", personId],
    queryFn: async (): Promise<ProviderProfile | null> => {
      const { data, error } = await supabase
        .from("providers")
        .select(
          "id, level, what_we_do, who_we_serve, link_url, offers_free_consultation, consultation_details, proof_points, published_at, organizations(name), provider_categories(category)",
        )
        .eq("person_id", personId)
        .maybeSingle();
      if (error) throw error;
      if (!data) return null;
      return {
        id: data.id,
        businessName: data.organizations?.name ?? "",
        level: data.level,
        whatWeDo: data.what_we_do,
        whoWeServe: data.who_we_serve,
        linkUrl: data.link_url,
        offersFreeConsultation: data.offers_free_consultation,
        consultationDetails: data.consultation_details ?? "",
        proofPoints: data.proof_points ?? "",
        categories: data.provider_categories.map((c) => c.category),
        publishedAt: data.published_at,
      };
    },
  });

/** Why a save was refused, when the DB says so in a way worth showing. */
export type SaveProblem = "levelLocked" | "closed" | "other";

/**
 * Creates or updates the listing (and the provider's business org + membership) in one call.
 * The DB validates everything again and always leaves new listings unpublished.
 */
export async function saveProvider(f: ProviderForm): Promise<SaveProblem | null> {
  const { error } = await supabase.rpc("save_provider_profile", {
    p_first_name: f.firstName,
    p_last_name: f.lastName,
    p_business_name: f.businessName,
    p_level: f.level,
    p_what_we_do: f.whatWeDo,
    p_who_we_serve: f.whoWeServe,
    p_link_url: f.linkUrl,
    p_offers_free_consultation: f.offersFreeConsultation,
    p_consultation_details: f.consultationDetails,
    p_proof_points: f.proofPoints,
    p_capacity_confirmed: f.capacityConfirmed,
    p_categories: f.categories,
  });
  if (!error) return null;
  console.error(error);
  if (error.message.includes("level is set by organizers")) return "levelLocked";
  if (error.message.includes("Expo is closed")) return "closed";
  return "other";
}

/** Same check the DB makes: something that looks like a web address. */
export function looksLikeUrl(value: string) {
  const v = value.trim();
  return /^(https?:\/\/)?[^\s/]+\.[^\s/]+(\/\S*)?$/i.test(v);
}

export type AdminProvider = {
  id: string;
  businessName: string;
  contactName: string;
  contactEmail: string;
  level: ProviderLevel;
  linkUrl: string;
  categories: string[];
  createdAt: string;
  publishedAt: string | null;
  /** Matches of any status (admins read all matches). */
  matchCount: number;
};

/** Every listing, pending first (admins can read all providers through RLS). */
export const adminProvidersQuery = queryOptions({
  queryKey: ["admin_providers"],
  queryFn: async (): Promise<AdminProvider[]> => {
    const { data, error } = await supabase
      .from("providers")
      .select(
        "id, level, link_url, created_at, published_at, organizations(name), people(email, first_name, last_name), provider_categories(category), matches(count)",
      )
      .order("created_at", { ascending: false });
    if (error) throw error;
    return data
      .map((p) => ({
        id: p.id,
        businessName: p.organizations?.name ?? "",
        contactName: [p.people?.first_name, p.people?.last_name].filter(Boolean).join(" "),
        contactEmail: p.people?.email ?? "",
        level: p.level,
        linkUrl: p.link_url,
        categories: p.provider_categories.map((c) => c.category),
        createdAt: p.created_at,
        publishedAt: p.published_at,
        matchCount: p.matches[0]?.count ?? 0,
      }))
      .sort((a, b) => Number(a.publishedAt !== null) - Number(b.publishedAt !== null));
  },
});

export type ProviderPayment = {
  id: string;
  email: string;
  name: string;
  ticket: string | null;
  importedAt: string;
  /** "invoice:<provider id>" when an organizer marked the invoice paid; a Bevy attendee id otherwise. */
  sourceRef: string;
};

/** Paid Expo listings: invoices marked paid, or confirmed Bevy tickets (admins read all, through RLS). */
export const adminProviderPaymentsQuery = queryOptions({
  queryKey: ["admin_provider_payments"],
  queryFn: async (): Promise<ProviderPayment[]> => {
    const { data, error } = await supabase
      .from("provider_payments")
      .select("id, email, first_name, last_name, ticket, imported_at, source_ref")
      .order("imported_at", { ascending: false });
    if (error) throw error;
    return data.map((p) => ({
      id: p.id,
      email: p.email,
      name: [p.first_name, p.last_name].filter(Boolean).join(" "),
      ticket: p.ticket,
      importedAt: p.imported_at,
      sourceRef: p.source_ref,
    }));
  },
});

export type ProviderInvoice = {
  providerId: string;
  /** The level the invoice was for (the listing's level when it was sent). */
  level: ProviderLevel;
  sentAt: string;
  /** When the provider tapped "I've paid", if they did. Organizers still confirm. */
  saidPaidAt: string | null;
};

type InvoiceRow = Database["portal"]["Tables"]["provider_invoices"]["Row"];
const toInvoice = (i: Pick<InvoiceRow, "provider_id" | "level" | "sent_at" | "said_paid_at">) => ({
  providerId: i.provider_id,
  level: i.level,
  sentAt: i.sent_at,
  saidPaidAt: i.said_paid_at,
});

/**
 * Listings are paid by invoice, sent by hand from Bevy, so the app only tracks them
 * (portal.provider_invoices). Organizers read their world's, through RLS.
 */
export const adminProviderInvoicesQuery = queryOptions({
  queryKey: ["admin_provider_invoices"],
  queryFn: async (): Promise<ProviderInvoice[]> => {
    const { data, error } = await supabase
      .from("provider_invoices")
      .select("provider_id, level, sent_at, said_paid_at");
    if (error) throw error;
    return data.map(toInvoice);
  },
});

/** The payment recorded for a listing: its own invoice first, else one for its contact email. */
export function paymentFor(provider: AdminProvider, payments: ProviderPayment[]) {
  const email = provider.contactEmail.toLowerCase();
  return (
    payments.find((pay) => pay.sourceRef === `invoice:${provider.id}`) ??
    payments.find((pay) => pay.email.toLowerCase() === email) ??
    null
  );
}

/** Unpublished, unpaid listings an organizer has to act on: no invoice yet, or the provider says they paid. */
export function listingsToInvoice(
  providers: AdminProvider[],
  payments: ProviderPayment[],
  invoices: ProviderInvoice[],
) {
  return providers.filter((p) => {
    if (p.publishedAt || paymentFor(p, payments)) return false;
    const invoice = invoices.find((i) => i.providerId === p.id);
    return !invoice || invoice.saidPaidAt !== null;
  });
}

/** Organizer action: track a listing's invoice. "sent" after "paid" undoes the payment; "none" clears both. */
export async function setListingInvoice(providerId: string, status: "none" | "sent" | "paid") {
  const { error } = await supabase.rpc("admin_set_listing_invoice", {
    p_provider: providerId,
    p_status: status,
  });
  if (error) throw error;
}

/** Organizer action: publish (grants the provider role) or unpublish (revokes it). */
export async function setProviderPublished(providerId: string, published: boolean) {
  const { error } = await supabase.rpc("admin_set_provider_published", {
    p_provider: providerId,
    p_published: published,
  });
  if (error) throw error;
}

export type ProviderIntroduction = {
  matchId: string;
  approvedAt: string;
  founderName: string;
  founderEmail: string;
  startupName: string | null;
  startupDescription: string | null;
  /** Category slugs the match was made on, in display order. */
  categories: string[];
};

/**
 * Founders who approved an introduction to this provider's listing (portal.my_introductions):
 * approved matches only, newest first, still shown after unpublish or close.
 */
export const myIntroductionsQuery = (personId: string) =>
  queryOptions({
    queryKey: ["my_introductions", personId],
    queryFn: async (): Promise<ProviderIntroduction[]> => {
      const { data, error } = await supabase.rpc("my_introductions");
      if (error) throw error;
      // The generator types nullable columns as non-null; treat them as possibly null.
      return data.map((r) => ({
        matchId: r.match_id,
        approvedAt: r.approved_at,
        founderName:
          [r.founder_first_name, r.founder_last_name].filter(Boolean).join(" ") || r.founder_email,
        founderEmail: r.founder_email,
        startupName: r.startup_name ?? null,
        startupDescription: r.startup_description ?? null,
        categories: r.categories,
      }));
    },
  });

/** Bevy page for the Expo listing ticket (portal.settings.provider_ticket_url), or null. */
export const providerTicketUrlQuery = queryOptions({
  queryKey: ["provider_ticket_url"],
  queryFn: async (): Promise<string | null> => {
    const { data, error } = await supabase
      .from("settings")
      .select("value")
      .eq("key", "provider_ticket_url")
      .maybeSingle();
    if (error) throw error;
    return typeof data?.value === "string" ? data.value : null;
  },
});

/** The email this provider says they paid with in Bevy, if any (RLS: own row only). */
export const myPaymentEmailQuery = (personId: string) =>
  queryOptions({
    queryKey: ["my_payment_email", personId],
    queryFn: async (): Promise<string | null> => {
      const { data, error } = await supabase
        .from("provider_payment_emails")
        .select("email")
        .maybeSingle();
      if (error) throw error;
      return data?.email ?? null;
    },
  });

/** Save (or with "" clear) the email this provider paid with. Matches through it wait for an organizer. */
export async function setMyPaymentEmail(email: string) {
  const { error } = await supabase.rpc("set_my_payment_email", { p_email: email });
  if (!error) return null;
  console.error(error);
  return error.code === "22023" ? ("invalid" as const) : ("other" as const);
}

/** This provider's invoice, once an organizer sent it (organizers read others' too: keep it to this listing). */
export const myInvoiceQuery = (providerId: string) =>
  queryOptions({
    queryKey: ["my_invoice", providerId],
    queryFn: async (): Promise<ProviderInvoice | null> => {
      const { data, error } = await supabase
        .from("provider_invoices")
        .select("provider_id, level, sent_at, said_paid_at")
        .eq("provider_id", providerId)
        .maybeSingle();
      if (error) throw error;
      return data ? toInvoice(data) : null;
    },
  });

/** The provider's "I've paid": the chapter gets no payment notice, so this is how organizers hear. */
export async function markMyInvoicePaid() {
  const { error } = await supabase.rpc("mark_my_invoice_paid");
  if (error) throw error;
}

/** Is a payment recorded for this login's email (invoice marked paid, or a Bevy ticket)? (RLS: own rows only.) */
export const myListingPaidQuery = (personId: string, email: string) =>
  queryOptions({
    queryKey: ["my_listing_paid", personId],
    queryFn: async (): Promise<boolean> => {
      const { count, error } = await supabase
        .from("provider_payments")
        .select("id", { count: "exact", head: true })
        .eq("email", email); // organizers read every payment; keep it to this login's own
      if (error) throw error;
      return (count ?? 0) > 0;
    },
  });
