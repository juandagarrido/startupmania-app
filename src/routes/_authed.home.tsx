import { createFileRoute } from "@tanstack/react-router";

export const Route = createFileRoute("/_authed/home")({ component: Home });

function Home() {
  return (
    <section className="space-y-2">
      <h1 className="font-display text-2xl font-bold">Welcome</h1>
      <p className="text-sm text-muted-foreground">
        The Services Expo directory will live here. See CLAUDE.md for the v1 build order.
      </p>
    </section>
  );
}
