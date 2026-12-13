import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ExternalLink } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { useClaimTicket } from "@/components/admin/bevy-match";
import { Notice, formatDate } from "@/components/admin/shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import {
  type BevyMatch,
  adminBevyMatchesQuery,
  adminUnmatchedListingsQuery,
  isListingKind,
} from "@/lib/admin";
import { admin as copy, providerForm } from "@/lib/copy";
import { categoriesQuery } from "@/lib/expo";
import {
  type AdminProvider,
  type ProviderPayment,
  adminProviderPaymentsQuery,
  adminProvidersQuery,
  setProviderPublished,
} from "@/lib/providers";

/**
 * Publish flow (step 5) + match counts, with a filter for live matching listings that have none.
 * "Paid" = a confirmed Bevy Expo listing ticket recorded for the listing's contact email. Clear
 * cases confirm themselves; a listing ticket that fits less clearly (or through the email the
 * provider says they paid with) shows up as "likely theirs" to confirm. Listing tickets nobody
 * fits are listed at the bottom (real world only).
 */
export function ListingsTab({ demo = false }: { demo?: boolean }) {
  const { data: providers, isPending, isError } = useQuery(adminProvidersQuery);
  const payments = useQuery(adminProviderPaymentsQuery);
  const { data: matches = [] } = useQuery({ ...adminBevyMatchesQuery, enabled: !demo });
  const { data: unmatched = [] } = useQuery({ ...adminUnmatchedListingsQuery, enabled: !demo });
  const [zeroOnly, setZeroOnly] = useState(false);

  if (isPending || payments.isPending) return <Skeleton className="h-32 w-full rounded-2xl" />;
  if (isError || payments.isError) return <Notice>{copy.error}</Notice>;

  const paidBy = new Map<string, ProviderPayment>();
  for (const pay of payments.data) {
    const key = pay.email.toLowerCase();
    if (!paidBy.has(key)) paidBy.set(key, pay);
  }

  const unpaidEmails = providers
    .filter((p) => !p.publishedAt && !paidBy.has(p.contactEmail.toLowerCase()))
    .map((p) => p.contactEmail);
  async function copyUnpaid() {
    try {
      await navigator.clipboard.writeText(unpaidEmails.join(", "));
      toast.success(copy.copiedUnpaid(unpaidEmails.length));
    } catch {
      toast.error(copy.error);
    }
  }

  const shown = zeroOnly
    ? providers.filter((p) => p.publishedAt && p.level === "matching" && p.matchCount === 0)
    : providers;

  return (
    <div className="space-y-4">
      <p className="text-sm text-muted-foreground">{copy.listingsIntro}</p>
      {unpaidEmails.length > 0 && (
        <Button size="sm" variant="outline" onClick={copyUnpaid}>
          {copy.copyUnpaid(unpaidEmails.length)}
        </Button>
      )}
      {providers.length > 0 && (
        <div className="flex items-center gap-3">
          <Switch id="zero-only" checked={zeroOnly} onCheckedChange={setZeroOnly} />
          <Label htmlFor="zero-only" className="text-sm font-normal">
            {copy.zeroMatchesOnly}
          </Label>
        </div>
      )}
      {providers.length === 0 ? (
        <Notice>{copy.empty}</Notice>
      ) : shown.length === 0 ? (
        <Notice>{copy.noZeroMatches}</Notice>
      ) : (
        <ul className="space-y-3">
          {shown.map((p) => (
            <ProviderRow
              key={p.id}
              provider={p}
              payment={paidBy.get(p.contactEmail.toLowerCase()) ?? null}
              likely={matches.filter((m) => m.providerId === p.id && isListingKind(m.kind))}
            />
          ))}
        </ul>
      )}
      {unmatched.length > 0 && (
        <section className="space-y-2 rounded-2xl border bg-muted/50 p-4">
          <h3 className="font-display font-bold uppercase tracking-tight">{copy.paidNoListing}</h3>
          <p className="text-sm text-muted-foreground">{copy.paidNoListingIntro}</p>
          <ul className="space-y-1 text-sm">
            {unmatched.map((t) => (
              <li key={t.attendeeId} className="break-all">
                {t.ticketName || "—"} · {t.maskedEmail}
                <span className="text-muted-foreground">
                  {" "}
                  · {t.ticketTitle}
                  {t.registeredAt && ` · ${formatDate(t.registeredAt)}`}
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

function ProviderRow({
  provider: p,
  payment,
  likely,
}: {
  provider: AdminProvider;
  payment: ProviderPayment | null;
  likely: BevyMatch[];
}) {
  const queryClient = useQueryClient();
  const { data: categories = [] } = useQuery(categoriesQuery);
  const [busy, setBusy] = useState(false);
  const live = p.publishedAt !== null;

  async function toggle() {
    if (live && !window.confirm(copy.confirmUnpublish)) return;
    setBusy(true);
    try {
      await setProviderPublished(p.id, !live);
      await queryClient.invalidateQueries({ queryKey: adminProvidersQuery.queryKey });
      await queryClient.invalidateQueries({ queryKey: ["directory"] });
      await queryClient.invalidateQueries({ queryKey: ["admin_people"] });
    } catch (e) {
      console.error(e);
      toast.error(copy.error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <li className="space-y-3 surface p-4">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 space-y-1">
          <p className="font-display font-bold uppercase tracking-tight">{p.businessName}</p>
          <p className="break-all text-sm text-muted-foreground">
            {p.contactName ? `${p.contactName} · ` : ""}
            {p.contactEmail}
          </p>
        </div>
        <Badge variant={live ? "default" : "secondary"}>{live ? copy.live : copy.pending}</Badge>
      </div>
      <div className="flex flex-wrap gap-1.5">
        <Badge
          variant={payment ? "secondary" : "outline"}
          className={payment ? "" : "font-normal text-muted-foreground"}
        >
          {payment
            ? `${payment.ticket ? copy.paidTicket(payment.ticket) : copy.paid} ✓`
            : copy.notPaid}
        </Badge>
        <Badge variant="outline">{providerForm.levels[p.level].label}</Badge>
        {p.level === "matching" && (
          <Badge
            variant="outline"
            className={live && p.matchCount === 0 ? "text-coral-deep" : "font-normal"}
          >
            {copy.matchCount(p.matchCount)}
          </Badge>
        )}
        {p.categories.map((slug) => (
          <Badge key={slug} variant="outline" className="font-normal">
            {categories.find((c) => c.slug === slug)?.label ?? slug}
          </Badge>
        ))}
      </div>
      {!payment && likely.map((m) => <LikelyPayment key={m.attendeeId} match={m} />)}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <a
          href={p.linkUrl.startsWith("http") ? p.linkUrl : `https://${p.linkUrl}`}
          target="_blank"
          rel="noopener noreferrer"
          className="inline-flex items-center gap-1 break-all text-sm text-muted-foreground underline-offset-4 hover:underline"
        >
          {p.linkUrl}
          <ExternalLink className="size-3.5 shrink-0" />
        </a>
        <Button size="sm" variant={live ? "outline" : "default"} disabled={busy} onClick={toggle}>
          {live ? copy.unpublish : copy.publish}
        </Button>
      </div>
    </li>
  );
}

/** A Bevy listing ticket whose masked email fits this listing's contact: confirm the payment. */
function LikelyPayment({ match: m }: { match: BevyMatch }) {
  const { claim, busy } = useClaimTicket();
  return (
    <div className="flex flex-col gap-2 rounded-lg border border-dashed p-3 text-sm sm:flex-row sm:items-center sm:justify-between">
      <span className="min-w-0 break-words">
        {copy.bevyLikelyPaid(m.ticketTitle, m.ticketName || "—")}
        <span className="block text-xs text-muted-foreground">
          {m.maskedEmail} · {m.nameMatch ? copy.nameMatches : copy.nameDiffers}
          {m.via === "payment_email" && ` · ${copy.viaPaymentEmail}`}
        </span>
      </span>
      <Button size="sm" disabled={busy} onClick={() => claim(m.attendeeId, m.personId)}>
        {copy.confirmPayment}
      </Button>
    </div>
  );
}
