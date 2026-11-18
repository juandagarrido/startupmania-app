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
  providerCard: "Your Services Expo listing", // DRAFT
  providerCardBody: "See your listing's status and keep it up to date.", // DRAFT
  becomeProvider: "Offer services to startups? List your business in the Services Expo.", // DRAFT
  matchesCard: "Your provider matches", // DRAFT
  matchesCardBody: (pending: number) =>
    // DRAFT
    pending === 0
      ? "See the providers you've been matched and introduced to."
      : `${pending} ${pending === 1 ? "match is" : "matches are"} waiting for your decision.`,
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

// DRAFT — /admin: minimal organizer controls (full admin is build step 7).
export const admin = {
  title: "Services Expo listings",
  intro:
    "Publish a listing once the provider is approved (and has paid, if that applies). " +
    "Publishing shows it in the directory, gives the provider access, and, for matching " +
    "listings, starts suggesting founders.",
  pending: "Waiting for review",
  live: "Live",
  publish: "Publish",
  unpublish: "Unpublish",
  confirmUnpublish:
    "Unpublish this listing? It leaves the directory and the provider loses access. " +
    "Existing introductions stay.",
  empty: "No provider listings yet.",
  noAccess: "Organizers only.",
  error: "That didn't work. Try again.",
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
  categoryLabel: string;
};
export const introEmail = {
  subject: (i: IntroEmail) =>
    `Startup Mania intro: ${i.founderName}${i.startupName ? ` (${i.startupName})` : ""}`,
  body: (i: IntroEmail) =>
    [
      `Hi ${i.providerFirstName ?? "there"},`,
      "",
      `${i.founderName}${i.startupName ? ` of ${i.startupName}` : ""} asked for help with ` +
        `"${i.categoryLabel}" and approved an introduction to ${i.businessName} through the ` +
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
