import { useQuery, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";

import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { aboutYou, expoPrefs } from "@/lib/copy";
import {
  type ExpoPrefs,
  categoriesQuery,
  expoOpenQuery,
  expoPrefsQuery,
  setCategory,
  setOptIn,
} from "@/lib/expo";

/**
 * Category picker + matching opt-in for founders (applicant / competing_founder) and attendees
 * (who match once they've answered "about you").
 * Each change saves immediately; matching runs in the DB (triggers on person_categories and
 * people.expo_opt_in). Removing a category keeps pending matches (EXPO-09).
 */
export function ExpoPreferences({ personId, founder }: { personId: string; founder: boolean }) {
  const queryClient = useQueryClient();
  const prefsQuery = expoPrefsQuery(personId);
  const { data: categories } = useQuery(categoriesQuery);
  const { data: prefs } = useQuery(prefsQuery);
  const { data: open = true } = useQuery(expoOpenQuery);

  /** Optimistic: show the change now, roll back and toast if the write fails. */
  async function save(next: ExpoPrefs, write: () => Promise<void>) {
    const previous = queryClient.getQueryData(prefsQuery.queryKey);
    queryClient.setQueryData(prefsQuery.queryKey, next);
    try {
      await write();
    } catch (e) {
      console.error(e);
      queryClient.setQueryData(prefsQuery.queryKey, previous);
      toast.error(expoPrefs.saveError);
    }
  }

  function toggleCategory(slug: string, selected: boolean) {
    if (!prefs) return;
    const next = selected
      ? [...prefs.categories, slug]
      : prefs.categories.filter((c) => c !== slug);
    void save({ ...prefs, categories: next }, () => setCategory(personId, slug, selected));
  }

  function toggleOptIn(optIn: boolean) {
    if (!prefs) return;
    void save({ ...prefs, optIn }, () => setOptIn(personId, optIn));
  }

  return (
    <section className="space-y-5 surface p-5">
      <header className="space-y-1">
        <h2 className="font-display text-lg font-bold uppercase tracking-tight">
          {expoPrefs.title}
        </h2>
        <p className="text-sm text-muted-foreground">{open ? expoPrefs.body : expoPrefs.closed}</p>
      </header>

      {!categories || !prefs ? (
        <div className="space-y-3">
          {Array.from({ length: 5 }, (_, i) => (
            <Skeleton key={i} className="h-5 w-2/3" />
          ))}
        </div>
      ) : (
        <>
          <ul className="grid gap-3 sm:grid-cols-2">
            {categories.map((c) => {
              const id = `cat-${c.slug}`;
              return (
                <li key={c.slug} className="flex items-start gap-3">
                  <Checkbox
                    id={id}
                    className="mt-0.5"
                    disabled={!open}
                    checked={prefs.categories.includes(c.slug)}
                    onCheckedChange={(v) => toggleCategory(c.slug, v === true)}
                  />
                  <Label htmlFor={id} className="text-sm font-normal leading-snug">
                    {c.label}
                  </Label>
                </li>
              );
            })}
          </ul>

          {open && (
            <div className="space-y-2 border-t pt-4">
              <div className="flex items-center justify-between gap-4">
                <Label htmlFor="expo-opt-in" className="text-sm font-medium">
                  {expoPrefs.optInLabel}
                </Label>
                <Switch id="expo-opt-in" checked={prefs.optIn} onCheckedChange={toggleOptIn} />
              </div>
              <p className="text-xs text-muted-foreground">
                {!prefs.optIn
                  ? expoPrefs.optInOff
                  : !founder && !prefs.oneLiner
                    ? aboutYou.answerFirst
                    : prefs.categories.length === 0
                      ? expoPrefs.noCategories
                      : expoPrefs.optInOn}
              </p>
            </div>
          )}
        </>
      )}
    </section>
  );
}
