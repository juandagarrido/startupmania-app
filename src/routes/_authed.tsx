import { Link, Outlet, createFileRoute, redirect, useLocation } from "@tanstack/react-router";

import { RequestAccess } from "@/components/access/request-access";
import { Button } from "@/components/ui/button";
import { meQueryOptions, useMe } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";
import { appShell, nav, noAccess } from "@/lib/copy";
import { canMatch, canSeeDirectory } from "@/lib/expo";

async function signOut() {
  await supabase.auth.signOut();
  window.location.assign("/");
}

/** The site's header links: small display type, faded ink, full ink on hover. */
const navLink =
  "whitespace-nowrap rounded-md py-1 font-display text-sm font-semibold tracking-wide text-ink/70 transition-colors hover:text-ink focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-coral-deep";

/** Pages a signed-in person with no roles may still open: providers self-select (agreed Oct 29). */
const OPEN_WITHOUT_ROLES = ["/provider"];

/**
 * Authenticated shell (pathless layout: /home, /directory…). Every child needs a session AND a linked portal.people row;
 * a person with no active entitlements gets the "no access yet" screen instead of the app, except
 * on /provider, where would-be providers submit a listing for organizer review.
 * Client-only: the session lives in browser storage, so the server can't check it.
 */
export const Route = createFileRoute("/_authed")({
  ssr: false,
  beforeLoad: async ({ context }) => {
    const me = await context.queryClient.ensureQueryData(meQueryOptions);
    if (!me) throw redirect({ to: "/" });
    return { me };
  },
  component: AppLayout,
});

function AppLayout() {
  const { data: me } = useMe();
  const email = me?.person?.email ?? me?.email ?? "";
  const hasAccess = Boolean(me?.person) && (me?.roles.length ?? 0) > 0;
  const pathname = useLocation({ select: (l) => l.pathname });
  const openPage = Boolean(me?.person) && OPEN_WITHOUT_ROLES.includes(pathname);
  const links: [string, string][] = [];
  if (me && hasAccess) {
    if (canSeeDirectory(me.roles)) links.push(["/home", nav.home], ["/directory", nav.directory]);
    if (canMatch(me.roles)) links.push(["/matches", nav.matches]);
    if (me.roles.includes("provider")) links.push(["/provider", nav.listing]);
    if (me.roles.includes("admin")) links.push(["/admin", nav.admin]);
  }

  return (
    <div className="mx-auto flex min-h-screen w-full max-w-3xl flex-col px-4 pb-[max(1rem,env(safe-area-inset-bottom))] pt-[max(1rem,env(safe-area-inset-top))]">
      {/* Phone: brand + sign out on top, nav on its own row. Wider: one row. */}
      <header className="flex flex-wrap items-center justify-between gap-x-5 gap-y-2 py-2">
        <span className="whitespace-nowrap font-display text-xl font-bold uppercase leading-none tracking-tight text-ink">
          {appShell.name}
        </span>
        {links.length > 0 && (
          <nav className="order-last flex basis-full flex-wrap gap-x-5 gap-y-1 sm:order-none sm:flex-1 sm:basis-auto">
            {links.map(([to, label]) => (
              <Link
                key={to}
                to={to}
                className={`${navLink} data-[status=active]:text-ink data-[status=active]:underline data-[status=active]:decoration-coral data-[status=active]:decoration-2 data-[status=active]:underline-offset-[6px]`}
              >
                {label}
              </Link>
            ))}
          </nav>
        )}
        <button className={navLink} onClick={signOut}>
          {appShell.signOut}
        </button>
      </header>
      {me?.person?.isDemo && (
        <p className="rounded-lg border border-dashed px-3 py-2 text-center text-xs text-muted-foreground">
          {appShell.demoRibbon}
        </p>
      )}
      <main className="flex-1 py-4">
        {hasAccess || openPage ? (
          <Outlet />
        ) : (
          <NoAccess email={email} personId={me?.person?.id ?? null} />
        )}
      </main>
    </div>
  );
}

function NoAccess({ email, personId }: { email: string; personId: string | null }) {
  return (
    <section className="mx-auto max-w-md space-y-4 py-12 text-center">
      <h1 className="page-title">{noAccess.title}</h1>
      <p className="text-sm text-muted-foreground">{noAccess.body(email)}</p>
      <Button variant="outline" onClick={signOut}>
        {noAccess.signOut}
      </Button>
      {personId && (
        <>
          <div className="border-t pt-6">
            <RequestAccess personId={personId} />
          </div>
          <div className="space-y-2 border-t pt-6">
            <p className="text-sm text-muted-foreground">{noAccess.providerPrompt}</p>
            <Button asChild>
              <Link to="/provider">{noAccess.providerCta}</Link>
            </Button>
          </div>
        </>
      )}
    </section>
  );
}
