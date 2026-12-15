import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { toast } from "sonner";

import { Notice, formatDate } from "@/components/admin/shared";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { useMe } from "@/hooks/use-me";
import {
  type EmailList,
  adminEmailListsQuery,
  adminEmailSendsQuery,
  adminEmailSyncStatusQuery,
  sendEmail,
  syncEmailLists,
} from "@/lib/admin";
import { admin as copy, newsletterEmail } from "@/lib/copy";
import { cn } from "@/lib/utils";

const SUBJECT_MAX = 150;
const BODY_MAX = 10_000;

/**
 * Emails. Organizers write an email here and send it to a list (a test to themselves first);
 * the email-lists-sync function delivers it through Resend, which adds the unsubscribe link. The
 * lists fill themselves from roles: this also shows who is on each and whether Resend has caught
 * up. Real organizers only (the DB refuses the demo).
 */
export function EmailsTab() {
  const lists = useQuery(adminEmailListsQuery);
  if (lists.isPending) return <Skeleton className="h-32 w-full rounded-2xl" />;
  if (lists.isError) return <Notice>{copy.error}</Notice>;
  return (
    <div className="space-y-8">
      <Compose lists={lists.data} />
      <Sends />
      <Lists lists={lists.data} />
    </div>
  );
}

function Compose({ lists }: { lists: EmailList[] }) {
  const queryClient = useQueryClient();
  const { data: me } = useMe();
  const [listKey, setListKey] = useState("");
  const [subject, setSubject] = useState("");
  const [body, setBody] = useState("");
  const [busy, setBusy] = useState(false);

  const list = lists.find((l) => l.key === listKey) ?? lists[0];
  const written = subject.trim() !== "" && body.trim() !== "";

  async function send(test: boolean) {
    if (!list || !written) return;
    if (!test && !window.confirm(copy.emailsConfirmSend(subject.trim(), list.name, list.people)))
      return;
    setBusy(true);
    const problem = await sendEmail(list.key, subject, body, test).catch(() => "other" as const);
    if (problem) toast.error(copy.emailsSendErrors[problem]);
    else if (test) toast.success(copy.emailsTestQueued(me?.email ?? ""));
    else {
      toast.success(copy.emailsSendQueued);
      setSubject("");
      setBody("");
    }
    await queryClient.invalidateQueries({ queryKey: adminEmailSendsQuery.queryKey });
    setBusy(false);
  }

  return (
    <section className="space-y-4">
      <h2 className="font-display font-bold uppercase tracking-tight">{copy.emailsCompose}</h2>
      <div className="grid gap-6 lg:grid-cols-2">
        <form className="space-y-4 surface p-4" onSubmit={(e) => e.preventDefault()}>
          <div className="space-y-2">
            <Label htmlFor="email-list">{copy.emailsTo}</Label>
            <select
              id="email-list"
              className="h-10 w-full rounded-full border-2 border-input bg-background px-4 text-sm"
              value={list?.key ?? ""}
              onChange={(e) => setListKey(e.target.value)}
            >
              {lists.map((l) => (
                <option key={l.key} value={l.key}>
                  {copy.emailsToOption(l.name, l.people)}
                </option>
              ))}
            </select>
          </div>
          <div className="space-y-2">
            <Label htmlFor="email-subject">{copy.emailsSubject}</Label>
            <Input
              id="email-subject"
              maxLength={SUBJECT_MAX}
              value={subject}
              onChange={(e) => setSubject(e.target.value)}
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="email-body">{copy.emailsMessage}</Label>
            <Textarea
              id="email-body"
              rows={12}
              maxLength={BODY_MAX}
              value={body}
              onChange={(e) => setBody(e.target.value)}
            />
            <p className="text-xs text-muted-foreground">{copy.emailsMessageHint}</p>
          </div>
          {list && !list.ready && (
            <p className="text-xs text-destructive">{copy.emailsSendErrors.notReady}</p>
          )}
          {me?.email && (
            <p className="text-xs text-muted-foreground">{copy.emailsReplyTo(me.email)}</p>
          )}
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              variant="outline"
              disabled={busy || !written || !list}
              onClick={() => send(true)}
            >
              {copy.emailsSendTest}
            </Button>
            <Button
              type="button"
              disabled={busy || !written || !list?.ready || list.people === 0}
              onClick={() => send(false)}
            >
              {copy.emailsSend(list?.people ?? 0)}
            </Button>
          </div>
        </form>
        <div className="space-y-2">
          <p className="text-sm font-medium">{copy.emailsPreview}</p>
          <iframe
            title={copy.emailsPreview}
            sandbox=""
            className="h-[38rem] w-full rounded-2xl border bg-white"
            srcDoc={newsletterEmail.html(
              { subject: subject.trim() || copy.emailsSubject, body: body || copy.emailsMessage },
              "#", // shown as recipients see it; Resend puts each person's own link there
            )}
          />
        </div>
      </div>
    </section>
  );
}

