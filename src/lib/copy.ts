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
  demoRibbon: "Demo account: everything here is sample data. Real participants never see it.",
};

// DRAFT — signed in, but no active entitlement (or the login couldn't be matched to a person).
export const noAccess = {
  title: "You're signed in, but there's nothing here for you yet",
  body: (email: string) =>
    `We don't have a Startup Mania application or registration for ${email} yet. ` +
    "Applicants get access as soon as their application comes through. " +
    "If you applied or registered with a different email, sign out and use that one.",
  signOut: "Sign out and try another email",
  // DRAFT — the way in for service providers (they self-select; listing waits for organizer review).
  providerPrompt: "Offering services to startups?",
  providerCta: "Apply to list your business in the Services Expo",
  // DRAFT — "I bought a ticket" request (Bevy isn't connected; an organizer checks the order).
  requestPrompt: "Bought a Startup Mania ticket in Bevy?",
  requestCta: "Tell us which ticket",
  requestTitle: "Which ticket did you buy?",
  requestTickets: {
    attendee: "Attendee ticket",
    competing_founder: "Tournament competitor pass",
    guest: "Guest pass (team member, competition day)",
  } as Record<string, string>,
  requestOrderEmail: "Email on the Bevy order",
  requestOrderEmailHint: "If it's different from the one you signed in with.",
  requestNote: "Anything else? (optional)",
  requestSubmit: "Send to organizers",
  requestCancel: "Cancel",
  requestPending:
    "Thanks — an organizer will check your order in Bevy and give you access. We'll have it sorted soon.",
  requestDeclined:
    "We couldn't match that request to a Bevy order. Check the email on your order and try again.",
  requestDuplicate: "You already have a request waiting.",
  requestError: "Couldn't send that. Try again.",
};

