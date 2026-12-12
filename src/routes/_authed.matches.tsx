import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, createFileRoute } from "@tanstack/react-router";
import { ExternalLink } from "lucide-react";
import { useMemo, useState } from "react";
import { toast } from "sonner";

import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from "@/components/ui/alert-dialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { useMe } from "@/hooks/use-me";
import { directory, expo, matches as copy } from "@/lib/copy";
import { canMatch, categoriesQuery, expoOpenQuery, expoPrefsQuery, isFounder } from "@/lib/expo";
import { type InboxMatch, type MatchStatus, decideMatch, myMatchesQuery } from "@/lib/matches";

export const Route = createFileRoute("/_authed/matches")({ component: MatchesPage });

/** EXPO-10/11: founders and attendees approve or decline each provider match. */
function MatchesPage() {
  const { data: me } = useMe();
  const personId = me?.person && canMatch(me.roles) ? me.person.id : null;
  const founder = Boolean(me && isFounder(me.roles));

  return (
    <div className="space-y-6">
      <header className="space-y-1">
        <h1 className="font-display text-2xl font-bold">{copy.title}</h1>
        {personId && <p className="text-sm text-muted-foreground">{copy.intro}</p>}
      </header>
      {personId ? (
        <Inbox personId={personId} founder={founder} />
      ) : (
        <Notice>{copy.notFounder}</Notice>
      )}
    </div>
  );
}

const SECTIONS: { status: MatchStatus; title: string; empty: string }[] = [
  { status: "pending", title: copy.pending, empty: copy.noneWaiting },
  { status: "approved", title: copy.introduced, empty: copy.noneIntroduced },
  { status: "declined", title: copy.declined, empty: copy.noneDeclined },
];

function Inbox({ personId, founder }: { personId: string; founder: boolean }) {
  const { data: rows, isPending, isError } = useQuery(myMatchesQuery(personId));
  const { data: open = true } = useQuery(expoOpenQuery);
  const { data: prefs } = useQuery(expoPrefsQuery(personId));
  const { data: categories = [] } = useQuery(categoriesQuery);
  const labels = useMemo(() => new Map(categories.map((c) => [c.slug, c.label])), [categories]);

  if (isError) return <Notice>{copy.loadError}</Notice>;
  if (isPending) {
    return (
      <div className="space-y-3">
        {Array.from({ length: 2 }, (_, i) => (
          <Skeleton key={i} className="h-40 w-full rounded-xl" />
        ))}
      </div>
    );
  }

  if (rows.length === 0) {
    if (!open) return <Notice>{copy.closedEmpty}</Notice>;
    const needsPrefs =
      prefs && (!prefs.optIn || prefs.categories.length === 0 || (!founder && !prefs.oneLiner));
    return (
      <Notice>
        {needsPrefs ? copy.emptyNoPrefs : copy.empty}{" "}
        <Link to="/home" className="whitespace-nowrap underline underline-offset-4">
          {copy.editCategories}
        </Link>
      </Notice>
    );
  }

  return (
    <div className="space-y-8">
      {!open && (
        <p className="rounded-xl border bg-muted/50 p-4 text-sm text-muted-foreground">
          {copy.closed}
        </p>
      )}
      {/* Opens on "Waiting for you"; introduced and declined stay a tap away (Brittany, Dec 8). */}
      <Tabs defaultValue="pending">
        <TabsList className="w-full">
          {SECTIONS.map(({ status, title }) => (
            <TabsTrigger key={status} value={status} className="flex-1 gap-1.5 px-2">
              {title}
              <span className="text-xs text-muted-foreground">
                {rows.filter((m) => m.status === status).length}
              </span>
            </TabsTrigger>
          ))}
        </TabsList>
        {SECTIONS.map(({ status, empty }) => {
          const list = rows.filter((m) => m.status === status);
          return (
            <TabsContent key={status} value={status} className="mt-4">
              {list.length === 0 ? (
                <Notice>{empty}</Notice>
              ) : (
                <ul className="space-y-3">
                  {list.map((m) => (
                    <MatchCard
                      key={m.id}
                      match={m}
                      personId={personId}
                      open={open}
                      categoryLabels={m.categories.map((c) => labels.get(c) ?? c)}
                    />
                  ))}
                </ul>
              )}
            </TabsContent>
          );
        })}
      </Tabs>
    </div>
  );
}

