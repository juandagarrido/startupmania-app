import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { toast } from "sonner";

import { formatDate } from "@/components/admin/shared";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { expoCloseQuery, resetDemo, setExpoClose } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

/** ISO → value for <input type="datetime-local"> in the organizer's timezone. */
function toLocalInput(iso: string | null) {
  if (!iso) return "";
  const d = new Date(iso);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function ExpoTab({ demo = false }: { demo?: boolean }) {
  return demo ? <DemoReset /> : <CloseDate />;
}

/** Demo organizers: re-seed the demo world (portal.admin_reset_demo). */
function DemoReset() {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);

  async function reset() {
    setBusy(true);
    const problem = await resetDemo().catch(() => "other" as const);
    if (problem) toast.error(copy.error);
    else toast.success(copy.demoResetDone);
    // The seed recreates every demo row (the login's person included), so refetch everything.
    await queryClient.invalidateQueries();
    setBusy(false);
  }

  return (
    <section className="space-y-3 surface p-4">
      <h3 className="font-display text-lg font-bold uppercase tracking-tight">{copy.demoTitle}</h3>
      <p className="text-sm text-muted-foreground">{copy.demoIntro}</p>
      <Button variant="outline" disabled={busy} onClick={reset}>
        {copy.demoReset}
      </Button>
    </section>
  );
}

function CloseDate() {
  const queryClient = useQueryClient();
  const { data: closeAt, isPending } = useQuery(expoCloseQuery);
  const [value, setValue] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => setValue(toLocalInput(closeAt ?? null)), [closeAt]);

  async function save(next: string | null) {
    setBusy(true);
    const problem = await setExpoClose(next).catch(() => "other" as const);
    if (problem) toast.error(copy.error);
    else toast.success(copy.saved);
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: expoCloseQuery.queryKey }),
      queryClient.invalidateQueries({ queryKey: ["expo_is_open"] }),
    ]);
    setBusy(false);
  }

  if (isPending) return <Skeleton className="h-28 w-full rounded-2xl" />;
  const closed = closeAt !== null && closeAt !== undefined && new Date(closeAt) <= new Date();

  return (
    <section className="space-y-3 surface p-4">
      <p className="text-sm text-muted-foreground">{copy.expoIntro}</p>
      <p className="text-sm font-medium">
        {!closeAt
          ? copy.closeNotSet
          : closed
            ? copy.closedSince(formatDate(closeAt, true))
            : copy.openUntil(formatDate(closeAt, true))}
      </p>
      <form
        className="space-y-2"
        onSubmit={(e) => {
          e.preventDefault();
          if (value) void save(new Date(value).toISOString());
        }}
      >
        <Label htmlFor="close-at">{copy.closeAt}</Label>
        <Input
          id="close-at"
          type="datetime-local"
          value={value}
          onChange={(e) => setValue(e.target.value)}
        />
        <p className="text-xs text-muted-foreground">{copy.closeAtHint}</p>
        <div className="flex gap-2">
          <Button type="submit" disabled={busy || !value}>
            {copy.save}
          </Button>
          {closeAt && (
            <Button type="button" variant="outline" disabled={busy} onClick={() => save(null)}>
              {copy.clear}
            </Button>
          )}
        </div>
      </form>
    </section>
  );
}
