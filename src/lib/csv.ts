import type { Role } from "@/hooks/use-me";

/** RFC 4180-ish CSV: quoted fields, "" escapes, commas/newlines inside quotes, CRLF, BOM. */
export function parseCsv(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let field = "";
  let quoted = false;
  const s = text.replace(/^﻿/, "");

  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (quoted) {
      if (c === '"') {
        if (s[i + 1] === '"') {
          field += '"';
          i++;
        } else quoted = false;
      } else field += c;
    } else if (c === '"') quoted = true;
    else if (c === ",") {
      row.push(field);
      field = "";
    } else if (c === "\n" || c === "\r") {
      if (c === "\r" && s[i + 1] === "\n") i++;
      row.push(field);
      rows.push(row);
      row = [];
      field = "";
    } else field += c;
  }
  if (field !== "" || row.length > 0) {
    row.push(field);
    rows.push(row);
  }
  return rows.filter((r) => r.some((f) => f.trim() !== ""));
}

export type ColumnKey = "email" | "first" | "last" | "name" | "ticket" | "ref";
export type ColumnMap = Record<ColumnKey, number | null>;

// Most specific first; a key keeps the first column that matches.
const PATTERNS: [ColumnKey, RegExp][] = [
  ["email", /^(attendee )?e-?mail( address)?$/i],
  ["email", /e-?mail/i],
  ["first", /first/i],
  ["last", /last|surname/i],
  ["ticket", /^ticket( title| type| name)?$/i],
  ["ticket", /ticket(?!.*(id|number|#))/i],
  ["ref", /^(order|attendee|ticket) ?(id|number|#)$|^id$/i],
  ["ref", /order.?(id|number|#)|attendee.?id/i],
  ["name", /^(full )?name$/i],
];

/** Best guess at which column is which in a Bevy attendee export (headers vary by export). */
export function detectColumns(headers: string[]): ColumnMap {
  const map: ColumnMap = {
    email: null,
    first: null,
    last: null,
    name: null,
    ticket: null,
    ref: null,
  };
  const taken = new Set<number>();
  for (const [key, re] of PATTERNS) {
    if (map[key] !== null) continue;
    const i = headers.findIndex((h, idx) => !taken.has(idx) && re.test(h.trim()));
    if (i >= 0) {
      map[key] = i;
      taken.add(i);
    }
  }
  return map;
}

/** Roles a Bevy ticket can give (the DB accepts the same set). */
export const TICKET_ROLES: Role[] = ["attendee", "competing_founder", "guest", "judge", "investor"];

/**
 * Not a role: rows mapped to this record that the email paid for an Expo listing
 * (portal.provider_payments), which /admin → Listings shows as "Paid". Publishing still grants the
 * provider role.
 */
export const PAID_LISTING: Role = "provider";

/**
 * Default role for a ticket title (or PAID_LISTING for Expo listing tickets). Organizers can change every one before importing.
 * "Startup Pass" (SM2) is an attendee ticket; the 64 buy a "Tournament Competitor Pass".
 */
export function guessTicketRole(title: string): Role | null {
  const t = title.toLowerCase();
  if (/competitor|tournament|competing/.test(t)) return "competing_founder";
  if (/guest|team member/.test(t)) return "guest";
  if (/judge/.test(t)) return "judge";
  if (/investor|vc pass/.test(t)) return "investor";
  if (/provider|expo|exhibitor|vendor|listing/.test(t)) return PAID_LISTING;
  if (/sponsor/.test(t)) return null;
  if (/attendee|general|admission|startup pass|vip|ticket|pass/.test(t)) return "attendee";
  return null;
}

export type ImportRow = {
  email: string;
  first_name: string;
  last_name: string;
  role: Role;
  ref: string;
  /** Ticket title as exported ("" when no ticket column), kept on paid listings. */
  ticket: string;
};

/** Turns CSV rows into import rows; tickets mapped to null are left out. */
export function buildImportRows(
  rows: string[][],
  map: ColumnMap,
  ticketRoles: Record<string, Role | null>,
  fallbackRole: Role | null,
): ImportRow[] {
  const cell = (r: string[], i: number | null) => (i === null ? "" : (r[i] ?? "").trim());
  const out: ImportRow[] = [];
  for (const r of rows) {
    const email = cell(r, map.email).toLowerCase();
    if (!email) continue;
    const ticket = cell(r, map.ticket);
    const role = map.ticket === null ? fallbackRole : (ticketRoles[ticket] ?? null);
    if (!role) continue;
    let first = cell(r, map.first);
    let last = cell(r, map.last);
    if (!first && !last && map.name !== null) {
      const parts = cell(r, map.name).split(/\s+/);
      first = parts.shift() ?? "";
      last = parts.join(" ");
    }
    const ref = cell(r, map.ref) || `${email}|${ticket}`;
    out.push({ email, first_name: first, last_name: last, role, ref, ticket });
  }
  return out;
}
