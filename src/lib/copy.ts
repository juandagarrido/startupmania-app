/**
 * All user-facing copy lives here so the team can edit voice without touching components.
 * Lines marked DRAFT haven't been reviewed by Brittany yet.
 */

export const brand = {
  presenter: "Startup Grind Chicago presents",
  product: "Startup Mania Portal",
  /** Agreed with Brittany, Oct 19 — "Created by", not "Powered by". Used in match messages. */
  matchCredit: "Created by Inciteful",
};

export const signIn = {
  subtitle: "Sign in with the email you used to apply.",
  emailLabel: "Email",
  sendCode: "Email me a code",
  codeLabel: (email: string) => `Code sent to ${email}`,
  submit: "Sign in",
  changeEmail: "Use a different email",
  divider: "or",
  google: "Continue with Google",
  notConfigured: "Sign-in isn't available yet. Check back soon.", // DRAFT
};

export const appShell = {
  name: "Startup Mania",
  signOut: "Sign out",
  demoRibbon: "Demo account: sample data only.",
};

// DRAFT — signed in, but no active entitlement (or the login couldn't be matched to a person).
export const noAccess = {
  title: "Nothing here for you yet",
  body: (email: string) =>
    `We don't have an application or ticket for ${email}. ` +
    "Used a different email? Sign out and try that one.",
  signOut: "Sign out and try another email",
  // DRAFT — the way in for service providers (they self-select; listing waits for organizer review).
  providerPrompt: "Offering services to startups?",
  providerCta: "List your business",
  // DRAFT — "I bought a ticket" request. Bevy hides buyers' emails from us, so organizers match
  // tickets to logins by hand (helped by a daily pull of the attendee list).
  requestPrompt: "Bought a Startup Mania ticket in Bevy?",
  requestHint:
    "Sign in with the email you bought it with and tell us which ticket. We'll check it in Bevy.",
  requestCta: "Tell us which ticket",
  requestTitle: "Which ticket did you buy?",
  requestTickets: {
    attendee: "Attendee ticket",
    competing_founder: "Tournament competitor pass",
    guest: "Guest pass (team member, competition day)",
  } as Record<string, string>,
  requestOrderEmail: "Email you used in Bevy",
  requestOrderEmailHint: "Only if it's different from your sign-in email.",
  requestNote: "Anything else? (optional)",
  requestSubmit: "Send to organizers",
  requestCancel: "Cancel",
  requestPending:
    "Thanks. We'll check your ticket in Bevy and give you access, usually within a day.",
  requestDeclined: "We couldn't find that ticket. Check the email you used in Bevy and try again.",
  requestDuplicate: "You already have a request waiting.",
  requestError: "Couldn't send that. Try again.",
};

// DRAFT — emailed once to each applicant when organizers switch onboarding emails on
// (supabase/functions/airtable-sync, which imports this file). Plain text; no links but the app's.
export const onboardingEmail = {
  subject: "Your Startup Mania portal is ready",
  body: (firstName: string | null, appUrl: string) =>
    [
      `Hi${firstName ? ` ${firstName}` : ""},`,
      "",
      "Thanks for applying to Startup Mania 3. While we review applications, tell us what help " +
        "your startup needs and we'll introduce you to Services Expo providers — only the ones " +
        "you approve.",
      "",
      `Sign in at ${appUrl} with this email. We'll send you a code.`,
      "",
      "Startup Grind Chicago",
    ].join("\n"),
};

/** A sync error in plain words (organizers see the raw one in /admin). */
export function syncErrorText(raw: string): string {
  const status = raw.match(/Airtable (\d{3})/)?.[1];
  if (status === "401")
    return "Airtable rejected the token (401). It may have been deleted or expired.";
  if (status === "403")
    return "Airtable refused access (403). The token has probably lost access to the Applications base.";
  if (status === "404")
    return "Airtable couldn't find the Applications base or table (404). It may have been moved or deleted.";
  if (status === "429")
    return "Airtable is limiting requests (429). The free plan allows 1,000 calls a month.";
  if (status?.startsWith("5"))
    return `Airtable had a server error (${status}). The next run will try again.`;
  return raw.replace(/^Error:\s*/, "").slice(0, 300);
}

// Emailed to organizers when the nightly Airtable sync fails (supabase/functions/airtable-sync).
export const syncAlertEmail = {
  subject: "Startup Mania portal: Airtable sync failed",
  body: (firstName: string | null, error: string, lastSuccess: string | null, appUrl: string) =>
    [
      `Hi${firstName ? ` ${firstName}` : ""},`,
      "",
      "The Airtable sync failed, so new applicants aren't getting into the portal.",
      "",
      syncErrorText(error),
      `Last successful sync: ${lastSuccess ?? "none recorded"}`,
      "",
      `Status: ${appUrl}/admin`,
    ].join("\n"),
};