function Sends() {
  // While something is on its way, keep checking.
  const { data: sends = [] } = useQuery({
    ...adminEmailSendsQuery,
    refetchInterval: (q) =>
      q.state.data?.some((s) => s.status === "queued" || s.status === "sending") ? 3_000 : false,
  });
  return (
    <section className="space-y-3">
      <h2 className="font-display font-bold uppercase tracking-tight">{copy.emailsSent}</h2>
      {sends.length === 0 ? (
        <p className="text-sm text-muted-foreground">{copy.emailsNoSends}</p>
      ) : (
        <ul className="divide-y rounded-2xl border text-sm">
          {sends.map((s) => {
            const bad = s.status === "failed" || s.status === "unknown";
            return (
              <li key={s.id} className="space-y-1 px-4 py-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="min-w-0 break-words font-medium">
                    {s.subject}
                    {s.isTest && (
                      <Badge variant="outline" className="ml-2 font-normal">
                        {copy.emailsTestBadge}
                      </Badge>
                    )}
                  </span>
                  <span
                    className={cn("text-xs", bad ? "text-destructive" : "text-muted-foreground")}
                  >
                    {copy.emailsSendStatus[s.status] ?? s.status}
                  </span>
                </div>
                <p className="text-xs text-muted-foreground">
                  {copy.emailsSentLine(
                    s.listName,
                    s.isTest ? null : s.recipients,
                    s.sender,
                    formatDate(s.createdAt, true),
                  )}
                </p>
                {s.status === "failed" && s.error && (
                  <p className="break-words text-xs text-destructive">{s.error}</p>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}

function Lists({ lists }: { lists: EmailList[] }) {
  const queryClient = useQueryClient();
  // While people are waiting to sync, keep the counts fresh.
  const status = useQuery({
    ...adminEmailSyncStatusQuery,
    refetchInterval: (q) => ((q.state.data?.pending ?? 0) > 0 ? 15_000 : false),
  });
  const [busy, setBusy] = useState(false);
  const s = status.data;

  async function sync() {
    setBusy(true);
    try {
      if (await syncEmailLists()) toast.success(copy.emailsSyncStarted);
      else toast.error(copy.emailsSyncNotStarted);
      await queryClient.invalidateQueries({ queryKey: adminEmailSyncStatusQuery.queryKey });
      await queryClient.invalidateQueries({ queryKey: adminEmailListsQuery.queryKey });
    } catch (e) {
      console.error(e);
      toast.error(copy.error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="font-display font-bold uppercase tracking-tight">{copy.emailsLists}</h2>
        <Button size="sm" variant="outline" disabled={busy} onClick={sync}>
          {copy.emailsSync}
        </Button>
      </div>

      {s &&
        (s.lastRunOk === false ? (
          <div className="space-y-1 rounded-2xl border border-destructive/40 bg-destructive/5 p-3 text-sm text-destructive">
            <p className="font-medium">
              {copy.emailsFailing(s.lastSuccessAt ? formatDate(s.lastSuccessAt, true) : null)}
            </p>
            {s.lastError && <p className="break-words text-xs opacity-80">{s.lastError}</p>}
          </div>
        ) : (
          <p className="text-xs text-muted-foreground">
            {s.pending > 0
              ? copy.emailsPending(s.pending)
              : s.lastRunAt
                ? copy.emailsUpToDate(formatDate(s.lastRunAt, true))
                : copy.emailsNever}
            {s.failing > 0 && ` ${copy.emailsRejected(s.failing)}`}
          </p>
        ))}

      <div className="surface overflow-hidden">
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b text-left text-xs text-muted-foreground">
              <th className="px-4 py-2 font-medium">{copy.emailsList}</th>
              <th className="px-4 py-2 text-right font-medium">{copy.emailsPeople}</th>
            </tr>
          </thead>
          <tbody>
            {lists.map((l) => (
              <tr key={l.key} className="border-b last:border-0">
                <td className="px-4 py-2.5 font-medium">
                  {l.name}
                  {!l.ready && (
                    <span className="block break-words text-xs font-normal text-destructive">
                      {copy.emailsNotInResend}
                      {l.error && `: ${l.error}`}
                    </span>
                  )}
                </td>
                <td className="px-4 py-2.5 text-right tabular-nums">
                  {l.people}
                  {l.ready && l.inResend !== l.people && (
                    <span className="block text-xs text-muted-foreground">
                      {copy.emailsInResend(l.inResend)}
                    </span>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="text-xs text-muted-foreground">{copy.emailsRules}</p>
    </section>
  );
}
