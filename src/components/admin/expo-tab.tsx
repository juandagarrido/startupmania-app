import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { toast } from "sonner";

import { Notice, formatDate } from "@/components/admin/shared";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import {
  expoCloseQuery,
  resetDemo,
  setExpoClose,
  setProviderTicketUrl,
  suggestionsQuery,
} from "@/lib/admin";
import { admin as copy } from "@/lib/copy";
import { providerTicketUrlQuery } from "@/lib/providers";

/** ISO → value for <input type="datetime-local"> in the organizer's timezone. */
function toLocalInput(iso: string | null) {
  if (!iso) return "";
  const d = new Date(iso);
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

export function ExpoTab({ demo = false }: { demo?: boolean }) {
  return (
    <div className="space-y-8">
      {demo ? (
        <DemoReset />
      ) : (
        <>
          <CloseDate />
          <TicketUrl />
        </>
      )}
      <Suggestions />
    </div>
  );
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
    <section className="space-y-3 rounded-xl border bg-card p-4">
      <h3 className="font-display text-lg font-semibold">{copy.demoTitle}</h3>
      <p className="text-sm text-muted-foreground">{copy.demoIntro}</p>
      <p className="text-xs text-muted-foreground">{copy.demoRealOnly}</p>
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

  if (isPending) return <Skeleton className="h-28 w-full rounded-xl" />;
  const closed = closeAt !== null && closeAt !== undefined && new Date(closeAt) <= new Date();

  return (
    <section className="space-y-3 rounded-xl border bg-card p-4">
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

/** The Bevy page providers pay on (shown on /provider until their listing is paid). */
function TicketUrl() {
  const queryClient = useQueryClient();
  const { data: url, isPending } = useQuery(providerTicketUrlQuery);
  const [value, setValue] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => setValue(url ?? ""), [url]);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const problem = await setProviderTicketUrl(value).catch(() => "other" as const);
    if (problem) toast.error(problem === "invalid" ? copy.ticketUrlInvalid : copy.error);
    else toast.success(copy.saved);
    await queryClient.invalidateQueries({ queryKey: providerTicketUrlQuery.queryKey });
    setBusy(false);
  }

  if (isPending) return <Skeleton className="h-28 w-full rounded-xl" />;
  return (
    <form onSubmit={save} className="space-y-2 rounded-xl border bg-card p-4">
      <Label htmlFor="ticket-url">{copy.ticketUrl}</Label>
      <Input
        id="ticket-url"
        type="url"
        inputMode="url"
        placeholder="https://www.startupgrind.com/events/details/…"
        maxLength={500}
        value={value}
        onChange={(e) => setValue(e.target.value)}
      />
      <p className="text-xs text-muted-foreground">{copy.ticketUrlHint}</p>
      <Button type="submit" disabled={busy || value.trim() === (url ?? "")}>
        {copy.save}
      </Button>
    </form>
  );
}

function Suggestions() {
  const { data, isPending, isError } = useQuery(suggestionsQuery);
  return (
    <section className="space-y-3">
      <header className="space-y-1">
        <h3 className="font-display text-lg font-semibold">{copy.suggestions}</h3>
        <p className="text-sm text-muted-foreground">{copy.suggestionsIntro}</p>
      </header>
      {isPending ? (
        <Skeleton className="h-20 w-full rounded-xl" />
      ) : isError ? (
        <Notice>{copy.error}</Notice>
      ) : data.length === 0 ? (
        <Notice>{copy.noSuggestions}</Notice>
      ) : (
        <ul className="space-y-3">
          {data.map((s) => (
            <li key={s.id} className="space-y-1 rounded-xl border bg-card p-4 text-sm">
              <p className="font-medium">{s.providerName}</p>
              {s.contact && <p className="break-all text-muted-foreground">{s.contact}</p>}
              <p>{s.serviceUsed}</p>
              <p className="text-muted-foreground">{s.outcome}</p>
              <p className="text-xs text-muted-foreground">
                {s.author} · {formatDate(s.createdAt)}
              </p>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