export const notFound = {
  title: "404",
  body: "That page doesn't exist.",
  back: "Back to sign in",
};

export const expo = {
  // DRAFT — shown at provider signup (EXPO-02): follow-up is the provider's job, no outcome guaranteed.
  providerExpectations:
    "When a founder approves a match, we'll email you their contact details. " +
    "Following up is up to you; we don't guarantee any outcome.",
  capacityCheckbox: "I have capacity to respond to founders.", // DRAFT

  // DRAFT — shown when a founder approves a match (EXPO-10/11/12). Step 6 added the "no outcome"
  // sentence, which EXPO-12 requires at approval.
  approveExpectations:
    "We'll send this provider your name and email. " +
    "Following up is up to them, and we can't promise a reply or any outcome.",
  approve: "Approve",
  decline: "Decline",

  directoryClosed: "The Services Expo directory is closed.", // DRAFT
};

export const nav = {
  home: "Home",
  directory: "Directory",
  matches: "Matches", // DRAFT
  listing: "My listing", // DRAFT
  admin: "Admin", // DRAFT
};

// DRAFT — /home.
export const home = {
  greeting: (firstName: string | null) => (firstName ? `Hi ${firstName}` : "Welcome"),
  intro:
    "The Services Expo connects founders with lawyers, accountants, recruiters and other " +
    "providers who work with startups.",
  browseDirectory: "Browse the directory",
  notFounder: "See this year's Services Expo providers.",
  // DRAFT — roles that don't have app features yet (guests: competition day only, PROF-08).
  guest:
    "You're a guest for competition day. Schedules and your team page will appear here closer " +
    "to the event.",
  comingSoon: "You're registered. More here closer to the event.",
  providerCard: "Your Services Expo listing", // DRAFT
  providerCardBody: "Check its status and keep it up to date.", // DRAFT
  becomeProvider: "Offer services to startups? List your business.", // DRAFT
  matchesCard: "Your provider matches", // DRAFT
  matchesCardBody: (pending: number) =>
    // DRAFT
    pending === 0 ? "Your matches and introductions." : `${pending} waiting for your decision.`,

  // DRAFT — providers: founders who approved an introduction (portal.my_introductions).
  introsTitle: "Founders who want to meet you",
  introsIntro: "Reach out by email.",
  introsEmpty: "No introductions yet. Founders who approve a match show up here.",
  introsMatchedOn: (labels: string) => `Matched on ${labels}`,
  introsApproved: (date: string) => `Asked to meet ${date}`,
  introsError: "Couldn't load introductions. Try again.",
};

// DRAFT — category editing + matching opt-in (EXPO-04/07/08), on /home for applicants.
export const expoPrefs = {
  title: "What does your startup need help with?",
  body: "We'll match you with providers who offer it. Nothing is shared until you approve.",
  saveError: "Couldn't save that change. Try again.",
  optInLabel: "Match me with Expo providers",
  optInOn: "You approve each match.",
  optInOff: "Matching is off. You can still browse the directory.",
  noCategories: "Pick at least one category to get matches.",
  closed: "Expo matching is closed for this year.",
};

// DRAFT — /directory.
export const directory = {
  title: "Services Expo directory",
  intro: "Providers offering help to Startup Mania founders.",
  search: "Search providers",
  all: "All",
  mine: "My categories",
  freeConsultation: "Free consultation",
  whoWeServe: "Who they serve",
  proofPoints: "Track record",
  visit: "Visit website",
  empty: "Providers are joining now. Check back soon.",
  noResults: "No providers match. Try another category or search.",
  noAccess: "The directory is open to applicants, attendees and providers.",
  loadError: "Couldn't load the directory. Refresh to try again.",
};

