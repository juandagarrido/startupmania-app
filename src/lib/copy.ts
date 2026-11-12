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

  // DRAFT — shown when a founder approves a match (EXPO-10/11).
  approveExpectations:
    "Approving shares your name and email with this provider, and we'll send them an introduction. " +
    "They'll follow up with you directly. We don't send reminders, and there's no obligation on either side.",
  approve: "Approve",
  decline: "Decline",

  directoryClosed: "The Services Expo directory is closed.", // DRAFT
};

export const nav = {
  home: "Home",
  directory: "Directory",
};

// DRAFT — /home.
export const home = {
  greeting: (firstName: string | null) => (firstName ? `Hi ${firstName}` : "Welcome"),
  intro:
    "Startup Mania's Services Expo connects founders with service providers — lawyers, " +
    "accountants, recruiters and more — who work with early-stage startups.",
  browseDirectory: "Browse the directory",
  notFounder: "Browse the Services Expo directory to see the providers taking part this year.",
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
