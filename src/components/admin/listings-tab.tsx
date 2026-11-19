import { useQuery, useQueryClient } from "@tanstack/react-query";
import { ExternalLink } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { Notice } from "@/components/admin/shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { admin as copy, providerForm } from "@/lib/copy";
import { categoriesQuery } from "@/lib/expo";
import { type AdminProvider, adminProvidersQuery, setProviderPublished } from "@/lib/providers";

/** Publish flow (step 5) + match counts, with a filter for live matching listings that have none. */
export function ListingsTab() {
  const { data: providers, isPending, isError } = useQuery(adminProvidersQuery);
  const [zeroOnly, setZeroOnly] = useState(false);

  if (isPending) return <Skeleton className="h-32 w-full rounded-xl" />;
  if (isError) return <Notice>{copy.error}</Notice>;

  const shown = zeroOnly
    ? providers.filter((p) => p.publishedAt && p.level === "matching" && p.matchCount === 0)
    : providers;

  return (
    <div className="space-y-4">
      <p className="text-sm text-muted-foreground">{copy.listingsIntro}</p>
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
            <ProviderRow key={p.id} provider={p} />
          ))}
        </ul>
      )}
    </div>
  );
}

function ProviderRow({ provider: p }: { provider: AdminProvider }) {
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
    <li className="space-y-3 rounded-xl border bg-card p-4">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 space-y-1">
          <p className="font-display font-semibold">{p.businessName}</p>
          <p className="break-all text-sm text-muted-foreground">
            {p.contactName ? `${p.contactName} · ` : ""}
            {p.contactEmail}
          </p>
        </div>
        <Badge variant={live ? "default" : "secondary"}>{live ? copy.live : copy.pending}</Badge>
      </div>
      <div className="flex flex-wrap gap-1.5">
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