// DRAFT — /matches: the founder inbox (EXPO-10/11). The confirm step shows expo.approveExpectations.
// What's shown after the match flow closes is a default (Brittany's call): introductions only.
export const matches = {
  title: "Your provider matches",
  intro: "Approve a match and we'll introduce you by email. Nothing is shared until then.",
  pending: "Waiting for you",
  introduced: "Introduced",
  declined: "Declined",
  matchedOn: "Matched on",
  introducedOn: (date: string) => `Introduced ${date}`,
  introducedBody: "We shared your name and email. They'll reach out.",
  unlisted: "No longer in the directory",
  reconsider: "Changed your mind? You can still approve.",
  confirmTitle: (name: string) => `Introduce yourself to ${name}?`,
  confirmApprove: "Approve and introduce me",
  cancel: "Cancel",
  approved: (name: string) => `Introducing you to ${name}.`,
  declinedToast: "Declined. You can still approve it later.",
  errors: {
    alreadyApproved: "Already approved — the introduction is on its way.",
    unlisted: "This provider is no longer listed.",
    closed: "Expo matching is closed.",
    other: "That didn't work. Try again.",
  },
  empty: "No matches yet. They'll show up here as providers join.",
  emptyNoPrefs: "Pick the help you need on your home page to get matches.",
  editCategories: "Edit your categories",
  closed: "Expo matching is closed. Your introductions stay here.",
  closedEmpty: "Expo matching is closed.",
  notFounder: "Matches are for Startup Mania applicants.",
  loadError: "Couldn't load your matches. Refresh to try again.",
};

// DRAFT — /provider: provider signup and profile (EXPO-02, PROF-11). Field set follows the
// providers table; which fields are required is Brittany's call (defaults marked in the PR).
export const providerForm = {
  title: "Your Services Expo listing",
  intro: "Tell founders what you offer. We review every listing before it goes live.",
  statusPending: "Waiting for review",
  statusPendingBody: "We'll let you know when it's live. You can keep editing.",
  // DRAFT — unpaid listing: pay in Bevy. Bevy masks emails, so the app matches the payment to
  // this email (within a day); a different email waits for an organizer to confirm.
  payTitle: "Pay for your listing",
  payBody:
    "Buy the listing ticket in Bevy with this email address. Within a day the payment shows " +
    "up here, and we review your listing.",
  payPrices: "Directory listing $250 · Directory + matching $1,200 (early) / $2,000",
  payCta: "Pay in Bevy",
  payNoLink: "We'll email you the payment link.",
  payOtherEmail: "Paid with a different email?",
  payOtherEmailHint: "Tell us the email you used in Bevy and we'll match the payment by hand.",
  payOtherEmailLabel: "Email you paid with",
  payOtherEmailSaved: (email: string) => `We'll also look for a payment from ${email}.`,
  payOtherEmailSave: "Save",
  payOtherEmailChange: "Change",
  payOtherEmailRemove: "Remove",
  payOtherEmailInvalid: "Enter an email address.",
  payOtherEmailError: "Couldn't save that email. Try again.",
  paidNote: "Payment received.",
  statusLive: "Live in the directory",
  statusLiveBody: "Founders can see it. Changes show up right away.",
  firstName: "First name",
  lastName: "Last name",
  businessName: "Business name",
  linkUrl: "Website",
  linkUrlHint: "Where founders can learn more.",
  whatWeDo: "What you do",
  whatWeDoHint: "A sentence or two.",
  whoWeServe: "Who you work with",
  whoWeServeHint: "Stages, industries or kinds of founders.",
  proofPoints: "Track record (optional)",
  proofPointsHint: "Results, notable clients, years in practice.",
  categories: "Categories",
  categoriesHint: "Founders are matched with you by these.",
  level: "Listing type",
  levels: {
    directory: {
      label: "Directory listing",
      body: "Founders find you in the directory and reach out.",
    },
    matching: {
      label: "Directory + matching",
      body: "Also get introduced to founders who need help in your categories.",
    },
  },
  levelLocked: "Contact the organizers to change your listing type.",
  freeConsultation: "I offer a free consultation to Startup Mania founders",
  consultationDetails: "Consultation details",
  consultationDetailsHint: "e.g. a free 30-minute call.",
  submit: "Submit for review",
  save: "Save changes",
  saved: "Saved.",
  saveError: "Couldn't save. Check the fields and try again.",
  required: "Required",
  invalidUrl: "Enter a web address, like example.com",
  pickCategory: "Pick at least one category.",
  confirmCapacity: "Confirm you have capacity.",
  closed: "The Expo isn't taking new listings this year.",
};

