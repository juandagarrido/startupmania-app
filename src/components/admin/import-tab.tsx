import { useQueryClient } from "@tanstack/react-query";
import { Upload } from "lucide-react";
import { useMemo, useRef, useState } from "react";
import { toast } from "sonner";

import { NativeSelect } from "@/components/admin/shared";
import { Button } from "@/components/ui/button";
import type { Role } from "@/hooks/use-me";
import { type ImportResult, importBevy } from "@/lib/admin";
import { admin as copy } from "@/lib/copy";
import {
  type ColumnKey,
  type ColumnMap,
  PAID_LISTING,
  TICKET_ROLES,
  buildImportRows,
  detectColumns,
  guessTicketRole,
  parseCsv,
} from "@/lib/csv";

const COLUMN_KEYS: ColumnKey[] = ["email", "first", "last", "name", "ticket", "ref"];
const SKIP = "__skip";

/**
 * Bevy has no usable API (the MCP masks emails), so organizers upload the dashboard's attendee
 * CSV. Columns and ticket → role are guessed, shown, and editable before anything is sent.
 */
export function ImportTab() {
  const queryClient = useQueryClient();
  const fileRef = useRef<HTMLInputElement>(null);
  const [fileName, setFileName] = useState("");
  const [headers, setHeaders] = useState<string[]>([]);
  const [body, setBody] = useState<string[][]>([]);
  const [map, setMap] = useState<ColumnMap | null>(null);
  const [ticketRoles, setTicketRoles] = useState<Record<string, Role | null>>({});
  const [fallbackRole, setFallbackRole] = useState<Role | null>("attendee");
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<ImportResult | null>(null);

  async function onFile(file: File) {
    setResult(null);
    try {
      const [head, ...rest] = parseCsv(await file.text());
      if (!head || rest.length === 0) throw new Error("empty");
      const detected = detectColumns(head);
      setFileName(file.name);
      setHeaders(head);
      setBody(rest);
      setMap(detected);
      setTicketRoles(ticketDefaults(rest, detected.ticket));
    } catch (e) {
      console.error(e);
      toast.error(copy.parseError);
    }
  }

  const tickets = useMemo(() => {
    if (!map || map.ticket === null) return [];
    const counts = new Map<string, number>();
    for (const r of body) {
      const t = (r[map.ticket] ?? "").trim();
      counts.set(t, (counts.get(t) ?? 0) + 1);
    }
    return [...counts.entries()].sort((a, b) => b[1] - a[1]);
  }, [body, map]);

  const rows = useMemo(
    () => (map ? buildImportRows(body, map, ticketRoles, fallbackRole) : []),
    [body, map, ticketRoles, fallbackRole],
  );

  async function run() {
    setBusy(true);
    try {
      const r = await importBevy(rows);
      setResult(r);

      await queryClient.invalidateQueries({ queryKey: ["admin_people"] });
      await queryClient.invalidateQueries({ queryKey: ["admin_provider_payments"] });
    } catch (e) {
      console.error(e);
      toast.error(copy.error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-4">
      <p className="text-sm text-muted-foreground">{copy.importIntro}</p>
      <input
        ref={fileRef}
        type="file"
        accept=".csv,text/csv"
        className="sr-only"
        aria-label={copy.chooseFile}
        onChange={(e) => {
          const f = e.target.files?.[0];
          if (f) void onFile(f);
          e.target.value = "";
        }}
      />
      <Button variant="outline" onClick={() => fileRef.current?.click()}>
        <Upload className="size-4" />
        {fileName || copy.chooseFile}
      </Button>

      {map && (
        <>
          <section className="space-y-3 rounded-xl border bg-card p-4">
            <h3 className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
              {copy.columns}
            </h3>
            <div className="grid gap-3 sm:grid-cols-2">
              {COLUMN_KEYS.map((key) => (
                <label key={key} className="flex items-center justify-between gap-3 text-sm">
                  <span>{copy.columnLabels[key]}</span>
                  <NativeSelect
                    className="w-44"
                    value={map[key] ?? ""}
                    onChange={(e) => {
                      const next = {
                        ...map,
                        [key]: e.target.value === "" ? null : Number(e.target.value),
                      };
                      setMap(next);
                      if (key === "ticket") setTicketRoles(ticketDefaults(body, next.ticket));
                    }}
                  >
                    <option value="">{copy.noColumn}</option>
                    {headers.map((h, i) => (
                      <option key={i} value={i}>
                        {h || `#${i + 1}`}
                      </option>
                    ))}
                  </NativeSelect>
                </label>
              ))}
            </div>
            {map.ref === null && <p className="text-xs text-coral-deep">{copy.noRefWarning}</p>}
          </section>

          <section className="space-y-3 rounded-xl border bg-card p-4">
            <h3 className="text-xs font-medium uppercase tracking-wide text-muted-foreground">
              {copy.tickets}
            </h3>
            <p className="text-xs text-muted-foreground">{copy.ticketsHint}</p>
            {map.ticket === null ? (
              <RoleSelect
                value={fallbackRole}
                onChange={setFallbackRole}
                label={copy.columnLabels.ticket}
              />
            ) : (
              <ul className="space-y-2">
                {tickets.map(([title, n]) => (
                  <li key={title} className="flex items-center justify-between gap-3 text-sm">
                    <span className="min-w-0">
                      {title || "—"} <span className="text-muted-foreground">· {n}</span>
                    </span>
                    <RoleSelect
                      label={title}
                      value={ticketRoles[title] ?? null}
                      onChange={(r) => setTicketRoles({ ...ticketRoles, [title]: r })}
                    />
                  </li>
                ))}
              </ul>
            )}
          </section>

          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="text-sm">{copy.rowsReady(rows.length)}</p>
            <Button disabled={busy || rows.length === 0 || map.email === null} onClick={run}>
              {busy ? copy.importing : copy.importButton}
            </Button>
          </div>
        </>
      )}

      {result && (
        <section className="space-y-2 rounded-xl border bg-muted/50 p-4 text-sm">
          <p className="font-medium">
            {copy.importResult({ ...result, skipped: result.skipped.length })}
          </p>
          {result.skipped.length > 0 && (
            <ul className="space-y-1 text-xs text-muted-foreground">
              {result.skipped.slice(0, 20).map((s, i) => (
                <li key={i} className="break-all">
                  {s.row.email || "—"} ({s.row.ref}): {copy.skippedReasons[s.reason] ?? s.reason}
                </li>
              ))}
            </ul>
          )}
        </section>
      )}
    </div>
  );
}

function ticketDefaults(rows: string[][], col: number | null) {
  const out: Record<string, Role | null> = {};
  if (col === null) return out;
  for (const r of rows) {
    const t = (r[col] ?? "").trim();
    if (!(t in out)) out[t] = guessTicketRole(t);
  }
  return out;
}

function RoleSelect({
  value,
  onChange,
  label,
}: {
  value: Role | null;
  onChange: (r: Role | null) => void;
  label: string;
}) {
  return (
    <NativeSelect
      aria-label={label}
      className="w-44 shrink-0"
      value={value ?? SKIP}
      onChange={(e) => onChange(e.target.value === SKIP ? null : (e.target.value as Role))}
    >
      <option value={SKIP}>{copy.skip}</option>
      {TICKET_ROLES.map((r) => (
        <option key={r} value={r}>
          {copy.roles[r]}
        </option>
      ))}
      <option value={PAID_LISTING}>{copy.paidListingOption}</option>
    </NativeSelect>
  );
}
