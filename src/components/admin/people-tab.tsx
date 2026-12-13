import { keepPreviousData, useQuery, useQueryClient } from "@tanstack/react-query";
import { Search, X } from "lucide-react";
import { useDeferredValue, useState } from "react";
import { toast } from "sonner";

import { NativeSelect, Notice, formatDate } from "@/components/admin/shared";
import { SyncStatus } from "@/components/admin/sync-status";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import type { Role } from "@/hooks/use-me";
import {
  type AdminPerson,
  type AdminProblem,
  adminPeopleQuery,
  grantRole,
  orgSearchQuery,
  revokeEntitlement,
  setMembership,
} from "@/lib/admin";
import { admin as copy } from "@/lib/copy";

/** Roles an organizer can hand out here (provider comes from publishing a listing). */
const GRANTABLE: Role[] = [
  "applicant",
  "competing_founder",
  "attendee",
  "guest",
  "judge",
  "investor",
  "admin",
];
const FILTERS: Role[] = [
  "applicant",
  "competing_founder",
  "attendee",
  "guest",
  "provider",
  "admin",
];

export function PeopleTab() {
  const [search, setSearch] = useState("");
  const [role, setRole] = useState<Role | null>(null);
  const deferred = useDeferredValue(search);
  const { data, isPending, isError } = useQuery({
    ...adminPeopleQuery(deferred, role),
    placeholderData: keepPreviousData,
  });

  return (
    <div className="space-y-4">
      <SyncStatus />
      <p className="text-sm text-muted-foreground">{copy.peopleIntro}</p>
      <div className="relative">
        <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
        <Input
          type="search"
          aria-label={copy.search}
          placeholder={copy.search}
          className="pl-9"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
      </div>
      <div className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1" role="group">
        {[null, ...FILTERS].map((r) => (
          <button
            key={r ?? "all"}
            type="button"
            aria-pressed={role === r}
            onClick={() => setRole(r)}
            className={
              "shrink-0 rounded-full border px-3 py-1 text-xs font-medium transition-colors " +
              (role === r
                ? "border-primary bg-primary text-primary-foreground"
                : "bg-background text-muted-foreground hover:text-foreground")
            }
          >
            {r ? copy.roles[r] : copy.allRoles}
          </button>
        ))}
      </div>

      {isError ? (
        <Notice>{copy.error}</Notice>
      ) : isPending ? (
        <Skeleton className="h-40 w-full rounded-2xl" />
      ) : data.people.length === 0 ? (
        <Notice>{copy.noPeople}</Notice>
      ) : (
        <>
          <p className="text-xs text-muted-foreground">
            {copy.peopleCount(data.people.length, data.total)}
          </p>
          <ul className="space-y-3">
            {data.people.map((p) => (
              <PersonCard key={p.id} person={p} />
            ))}
          </ul>
        </>
      )}
    </div>
  );
}