// DRAFT — /admin: organizer tools (build step 7, minimum slice of ADM-01…04).
export const admin = {
  title: "Organizer tools",
  noAccess: "Organizers only.",
  error: "That didn't work. Try again.",
  saved: "Saved.",
  tabs: {
    people: "People",
    listings: "Listings",
    requests: "Requests",
    bevy: "Bevy",
    expo: "Expo",
  },

  /** Role names as organizers see them. */
  roles: {
    applicant: "Applicant",
    competing_founder: "Competing founder",
    guest: "Guest",
    attendee: "Attendee",
    provider: "Provider",
    judge: "Judge",
    investor: "Investor",
    admin: "Organizer",
  },
  /** Where a role came from ("payment source"). */
  sources: {
    airtable: "Airtable",
    bevy: "Bevy",
    manual: "Manual",
    stripe: "Stripe",
  },

  // Airtable sync status (top of People)
  syncOk: (date: string) => `Airtable sync: last ran ${date}.`,
  syncNever: "Airtable sync: no runs recorded yet.",
  syncFailing: (since: string | null) =>
    `Airtable sync is failing${since ? ` (last success ${since})` : ""}. New applicants aren't coming in.`,
  syncStale: (date: string) => `Airtable sync hasn't run since ${date}.`,
  syncLookups: (n: number) =>
    `${n} sign-in ${n === 1 ? "lookup" : "lookups"} failed in the last day.`,

  // People
  peopleIntro: "Everyone with a login or application. Roles decide what they can open.",
  search: "Search name or email",
  allRoles: "All",
  peopleCount: (shown: number, total: number) =>
    total > shown ? `Showing ${shown} of ${total}. Search to narrow it down.` : `${total} people`,
  noPeople: "Nobody matches.",
  signedIn: "Signed in",
  neverSignedIn: "Hasn't signed in yet",
  noRoles: 'No roles — sees "Nothing here for you yet".',
  revoke: "Revoke",
  confirmRevoke: (role: string, name: string) =>
    `Revoke ${role} from ${name}? Takes effect right away.`,
  revokeProvider: "Unpublish their listing to remove this role.",
  revokedOn: (date: string) => `revoked ${date}`,
  grant: "Give role",
  grantPick: "Choose a role",
  organizations: "Organizations",
  noOrganizations: "Not connected to an organization.",
  connect: "Connect",
  connectSearch: "Search organizations",
  disconnect: "Remove",
  confirmDisconnect: (org: string) => `Remove them from ${org}?`,
  orgKinds: {
    startup: "Startup",
    investment_firm: "Investment firm",
    service_business: "Provider business",
  },
  errors: {
    lastAdmin: "That's the last organizer — add another one first.",
    provider: "The provider role comes from publishing a listing.",
  },

  // Listings (was the whole page in step 5)
  listingsIntro:
    'Publish once it looks right and is paid. "Paid" comes from a confirmed Bevy ticket.',
  paid: "Paid",
  notPaid: "No payment found",
  paidTicket: (ticket: string) => `Paid: ${ticket}`,
  paidNoListing: "Paid in Bevy, no listing yet",
  paidNoListingIntro:
    "Listing tickets no listing's email fits. Send them app.startupmania.org/provider; if " +
    "they paid with another email, they can add it there.",
  bevyLikelyPaid: (ticket: string, name: string) =>
    `Bevy ticket likely theirs: ${ticket} (${name})`,
  confirmPayment: "Confirm payment",
  copyUnpaid: (n: number) => `Copy emails of unpaid listings (${n})`,
  copiedUnpaid: (n: number) => `Copied ${n} ${n === 1 ? "email" : "emails"}.`,
  pending: "Waiting for review",
  live: "Live",
  publish: "Publish",
  unpublish: "Unpublish",
  confirmUnpublish: "Unpublish? It leaves the directory. Existing introductions stay.",
  empty: "No provider listings yet.",
  matchCount: (n: number) => (n === 1 ? "1 match" : `${n} matches`),
  zeroMatchesOnly: "Live matching listings with no matches",
  noZeroMatches: "Every live matching listing has at least one match.",

  // Requests ("I bought a ticket")
  requestsIntro:
    "Approve with their Bevy ticket when we found it. Otherwise find it by name, or check Bevy and approve without one.",
  likelyTicket: "Likely their ticket",
  findTicket: "Find their ticket by name",
  findTicketPlaceholder: "Name on the ticket",
  noTicketFound: "No unclaimed ticket with that name.",
  approveWithTicket: "Approve with this ticket",
  approveWithout: "Approve without a ticket as",
  noRequests: "No requests waiting.",
  orderEmail: "Order email",
  approveAs: "Approve as",
  approveAsShort: "Give",
  approve: "Approve",
  decline: "Decline",
  decided: "Decided",
  approved: "Approved",
  declined: "Declined",

  // Bevy tickets (daily pull of the attendee list; emails come masked)
  bevyIntro:
    "Bevy hides buyers' emails (a*****@example.com), so we match each ticket to a login whose " +
    "email fits: same first letter, length and domain. Clear cases confirm themselves; the rest " +
    "wait here. Check the name, then confirm.",
  autoClaims: "Confirmed automatically",
  autoClaimsIntro:
    "Their sign-in email fit the ticket and the name matched (or a company email with no name " +
    "yet). Undo removes the role; that ticket then waits here for you.",
  noAutoClaims: "None yet.",
  undo: "Undo",
  confirmUndo: (name: string, ticket: string) =>
    `Undo ${ticket} for ${name}? They lose what it gave them.`,
  bevyOk: (date: string, tickets: number, unclaimed: number) =>
    `Bevy: last pulled ${date}. ${tickets} tickets, ${unclaimed} not matched to anyone yet.`,
  bevyNever: "Bevy: no pulls yet.",
  bevyFailing: (since: string | null) =>
    `Bevy pull is failing${since ? ` (last success ${since})` : ""}. New tickets aren't coming in.`,
  bevyStale: (date: string) => `Bevy hasn't been pulled since ${date}.`,
  bevyMatches: "Likely matches",
  noBevyMatches: "Nothing to confirm. New ticket holders show up here after they sign in.",
  ticketOf: (name: string) => `Ticket name: ${name}`,
  nameMatches: "Same name",
  nameDiffers: "Different name: check before confirming",
  viaOrderEmail: "Fits the email on their request",
  viaPaymentEmail: "Fits the email they say they paid with",
  gives: {
    "listing:directory": "Marks their listing paid (directory)",
    "listing:matching": "Marks their listing paid (matching)",
  } as Record<string, string>,
  givesRole: (role: string) => `Gives ${role}`,
  paidListing: "Expo listing paid",
  unknownTicket: "Unknown ticket type: pick what it gives",
  confirm: "Confirm",
  claimErrors: {
    claimed: "That ticket is already matched to someone else.",
    noListing: "They have no Expo listing yet.",
    pickRole: "Pick what this ticket gives.",
    other: "That didn't work. Try again.",
  } as Record<string, string>,
  confirmed: "Confirmed.",

  // Demo account (portal.people.is_demo): sample data only
  demoTitle: "Demo data",
  demoIntro: "Everything here is sample data. Nothing reaches real participants or sends email.",
  demoReset: "Reset demo data",
  demoResetDone: "Demo data reset.",
  demoRealOnly: "Close date, Bevy tickets and the payment link are for real accounts only.",

  // Expo settings
  expoIntro: "After this, the directory closes and founders can't approve or decline.",
  closeAt: "Matching closes",
  closeAtHint: "Planned: one week after the event. In your timezone.",
  closeNotSet: "No close date set — the Expo stays open.",
  openUntil: (date: string) => `Open until ${date}.`,
  closedSince: (date: string) => `Closed since ${date}.`,
  save: "Save",
  clear: "Clear date",
  ticketUrl: "Bevy link for the listing ticket",
  ticketUrlHint: 'Providers see a "Pay in Bevy" button with this link until their listing is paid.',
  ticketUrlInvalid: "Use a full https:// link.",
  suggestions: "Provider suggestions",
  suggestionsIntro: "Providers founders suggested (outreach leads).",
  noSuggestions: "No suggestions yet.",
};