function MatchCard({
  match: m,
  personId,
  open,
  categoryLabels,
}: {
  match: InboxMatch;
  personId: string;
  open: boolean;
  categoryLabels: string[];
}) {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const canDecide = open && m.status !== "approved" && m.providerListed;

  async function decide(status: "approved" | "declined") {
    setBusy(true);
    const problem = await decideMatch(m.id, status).catch(() => "other" as const);
    if (problem) {
      toast.error(copy.errors[problem]);
      if (problem === "closed") void queryClient.invalidateQueries(expoOpenQuery);
    } else {
      toast.success(status === "approved" ? copy.approved(m.providerName) : copy.declinedToast);
    }
    await queryClient.invalidateQueries(myMatchesQuery(personId));
    setBusy(false);
  }

  return (
    <li className="space-y-3 rounded-xl border bg-card p-5">
      <div className="flex items-start justify-between gap-3">
        <h2 className="font-display text-lg font-semibold leading-tight">{m.providerName}</h2>
        {m.freeConsultation !== null && (
          <Badge variant="secondary" className="shrink-0 text-coral-deep">
            {directory.freeConsultation}
          </Badge>
        )}
      </div>
      <p className="text-sm">{m.whatWeDo}</p>
      <dl className="space-y-2 text-sm">
        <Detail term={directory.whoWeServe}>{m.whoWeServe}</Detail>
        {m.freeConsultation && (
          <Detail term={directory.freeConsultation}>{m.freeConsultation}</Detail>
        )}
        {m.proofPoints && <Detail term={directory.proofPoints}>{m.proofPoints}</Detail>}
      </dl>
      <div className="flex flex-wrap items-center gap-2">
        <Badge variant="outline" className="font-normal">
          <span className="text-muted-foreground">{copy.matchedOn}:</span>&nbsp;
          {categoryLabels.join(", ")}
        </Badge>
        {!m.providerListed && (
          <Badge variant="outline" className="font-normal text-muted-foreground">
            {copy.unlisted}
          </Badge>
        )}
        {m.linkUrl && (
          <a
            href={m.linkUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="ml-auto inline-flex items-center gap-1 text-sm font-medium underline underline-offset-4"
          >
            {directory.visit}
            <ExternalLink className="size-3.5" />
          </a>
        )}
      </div>

      {m.status === "approved" && (
        <div className="space-y-0.5 border-t pt-3 text-sm">
          <p className="font-medium">{copy.introducedOn(formatDate(m.decidedAt ?? m.createdAt))}</p>
          <p className="text-muted-foreground">{copy.introducedBody}</p>
        </div>
      )}

      {canDecide && (
        <div className="space-y-3 border-t pt-3">
          {m.status === "declined" && (
            <p className="text-sm text-muted-foreground">{copy.reconsider}</p>
          )}
          <div className="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
            {m.status === "pending" && (
              <Button variant="outline" disabled={busy} onClick={() => decide("declined")}>
                {expo.decline}
              </Button>
            )}
            <ApproveButton name={m.providerName} busy={busy} onConfirm={() => decide("approved")} />
          </div>
        </div>
      )}
    </li>
  );
}

/** Approval shares the founder's contact and can't be undone, so it always asks first (EXPO-12). */
function ApproveButton({
  name,
  busy,
  onConfirm,
}: {
  name: string;
  busy: boolean;
  onConfirm: () => void;
}) {
  return (
    <AlertDialog>
      <AlertDialogTrigger asChild>
        <Button disabled={busy}>{expo.approve}</Button>
      </AlertDialogTrigger>
      <AlertDialogContent className="w-[calc(100%-2rem)] rounded-xl">
        <AlertDialogHeader>
          <AlertDialogTitle>{copy.confirmTitle(name)}</AlertDialogTitle>
          <AlertDialogDescription>{expo.approveExpectations}</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>{copy.cancel}</AlertDialogCancel>
          <AlertDialogAction onClick={onConfirm}>{copy.confirmApprove}</AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}

function Detail({ term, children }: { term: string; children: React.ReactNode }) {
  return (
    <div>
      <dt className="text-xs font-medium uppercase tracking-wide text-muted-foreground">{term}</dt>
      <dd>{children}</dd>
    </div>
  );
}

function formatDate(iso: string) {
  return new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric" });
}

function Notice({ children }: { children: React.ReactNode }) {
  return (
    <p className="rounded-xl border border-dashed p-8 text-center text-sm text-muted-foreground">
      {children}
    </p>
  );
}
