import { useQuery } from "@tanstack/react-query";

import { MatchCard } from "@/components/admin/bevy-match";
import { Notice, formatDate } from "@/components/admin/shared";
import { Skeleton } from "@/components/ui/skeleton";
import { adminBevyMatchesQuery, bevyStatusQuery } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

/** The pull runs daily; two days without a good one means the scheduled task is broken. */
const STALE_MS = 48 * 60 * 60 * 1000;

/**
 * Bevy tickets (real organizers only; the tab is hidden for demo organizers and the DB refuses
 * them). A scheduled task pulls the attendee list daily; here organizers confirm which login holds
 * which ticket. Requests and Listings show the same matches next to the person.
 */
export function BevyTab() {
  const { data: matches, isPending, isError } = useQuery(adminBevyMatchesQuery);

  return (
    <div className="space-y-4">
      <BevyStatusLine />
      <p className="text-sm text-muted-foreground">{copy.bevyIntro}</p>
      <h2 className="font-display font-semibold">{copy.bevyMatches}</h2>
      {isPending ? (
        <Skeleton className="h-32 w-full rounded-xl" />
      ) : isError ? (
        <Notice>{copy.error}</Notice>
      ) : matches.length === 0 ? (
        <Notice>{copy.noBevyMatches}</Notice>
      ) : (
        <ul className="space-y-3">
          {matches.map((m) => (
            <MatchCard key={`${m.attendeeId}:${m.personId}`} match={m} />
          ))}
        </ul>
      )}
    </div>
  );
}

/** One line on the daily pull; a red box when it's failing or hasn't run in two days. */
export function BevyStatusLine() {
  const { data } = useQuery(bevyStatusQuery);
  if (!data) return null;
  const stale =
    data.lastRunAt !== null && Date.now() - new Date(data.lastRunAt).getTime() > STALE_MS;
  const failing = data.lastRunOk === false;
  const since = data.lastSuccessAt ? formatDate(data.lastSuccessAt, true) : null;

  if (!failing && !stale) {
    return (
      <p className="text-xs text-muted-foreground">
        {data.lastRunAt
          ? copy.bevyOk(formatDate(data.lastRunAt, true), data.tickets, data.unclaimed)
          : copy.bevyNever}
      </p>
    );
  }
  return (
    <div className="space-y-1 rounded-xl border border-destructive/40 bg-destructive/5 p-3 text-sm text-destructive">
      <p className="font-medium">
        {failing ? copy.bevyFailing(since) : copy.bevyStale(formatDate(data.lastRunAt!, true))}
      </p>
      {failing && data.lastError && (
        <p className="break-words text-xs opacity-80">{data.lastError.slice(0, 300)}</p>
      )}
    </div>
  );
}
