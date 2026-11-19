import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { NativeSelect, Notice, formatDate } from "@/components/admin/shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { Role } from "@/hooks/use-me";
import { type AdminRequest, adminRequestsQuery, decideRequest } from "@/lib/admin";
import { admin as copy, noAccess } from "@/lib/copy";
import { TICKET_ROLES } from "@/lib/csv";

/** "I bought a ticket" requests: the organizer checks Bevy, then approves or declines. */
export function RequestsTab() {
  const { data: requests, isPending, isError } = useQuery(adminRequestsQuery);
  if (isPending) return <Skeleton className="h-32 w-full rounded-xl" />;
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
            <RequestCard key={r.id} request={r} />
          ))}
        </ul>
      )}
      {decided.length > 0 && (
        <section className="space-y-2 pt-2">
          <h3 className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
            {copy.decided}
          </h3>
          <ul className="divide-y rounded-xl border text-sm">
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

function RequestCard({ request: r }: { request: AdminRequest }) {
  const queryClient = useQueryClient();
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
    <li className="space-y-3 rounded-xl border bg-card p-4">
      <div className="min-w-0">
        <p className="font-display font-semibold">{r.person.name || "—"}</p>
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
      <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center sm:justify-end">
        <label className="flex items-center gap-2 text-sm">
          <span className="text-muted-foreground">{copy.approveAs}</span>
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
