import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { aboutYou as copy } from "@/lib/copy";
import { type ExpoPrefs, expoPrefsQuery, saveAboutMe } from "@/lib/expo";
import { myMatchesQuery } from "@/lib/matches";

const ONE_LINER_MAX = 200;

/**
 * "About you" (Brittany, Dec 8): startup name (or "just exploring an idea"), a one-liner and an
 * optional link, sent to providers in the intro email. Applicants' startup comes from Airtable.
 * Saving it is what lets an attendee get matched.
 */
export function AboutYou({ personId }: { personId: string }) {
  const { data: prefs } = useQuery(expoPrefsQuery(personId));
  return (
    <section className="space-y-5 surface p-5">
      <header className="space-y-1">
        <h2 className="font-display text-lg font-bold uppercase tracking-tight">{copy.title}</h2>
        <p className="text-sm text-muted-foreground">{copy.body}</p>
      </header>
      {prefs ? (
        // Re-mount when the saved answers change (not when categories do), so a fresh read never
        // clobbers edits in progress.
        <AboutForm
          key={[prefs.startupName, prefs.exploringIdea, prefs.oneLiner, prefs.linkedinUrl].join(
            "|",
          )}
          personId={personId}
          prefs={prefs}
        />
      ) : (
        <div className="space-y-3">
          <Skeleton className="h-9 w-full" />
          <Skeleton className="h-16 w-full" />
        </div>
      )}
    </section>
  );
}

function AboutForm({ personId, prefs }: { personId: string; prefs: ExpoPrefs }) {
  const queryClient = useQueryClient();
  const locked = prefs.startupFromApplication;
  const [name, setName] = useState(prefs.startupName ?? "");
  const [exploring, setExploring] = useState(!locked && prefs.exploringIdea);
  const [line, setLine] = useState(prefs.oneLiner ?? "");
  const [link, setLink] = useState(prefs.linkedinUrl ?? "");
  const [busy, setBusy] = useState(false);
  const [linkError, setLinkError] = useState(false);

  const startup = exploring ? null : name.trim() || null;
  const valid = line.trim().length > 0 && (exploring || locked || Boolean(startup));
  const changed =
    line.trim() !== (prefs.oneLiner ?? "") ||
    link.trim() !== (prefs.linkedinUrl ?? "") ||
    (!locked &&
      (exploring !== prefs.exploringIdea || (startup ?? "") !== (prefs.startupName ?? "")));

  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (!valid || busy) return;
    setBusy(true);
    setLinkError(false);
    const problem = await saveAboutMe(
      locked ? prefs.startupName : startup,
      line,
      link.trim() || null,
    );
    if (problem === "badLink") setLinkError(true);
    else if (problem) toast.error(copy.saveError);
    else {
      toast.success(copy.saved);
      await Promise.all([
        queryClient.invalidateQueries(expoPrefsQuery(personId)),
        // An attendee's first answer backfills their matches.
        queryClient.invalidateQueries(myMatchesQuery(personId)),
      ]);
    }
    setBusy(false);
  }

  return (
    <form onSubmit={save} className="space-y-4">
      <div className="space-y-2">
        <Label htmlFor="about-startup">{copy.startupLabel}</Label>
        {locked ? (
          <p id="about-startup" className="text-sm">
            {prefs.startupName}{" "}
            <span className="text-muted-foreground">· {copy.fromApplication}</span>
          </p>
        ) : (
          <>
            <Input
              id="about-startup"
              value={exploring ? "" : name}
              disabled={exploring}
              maxLength={120}
              onChange={(e) => setName(e.target.value)}
            />
            <div className="flex items-center gap-2">
              <Checkbox
                id="about-exploring"
                checked={exploring}
                onCheckedChange={(v) => setExploring(v === true)}
              />
              <Label htmlFor="about-exploring" className="text-sm font-normal">
                {copy.exploringLabel}
              </Label>
            </div>
          </>
        )}
      </div>

      <div className="space-y-2">
        <Label htmlFor="about-line">{copy.oneLinerLabel(exploring)}</Label>
        <Textarea
          id="about-line"
          rows={2}
          maxLength={ONE_LINER_MAX}
          placeholder={copy.oneLinerPlaceholder(exploring)}
          value={line}
          onChange={(e) => setLine(e.target.value.replace(/\n/g, " "))}
        />
        <p className="text-right text-xs text-muted-foreground">
          {line.length}/{ONE_LINER_MAX}
        </p>
      </div>

      <div className="space-y-2">
        <Label htmlFor="about-link">{copy.linkLabel}</Label>
        <Input
          id="about-link"
          inputMode="url"
          maxLength={300}
          value={link}
          aria-invalid={linkError}
          onChange={(e) => setLink(e.target.value)}
        />
        {linkError && <p className="text-xs text-destructive">{copy.badLink}</p>}
      </div>

      <div className="flex justify-end">
        <Button type="submit" disabled={!valid || !changed || busy}>
          {copy.save}
        </Button>
      </div>
    </form>
  );
}
