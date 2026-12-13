import { useQuery, useQueryClient } from "@tanstack/react-query";
import { createFileRoute } from "@tanstack/react-router";
import { CheckCircle2, Clock, CreditCard, ExternalLink } from "lucide-react";
import { type FormEvent, type ReactNode, useEffect, useState } from "react";
import { toast } from "sonner";

import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { type Me, meQueryOptions, useMe } from "@/hooks/use-me";
import { expo, providerForm as copy } from "@/lib/copy";
import { categoriesQuery, expoOpenQuery } from "@/lib/expo";
import {
  type ProviderForm,
  type ProviderLevel,
  type ProviderProfile,
  looksLikeUrl,
  markMyInvoicePaid,
  myInvoiceQuery,
  myListingPaidQuery,
  myPaymentEmailQuery,
  myProviderQuery,
  providerTicketUrlQuery,
  saveProvider,
  setMyPaymentEmail,
} from "@/lib/providers";
import { cn } from "@/lib/utils";

/**
 * Provider signup + profile (EXPO-02, PROF-11). Open to any signed-in person, including plain
 * accounts with no roles (the _authed layout lets this page through): providers self-select,
 * and the listing stays unpublished, with no directory access, until an organizer publishes it.
 */
export const Route = createFileRoute("/_authed/provider")({ component: ProviderPage });

function ProviderPage() {
  const { data: me } = useMe();
  if (!me?.person) return null;
  return <ProviderLoader me={me} personId={me.person.id} />;
}

function ProviderLoader({ me, personId }: { me: Me; personId: string }) {
  const { data: provider, isPending } = useQuery(myProviderQuery(personId));
  const { data: open = true } = useQuery(expoOpenQuery);

  return (
    <div className="space-y-6">
      <header className="space-y-1">
        <h1 className="page-title">{copy.title}</h1>
        <p className="text-sm text-muted-foreground">{copy.intro}</p>
      </header>
      {isPending ? (
        <div className="space-y-3">
          {Array.from({ length: 6 }, (_, i) => (
            <Skeleton key={i} className="h-10 w-full" />
          ))}
        </div>
      ) : !provider && !open ? (
        <p className="surface p-5 text-sm text-muted-foreground">{copy.closed}</p>
      ) : (
        <>
          {provider && <Status publishedAt={provider.publishedAt} />}
          {provider && !provider.publishedAt && (
            <PayStep
              personId={personId}
              providerId={provider.id}
              email={me.person?.email ?? me.email}
            />
          )}
          <ProviderEditor me={me} personId={personId} provider={provider ?? null} />
        </>
      )}
    </div>
  );
}

function Status({ publishedAt }: { publishedAt: string | null }) {
  const live = publishedAt !== null;
  const Icon = live ? CheckCircle2 : Clock;
  return (
    <div className="flex gap-3 surface p-4">
      <Icon
        className={cn("mt-0.5 size-5 shrink-0", live ? "text-primary" : "text-muted-foreground")}
      />
      <div className="space-y-1">
        <p className="text-sm font-medium">{live ? copy.statusLive : copy.statusPending}</p>
        <p className="text-sm text-muted-foreground">
          {live ? copy.statusLiveBody : copy.statusPendingBody}
        </p>
      </div>
    </div>
  );
}

/**
 * Unpublished listing: how it gets paid. Listings are paid by invoice, sent by hand from Bevy, so
 * this shows where the invoice stands (coming → sent → "I've paid" → payment received); the
 * organizers hear about a payment only through "I've paid". With a payment link set in /admin →
 * Expo (a Bevy listing ticket) it shows that link instead, plus a field for the email they paid
 * with if it's a different one (Bevy masks emails, so the app matches payments by email).
 */
