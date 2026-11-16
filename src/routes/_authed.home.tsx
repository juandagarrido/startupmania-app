import { Link, createFileRoute } from "@tanstack/react-router";

import { ExpoPreferences } from "@/components/expo/expo-preferences";
import { Button } from "@/components/ui/button";
import { useMe } from "@/hooks/use-me";
import { home } from "@/lib/copy";
import { canSeeDirectory, isFounder } from "@/lib/expo";

export const Route = createFileRoute("/_authed/home")({ component: Home });

function Home() {
  const { data: me } = useMe();
  if (!me?.person) return null; // the _authed layout shows "no access" instead
  const founder = isFounder(me.roles);

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="font-display text-2xl font-bold">{home.greeting(me.person.firstName)}</h1>
        <p className="text-sm text-muted-foreground">{founder ? home.intro : home.notFounder}</p>
      </section>

      {founder && <ExpoPreferences personId={me.person.id} />}

      {me.roles.includes("provider") && (
        <Link to="/provider" className="block space-y-1 rounded-xl border bg-card p-5">
          <span className="block font-display text-lg font-semibold">{home.providerCard}</span>
          <span className="block text-sm text-muted-foreground">{home.providerCardBody}</span>
        </Link>
      )}

      {canSeeDirectory(me.roles) && (
        <Button asChild variant="outline">
          <Link to="/directory">{home.browseDirectory}</Link>
        </Button>
      )}

      {!me.roles.includes("provider") && (
        <p className="text-sm text-muted-foreground">
          <Link to="/provider" className="underline underline-offset-4">
            {home.becomeProvider}
          </Link>
        </p>
      )}
    </div>
  );
}
