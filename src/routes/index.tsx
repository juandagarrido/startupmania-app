import { createFileRoute } from "@tanstack/react-router";
import { useState } from "react";
import { toast } from "sonner";

import logo from "@/assets/startup-mania-logo.png";
import { SiteFooter } from "@/components/site-footer";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { isSupabaseConfigured, supabase } from "@/integrations/supabase/client";
import { brand, signIn } from "@/lib/copy";

export const Route = createFileRoute("/")({ component: SignIn });

/**
 * Sign-in: emailed one-time code (not a magic link) + Google.
 * Portal access is not public — applicants receive the link by email after applying.
 */
function SignIn() {
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [stage, setStage] = useState<"email" | "code">("email");
  const [busy, setBusy] = useState(false);

  async function sendCode(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    // New emails must get a login too: Airtable is only checked after sign-in (useMe).
    const { error } = await supabase.auth.signInWithOtp({ email });
    setBusy(false);
    if (error) {
      toast.error(error.message);
      return;
    }
    setStage("code");
  }

  async function verify(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const { error } = await supabase.auth.verifyOtp({ email, token: code, type: "email" });
    setBusy(false);
    if (error) {
      toast.error(error.message);
      return;
    }
    window.location.assign("/home");
  }

  async function google() {
    const { error } = await supabase.auth.signInWithOAuth({
      provider: "google",
      options: { redirectTo: `${window.location.origin}/home` },
    });
    if (error) toast.error(error.message);
  }

  return (
    <div className="flex min-h-screen flex-col">
      <main className="flex flex-1 flex-col items-center justify-center px-6 py-12">
        <div className="w-full max-w-md space-y-8">
          <header>
            <p className="font-display text-xs font-semibold uppercase tracking-[0.2em] text-coral-deep">
              {brand.presenter}
            </p>
            <h1 className="mt-4">
              <img
                src={logo}
                alt={brand.product}
                width={800}
                height={188}
                className="h-auto w-full"
              />
            </h1>
            <p className="mt-3 leading-relaxed text-muted-foreground">
              {isSupabaseConfigured ? signIn.subtitle : signIn.notConfigured}
            </p>
          </header>

          {stage === "email" ? (
            <form onSubmit={sendCode} className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="email">{signIn.emailLabel}</Label>
                <Input
                  id="email"
                  type="email"
                  autoComplete="email"
                  required
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                />
              </div>
              <Button type="submit" className="w-full" disabled={busy || !isSupabaseConfigured}>
                {signIn.sendCode}
              </Button>
            </form>
          ) : (
            <form onSubmit={verify} className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="code">{signIn.codeLabel(email)}</Label>
                <Input
                  id="code"
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  required
                  value={code}
                  onChange={(e) => setCode(e.target.value)}
                />
              </div>
              <Button type="submit" className="w-full" disabled={busy || !isSupabaseConfigured}>
                {signIn.submit}
              </Button>
              <button
                type="button"
                className="w-full text-sm font-semibold text-muted-foreground transition-colors hover:text-coral-deep"
                onClick={() => setStage("email")}
              >
                {signIn.changeEmail}
              </button>
            </form>
          )}

          <div className="flex items-center gap-3 text-xs font-semibold text-muted-foreground">
            <div className="h-px flex-1 bg-ink/15" />
            {signIn.divider}
            <div className="h-px flex-1 bg-ink/15" />
          </div>

          <Button
            type="button"
            variant="secondary"
            className="w-full"
            onClick={google}
            disabled={!isSupabaseConfigured}
          >
            {signIn.google}
          </Button>
        </div>
      </main>
      <SiteFooter />
    </div>
  );
}
