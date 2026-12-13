import { useQuery } from "@tanstack/react-query";
import { useMemo } from "react";

import { Skeleton } from "@/components/ui/skeleton";
import { home as copy } from "@/lib/copy";
import { categoriesQuery } from "@/lib/expo";
import { myIntroductionsQuery } from "@/lib/providers";

const formatDay = (iso: string) =>
  new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric" });

/** /home for providers: founders who approved an introduction, with their contact details. */
export function ProviderIntroductions({ personId }: { personId: string }) {
  const { data, isPending, isError } = useQuery(myIntroductionsQuery(personId));
  const { data: categories = [] } = useQuery(categoriesQuery);
  const labels = useMemo(() => new Map(categories.map((c) => [c.slug, c.label])), [categories]);

  return (
    <section className="space-y-3 surface p-5">
      <header className="space-y-1">
        <h2 className="flex items-center gap-2 font-display text-lg font-bold uppercase tracking-tight">
          {copy.introsTitle}
          {data && data.length > 0 && (
            <span className="rounded-full bg-primary px-2 py-0.5 text-xs font-medium text-primary-foreground">
              {data.length}
            </span>
          )}
        </h2>
        <p className="text-sm text-muted-foreground">
          {data && data.length > 0 ? copy.introsIntro : copy.introsEmpty}
        </p>
      </header>
      {isPending ? (
        <Skeleton className="h-20 w-full rounded-lg" />
      ) : isError ? (
        <p className="text-sm text-muted-foreground">{copy.introsError}</p>
      ) : (
        data.length > 0 && (
          <ul className="divide-y">
            {data.map((i) => (
              <li key={i.matchId} className="space-y-1 py-3 first:pt-0 last:pb-0">
                <div className="flex flex-wrap items-baseline justify-between gap-x-3">
                  <p className="font-medium">
                    {i.founderName}
                    {i.startupName && (
                      <span className="font-normal text-muted-foreground"> · {i.startupName}</span>
                    )}
                  </p>
                  <span className="text-xs text-muted-foreground">
                    {copy.introsApproved(formatDay(i.approvedAt))}
                  </span>
                </div>
                {i.startupDescription && <p className="text-sm">{i.startupDescription}</p>}
                <p className="text-xs text-muted-foreground">
                  {copy.introsMatchedOn(i.categories.map((c) => labels.get(c) ?? c).join(", "))}
                </p>
                <a
                  href={`mailto:${i.founderEmail}`}
                  className="inline-block break-all text-sm font-medium underline underline-offset-4"
                >
                  {i.founderEmail}
                </a>
              </li>
            ))}
          </ul>
        )
      )}
    </section>
  );
}
