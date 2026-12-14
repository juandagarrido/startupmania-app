import { useQuery } from "@tanstack/react-query";
import { createFileRoute, useNavigate } from "@tanstack/react-router";

import { BevyTab } from "@/components/admin/bevy-tab";
import { EmailsTab } from "@/components/admin/emails-tab";
import { ExpoTab } from "@/components/admin/expo-tab";
import { ListingsTab } from "@/components/admin/listings-tab";
import { PeopleTab } from "@/components/admin/people-tab";
import { RequestsTab } from "@/components/admin/requests-tab";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { useMe } from "@/hooks/use-me";
import { adminBevyMatchesQuery, adminRequestsQuery } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";
import {
  adminProviderInvoicesQuery,
  adminProviderPaymentsQuery,
  adminProvidersQuery,
  listingsToInvoice,
} from "@/lib/providers";

const TABS = ["people", "listings", "requests", "bevy", "emails", "expo"] as const;
type Tab = (typeof TABS)[number];

/**
 * Organizer tools (build step 7). The DB enforces admin-only on every action
 * (portal_private.assert_admin) and admin-only reads through RLS; this page just hides itself.
 * A demo organizer only ever sees demo rows (RLS); Bevy tickets, email lists and the close date
 * are the real world, so they're hidden for them (and refused by the DB).
 */
export const Route = createFileRoute("/_authed/admin")({
  validateSearch: (s: Record<string, unknown>): { tab?: Tab } =>
    TABS.includes(s["tab"] as Tab) ? { tab: s["tab"] as Tab } : {},
  component: AdminPage,
});

function AdminPage() {
  const { data: me } = useMe();
  const isAdmin = Boolean(me?.roles.includes("admin"));
  return (
    <div className="space-y-6">
      <h1 className="page-title">{copy.title}</h1>
      {isAdmin ? (
        <AdminTabs demo={Boolean(me?.person?.isDemo)} />
      ) : (
        <p className="text-sm text-muted-foreground">{copy.noAccess}</p>
      )}
    </div>
  );
}

function AdminTabs({ demo }: { demo: boolean }) {
  const { tab = "people" } = Route.useSearch();
  const tabs = demo ? TABS.filter((t) => t !== "bevy" && t !== "emails") : TABS;
  const navigate = useNavigate({ from: Route.fullPath });
  const { data: requests = [] } = useQuery(adminRequestsQuery);
  const waiting = requests.filter((r) => r.status === "pending").length;
  const { data: matches = [] } = useQuery({ ...adminBevyMatchesQuery, enabled: !demo });
  // Listings that need an organizer: no invoice yet, or the provider says they paid.
  const { data: providers = [] } = useQuery(adminProvidersQuery);
  const { data: payments = [] } = useQuery(adminProviderPaymentsQuery);
  const { data: invoices = [] } = useQuery(adminProviderInvoicesQuery);
  const counts: Partial<Record<Tab, number>> = {
    listings: listingsToInvoice(providers, payments, invoices).length,
    requests: waiting,
    bevy: matches.length,
  };

  return (
    <Tabs value={tab} onValueChange={(t) => navigate({ search: { tab: t as Tab }, replace: true })}>
      <TabsList className="h-auto flex-wrap justify-start rounded-3xl">
        {tabs.map((t) => (
          <TabsTrigger key={t} value={t} className="gap-1.5">
            {copy.tabs[t]}
            {(counts[t] ?? 0) > 0 && (
              <span className="rounded-full bg-primary px-1.5 text-[10px] font-medium leading-4 text-primary-foreground">
                {counts[t]}
              </span>
            )}
          </TabsTrigger>
        ))}
      </TabsList>
      <TabsContent value="people" className="pt-4">
        <PeopleTab />
      </TabsContent>
      <TabsContent value="listings" className="pt-4">
        <ListingsTab demo={demo} />
      </TabsContent>
      <TabsContent value="requests" className="pt-4">
        <RequestsTab demo={demo} />
      </TabsContent>
      {!demo && (
        <TabsContent value="bevy" className="pt-4">
          <BevyTab />
        </TabsContent>
      )}
      {!demo && (
        <TabsContent value="emails" className="pt-4">
          <EmailsTab />
        </TabsContent>
      )}
      <TabsContent value="expo" className="pt-4">
        <ExpoTab demo={demo} />
      </TabsContent>
    </Tabs>
  );
}
