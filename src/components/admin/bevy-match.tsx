import { useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { NativeSelect, formatDate } from "@/components/admin/shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import type { Role } from "@/hooks/use-me";
import { TICKET_ROLES } from "@/lib/access";
import {
  BEVY_QUERY_KEYS,
  type BevyKind,
  type BevyMatch,
  claimBevyTicket,
  isListingKind,
} from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

/** Confirm a Bevy ticket for a person, then refresh everything it can change. */
export function useClaimTicket() {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  /** `ifUnknown`: the role to give when the DB doesn't recognize the ticket type. */
  async function claim(attendeeId: string, personId: string, role?: Role, ifUnknown?: Role) {
    setBusy(true);
    const attempt = (r?: Role) =>
      claimBevyTicket(attendeeId, personId, r).catch(() => "other" as const);
    let problem = await attempt(role);
    if (problem === "pickRole" && !role && ifUnknown) problem = await attempt(ifUnknown);
    if (problem) toast.error(copy.claimErrors[problem]);
    else toast.success(copy.confirmed);
    await Promise.all(
      BEVY_QUERY_KEYS.map((queryKey) => queryClient.invalidateQueries({ queryKey })),
    );
    setBusy(false);
    return !problem;
  }
  return { claim, busy };
}

/** What confirming this ticket does, in words. */
export function givesLabel(kind: BevyKind) {
  if (kind === null) return copy.unknownTicket;
  if (isListingKind(kind)) return copy.gives[kind] ?? kind;
  return copy.givesRole(copy.roles[kind as Role] ?? kind);
}

/**
 * One likely match: the ticket as Bevy has it next to the login it fits, with the one-click
 * confirm. `compact` drops the person (used where the person is already on screen).
 */
export function MatchCard({ match: m, compact = false }: { match: BevyMatch; compact?: boolean }) {
  const { claim, busy } = useClaimTicket();
  const [role, setRole] = useState<Role | "">("");
  const needsRole = m.kind === null;

  return (
    <li className="space-y-3 surface p-4">
      {!compact && (
        <div className="min-w-0">
          <p className="font-display font-bold uppercase tracking-tight">{m.personName || "—"}</p>
          <p className="break-all text-sm text-muted-foreground">{m.personEmail}</p>
        </div>
      )}
      <dl className="space-y-1 text-sm">
        <div>
          <dt className="sr-only">Ticket</dt>
          <dd className="font-medium">{m.ticketTitle}</dd>
        </div>
        <div className="break-all text-muted-foreground">
          <dt className="sr-only">Bevy</dt>
          <dd>
            {copy.ticketOf(m.ticketName || "—")} · {m.maskedEmail}
            {m.registeredAt && ` · ${formatDate(m.registeredAt)}`}
          </dd>
        </div>
      </dl>
      <div className="flex flex-wrap gap-1.5">
        <Badge
          variant={m.nameMatch ? "secondary" : "outline"}
          className={m.nameMatch ? "" : "font-normal text-coral-deep"}
        >
          {m.nameMatch ? copy.nameMatches : copy.nameDiffers}
        </Badge>
        {m.via !== "email" && (
          <Badge variant="outline" className="font-normal">
            {m.via === "order_email" ? copy.viaOrderEmail : copy.viaPaymentEmail}
          </Badge>
        )}
        <Badge variant="outline" className="font-normal">
          {givesLabel(m.kind)}
        </Badge>
      </div>
      <div className="flex flex-col gap-2 border-t pt-3 sm:flex-row sm:items-center sm:justify-end">
        {needsRole && (
          <NativeSelect
            aria-label={copy.unknownTicket}
            value={role}
            onChange={(e) => setRole(e.target.value as Role | "")}
          >
            <option value="">—</option>
            {TICKET_ROLES.map((t) => (
              <option key={t} value={t}>
                {copy.roles[t]}
              </option>
            ))}
            {m.providerId && <option value="provider">{copy.paidListing}</option>}
          </NativeSelect>
        )}
        <Button
          disabled={busy || (needsRole && !role)}
          onClick={() => claim(m.attendeeId, m.personId, role || undefined)}
        >
          {isListingKind(m.kind) ? copy.confirmPayment : copy.confirm}
        </Button>
      </div>
    </li>
  );
}