// DRAFT — emailed to a provider when a founder approves a match (EXPO-11), by
// supabase/functions/expo-intro-emails (which imports this file). Plain text. Reply-To is the
// founder, so replying reaches them directly.
export type IntroEmail = {
  providerFirstName: string | null;
  businessName: string;
  founderName: string;
  founderEmail: string;
  startupName: string | null;
  /** Every category the match was made on, in display order (at least one). */
  categoryLabels: string[];
};
/** "A" · "A" and "B" · "A", "B" and "C" */
const quotedList = (items: string[]) => {
  const q = items.map((i) => `"${i}"`);
  return q.length <= 1 ? (q[0] ?? "") : `${q.slice(0, -1).join(", ")} and ${q[q.length - 1]}`;
};
export const introEmail = {
  subject: (i: IntroEmail) =>
    `Startup Mania intro: ${i.founderName}${i.startupName ? ` (${i.startupName})` : ""}`,
  body: (i: IntroEmail) =>
    [
      `Hi${i.providerFirstName ? ` ${i.providerFirstName}` : ""},`,
      "",
      `${i.founderName}${i.startupName ? ` of ${i.startupName}` : ""} approved an introduction ` +
        `to ${i.businessName} for help with ${quotedList(i.categoryLabels)}.`,
      "",
      `Name: ${i.founderName}`,
      `Email: ${i.founderEmail}`,
      ...(i.startupName ? [`Startup: ${i.startupName}`] : []),
      "",
      "Reply to reach them directly. Following up is up to you.",
      "",
      "Startup Grind Chicago",
      brand.matchCredit,
    ].join("\n"),
};