function PayStep({
  personId,
  providerId,
  email,
}: {
  personId: string;
  providerId: string;
  email: string;
}) {
  const queryClient = useQueryClient();
  const { data: paid, isPending } = useQuery(myListingPaidQuery(personId, email));
  const invoice = useQuery(myInvoiceQuery(providerId));
  const { data: url } = useQuery(providerTicketUrlQuery);
  const [busy, setBusy] = useState(false);
  if (isPending || invoice.isPending) return null;
  if (paid) {
    return (
      <p className="flex items-center gap-2 text-sm text-muted-foreground">
        <CheckCircle2 className="size-4 shrink-0 text-primary" />
        {copy.paidNote}
      </p>
    );
  }

  async function saidPaid() {
    setBusy(true);
    try {
      await markMyInvoicePaid();
      await queryClient.invalidateQueries({ queryKey: myInvoiceQuery(providerId).queryKey });
    } catch (e) {
      console.error(e);
      toast.error(copy.invoicePaidError);
    } finally {
      setBusy(false);
    }
  }

  const sent = invoice.data ?? null;
  return (
    <div className="flex gap-3 rounded-2xl border border-coral/40 bg-coral/5 p-4">
      <CreditCard className="mt-0.5 size-5 shrink-0 text-coral-deep" />
      {sent ? (
        <div className="min-w-0 space-y-2">
          <p className="text-sm font-medium">{copy.invoiceSentTitle(formatDay(sent.sentAt))}</p>
          <p className="text-sm text-muted-foreground">{copy.invoiceSentBody}</p>
          <p className="break-all text-sm font-medium">{email}</p>
          {sent.saidPaidAt ? (
            <p className="text-sm text-muted-foreground">
              {copy.invoiceSaidPaid(formatDay(sent.saidPaidAt))}
            </p>
          ) : (
            <Button size="sm" disabled={busy} onClick={saidPaid}>
              {copy.invoicePaidCta}
            </Button>
          )}
        </div>
      ) : url ? (
        <div className="min-w-0 space-y-2">
          <p className="text-sm font-medium">{copy.payTitle}</p>
          <p className="text-sm text-muted-foreground">{copy.payBody}</p>
          <p className="break-all text-sm font-medium">{email}</p>
          <p className="text-xs text-muted-foreground">{copy.payPrices}</p>
          <Button asChild size="sm">
            <a href={url} target="_blank" rel="noopener noreferrer">
              {copy.payCta}
              <ExternalLink className="size-3.5" />
            </a>
          </Button>
          <OtherPaymentEmail personId={personId} />
        </div>
      ) : (
        <div className="min-w-0 space-y-2">
          <p className="text-sm font-medium">{copy.invoiceNextTitle}</p>
          <p className="text-sm text-muted-foreground">{copy.invoiceNextBody}</p>
          <p className="break-all text-sm font-medium">{email}</p>
          <p className="text-xs text-muted-foreground">{copy.payPrices}</p>
        </div>
      )}
    </div>
  );
}

const formatDay = (iso: string) =>
  new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric" });

/** "Paid with a different email?": saved per listing, matched for an organizer to confirm. */
function OtherPaymentEmail({ personId }: { personId: string }) {
  const queryClient = useQueryClient();
  const { data: saved, isPending } = useQuery(myPaymentEmailQuery(personId));
  const [open, setOpen] = useState(false);
  const [value, setValue] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function save(email: string) {
    setBusy(true);
    setError(null);
    const problem = await setMyPaymentEmail(email).catch(() => "other" as const);
    setBusy(false);
    if (problem) {
      setError(problem === "invalid" ? copy.payOtherEmailInvalid : copy.payOtherEmailError);
      return;
    }
    await queryClient.invalidateQueries({ queryKey: myPaymentEmailQuery(personId).queryKey });
    setOpen(false);
  }

  function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(value.trim())) {
      setError(copy.payOtherEmailInvalid);
      return;
    }
    void save(value.trim());
  }

  if (isPending) return null;
  if (saved && !open) {
    return (
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 border-t pt-2 text-sm">
        <span className="min-w-0 break-all text-muted-foreground">
          {copy.payOtherEmailSaved(saved)}
        </span>
        <span className="flex gap-1">
          <Button
            size="sm"
            variant="ghost"
            disabled={busy}
            onClick={() => {
              setValue(saved);
              setOpen(true);
            }}
          >
            {copy.payOtherEmailChange}
          </Button>
          <Button size="sm" variant="ghost" disabled={busy} onClick={() => save("")}>
            {copy.payOtherEmailRemove}
          </Button>
        </span>
      </div>
    );
  }
  if (!open) {
    return (
      <button
        type="button"
        className="block text-sm text-muted-foreground underline underline-offset-4 hover:text-foreground"
        onClick={() => setOpen(true)}
      >
        {copy.payOtherEmail}
      </button>
    );
  }
  return (
    <form onSubmit={onSubmit} className="space-y-2 border-t pt-2" noValidate>
      <p className="text-sm text-muted-foreground">{copy.payOtherEmailHint}</p>
      <Label htmlFor="payment-email" className="text-sm">
        {copy.payOtherEmailLabel}
      </Label>
      <div className="flex flex-col gap-2 sm:flex-row">
        <Input
          id="payment-email"
          type="email"
          autoComplete="email"
          value={value}
          onChange={(e) => setValue(e.target.value)}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? "payment-email-error" : undefined}
        />
        <Button type="submit" size="sm" disabled={busy} className="sm:self-center">
          {copy.payOtherEmailSave}
        </Button>
      </div>
      {error && (
        <p id="payment-email-error" className="text-sm text-destructive">
          {error}
        </p>
      )}
    </form>
  );
}

