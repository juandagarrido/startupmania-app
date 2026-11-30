import { useQuery } from "@tanstack/react-query";
import { createFileRoute, useNavigate } from "@tanstack/react-router";

import { ExpoTab } from "@/components/admin/expo-tab";
import { ImportTab } from "@/components/admin/import-tab";
import { ListingsTab } from "@/components/admin/listings-tab";
import { PeopleTab } from "@/components/admin/people-tab";
import { RequestsTab } from "@/components/admin/requests-tab";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { useMe } from "@/hooks/use-me";
import { adminRequestsQuery } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

const TABS = ["people", "listings", "requests", "import", "expo"] as const;
type Tab = (typeof TABS)[number];

/**
 * Organizer tools (build step 7). The DB enforces admin-only on every action
 * (portal_private.assert_admin) and admin-only reads through RLS; this page just hides itself.
 * A demo organizer only ever sees demo rows (RLS); the Bevy import and close date act on the real
 * world, so they're hidden for them (and refused by the DB).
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
      <h1 className="font-display text-2xl font-bold">{copy.title}</h1>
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
  const tabs = demo ? TABS.filter((t) => t !== "import") : TABS;
  const navigate = useNavigate({ from: Route.fullPath });
  const { data: requests = [] } = useQuery(adminRequestsQuery);
  const waiting = requests.filter((r) => r.status === "pending").length;

  return (
    <Tabs value={tab} onValueChange={(t) => navigate({ search: { tab: t as Tab }, replace: true })}>
      <TabsList className="h-auto flex-wrap justify-start">
        {tabs.map((t) => (
          <TabsTrigger key={t} value={t} className="gap-1.5">
            {copy.tabs[t]}
            {t === "requests" && waiting > 0 && (
              <span className="rounded-full bg-primary px-1.5 text-[10px] font-medium leading-4 text-primary-foreground">
                {waiting}
              </span>
            )}
          </TabsTrigger>
        ))}
      </TabsList>
      <TabsContent value="people" className="pt-4">
        <PeopleTab />
      </TabsContent>
      <TabsContent value="listings" className="pt-4">
        <ListingsTab />
      </TabsContent>
      <TabsContent value="requests" className="pt-4">
        <RequestsTab />
      </TabsContent>
      {!demo && (
        <TabsContent value="import" className="pt-4">
          <ImportTab />
        </TabsContent>
      )}
      <TabsContent value="expo" className="pt-4">
        <ExpoTab demo={demo} />
      </TabsContent>
    </Tabs>
  );
}