// DRAFT — emailed once to each applicant when organizers switch onboarding emails on
// (supabase/functions/airtable-sync, which imports this file). Plain text; no links but the app's.
export const onboardingEmail = {
  subject: "Your Startup Mania portal is ready",
  body: (firstName: string | null, appUrl: string) =>
    [
      `Hi ${firstName ?? "there"},`,
      "",
      "Thanks for applying to Startup Mania 3. While we review applications, you can already use " +
        "the Startup Mania portal: pick the kinds of help your startup needs and we'll connect you " +
        "with Services Expo providers who offer it. You decide which introductions happen.",
      "",
      `Sign in with this email address at ${appUrl}. We'll email you a 6-digit code — no password.`,
      "",
      "Startup Grind Chicago",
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
    "When a founder approves a match, we'll email you an introduction with their contact details. " +
    "From there, following up is up to you. Startup Mania makes the introduction; it doesn't " +
    "guarantee a meeting, a reply, or any outcome.",
  capacityCheckbox: "I have the capacity to respond to founders who approve a match.", // DRAFT

  // DRAFT — shown when a founder approves a match (EXPO-10/11/12). Step 6 added the "no outcome"
  // sentence, which EXPO-12 requires at approval.
  approveExpectations:
    "Approving shares your name and email with this provider, and we'll send them an introduction. " +
    "Following up is up to them, and we can't promise a reply or any outcome. " +
    "We don't send reminders, and there's no obligation on either side.",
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
    "Startup Mania's Services Expo connects founders with service providers — lawyers, " +
    "accountants, recruiters and more — who work with early-stage startups.",
  browseDirectory: "Browse the directory",
  notFounder: "Browse the Services Expo directory to see the providers taking part this year.",
  // DRAFT — roles that don't have app features yet (guests: competition day only, PROF-08).
  guest:
    "You're registered as a guest for competition day. Schedules and your team's page arrive " +
    "here closer to the event.",
  comingSoon: "You're registered. More arrives here closer to the event.",
  providerCard: "Your Services Expo listing", // DRAFT
  providerCardBody: "See your listing's status and keep it up to date.", // DRAFT
  becomeProvider: "Offer services to startups? List your business in the Services Expo.", // DRAFT
  matchesCard: "Your provider matches", // DRAFT
  matchesCardBody: (pending: number) =>
    // DRAFT
    pending === 0
      ? "See the providers you've been matched and introduced to."
      : `${pending} ${pending === 1 ? "match is" : "matches are"} waiting for your decision.`,

  // DRAFT — providers: founders who approved an introduction (portal.my_introductions).
  introsTitle: "Founders who want to meet you",
  introsIntro:
    "These founders matched with your listing and asked to be introduced. Reach out by email — " +
    "following up is up to you.",
  introsEmpty:
    "No introductions yet. When a founder matched with your listing asks to meet you, they'll " +
    "show up here with their contact details.",
  introsMatchedOn: (labels: string) => `Matched on ${labels}`,
  introsApproved: (date: string) => `Asked to meet ${date}`,
  introsError: "Couldn't load your introductions. Try again in a moment.",
};

// DRAFT — category editing + matching opt-in (EXPO-04/07/08), on /home for applicants.
export const expoPrefs = {
  title: "What does your startup need help with?",
  body:
    "Pick the kinds of support you're looking for. When a provider offering it joins, " +
    "we'll suggest a match — nothing is shared until you approve it.",
  saveError: "Couldn't save that change. Try again.",
  optInLabel: "Match me with Expo providers",
  optInOn: "You'll get match suggestions for the categories you picked. You approve each one.",
  optInOff:
    "Matching is off, so you won't get suggestions. You can still browse the directory, " +
    "and switch matching on any time.",
  noCategories: "Pick at least one category to get matches.",
  closed: "Expo matching has closed for this year. You can still see what you picked.",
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
  intro:
    "Providers who offer help in the categories you picked. Nothing is shared until you approve " +
    "a match — then we introduce you by email.",
  pending: "Waiting for you",
  introduced: "Introduced",
  declined: "Declined",
  matchedOn: "Matched on",
  introducedOn: (date: string) => `Introduced ${date}`,
  introducedBody: "We've shared your name and email. They'll follow up with you directly.",
  unlisted: "No longer in the directory",
  reconsider: "Changed your mind? You can still approve.",
  confirmTitle: (name: string) => `Introduce yourself to ${name}?`,
  confirmApprove: "Approve and introduce me",
  cancel: "Cancel",
  approved: (name: string) => `Done — we're introducing you to ${name}.`,
  declinedToast: "Declined. You can still approve it later from this page.",
  errors: {
    alreadyApproved: "You've already approved this one, so the introduction is on its way.",
    unlisted: "This provider is no longer listed, so we can't introduce you.",
    closed: "Expo matching has closed for this year, so matches can't be changed.",
    other: "That didn't work. Try again.",
  },
  empty:
    "No matches yet. When a provider offering help in one of your categories joins, they'll show up here.",
  emptyNoPrefs: "Pick the kinds of help you need on your home page to start getting matches.",
  editCategories: "Edit your categories",
  closed: "Expo matching has closed for this year. Your introductions stay here for reference.",
  closedEmpty: "Expo matching has closed for this year.",
  notFounder: "Matches are for founders who applied to Startup Mania.",
  loadError: "Couldn't load your matches. Refresh to try again.",
};

// DRAFT — /provider: provider signup and profile (EXPO-02, PROF-11). Field set follows the
// providers table; which fields are required is Brittany's call (defaults marked in the PR).
export const providerForm = {
  title: "Your Services Expo listing",
  intro:
    "Tell founders what you offer. An organizer reviews every listing before it appears in " +
    "the directory or gets matched with founders.",
  statusPending: "Waiting for review",
  statusPendingBody:
    "Thanks — we've got your listing. An organizer will review it and let you know when it's live. " +
    "You can keep editing it in the meantime.",
  statusLive: "Live in the directory",
  statusLiveBody: "Founders can see your listing. Changes you save show up right away.",
  firstName: "First name",
  lastName: "Last name",
  businessName: "Business name",
  linkUrl: "Website",
  linkUrlHint: "Where founders can learn more about you.",
  whatWeDo: "What you do",
  whatWeDoHint: "The services you offer startups, in a sentence or two.",
  whoWeServe: "Who you work with",
  whoWeServeHint: "Stages, industries or kinds of founders you serve best.",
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
      body: "Also get introduced to founders who ask for help in your categories and approve the match.",
    },
  },
  levelLocked: "Your listing type is set. Contact the organizers to change it.",
  freeConsultation: "I offer a free consultation to Startup Mania founders",
  consultationDetails: "Consultation details",
  consultationDetailsHint: "e.g. a free 30-minute call.",
  submit: "Submit for review",
  save: "Save changes",
  saved: "Saved.",
  saveError: "Couldn't save your listing. Check the fields and try again.",
  required: "Required",
  invalidUrl: "Enter a web address, like example.com",
  pickCategory: "Pick at least one category.",
  confirmCapacity: "Please confirm you have capacity.",
  closed: "The Services Expo isn't taking new listings this year.",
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
    import: "Bevy import",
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

  // People
  peopleIntro:
    "Everyone with a login or an application. Roles decide what they can open in the app.",
  search: "Search name or email",
  allRoles: "All",
  peopleCount: (shown: number, total: number) =>
    total > shown ? `Showing ${shown} of ${total}. Search to narrow it down.` : `${total} people`,
  noPeople: "Nobody matches.",
  signedIn: "Signed in",
  neverSignedIn: "Hasn't signed in yet",
  noRoles: 'No roles — sees the "nothing here yet" screen.',
  revoke: "Revoke",
  confirmRevoke: (role: string, name: string) =>
    `Revoke ${role} from ${name}? They lose what that role gives them right away.`,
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
    'Publish a listing once it looks right and the provider has paid. "Paid" comes from Expo ' +
    "listing tickets in the Bevy import (matched by email). Publishing shows it in the " +
    "directory, gives the provider access, and, for matching listings, starts suggesting founders.",
  paid: "Paid",
  notPaid: "No payment found",
  paidTicket: (ticket: string) => `Paid: ${ticket}`,
  paidNoListing: "Paid, no listing yet",
  paidNoListingIntro:
    "Bought an Expo listing in Bevy but haven't filled in the listing form (or used another " +
    "email). Send them app.startupmania.org/provider.",
  pending: "Waiting for review",
  live: "Live",
  publish: "Publish",
  unpublish: "Unpublish",
  confirmUnpublish:
    "Unpublish this listing? It leaves the directory and the provider loses access. " +
    "Existing introductions stay.",
  empty: "No provider listings yet.",
  matchCount: (n: number) => (n === 1 ? "1 match" : `${n} matches`),
  zeroMatchesOnly: "Live matching listings with no matches",
  noZeroMatches: "Every live matching listing has at least one match.",

  // Requests ("I bought a ticket")
  requestsIntro:
    "People who signed in and say they bought a ticket. Check the order in Bevy, then approve " +
    "to give them the role, or decline.",
  noRequests: "No requests waiting.",
  orderEmail: "Order email",
  approveAs: "Approve as",
  approve: "Approve",
  decline: "Decline",
  decided: "Decided",
  approved: "Approved",
  declined: "Declined",

  // Bevy import
  importIntro:
    "Export the attendee list from the event's Bevy dashboard as CSV and upload it here. " +
    "Each ticket gives its holder a role; they get in when they sign in with that email. " +
    "Uploading the same file again changes nothing.",
  chooseFile: "Choose CSV file",
  columns: "Columns",
  columnLabels: {
    email: "Email",
    first: "First name",
    last: "Last name",
    name: "Full name",
    ticket: "Ticket type",
    ref: "Order / attendee ID",
  },
  noColumn: "— none —",
  noRefWarning:
    "No ID column picked: each email + ticket type counts as one ticket, so claim-once can't " +
    "tell two orders apart.",
  tickets: "Ticket types",
  ticketsHint:
    'Pick the role each ticket type gives. "Expo listing paid" marks the provider\'s listing as ' +
    'paid in Listings (you still publish it). "Skip" leaves those rows out.',
  paidListingOption: "Expo listing paid",
  skip: "Skip",
  rowsReady: (n: number) => `${n} ${n === 1 ? "row" : "rows"} ready to import.`,
  importButton: "Import",
  importing: "Importing…",
  importResult: (r: {
    granted: number;
    already: number;
    people: number;
    listingsPaid: number;
    skipped: number;
  }) =>
    `Done: ${r.granted} roles given (${r.people} new people), ` +
    (r.listingsPaid ? `${r.listingsPaid} Expo listings marked paid, ` : "") +
    `${r.already} already in, ${r.skipped} skipped.`,
  skippedReasons: {
    invalid: "missing or bad email / ID",
    claimed: "ticket ID already used by someone else",
  } as Record<string, string>,
  parseError: "Couldn't read that file. Is it a CSV export?",

  // Demo account (portal.people.is_demo): sample data only
  demoTitle: "Demo data",
  demoIntro:
    "This is the demo account. Every person, listing and match you see is sample data, and nothing you do here reaches real participants or sends email. Resetting puts the sample data back the way it started.",
  demoReset: "Reset demo data",
  demoResetDone: "Demo data reset.",
  demoRealOnly: "The close date and Bevy import only work on real accounts.",

  // Expo settings
  expoIntro: "When matching closes, the directory closes and founders can't approve or decline.",
  closeAt: "Matching closes",
  closeAtHint: "Planned as one week after the event. Times are in your timezone.",
  closeNotSet: "No close date set — the Expo stays open.",
  openUntil: (date: string) => `Open until ${date}.`,
  closedSince: (date: string) => `Closed since ${date}.`,
  save: "Save",
  clear: "Clear date",
  suggestions: "Provider suggestions",
  suggestionsIntro: "Providers founders suggested who aren't in the Expo yet (outreach leads).",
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
      `Hi ${i.providerFirstName ?? "there"},`,
      "",
      `${i.founderName}${i.startupName ? ` of ${i.startupName}` : ""} asked for help with ` +
        `${quotedList(i.categoryLabels)} and approved an introduction to ${i.businessName} through the ` +
        "Startup Mania Services Expo.",
      "",
      `Name: ${i.founderName}`,
      `Email: ${i.founderEmail}`,
      ...(i.startupName ? [`Startup: ${i.startupName}`] : []),
      "",
      "Reply to this email to reach them directly. Following up is up to you: Startup Mania " +
        "makes the introduction and won't send reminders to either of you.",
      "",
      "Startup Grind Chicago",
      brand.matchCredit,
    ].join("\n"),
};
