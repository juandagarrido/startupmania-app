import { Link, Outlet, createFileRoute, redirect } from "@tanstack/react-router";

import { Button } from "@/components/ui/button";
import { meQueryOptions, useMe } from "@/hooks/use-me";
import { supabase } from "@/integrations/supabase/client";
import { appShell, nav, noAccess } from "@/lib/copy";
import { canSeeDirectory } from "@/lib/expo";

async function signOut() {
  await supabase.auth.signOut();
  window.location.assign("/");
}

/**
 * Authenticated shell (pathless layout: /home, later /directory…). Every child needs a session AND a linked portal.people row;
 * a person with no active entitlements gets the "no access yet" screen instead of the app.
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

  return (
    <div className="mx-auto flex min-h-screen w-full max-w-3xl flex-col px-4 pb-[max(1rem,env(safe-area-inset-bottom))] pt-[max(1rem,env(safe-area-inset-top))]">
      <header className="flex items-center justify-between py-2">
        <div className="flex items-center gap-5">
          <span className="font-display text-lg font-bold">{appShell.name}</span>
          {hasAccess && me && canSeeDirectory(me.roles) && (
            <nav className="flex gap-4 text-sm">
              {(
                [
                  ["/home", nav.home],
                  ["/directory", nav.directory],
                ] as const
              ).map(([to, label]) => (
                <Link
                  key={to}
                  to={to}
                  className="text-muted-foreground"
                  activeProps={{ className: "font-medium text-foreground" }}
                >
                  {label}
                </Link>
              ))}
            </nav>
          )}
        </div>
        <button className="text-sm text-muted-foreground" onClick={signOut}>
          {appShell.signOut}
        </button>
      </header>
      <main className="flex-1 py-4">{hasAccess ? <Outlet /> : <NoAccess email={email} />}</main>
    </div>
  );
}

function NoAccess({ email }: { email: string }) {
  return (
    <section className="mx-auto max-w-md space-y-4 py-12 text-center">
      <h1 className="font-display text-2xl font-bold">{noAccess.title}</h1>
      <p className="text-sm text-muted-foreground">{noAccess.body(email)}</p>
      <Button variant="outline" onClick={signOut}>
        {noAccess.signOut}
      </Button>
    </section>
  );
}
