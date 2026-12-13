import { useQuery } from "@tanstack/react-query";
import { Link, createFileRoute } from "@tanstack/react-router";

import { AboutYou } from "@/components/expo/about-you";
import { ExpoPreferences } from "@/components/expo/expo-preferences";
import { ProviderIntroductions } from "@/components/expo/provider-introductions";
import { Button } from "@/components/ui/button";
import { useMe } from "@/hooks/use-me";
import { home } from "@/lib/copy";
import { canMatch, canSeeDirectory, isFounder } from "@/lib/expo";
import { myMatchesQuery } from "@/lib/matches";

export const Route = createFileRoute("/_authed/home")({ component: Home });

function Home() {
  const { data: me } = useMe();
  if (!me?.person) return null; // the _authed layout shows "no access" instead
  const founder = isFounder(me.roles);
  const matcher = canMatch(me.roles); // founders and attendees

  return (
    <div className="space-y-6">
      <section className="space-y-2">
        <h1 className="page-title">{home.greeting(me.person.firstName)}</h1>
        <p className="text-sm text-muted-foreground">
          {matcher
            ? home.intro
            : canSeeDirectory(me.roles)
              ? home.notFounder
              : me.roles.includes("guest")
                ? home.guest
                : home.comingSoon}
        </p>
      </section>

      {matcher && <MatchesCard personId={me.person.id} />}

      {matcher && <AboutYou personId={me.person.id} />}

      {matcher && <ExpoPreferences personId={me.person.id} founder={founder} />}

      {me.roles.includes("provider") && <ProviderIntroductions personId={me.person.id} />}

      {me.roles.includes("provider") && (
        <Link
          to="/provider"
          className="block space-y-1 surface p-5 transition-colors hover:border-ink/25"
        >
          <span className="block font-display text-lg font-bold uppercase tracking-tight">
            {home.providerCard}
          </span>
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

/** Pointer to the founder inbox, with the number of matches waiting for a decision. */
function MatchesCard({ personId }: { personId: string }) {
  const { data: matches } = useQuery(myMatchesQuery(personId));
  const pending = matches?.filter((m) => m.status === "pending").length ?? 0;
  return (
    <Link
      to="/matches"
      className="block space-y-1 surface p-5 transition-colors hover:border-ink/25"
    >
      <span className="flex items-center gap-2 font-display text-lg font-bold uppercase tracking-tight">
        {home.matchesCard}
        {pending > 0 && (
          <span className="rounded-full bg-primary px-2 py-0.5 text-xs font-medium text-primary-foreground">
            {pending}
          </span>
        )}
      </span>
      <span className="block text-sm text-muted-foreground">{home.matchesCardBody(pending)}</span>
    </Link>
  );
}