function PersonCard({ person: p }: { person: AdminPerson }) {
  const queryClient = useQueryClient();
  const [busy, setBusy] = useState(false);
  const [newRole, setNewRole] = useState<Role | "">("");
  const active = p.entitlements.filter((e) => !e.revokedAt);
  const revoked = p.entitlements.filter((e) => e.revokedAt);
  const label = p.name || p.email;

  async function run(action: () => Promise<AdminProblem | null>) {
    setBusy(true);
    const result = await action().catch(() => "other" as const);
    if (result) toast.error(result === "other" ? copy.error : copy.errors[result]);
    await queryClient.invalidateQueries({ queryKey: ["admin_people"] });
    setBusy(false);
    return result === null;
  }

  return (
    <li className="space-y-3 surface p-4">
      <div className="min-w-0">
        <p className="font-display font-bold uppercase tracking-tight">{p.name || "—"}</p>
        <p className="break-all text-sm text-muted-foreground">{p.email}</p>
        <p className="text-xs text-muted-foreground">
          {p.signedIn ? copy.signedIn : copy.neverSignedIn}
        </p>
      </div>

      <div className="space-y-2">
        {active.length === 0 ? (
          <p className="text-sm text-muted-foreground">{copy.noRoles}</p>
        ) : (
          <ul className="flex flex-wrap gap-2">
            {active.map((e) => {
              const fromListing = e.role === "provider" && e.sourceRef?.startsWith("provider:");
              return (
                <li key={e.id}>
                  <Badge variant="secondary" className="gap-1.5 py-1 pl-2.5 pr-1 font-normal">
                    <span className="font-medium">{copy.roles[e.role]}</span>
                    <span className="text-muted-foreground">· {copy.sources[e.source]}</span>
                    <button
                      type="button"
                      disabled={busy || fromListing}
                      title={fromListing ? copy.revokeProvider : copy.revoke}
                      aria-label={`${copy.revoke} ${copy.roles[e.role]}`}
                      className="rounded-full p-0.5 text-muted-foreground hover:bg-background hover:text-foreground disabled:opacity-40"
                      onClick={() => {
                        if (!window.confirm(copy.confirmRevoke(copy.roles[e.role], label))) return;
                        void run(() => revokeEntitlement(e.id));
                      }}
                    >
                      <X className="size-3.5" />
                    </button>
                  </Badge>
                </li>
              );
            })}
          </ul>
        )}
        {revoked.length > 0 && (
          <p className="text-xs text-muted-foreground">
            {revoked
              .map((e) => `${copy.roles[e.role]} (${copy.revokedOn(formatDate(e.revokedAt!))})`)
              .join(" · ")}
          </p>
        )}
        <form
          className="flex gap-2"
          onSubmit={(ev) => {
            ev.preventDefault();
            if (!newRole) return;
            void run(() => grantRole(p.id, newRole)).then((ok) => ok && setNewRole(""));
          }}
        >
          <NativeSelect
            aria-label={copy.grantPick}
            value={newRole}
            onChange={(ev) => setNewRole(ev.target.value as Role | "")}
            className="min-w-0 flex-1"
          >
            <option value="">{copy.grantPick}</option>
            {GRANTABLE.filter((r) => !active.some((e) => e.role === r)).map((r) => (
              <option key={r} value={r}>
                {copy.roles[r]}
              </option>
            ))}
          </NativeSelect>
          <Button type="submit" size="sm" variant="outline" disabled={busy || !newRole}>
            {copy.grant}
          </Button>
        </form>
      </div>

      <div className="space-y-2 border-t pt-3">
        <p className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
          {copy.organizations}
        </p>
        {p.orgs.length === 0 ? (
          <p className="text-sm text-muted-foreground">{copy.noOrganizations}</p>
        ) : (
          <ul className="space-y-1">
            {p.orgs.map((o) => (
              <li key={o.id} className="flex items-center justify-between gap-2 text-sm">
                <span className="min-w-0">
                  {o.name} <span className="text-muted-foreground">· {copy.orgKinds[o.kind]}</span>
                </span>
                <Button
                  size="sm"
                  variant="ghost"
                  disabled={busy}
                  onClick={() => {
                    if (!window.confirm(copy.confirmDisconnect(o.name))) return;
                    void run(() => setMembership(p.id, o.id, false));
                  }}
                >
                  {copy.disconnect}
                </Button>
              </li>
            ))}
          </ul>
        )}
        <OrgPicker
          exclude={p.orgs.map((o) => o.id)}
          disabled={busy}
          onPick={(orgId) => void run(() => setMembership(p.id, orgId, true))}
        />
      </div>
    </li>
  );
}

function OrgPicker({
  exclude,
  disabled,
  onPick,
}: {
  exclude: string[];
  disabled: boolean;
  onPick: (orgId: string) => void;
}) {
  const [q, setQ] = useState("");
  const deferred = useDeferredValue(q);
  const { data: orgs = [] } = useQuery(orgSearchQuery(deferred));
  const shown = q.trim().length >= 2 ? orgs.filter((o) => !exclude.includes(o.id)) : [];

  return (
    <div className="space-y-1">
      <Input
        type="search"
        aria-label={copy.connectSearch}
        placeholder={copy.connectSearch}
        value={q}
        onChange={(e) => setQ(e.target.value)}
        className="h-9"
      />
      {shown.length > 0 && (
        <ul className="divide-y rounded-md border">
          {shown.map((o) => (
            <li key={o.id} className="flex items-center justify-between gap-2 px-3 py-1.5 text-sm">
              <span className="min-w-0">
                {o.name} <span className="text-muted-foreground">· {copy.orgKinds[o.kind]}</span>
              </span>
              <Button
                size="sm"
                variant="outline"
                disabled={disabled}
                onClick={() => {
                  onPick(o.id);
                  setQ("");
                }}
              >
                {copy.connect}
              </Button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
