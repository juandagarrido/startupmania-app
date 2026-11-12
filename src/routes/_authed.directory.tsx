import { useQuery } from "@tanstack/react-query";
import { createFileRoute } from "@tanstack/react-router";
import { ExternalLink, Search } from "lucide-react";
import { useMemo, useState } from "react";

import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { useMe } from "@/hooks/use-me";
import { directory, expo } from "@/lib/copy";
import {
  type DirectoryProvider,
  canSeeDirectory,
  categoriesQuery,
  directoryQuery,
  expoOpenQuery,
  expoPrefsQuery,
  isFounder,
} from "@/lib/expo";
import { cn } from "@/lib/utils";

export const Route = createFileRoute("/_authed/directory")({ component: Directory });

const MINE = "__mine";

/** EXPO-03: published providers, for applicants/attendees/providers while the Expo is open. */
function Directory() {
  const { data: me } = useMe();
  const allowed = Boolean(me && canSeeDirectory(me.roles));
  const { data: open, isPending: openPending } = useQuery(expoOpenQuery);

  return (
    <div className="space-y-6">
      <header className="space-y-1">
        <h1 className="font-display text-2xl font-bold">{directory.title}</h1>
        <p className="text-sm text-muted-foreground">{directory.intro}</p>
      </header>
      {!allowed ? (
        <Notice>{directory.noAccess}</Notice>
      ) : openPending ? null : !open ? (
        <Notice>{expo.directoryClosed}</Notice>
      ) : (
        <ProviderList />
      )}
    </div>
  );
}

function ProviderList() {
  const { data: me } = useMe();
  const founderId = me?.person && isFounder(me.roles) ? me.person.id : null;
  const { data: providers, isPending, isError } = useQuery(directoryQuery);
  const { data: categories = [] } = useQuery(categoriesQuery);
  const { data: prefs } = useQuery({
    ...expoPrefsQuery(founderId ?? ""),
    enabled: Boolean(founderId),
  });
  const myCategories = prefs?.categories ?? [];

  const [filter, setFilter] = useState<string | null>(null);
  const [search, setSearch] = useState("");

  const labels = useMemo(() => new Map(categories.map((c) => [c.slug, c.label])), [categories]);

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    return (providers ?? []).filter((p) => {
      if (filter === MINE && !p.categories.some((c) => myCategories.includes(c))) return false;
      if (filter && filter !== MINE && !p.categories.includes(filter)) return false;
      if (!q) return true;
      return [p.name, p.whatWeDo, p.whoWeServe].some((s) => s.toLowerCase().includes(q));
    });
  }, [providers, filter, search, myCategories]);

  if (isError) return <Notice>{directory.loadError}</Notice>;
  if (isPending) {
    return (
      <div className="space-y-3">
        {Array.from({ length: 3 }, (_, i) => (
          <Skeleton key={i} className="h-32 w-full rounded-xl" />
        ))}
      </div>
    );
  }
  if (providers.length === 0) return <Notice>{directory.empty}</Notice>;

  const chips: { key: string | null; label: string }[] = [
    { key: null, label: directory.all },
    ...(myCategories.length > 0 ? [{ key: MINE, label: directory.mine }] : []),
    ...categories.map((c) => ({ key: c.slug, label: c.label })),
  ];

  return (
    <div className="space-y-4">
      <div className="relative">
        <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
        <Input
          type="search"
          aria-label={directory.search}
          placeholder={directory.search}
          className="pl-9"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
      </div>

      <div className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1" role="group">
        {chips.map((c) => (
          <button
            key={c.key ?? "all"}
            type="button"
            aria-pressed={filter === c.key}
            onClick={() => setFilter(c.key)}
            className={cn(
              "shrink-0 rounded-full border px-3 py-1 text-xs font-medium transition-colors",
              filter === c.key
                ? "border-primary bg-primary text-primary-foreground"
                : "bg-background text-muted-foreground hover:text-foreground",
            )}
          >
            {c.label}
          </button>
        ))}
      </div>

      {shown.length === 0 ? (
        <Notice>{directory.noResults}</Notice>
      ) : (
        <ul className="space-y-3">
          {shown.map((p) => (
            <ProviderCard key={p.id} provider={p} labels={labels} />
          ))}
        </ul>
      )}
    </div>
  );
}

function ProviderCard({
  provider: p,
  labels,
}: {
  provider: DirectoryProvider;
  labels: Map<string, string>;
}) {
  return (
    <li className="space-y-3 rounded-xl border bg-card p-5">
      <div className="flex items-start justify-between gap-3">
        <h2 className="font-display text-lg font-semibold leading-tight">{p.name}</h2>
        {p.freeConsultation !== null && (
          <Badge variant="secondary" className="shrink-0 text-coral-deep">
            {directory.freeConsultation}
          </Badge>
        )}
      </div>
      <p className="text-sm">{p.whatWeDo}</p>
      <dl className="space-y-2 text-sm">
        <div>
          <dt className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
            {directory.whoWeServe}
          </dt>
          <dd>{p.whoWeServe}</dd>
        </div>
        {p.freeConsultation && (
          <div>
            <dt className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
              {directory.freeConsultation}
            </dt>
            <dd>{p.freeConsultation}</dd>
          </div>
        )}
        {p.proofPoints && (
          <div>
            <dt className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
              {directory.proofPoints}
            </dt>
            <dd>{p.proofPoints}</dd>
          </div>
        )}
      </dl>
      <div className="flex flex-wrap items-center gap-2">
        {p.categories.map((c) => (
          <Badge key={c} variant="outline" className="font-normal">
            {labels.get(c) ?? c}
          </Badge>
        ))}
        {p.linkUrl && (
          <a
            href={p.linkUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="ml-auto inline-flex items-center gap-1 text-sm font-medium underline underline-offset-4"
          >
            {directory.visit}
            <ExternalLink className="size-3.5" />
          </a>
        )}
      </div>
    </li>
  );
}

function Notice({ children }: { children: React.ReactNode }) {
  return (
    <p className="rounded-xl border border-dashed p-8 text-center text-sm text-muted-foreground">
      {children}
    </p>
  );
}
