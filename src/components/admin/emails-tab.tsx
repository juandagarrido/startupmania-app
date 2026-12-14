import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ExternalLink } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { Notice, formatDate } from "@/components/admin/shared";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { adminEmailListsQuery, adminEmailSyncStatusQuery, syncEmailLists } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

const RESEND_BROADCASTS = "https://resend.com/broadcasts";

/**
 * Email lists by role. Organizers write and send emails in Resend; the app keeps one Resend
 * segment per list filled from roles (email-lists-sync, every 10 minutes while something changed).
 * This shows who is on each list, whether Resend has caught up, and a red box when the sync fails.
 * Real organizers only (the DB refuses the demo).
 */
export function EmailsTab() {
  const queryClient = useQueryClient();
  const lists = useQuery(adminEmailListsQuery);
  // While people are waiting to sync, keep the counts fresh.
  const status = useQuery({
    ...adminEmailSyncStatusQuery,
    refetchInterval: (q) => ((q.state.data?.pending ?? 0) > 0 ? 15_000 : false),
  });
  const [busy, setBusy] = useState(false);

  if (lists.isPending || status.isPending) return <Skeleton className="h-32 w-full rounded-2xl" />;
  if (lists.isError || status.isError) return <Notice>{copy.error}</Notice>;
  const s = status.data;

  async function sync() {
    setBusy(true);
    try {
      if (await syncEmailLists()) toast.success(copy.emailsSyncStarted);
      else toast.error(copy.emailsSyncNotStarted);
      await queryClient.invalidateQueries({ queryKey: adminEmailSyncStatusQuery.queryKey });
      await queryClient.invalidateQueries({ queryKey: adminEmailListsQuery.queryKey });
    } catch (e) {
      console.error(e);
      toast.error(copy.error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-4">
      <p className="text-sm text-muted-foreground">{copy.emailsIntro}</p>
      <div className="flex flex-wrap gap-2">
        <Button asChild size="sm">
          <a href={RESEND_BROADCASTS} target="_blank" rel="noopener noreferrer">
            {copy.emailsWrite}
            <ExternalLink className="size-3.5" />
          </a>
        </Button>
        <Button size="sm" variant="outline" disabled={busy} onClick={sync}>
          {copy.emailsSync}
        </Button>
      </div>

      {s.lastRunOk === false ? (
        <div className="space-y-1 rounded-2xl border border-destructive/40 bg-destructive/5 p-3 text-sm text-destructive">
          <p className="font-medium">
            {copy.emailsFailing(s.lastSuccessAt ? formatDate(s.lastSuccessAt, true) : null)}
          </p>
          {s.lastError && <p className="break-words text-xs opacity-80">{s.lastError}</p>}
        </div>
      ) : (
        <p className="text-xs text-muted-foreground">
          {s.pending > 0
            ? copy.emailsPending(s.pending)
            : s.lastRunAt
              ? copy.emailsUpToDate(formatDate(s.lastRunAt, true))
              : copy.emailsNever}
          {s.failing > 0 && ` ${copy.emailsRejected(s.failing)}`}
        </p>
      )}

      <div className="surface overflow-hidden">
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b text-left text-xs text-muted-foreground">
              <th className="px-4 py-2 font-medium">{copy.emailsList}</th>
              <th className="px-4 py-2 text-right font-medium">{copy.emailsPeople}</th>
            </tr>
          </thead>
          <tbody>
            {lists.data.map((l) => (
              <tr key={l.key} className="border-b last:border-0">
                <td className="px-4 py-2.5 font-medium">{l.name}</td>
                <td className="px-4 py-2.5 text-right tabular-nums">
                  {l.people}
                  {l.inResend !== l.people && (
                    <span className="block text-xs text-muted-foreground">
                      {copy.emailsInResend(l.inResend)}
                    </span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="text-xs text-muted-foreground">{copy.emailsRules}</p>
    </div>
  );
}
