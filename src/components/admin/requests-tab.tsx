import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { MatchCard, useClaimTicket } from "@/components/admin/bevy-match";
import { NativeSelect, Notice, formatDate } from "@/components/admin/shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import type { Role } from "@/hooks/use-me";
import { TICKET_ROLES } from "@/lib/access";
import {
  type AdminRequest,
  adminBevyMatchesQuery,
  adminRequestsQuery,
  adminUnclaimedTicketsQuery,
  decideRequest,
  isListingKind,
} from "@/lib/admin";
import { admin as copy, noAccess } from "@/lib/copy";

/**
 * "I bought a ticket" requests. With the daily Bevy pull, most come with their likely ticket
 * (approve with it in one click); otherwise find the ticket by name, or check Bevy and approve
 * without one. Demo organizers have no Bevy tickets (real world only).
 */
export function RequestsTab({ demo = false }: { demo?: boolean }) {
  const { data: requests, isPending, isError } = useQuery(adminRequestsQuery);
  if (isPending) return <Skeleton className="h-32 w-full rounded-2xl" />;
  if (isError) return <Notice>{copy.error}</Notice>;

  const pending = requests.filter((r) => r.status === "pending");
  const decided = requests.filter((r) => r.status !== "pending").slice(0, 20);

  return (
    <div className="space-y-4">
      <p className="text-sm text-muted-foreground">{copy.requestsIntro}</p>
      {pending.length === 0 ? (
        <Notice>{copy.noRequests}</Notice>
      ) : (
        <ul className="space-y-3">
          {pending.map((r) => (
            <RequestCard key={r.id} request={r} demo={demo} />
          ))}
        </ul>
      )}
      {decided.length > 0 && (
        <section className="space-y-2 pt-2">
          <h3 className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
            {copy.decided}
          </h3>
          <ul className="divide-y rounded-2xl border text-sm">
            {decided.map((r) => (
              <li
                key={r.id}
                className="flex flex-wrap items-center justify-between gap-2 px-4 py-2"
              >
                <span className="min-w-0 break-words">
                  {r.person.name || r.person.email}{" "}
                  <span className="text-muted-foreground">
                    · {noAccess.requestTickets[r.ticket]}
                  </span>
                </span>
                <Badge variant={r.status === "approved" ? "secondary" : "outline"}>
                  {r.status === "approved" ? copy.approved : copy.declined}
                </Badge>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

function RequestCard({ request: r, demo }: { request: AdminRequest; demo: boolean }) {
  const queryClient = useQueryClient();
  const { data: matches = [] } = useQuery({ ...adminBevyMatchesQuery, enabled: !demo });
  const likely = matches.filter((m) => m.personId === r.person.id && !isListingKind(m.kind));
  const [role, setRole] = useState<Role>(r.ticket);
  const [busy, setBusy] = useState(false);

  async function decide(approve: boolean) {
    setBusy(true);
    const problem = await decideRequest(r.id, approve, role).catch(() => "other" as const);
    if (problem) toast.error(copy.error);
    await queryClient.invalidateQueries({ queryKey: adminRequestsQuery.queryKey });
    await queryClient.invalidateQueries({ queryKey: ["admin_people"] });
    setBusy(false);
  }

  return (
    <li className="space-y-3 surface p-4">
      <div className="min-w-0">
        <p className="font-display font-bold uppercase tracking-tight">{r.person.name || "—"}</p>
        <p className="break-all text-sm text-muted-foreground">{r.person.email}</p>
        <p className="text-xs text-muted-foreground">{formatDate(r.createdAt, true)}</p>
      </div>
      <dl className="space-y-1 text-sm">
        <div>
          <dt className="inline text-muted-foreground">{noAccess.requestTitle} </dt>
          <dd className="inline font-medium">{noAccess.requestTickets[r.ticket]}</dd>
        </div>
        {r.orderEmail && r.orderEmail !== r.person.email && (
          <div className="break-all">
            <dt className="inline text-muted-foreground">{copy.orderEmail}: </dt>
            <dd className="inline">{r.orderEmail}</dd>
          </div>
        )}
        {r.note && <dd className="text-muted-foreground">“{r.note}”</dd>}
      </dl>
      {likely.length > 0 && (
        <section className="space-y-2">
          <h4 className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
            {copy.likelyTicket}
          </h4>
          <ul className="space-y-2">
            {likely.map((m) => (
              <MatchCard key={m.attendeeId} match={m} compact />
            ))}
          </ul>
        </section>
      )}
      {!demo && likely.length === 0 && <TicketFinder personId={r.person.id} fallbackRole={role} />}
      <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center sm:justify-end">
        <label className="flex items-center gap-2 text-sm">
          <span className="text-muted-foreground">
            {demo ? copy.approveAs : copy.approveWithout}
          </span>
          <NativeSelect value={role} onChange={(e) => setRole(e.target.value as Role)}>
            {TICKET_ROLES.map((t) => (
              <option key={t} value={t}>
                {copy.roles[t]}
              </option>
            ))}
          </NativeSelect>
        </label>
        <div className="flex gap-2">
          <Button
            variant="outline"
            disabled={busy}
            onClick={() => decide(false)}
            className="flex-1"
          >
            {copy.decline}
          </Button>
          <Button disabled={busy} onClick={() => decide(true)} className="flex-1">
            {copy.approve}
          </Button>
        </div>
      </div>
    </li>
  );
}

/**
 * When no ticket fits their email (bought with an address they didn't tell us): search unclaimed
 * tickets by the name on them. The DB reads what the ticket gives; an unknown ticket type gets the
 * role picked below.
 */
function TicketFinder({ personId, fallbackRole }: { personId: string; fallbackRole: Role }) {
  const { data: tickets = [] } = useQuery(adminUnclaimedTicketsQuery);
  const { claim, busy } = useClaimTicket();
  const [q, setQ] = useState("");
  const words = fold(q).split(/\s+/).filter(Boolean);
  const found =
    words.length === 0
      ? []
      : tickets.filter((t) => words.every((w) => fold(t.name).includes(w))).slice(0, 5);

  return (
    <section className="space-y-2">
      <label className="block space-y-1">
        <span className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
          {copy.findTicket}
        </span>
        <Input
          value={q}
          onChange={(e) => setQ(e.target.value)}
          placeholder={copy.findTicketPlaceholder}
          maxLength={80}
        />
      </label>
      {words.length > 0 &&
        (found.length === 0 ? (
          <p className="text-sm text-muted-foreground">{copy.noTicketFound}</p>
        ) : (
          <ul className="divide-y rounded-2xl border text-sm">
            {found.map((t) => (
              <li
                key={t.attendeeId}
                className="flex flex-wrap items-center justify-between gap-2 px-3 py-2"
              >
                <span className="min-w-0 break-words">
                  <span className="font-medium">{t.name || "—"}</span>{" "}
                  <span className="text-muted-foreground">
                    · {t.ticketTitle} · {t.maskedEmail}
                  </span>
                </span>
                <Button
                  size="sm"
                  disabled={busy}
                  onClick={() => claim(t.attendeeId, personId, undefined, fallbackRole)}
                >
                  {copy.approveWithTicket}
                </Button>
              </li>
            ))}
          </ul>
        ))}
    </section>
  );
}

/** Lowercase without accents (González = gonzalez), like the DB's name check. */
const fold = (s: string) =>
  s
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .trim();
