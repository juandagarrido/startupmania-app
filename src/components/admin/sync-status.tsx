import { useQuery } from "@tanstack/react-query";

import { formatDate } from "@/components/admin/shared";
import { useMe } from "@/hooks/use-me";
import { syncStatusQuery } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

/** Nightly run is 08:17 UTC; more than ~a day and a bit without one means the schedule is broken. */
const STALE_MS = 26 * 60 * 60 * 1000;

/**
 * One line on the Airtable sync; a red box when it's failing or hasn't run. Real organizers only:
 * the demo organizer never sees real plumbing (the DB refuses it too).
 */
export function SyncStatus() {
  const { data: me } = useMe();
  const demo = Boolean(me?.person?.isDemo);
  const { data } = useQuery({ ...syncStatusQuery, enabled: !demo });
  if (demo || !data) return null;

  const stale =
    data.lastRunAt !== null && Date.now() - new Date(data.lastRunAt).getTime() > STALE_MS;
  const failing = data.lastRunOk === false;
  const since = data.lastSuccessAt ? formatDate(data.lastSuccessAt, true) : null;

  if (!failing && !stale) {
    return (
      <p className="text-xs text-muted-foreground">
        {data.lastRunAt ? copy.syncOk(formatDate(data.lastRunAt, true)) : copy.syncNever}
        {data.failedLookups24h > 0 && ` ${copy.syncLookups(data.failedLookups24h)}`}
      </p>
    );
  }
  return (
    <div className="space-y-1 rounded-2xl border border-destructive/40 bg-destructive/5 p-3 text-sm text-destructive">
      <p className="font-medium">
        {failing ? copy.syncFailing(since) : copy.syncStale(formatDate(data.lastRunAt!, true))}
      </p>
      {failing && data.lastError && (
        <p className="break-words text-xs opacity-80">{data.lastError.slice(0, 300)}</p>
      )}
      {data.failedLookups24h > 0 && (
        <p className="text-xs">{copy.syncLookups(data.failedLookups24h)}</p>
      )}
    </div>
  );
}
