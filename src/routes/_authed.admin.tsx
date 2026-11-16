import { useQuery, useQueryClient } from "@tanstack/react-query";
import { createFileRoute } from "@tanstack/react-router";
import { ExternalLink } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";

import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { useMe } from "@/hooks/use-me";
import { admin, providerForm } from "@/lib/copy";
import { categoriesQuery } from "@/lib/expo";
import { type AdminProvider, adminProvidersQuery, setProviderPublished } from "@/lib/providers";

/**
 * Minimal organizer control for the Services Expo publish flow (full admin is build step 7).
 * The DB enforces admin-only (portal_private.set_provider_published); this page just hides itself.
 */
export const Route = createFileRoute("/_authed/admin")({ component: AdminPage });

function AdminPage() {
  const { data: me } = useMe();
  const isAdmin = Boolean(me?.roles.includes("admin"));
  return (
    <div className="space-y-6">
      <header className="space-y-1">
        <h1 className="font-display text-2xl font-bold">{admin.title}</h1>
        {isAdmin && <p className="text-sm text-muted-foreground">{admin.intro}</p>}
      </header>
      {isAdmin ? (
        <ProviderList />
      ) : (
        <p className="text-sm text-muted-foreground">{admin.noAccess}</p>
      )}
    </div>
  );
}

function ProviderList() {
  const { data: providers, isPending, isError } = useQuery(adminProvidersQuery);
  if (isPending) return <Skeleton className="h-32 w-full" />;
  if (isError) return <p className="text-sm text-destructive">{admin.error}</p>;
  if (providers.length === 0) return <p className="text-sm text-muted-foreground">{admin.empty}</p>;
  return (
    <ul className="space-y-3">
      {providers.map((p) => (
        <ProviderRow key={p.id} provider={p} />
      ))}
    </ul>
  );
}

function ProviderRow({ provider: p }: { provider: AdminProvider }) {
  const queryClient = useQueryClient();
  const { data: categories = [] } = useQuery(categoriesQuery);
  const [busy, setBusy] = useState(false);
  const live = p.publishedAt !== null;

  async function toggle() {
    if (live && !window.confirm(admin.confirmUnpublish)) return;
    setBusy(true);
    try {
      await setProviderPublished(p.id, !live);
      await queryClient.invalidateQueries({ queryKey: adminProvidersQuery.queryKey });
      await queryClient.invalidateQueries({ queryKey: ["directory"] });
    } catch (e) {
      console.error(e);
      toast.error(admin.error);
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
        <Badge variant={live ? "default" : "secondary"}>{live ? admin.live : admin.pending}</Badge>
      </div>
      <div className="flex flex-wrap gap-1.5">
        <Badge variant="outline">{providerForm.levels[p.level].label}</Badge>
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
          {live ? admin.unpublish : admin.publish}
        </Button>
      </div>
    </li>
  );
}