type Errors = { [K in keyof ProviderForm]?: string | undefined };

function emptyForm(me: Me): ProviderForm {
  return {
    firstName: me.person?.firstName ?? "",
    lastName: me.person?.lastName ?? "",
    businessName: "",
    level: "matching",
    whatWeDo: "",
    whoWeServe: "",
    linkUrl: "",
    offersFreeConsultation: false,
    consultationDetails: "",
    proofPoints: "",
    categories: [],
    capacityConfirmed: false,
  };
}

function fromProfile(me: Me, p: ProviderProfile): ProviderForm {
  const { id: _id, publishedAt: _published, ...rest } = p;
  // Saved listings always had capacity confirmed; ask again only for new ones.
  return { ...emptyForm(me), ...rest, capacityConfirmed: true };
}

function validate(f: ProviderForm): Errors {
  const e: Errors = {};
  for (const k of ["firstName", "lastName", "businessName", "whatWeDo", "whoWeServe"] as const) {
    if (!f[k].trim()) e[k] = copy.required;
  }
  if (!f.linkUrl.trim()) e.linkUrl = copy.required;
  else if (!looksLikeUrl(f.linkUrl)) e.linkUrl = copy.invalidUrl;
  if (f.categories.length === 0) e.categories = copy.pickCategory;
  if (!f.capacityConfirmed) e.capacityConfirmed = copy.confirmCapacity;
  return e;
}

