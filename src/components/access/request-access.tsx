import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Textarea } from "@/components/ui/textarea";
import type { Role } from "@/hooks/use-me";
import { REQUEST_TICKETS, myRequestQuery, requestAccess } from "@/lib/access";
import { noAccess as copy } from "@/lib/copy";

/**
 * "I bought a ticket": the person says which ticket (and the email they used in Bevy, if it's not
 * their sign-in email); an organizer matches it to a Bevy ticket in /admin. Bevy masks emails, so
 * the match fits the mask (first letter, length, domain) and an organizer confirms it.
 * One request waits at a time.
 */
export function RequestAccess({ personId }: { personId: string }) {
  const queryClient = useQueryClient();
  const { data: latest, isPending } = useQuery(myRequestQuery(personId));
  const [open, setOpen] = useState(false);
  const [ticket, setTicket] = useState<Role>("attendee");
  const [orderEmail, setOrderEmail] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);

  if (isPending) return null;
  if (latest?.status === "pending") {
    return <p className="rounded-xl border bg-muted/50 p-4 text-sm">{copy.requestPending}</p>;
  }

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const problem = await requestAccess(personId, ticket, orderEmail, note).catch(
      () => "other" as const,
    );
    if (problem) toast.error(problem === "duplicate" ? copy.requestDuplicate : copy.requestError);
    await queryClient.invalidateQueries({ queryKey: myRequestQuery(personId).queryKey });
    setBusy(false);
  }

  return (
    <div className="space-y-3 text-left">
      {latest?.status === "declined" && (
        <p className="rounded-xl border bg-muted/50 p-4 text-sm">{copy.requestDeclined}</p>
      )}
      {!open ? (
        <div className="space-y-2 text-center">
          <p className="text-sm text-muted-foreground">{copy.requestPrompt}</p>
          <p className="text-xs text-muted-foreground">{copy.requestHint}</p>
          <Button variant="outline" onClick={() => setOpen(true)}>
            {copy.requestCta}
          </Button>
        </div>
      ) : (
        <form onSubmit={submit} className="space-y-4 rounded-xl border bg-card p-4">
          <fieldset className="space-y-2">
            <legend className="mb-2 text-sm font-medium">{copy.requestTitle}</legend>
            <RadioGroup value={ticket} onValueChange={(v) => setTicket(v as Role)}>
              {REQUEST_TICKETS.map((t) => (
                <div key={t} className="flex items-center gap-2">
                  <RadioGroupItem id={`ticket-${t}`} value={t} />
                  <Label htmlFor={`ticket-${t}`} className="text-sm font-normal">
                    {copy.requestTickets[t]}
                  </Label>
                </div>
              ))}
            </RadioGroup>
          </fieldset>
          <div className="space-y-1">
            <Label htmlFor="order-email">{copy.requestOrderEmail}</Label>
            <Input
              id="order-email"
              type="email"
              maxLength={254}
              value={orderEmail}
              onChange={(e) => setOrderEmail(e.target.value)}
            />
            <p className="text-xs text-muted-foreground">{copy.requestOrderEmailHint}</p>
          </div>
          <div className="space-y-1">
            <Label htmlFor="request-note">{copy.requestNote}</Label>
            <Textarea
              id="request-note"
              maxLength={500}
              rows={2}
              value={note}
              onChange={(e) => setNote(e.target.value)}
            />
          </div>
          <div className="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
            <Button type="button" variant="ghost" onClick={() => setOpen(false)}>
              {copy.requestCancel}
            </Button>
            <Button type="submit" disabled={busy}>
              {copy.requestSubmit}
            </Button>
          </div>
        </form>
      )}
    </div>
  );
}
