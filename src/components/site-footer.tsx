import chicagoSkyline from "@/assets/chicago-skyline.svg";
import { footer } from "@/lib/copy";

/** The site's bottom bar: Chicago skyline over an ink band. In the page flow, not fixed. */
export function SiteFooter() {
  return (
    <footer className="mt-auto w-full" aria-label={footer.label}>
      <img
        src={chicagoSkyline}
        alt=""
        className="mx-auto -mb-px block h-11 w-auto max-w-none md:h-20"
      />
      <p className="bg-ink px-4 pb-[max(0.75rem,env(safe-area-inset-bottom))] pt-3 text-center font-display text-sm font-semibold tracking-wide text-paper">
        {footer.line}
      </p>
    </footer>
  );
}
