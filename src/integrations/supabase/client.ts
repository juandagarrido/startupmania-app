import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "./types";

const url = import.meta.env["VITE_SUPABASE_URL"];
const key = import.meta.env["VITE_SUPABASE_PUBLISHABLE_KEY"];

/** False until the env vars are set; pages can show a "not configured" state instead of crashing. */
export const isSupabaseConfigured = Boolean(url && key);

/**
 * The client is created on first use, not at import, so the server can render pages
 * (sign-in, 404) even when the env vars are missing — e.g. a first deploy or preview.
 */
let client: SupabaseClient<Database, "portal"> | undefined;
function getClient(): SupabaseClient<Database, "portal"> {
  if (!client) {
    if (!url || !key) {
      throw new Error(
        "Missing VITE_SUPABASE_URL or VITE_SUPABASE_PUBLISHABLE_KEY (see .env.example)",
      );
    }
    client = createClient<Database, "portal">(url, key, {
      db: { schema: "portal" },
      auth: { persistSession: true, autoRefreshToken: true, flowType: "pkce" },
    });
  }
  return client;
}

export const supabase = new Proxy({} as SupabaseClient<Database, "portal">, {
  get: (_, prop) => Reflect.get(getClient(), prop),
});
