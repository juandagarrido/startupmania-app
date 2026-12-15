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
  home: "Startup Mania home",
  signOut: "Sign out",
  demoRibbon: "Demo account: sample data only.",
};

export const footer = {
  label: "Startup Mania 3",
  line: "Startup Mania 3 · Chicago · March 23–25, 2027",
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

// DRAFT — "about you" on /home (founders and attendees). Goes into the intro email providers get.
export const aboutYou = {
  title: "Tell providers about you",
  body: "Providers see this only when you approve a match or ask for an introduction.",
  startupLabel: "Startup name",
  fromApplication: "From your application",
  exploringLabel: "I'm just exploring an idea",
  oneLinerLabel: (exploring: boolean) =>
    exploring ? "One line about your idea" : "One line about your startup",
  oneLinerPlaceholder: (exploring: boolean) =>
    exploring
      ? "e.g. Exploring a delivery service for local bakeries"
      : "e.g. Payroll software for small restaurants",
  linkLabel: "LinkedIn or website (optional)",
  save: "Save",
  saved: "Saved.",
  saveError: "Couldn't save. Try again.",
  badLink: "Enter a web address, like linkedin.com/in/you.",
  // Attendees match only once they've answered.
  answerFirst: "Answer “Tell providers about you” to start getting matches.",
};

// DRAFT — /directory.
export const directory = {
  title: "Services Expo directory",
  intro: "Providers offering help to Startup Mania founders.",
  search: "Search providers",
  all: "All",
  mine: "My categories",
  filterLabel: "Filter by category",
  freeConsultation: "Free consultation",
  whoWeServe: "Who they serve",
  proofPoints: "Track record",
  visit: "Visit website",
  empty: "Providers are joining now. Check back soon.",
  noResults: "No providers match. Try another category or search.",
  noAccess: "The directory is open to applicants, attendees and providers.",
  // DRAFT — requesting an introduction (any listing). The confirm step shows
  // expo.approveExpectations.
  requestIntro: "Request introduction",
  introduced: "Introduced",
  requestConfirmTitle: (name: string) => `Ask ${name} for an introduction?`,
  requestConfirm: "Send my details",
  requested: (name: string) => `Introducing you to ${name}.`,
  requestErrors: {
    notSetUp: "Tell providers about you on your home page first.",
    unavailable: "This provider isn't taking introductions right now.",
    closed: "Expo matching is closed.",
    other: "That didn't work. Try again.",
  },
  setUpFirst: "To request introductions, tell providers about you first.",
  setUpLink: "Go to your home page",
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
  noneWaiting: "Nothing waiting for you right now.",
  noneIntroduced: "No introductions yet.",
  noneDeclined: "Nothing declined.",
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
  notFounder: "Matches are for Startup Mania applicants and attendees.",
  loadError: "Couldn't load your matches. Refresh to try again.",
};

// DRAFT — /provider: provider signup and profile (EXPO-02, PROF-11). Field set follows the
// providers table; which fields are required is Brittany's call (defaults marked in the PR).
export const providerForm = {
  title: "Your Services Expo listing",
  intro: "Tell founders what you offer. We review every listing before it goes live.",
  statusPending: "Waiting for review",
  statusPendingBody: "We'll let you know when it's live. You can keep editing.",
  // DRAFT — unpaid listing. Listings are paid by invoice (Brittany, Dec 13): an organizer sends it
  // from Bevy by hand, the provider pays and taps "I've paid", an organizer confirms and publishes.
  invoiceNextTitle: "Next: your invoice",
  invoiceNextBody:
    "We'll email an invoice for your listing to this address. It goes live once the invoice is paid.",
  invoiceSentTitle: (date: string) => `Invoice sent ${date}`,
  invoiceSentBody:
    "Check this inbox (and spam) for it. Tell us when you've paid and we'll confirm it and put " +
    "your listing live.",
  invoicePaidCta: "I've paid",
  invoiceSaidPaid: (date: string) =>
    `Thanks. You told us you paid on ${date}. We're confirming it.`,
  invoicePaidError: "Couldn't save that. Try again.",
  // Only with a payment link set in /admin → Expo (a Bevy listing ticket): Bevy masks emails, so
  // the app matches the payment to this email; a different email waits for an organizer.
  payTitle: "Pay for your listing",
  payBody:
    "Buy the listing ticket in Bevy with this email address. Within a day the payment shows " +
    "up here, and we review your listing.",
  payPrices: "Directory listing $250 · Directory + matching $1,200 (early) / $2,000",
  payCta: "Pay in Bevy",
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
    emails: "Emails",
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
    "Invoice from Bevy (add them as a partner), mark it sent, mark it paid, then publish.",
  paid: "Paid",
  notPaid: "No payment recorded",
  toInvoice: "Needs an invoice",
  invoiced: (date: string) => `Invoiced ${date}`,
  saysPaid: (date: string) => `Says they paid ${date}`,
  invoiceLevelChanged: (invoiced: string, now: string) =>
    `Invoiced as "${invoiced}", but the listing now says "${now}".`,
  /** What to invoice for each listing type (shown next to it in Listings and the new-listing email). */
  listingPrices: {
    directory: "$250",
    matching: "$1,200 early / $2,000",
  },
  markInvoiceSent: "Invoice sent",
  markPaid: "Mark paid",
  undoInvoice: "Undo invoice",
  undoPayment: "Undo payment",
  confirmUndoPayment: "Undo this payment? The listing goes back to invoiced.",
  paidTicket: (ticket: string) => `Paid: ${ticket}`,
  paidNoListing: "Paid in Bevy, no listing yet",
  paidNoListingIntro:
    "Listing tickets no listing's email fits. Send them app.startupmania.org/provider; if " +
    "they paid with another email, they can add it there.",
  bevyLikelyPaid: (ticket: string, name: string) =>
    `Bevy ticket likely theirs: ${ticket} (${name})`,
  confirmPayment: "Confirm payment",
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
  requestsIntro: "Approve with their Bevy ticket, or without one once you've checked Bevy.",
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

  // Bevy tickets (hourly pull of the attendee list; emails come masked)
  bevyIntro:
    "Bevy hides buyers' emails, so tickets are matched to logins by the shape of the email. " +
    "Check the name, then confirm.",
  autoClaims: "Confirmed automatically",
  autoClaimsIntro: "Email and name both fit. Undo takes back what the ticket gave.",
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
  demoIntro: "Sample data only.",
  demoReset: "Reset demo data",
  demoResetDone: "Demo data reset.",

  // DRAFT — Emails: write an email here and send it to a list (Dec 15). Lists are filled from
  // roles; Resend delivers and handles unsubscribes.
  emailsCompose: "New email",
  emailsTo: "To",
  emailsToOption: (name: string, people: number) => `${name} (${people})`,
  emailsSubject: "Subject",
  emailsMessage: "Message",
  emailsMessageHint: "Plain text. Leave a blank line between paragraphs; links become clickable.",
  emailsReplyTo: (email: string) => `Replies go to ${email}.`,
  emailsPreview: "Preview",
  emailsSendTest: "Send me a test",
  emailsSend: (people: number) => `Send to ${people} ${people === 1 ? "person" : "people"}`,
  emailsConfirmSend: (subject: string, list: string, people: number) =>
    `Send "${subject}" to ${list} (${people} ${people === 1 ? "person" : "people"})? It can't be taken back.`,
  emailsTestQueued: (email: string) => `Test on its way to ${email}.`,
  emailsSendQueued: "Sending. It shows under Sent in a moment.",
  emailsSendErrors: {
    notReady: "This list isn't in Resend yet, so it can't be emailed. A test still works.",
    empty: "Nobody is on that list yet.",
    duplicate: "That email was already sent to this list a few minutes ago.",
    other: "Couldn't send that. Try again.",
  },
  emailsSent: "Sent",
  emailsNoSends: "Nothing sent yet.",
  emailsSendStatus: {
    queued: "Sending…",
    sending: "Sending…",
    sent: "Sent",
    failed: "Failed",
    unknown: "Didn't report back. Check your inbox before sending again.",
  } as Record<string, string>,
  emailsTestBadge: "Test",
  emailsSentLine: (list: string, people: number | null, sender: string | null, date: string) =>
    [list, people === null ? null : `${people} ${people === 1 ? "person" : "people"}`, sender, date]
      .filter(Boolean)
      .join(" · "),
  emailsLists: "Lists",
  emailsRules: "To change who's on a list, change their role in People.",
  emailsNotInResend: "Not in Resend yet",
  emailsList: "List",
  emailsPeople: "People",
  emailsInResend: (n: number) => `${n} in Resend so far`,
  emailsUpToDate: (date: string) => `Resend is up to date. Last sync ${date}.`,
  emailsNever: "Not synced yet.",
  emailsPending: (n: number) =>
    `${n} ${n === 1 ? "person is" : "people are"} waiting to sync. It runs every 10 minutes.`,
  emailsFailing: (since: string | null) =>
    `The sync to Resend is failing${since ? ` (last success ${since})` : ""}. Lists there aren't updating.`,
  emailsRejected: (n: number) =>
    `Resend rejected ${n} ${n === 1 ? "address" : "addresses"}; it tries again every hour.`,
  emailsSync: "Sync now",
  emailsSyncStarted: "Sync started. Counts update in a minute or two.",
  emailsSyncNotStarted: "Couldn't start the sync. It runs again within 10 minutes.",

  // Expo settings
  expoIntro: "After this, the directory closes and founders can't approve or decline.",
  closeAt: "Matching closes",
  closeAtHint: "In your timezone.",
  closeNotSet: "No close date set — the Expo stays open.",
  openUntil: (date: string) => `Open until ${date}.`,
  closedSince: (date: string) => `Closed since ${date}.`,
  save: "Save",
  clear: "Clear date",
};

// DRAFT — emailed to every organizer when a provider submits a listing, so someone can make the
// invoice (Brittany, Dec 15). One email per listing, addressed to all organizers; sent by
// supabase/functions/expo-intro-emails. Plain text.
export type ListingSubmittedEmail = {
  businessName: string;
  contactName: string | null;
  contactEmail: string;
  level: "directory" | "matching";
  categoryLabels: string[];
  whatWeDo: string;
  whoWeServe: string;
  linkUrl: string;
  /** null: no free consultation; otherwise its details (may be empty). */
  consultation: string | null;
  proofPoints: string | null;
  /** When they submitted, already formatted. */
  submitted: string;
};

export const listingSubmittedEmail = {
  subject: (l: ListingSubmittedEmail) => `New Expo listing: ${l.businessName}`,
  body: (l: ListingSubmittedEmail, appUrl: string) =>
    [
      `${l.businessName} submitted a Services Expo listing. It needs an invoice.`,
      "",
      `Contact: ${l.contactName ? `${l.contactName}, ` : ""}${l.contactEmail}`,
      `Listing type: ${providerForm.levels[l.level].label}`,
      `Invoice amount: ${admin.listingPrices[l.level]}`,
      `Categories: ${l.categoryLabels.join(", ")}`,
      `Website: ${l.linkUrl}`,
      `Submitted: ${l.submitted}`,
      "",
      `What they do: ${l.whatWeDo}`,
      "",
      `Who they work with: ${l.whoWeServe}`,
      ...(l.consultation !== null ? ["", `Free consultation: ${l.consultation || "yes"}`] : []),
      ...(l.proofPoints ? ["", `Track record: ${l.proofPoints}`] : []),
      "",
      "Next: send the invoice from Bevy, then mark it sent here:",
      `${appUrl}/admin?tab=listings`,
    ].join("\n"),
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
  /** Their one-liner (or the start of their application's description). */
  oneLiner: string | null;
  status: IntroStatus;
  /** LinkedIn, else their startup's website. */
  link: string | null;
  /** They asked from the directory, rather than approving a match. */
  requested: boolean;
};
export type IntroStatus = "competing" | "applicant" | "attending" | "exploring";

// DRAFT — Brittany's template (Dec 12). Her footer said "powered by"; we agreed "Created by"
// (Oct 19), so it says that.
const introStatus: Record<IntroStatus, string> = {
  competing: "Competing in the bracket",
  applicant: "Applied to compete",
  attending: "Attending",
  exploring: "Exploring an idea",
};
const introText = {
  eyebrow: "New connection · Services Expo",
  headline: (i: IntroEmail) =>
    `${i.founderName}${i.startupName ? ` from ${i.startupName}` : ""} would like to connect with you.`,
  greeting: (i: IntroEmail) =>
    `Hi${i.providerFirstName ? ` ${i.providerFirstName}` : ""}, a founder in the Startup Mania ` +
    `community ${i.requested ? "asked for an introduction" : "said yes to an introduction"}. ` +
    "Here's who they are.",
  about: "About them",
  helpWith: "Looking for help with",
  atEvent: "At Startup Mania",
  reach: "How to reach them",
  nextStep: (i: IntroEmail) =>
    `They've ${i.requested ? "asked" : "said yes"} to hear from you, so the next step is yours. ` +
    "We recommend reaching out soon, while they're still looking for help. A short, personal " +
    "note works best, along with your free consultation if you offer one.",
  thanks: "Thanks for supporting Startup Mania founders,",
  signature: "The Startup Mania team",
  credit: `Services Expo matching: ${brand.matchCredit}. Want to reach clients beyond Startup Mania?`,
  creditLink: "Learn more at inciteful.coach/startupmania",
  creditUrl: "https://inciteful.coach/startupmania",
  event: "Startup Mania 3 · March 23–25, 2027 · Chicago",
};

const esc = (v: string) =>
  v
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");

/** Only http(s) links become links; anything else is shown as text. */
const httpUrl = (v: string | null) => (v && /^https?:\/\//i.test(v) ? v : null);

export const introEmail = {
  subject: (i: IntroEmail) =>
    `New connection: ${i.founderName}${i.startupName ? ` from ${i.startupName}` : ""}`,
  body: (i: IntroEmail) =>
    [
      introText.eyebrow,
      "",
      introText.headline(i),
      "",
      introText.greeting(i),
      "",
      ...(i.oneLiner ? [`${introText.about}: ${i.oneLiner}`] : []),
      `${introText.helpWith}: ${i.categoryLabels.join(", ")}`,
      `${introText.atEvent}: ${introStatus[i.status]}`,
      "",
      `${introText.reach}:`,
      i.founderEmail,
      ...(i.link ? [i.link] : []),
      "",
      introText.nextStep(i),
      "",
      introText.thanks,
      introText.signature,
      "",
      "--",
      `${introText.credit} ${introText.creditUrl}`,
      introText.event,
    ].join("\n"),
  /** The same email as HTML (inline styles, tables: what email clients render reliably). */
  html: (i: IntroEmail) => {
    const ink = "#0f172a";
    const muted = "#64748b";
    const coral = "#e8342f";
    const font = "font-family:Inter,Helvetica,Arial,sans-serif;";
    const row = (label: string, value: string) =>
      `<tr><td style="${font}padding:12px 16px 12px 0;border-top:1px solid #e5e7eb;color:${muted};font-size:14px;width:38%;vertical-align:top">${esc(label)}</td>` +
      `<td style="${font}padding:12px 0;border-top:1px solid #e5e7eb;color:${ink};font-size:15px;vertical-align:top">${esc(value)}</td></tr>`;
    const link = httpUrl(i.link);
    const linkHtml = i.link
      ? `<div style="margin-top:6px">${link ? `<a href="${esc(link)}" style="color:${ink}">${esc(i.link)}</a>` : esc(i.link)}</div>`
      : "";
    return `<!DOCTYPE html><html><body style="margin:0;padding:0;background:#efefef">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#efefef"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px">
<tr><td align="center" style="padding-bottom:24px;${font}font-size:28px;font-weight:800;letter-spacing:-0.5px;color:${ink}">STARTUP <span style="color:#5aa9f0">MANIA</span></td></tr>
<tr><td style="background:#ffffff;border-radius:8px;padding:40px 44px">
<div style="${font}font-size:12px;font-weight:700;letter-spacing:1.5px;text-transform:uppercase;color:${coral}">${esc(introText.eyebrow)}</div>
<h1 style="${font}margin:12px 0 20px;font-size:28px;line-height:1.25;color:${ink}">${esc(introText.headline(i))}</h1>
<p style="${font}margin:0 0 24px;font-size:16px;line-height:1.55;color:#334155">${esc(introText.greeting(i))}</p>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border-bottom:1px solid #e5e7eb">
${i.oneLiner ? row(introText.about, i.oneLiner) : ""}${row(introText.helpWith, i.categoryLabels.join(", "))}${row(introText.atEvent, introStatus[i.status])}
</table>
<div style="${font}margin:24px 0;padding:18px 22px;background:#f5f5f5;border-radius:8px;font-size:15px;color:${ink}">
<div style="font-size:12px;font-weight:700;letter-spacing:1.5px;text-transform:uppercase;color:${muted};margin-bottom:8px">${esc(introText.reach)}</div>
<div><a href="mailto:${esc(i.founderEmail)}" style="color:${ink}">${esc(i.founderEmail)}</a></div>${linkHtml}
</div>
<p style="${font}margin:0 0 20px;font-size:16px;line-height:1.55;color:#334155">${esc(introText.nextStep(i))}</p>
<p style="${font}margin:0;font-size:16px;line-height:1.55;color:#334155">${esc(introText.thanks)}<br>${esc(introText.signature)}</p>
</td></tr>
<tr><td align="center" style="${font}padding:24px 16px 0;font-size:13px;line-height:1.6;color:${muted}">${esc(introText.credit)}<br><a href="${introText.creditUrl}" style="color:${coral};text-decoration:none">${esc(introText.creditLink)}</a></td></tr>
<tr><td align="center" style="${font}padding:12px 16px 0;font-size:12px;font-weight:700;letter-spacing:1.5px;text-transform:uppercase;color:${muted}">${esc(introText.event)}</td></tr>
</table></td></tr></table></body></html>`;
  },
};

// DRAFT — the frame around an email an organizer writes in /admin → Emails (same look as the
// introduction email). The subject is the headline; the message is plain text: blank lines make
// paragraphs and web links become clickable. Sent by supabase/functions/email-lists-sync (which
// imports this file) and shown as the preview in the app.
const newsletterText = {
  why: "You're getting this because you're part of Startup Mania 3.",
  unsubscribe: "Unsubscribe",
  testNote: "This is a test. The real email ends with an unsubscribe link.",
};

/** Escaped text with http(s) links made clickable and single line breaks kept. */
function linkify(text: string, color: string) {
  return text
    .split(/(https?:\/\/[^\s<>"']+)/g)
    .map((part, i) => {
      if (i % 2 === 0) return esc(part).replace(/\n/g, "<br>");
      const tail = part.match(/[.,;:!?)]+$/)?.[0] ?? "";
      const url = tail ? part.slice(0, -tail.length) : part;
      return `<a href="${esc(url)}" style="color:${color}">${esc(url)}</a>${esc(tail)}`;
    })
    .join("");
}

const paragraphs = (body: string) =>
  body
    .replace(/\r\n?/g, "\n")
    .split(/\n\s*\n/)
    .map((p) => p.trim())
    .filter(Boolean);

export type NewsletterEmail = { subject: string; body: string };

export const newsletterEmail = {
  testSubject: (subject: string) => `[Test] ${subject}`,
  /** `unsubscribeUrl` is Resend's placeholder for a real send; null for a test or the preview. */
  text: (e: NewsletterEmail, unsubscribeUrl: string | null) =>
    [
      ...paragraphs(e.body).flatMap((p) => [p, ""]),
      "--",
      introText.event,
      newsletterText.why,
      unsubscribeUrl ? `${newsletterText.unsubscribe}: ${unsubscribeUrl}` : newsletterText.testNote,
    ].join("\n"),
  html: (e: NewsletterEmail, unsubscribeUrl: string | null) => {
    const ink = "#0f172a";
    const muted = "#64748b";
    const font = "font-family:Inter,Helvetica,Arial,sans-serif;";
    const body = paragraphs(e.body)
      .map(
        (p) =>
          `<p style="${font}margin:0 0 18px;font-size:16px;line-height:1.55;color:#334155;overflow-wrap:anywhere">${linkify(p, ink)}</p>`,
      )
      .join("\n");
    const footer = unsubscribeUrl
      ? `<a href="${unsubscribeUrl}" style="color:${muted}">${esc(newsletterText.unsubscribe)}</a>`
      : esc(newsletterText.testNote);
    return `<!DOCTYPE html><html><body style="margin:0;padding:0;background:#efefef">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#efefef"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px">
<tr><td align="center" style="padding-bottom:24px;${font}font-size:28px;font-weight:800;letter-spacing:-0.5px;color:${ink}">STARTUP <span style="color:#5aa9f0">MANIA</span></td></tr>
<tr><td style="background:#ffffff;border-radius:8px;padding:40px 44px 26px">
<h1 style="${font}margin:0 0 20px;font-size:26px;line-height:1.25;color:${ink};overflow-wrap:anywhere">${esc(e.subject)}</h1>
${body}
</td></tr>
<tr><td align="center" style="${font}padding:24px 16px 0;font-size:12px;font-weight:700;letter-spacing:1.5px;text-transform:uppercase;color:${muted}">${esc(introText.event)}</td></tr>
<tr><td align="center" style="${font}padding:10px 16px 0;font-size:13px;line-height:1.6;color:${muted}">${esc(newsletterText.why)}<br>${footer}</td></tr>
</table></td></tr></table></body></html>`;
  },
};
