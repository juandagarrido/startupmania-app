import { Outlet, createFileRoute, redirect } from "@tanstack/react-router";

import { supabase } from "@/integrations/supabase/client";

/** Authenticated shell. Everything under /app requires a session. */
export const Route = createFileRoute("/app")({
  beforeLoad: async () => {
    if (typeof window === "undefined") return;
    const { data } = await supabase.auth.getSession();
    if (!data.session) throw redirect({ to: "/" });
  },
  component: AppLayout,
});

function AppLayout() {
  return (
    <div className="mx-auto flex min-h-screen w-full max-w-3xl flex-col px-4 pb-[max(1rem,env(safe-area-inset-bottom))] pt-[max(1rem,env(safe-area-inset-top))]">
      <header className="flex items-center justify-between py-2">
        <span className="font-display text-lg font-bold">Startup Mania</span>
        <button
          className="text-sm text-muted-foreground"
          onClick={async () => {
            await supabase.auth.signOut();
            window.location.assign("/");
          }}
        >
          Sign out
        </button>
      </header>
      <main className="flex-1 py-4">
        <Outlet />
      </main>
    </div>
  );
}