function ProviderEditor({
  me,
  personId,
  provider,
}: {
  me: Me;
  personId: string;
  provider: ProviderProfile | null;
}) {
  const queryClient = useQueryClient();
  const { data: categories } = useQuery(categoriesQuery);
  const [form, setForm] = useState<ProviderForm>(() =>
    provider ? fromProfile(me, provider) : emptyForm(me),
  );
  const [errors, setErrors] = useState<Errors>({});
  const [saving, setSaving] = useState(false);
  const levelLocked = provider?.publishedAt != null;

  useEffect(() => {
    if (provider) setForm(fromProfile(me, provider));
  }, [provider]); // reload the form only when the saved listing changes

  const set = <K extends keyof ProviderForm>(key: K, value: ProviderForm[K]) => {
    setForm((f) => ({ ...f, [key]: value }));
    setErrors((e) => ({ ...e, [key]: undefined }));
  };

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    const found = validate(form);
    setErrors(found);
    if (Object.keys(found).length > 0) return;
    setSaving(true);
    const problem = await saveProvider(form);
    setSaving(false);
    if (problem) {
      toast.error(
        problem === "levelLocked"
          ? copy.levelLocked
          : problem === "closed"
            ? copy.closed
            : copy.saveError,
      );
      return;
    }
    toast.success(copy.saved);
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: myProviderQuery(personId).queryKey }),
      queryClient.invalidateQueries({ queryKey: meQueryOptions.queryKey }),
    ]);
  }

  return (
    <form onSubmit={onSubmit} noValidate className="space-y-6">
      <section className="grid gap-4 sm:grid-cols-2">
        <Field id="firstName" label={copy.firstName} error={errors.firstName}>
          <Input
            id="firstName"
            autoComplete="given-name"
            value={form.firstName}
            onChange={(e) => set("firstName", e.target.value)}
          />
        </Field>
        <Field id="lastName" label={copy.lastName} error={errors.lastName}>
          <Input
            id="lastName"
            autoComplete="family-name"
            value={form.lastName}
            onChange={(e) => set("lastName", e.target.value)}
          />
        </Field>
        <Field id="businessName" label={copy.businessName} error={errors.businessName}>
          <Input
            id="businessName"
            autoComplete="organization"
            maxLength={120}
            value={form.businessName}
            onChange={(e) => set("businessName", e.target.value)}
          />
        </Field>
        <Field id="linkUrl" label={copy.linkUrl} hint={copy.linkUrlHint} error={errors.linkUrl}>
          <Input
            id="linkUrl"
            type="url"
            inputMode="url"
            autoComplete="url"
            placeholder="example.com"
            maxLength={300}
            value={form.linkUrl}
            onChange={(e) => set("linkUrl", e.target.value)}
          />
        </Field>
      </section>

      <Field id="whatWeDo" label={copy.whatWeDo} hint={copy.whatWeDoHint} error={errors.whatWeDo}>
        <Textarea
          id="whatWeDo"
          rows={3}
          maxLength={1000}
          value={form.whatWeDo}
          onChange={(e) => set("whatWeDo", e.target.value)}
        />
      </Field>
      <Field
        id="whoWeServe"
        label={copy.whoWeServe}
        hint={copy.whoWeServeHint}
        error={errors.whoWeServe}
      >
        <Textarea
          id="whoWeServe"
          rows={2}
          maxLength={500}
          value={form.whoWeServe}
          onChange={(e) => set("whoWeServe", e.target.value)}
        />
      </Field>
      <Field id="proofPoints" label={copy.proofPoints} hint={copy.proofPointsHint}>
        <Textarea
          id="proofPoints"
          rows={2}
          maxLength={1000}
          value={form.proofPoints}
          onChange={(e) => set("proofPoints", e.target.value)}
        />
      </Field>

      <fieldset className="space-y-3">
        <legend className="text-sm font-medium">{copy.categories}</legend>
        <p className="text-xs text-muted-foreground">{copy.categoriesHint}</p>
        <ul className="grid gap-3 sm:grid-cols-2">
          {(categories ?? []).map((c) => {
            const id = `pcat-${c.slug}`;
            return (
              <li key={c.slug} className="flex items-start gap-3">
                <Checkbox
                  id={id}
                  className="mt-0.5"
                  checked={form.categories.includes(c.slug)}
                  onCheckedChange={(v) =>
                    set(
                      "categories",
                      v === true
                        ? [...form.categories, c.slug]
                        : form.categories.filter((s) => s !== c.slug),
                    )
                  }
                />
                <Label htmlFor={id} className="text-sm font-normal leading-snug">
                  {c.label}
                </Label>
              </li>
            );
          })}
        </ul>
        {errors.categories && <p className="text-xs text-destructive">{errors.categories}</p>}
      </fieldset>

      <fieldset className="space-y-3">
        <legend className="text-sm font-medium">{copy.level}</legend>
        <RadioGroup
          value={form.level}
          onValueChange={(v) => set("level", v as ProviderLevel)}
          disabled={levelLocked}
          className="grid gap-3 sm:grid-cols-2"
        >
          {(["directory", "matching"] as const).map((level) => (
            <Label
              key={level}
              htmlFor={`level-${level}`}
              className={cn(
                "flex cursor-pointer gap-3 rounded-lg border p-4 font-normal",
                form.level === level && "border-primary",
                levelLocked && "cursor-not-allowed opacity-70",
              )}
            >
              <RadioGroupItem id={`level-${level}`} value={level} className="mt-0.5" />
              <span className="space-y-1">
                <span className="block text-sm font-medium">{copy.levels[level].label}</span>
                <span className="block text-xs text-muted-foreground">
                  {copy.levels[level].body}
                </span>
              </span>
            </Label>
          ))}
        </RadioGroup>
        {levelLocked && <p className="text-xs text-muted-foreground">{copy.levelLocked}</p>}
      </fieldset>

      <section className="space-y-3">
        <div className="flex items-start gap-3">
          <Checkbox
            id="freeConsultation"
            className="mt-0.5"
            checked={form.offersFreeConsultation}
            onCheckedChange={(v) => set("offersFreeConsultation", v === true)}
          />
          <Label htmlFor="freeConsultation" className="text-sm font-normal leading-snug">
            {copy.freeConsultation}
          </Label>
        </div>
        {form.offersFreeConsultation && (
          <Field
            id="consultationDetails"
            label={copy.consultationDetails}
            hint={copy.consultationDetailsHint}
          >
            <Input
              id="consultationDetails"
              maxLength={500}
              value={form.consultationDetails}
              onChange={(e) => set("consultationDetails", e.target.value)}
            />
          </Field>
        )}
      </section>

      <section className="space-y-4 rounded-2xl border bg-muted/40 p-5">
        <p className="text-sm text-muted-foreground">{expo.providerExpectations}</p>
        <div className="flex items-start gap-3">
          <Checkbox
            id="capacity"
            className="mt-0.5"
            checked={form.capacityConfirmed}
            onCheckedChange={(v) => set("capacityConfirmed", v === true)}
          />
          <Label htmlFor="capacity" className="text-sm font-normal leading-snug">
            {expo.capacityCheckbox}
          </Label>
        </div>
        {errors.capacityConfirmed && (
          <p className="text-xs text-destructive">{errors.capacityConfirmed}</p>
        )}
      </section>

      <Button type="submit" disabled={saving} className="w-full sm:w-auto">
        {provider ? copy.save : copy.submit}
      </Button>
    </form>
  );
}

function Field({
  id,
  label,
  hint,
  error,
  children,
}: {
  id: string;
  label: string;
  hint?: string | undefined;
  error?: string | undefined;
  children: ReactNode;
}) {
  return (
    <div className="space-y-1.5">
      <Label htmlFor={id}>{label}</Label>
      {children}
      {error ? (
        <p className="text-xs text-destructive">{error}</p>
      ) : (
        hint && <p className="text-xs text-muted-foreground">{hint}</p>
      )}
    </div>
  );
}
