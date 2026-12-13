import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { MatchCard } from "@/components/admin/bevy-match";
import { Notice, formatDate } from "@/components/admin/shared";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import {
  type AutoClaim,
  BEVY_QUERY_KEYS,
  adminAutoClaimsQuery,
  adminBevyMatchesQuery,
  bevyStatusQuery,
  releaseBevyTicket,
} from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

/** The pull runs daily; two days without a good one means the scheduled task is broken. */
const STALE_MS = 48 * 60 * 60 * 1000;

/**
 * Bevy tickets (real organizers only; the tab is hidden for demo organizers and the DB refuses
 * them). A scheduled task pulls the attendee list daily; clear cases confirm themselves (listed
 * here with an undo), the rest wait for an organizer. Requests and Listings show the same matches
 * next to the person.
 */
export function BevyTab() {
  const { data: matches, isPending, isError } = useQuery(adminBevyMatchesQuery);

  return (
    <div className="space-y-4">
      <BevyStatusLine />
      <p className="text-sm text-muted-foreground">{copy.bevyIntro}</p>
      <h2 className="font-display font-bold uppercase tracking-tight">{copy.bevyMatches}</h2>
      {isPending ? (
        <Skeleton className="h-32 w-full rounded-2xl" />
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
      <AutoClaims />
    </div>
  );
}

function AutoClaims() {
  const { data: claims = [], isPending } = useQuery(adminAutoClaimsQuery);
  if (isPending) return null;
  return (
    <section className="space-y-2 pt-2">
      <h2 className="font-display font-bold uppercase tracking-tight">{copy.autoClaims}</h2>
      <p className="text-sm text-muted-foreground">{copy.autoClaimsIntro}</p>
      {claims.length === 0 ? (
        <p className="text-sm text-muted-foreground">{copy.noAutoClaims}</p>
      ) : (
        <ul className="divide-y rounded-2xl border text-sm">
          {claims.map((c) => (
            <AutoClaimRow key={c.attendeeId} claim={c} />
          ))}
        </ul>
      )}
    </section>
  );
}

function AutoClaimRow({ claim: c }: { claim: AutoClaim }) {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const who = c.person.name || c.person.email;

  async function undo() {
    if (!window.confirm(copy.confirmUndo(who, c.ticketTitle))) return;
    setBusy(true);
    const problem = await releaseBevyTicket(c.attendeeId).catch(() => "other" as const);
    if (problem) toast.error(copy.error);
    await Promise.all(
      BEVY_QUERY_KEYS.map((queryKey) => queryClient.invalidateQueries({ queryKey })),
    );
    setBusy(false);
  }

  return (
    <li className="flex flex-wrap items-center justify-between gap-2 px-4 py-2">
      <span className="min-w-0 break-words">
        <span className="font-medium">{who}</span>
        <span className="text-muted-foreground"> · {c.ticketTitle}</span>
        <span className="block break-all text-xs text-muted-foreground">
          {c.person.email} ↔ {c.maskedEmail} ({copy.ticketOf(c.ticketName || "—")})
          {c.claimedAt && ` · ${formatDate(c.claimedAt, true)}`}
        </span>
      </span>
      <Button size="sm" variant="outline" disabled={busy} onClick={undo}>
        {copy.undo}
      </Button>
    </li>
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
    <div className="space-y-1 rounded-2xl border border-destructive/40 bg-destructive/5 p-3 text-sm text-destructive">
      <p className="font-medium">
        {failing ? copy.bevyFailing(since) : copy.bevyStale(formatDate(data.lastRunAt!, true))}
      </p>
      {failing && data.lastError && (
        <p className="break-words text-xs opacity-80">{data.lastError.slice(0, 300)}</p>
      )}
    </div>
  );
}
