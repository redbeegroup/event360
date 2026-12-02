'use client';

import { createContext, ReactNode, useActionState, useEffect, useRef, useState } from 'react';
import { useFormStatus } from 'react-dom';
import type { FormState } from '../actions';

/** Counts the saves this form has finished, so an editor inside it can reload its rows from the saved ones (and only then). */
export const SavesContext = createContext(0);

function SubmitButton({ label, variant, busy }: { label: string; variant?: 'secondary' | 'danger' | 'gold'; busy?: boolean }) {
  const { pending: sending } = useFormStatus();
  const pending = sending || !!busy;
  return (
    <button type="submit" className={variant === 'gold' ? 'btn-gold' : variant} disabled={pending} aria-busy={pending}>
      {pending ? '…' : label}
    </button>
  );
}

/** A form bound to a server action; shows its error/problems/ok message and an optional result block. */
export function ActionForm({
  action,
  submitLabel,
  children,
  variant,
  confirm,
  reviewConfirm,
  errorText,
  okText,
  inviteLabels,
  className,
  id,
  scrollResult,
  submitHidden,
}: {
  action: (state: FormState, fd: FormData) => Promise<FormState>;
  submitLabel: string;
  children?: ReactNode;
  /** gold = the page's single main action; omitted = navy filled. */
  variant?: 'secondary' | 'danger' | 'gold';
  confirm?: string;
  /**
   * For a save that can send a published event to review. On submit the same action is first called with `dryRun=1`
   * (nothing is written); only when it answers `wouldReview` is this text asked, and cancelling keeps every typed value.
   * A dry run that fails (network, validation) goes straight to the ordinary save so its usual error shows.
   */
  reviewConfirm?: string;
  errorText?: Record<string, string>;
  okText?: Record<string, string>;
  /** When the action returns data.inviteUrl, show it with these labels and a copy button. */
  inviteLabels?: { text: string; copy: string };
  className?: string;
  /** Lets a button elsewhere on the page submit this form (`form` attribute). */
  id?: string;
  /** Scroll the result message into view when the action returns (for forms submitted from a far-away button). */
  scrollResult?: boolean;
  /** Keeps the form (and its result message) but takes the button away, e.g. a reset that has nothing left to reset. */
  submitHidden?: boolean;
}) {
  const [actionState, formAction, isPending] = useActionState(action, {} as FormState);
  // A "dry run" the server answered as a finished save (no dry-run key in its reply) is shown as that save, never repeated
  const [finished, setFinished] = useState<FormState | null>(null);
  const state = finished ?? actionState;
  const [counted, setCounted] = useState(actionState);
  const [saves, setSaves] = useState(0);
  if (counted !== actionState) {
    setCounted(actionState);
    if (actionState.ok === 'saved' || actionState.ok === 'rereview') setSaves((n) => n + 1);
  }
  const result = useRef<HTMLDivElement>(null);
  const [checking, setChecking] = useState(false);
  const checked = useRef(false); // the next submit already passed the review check
  useEffect(() => {
    if (scrollResult && (state.error || state.ok || state.problems?.length)) result.current?.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }, [scrollResult, state]);
  return (
    <form
      action={formAction}
      id={id}
      inert={checking}
      onChange={() => { checked.current = false; }}
      data-pending={isPending || checking ? 'true' : undefined}
      className={className}
      onSubmit={(e) => {
        if (checked.current) {
          checked.current = false;
          setFinished(null);
          return;
        }
        if (confirm && !window.confirm(confirm)) {
          e.preventDefault();
          return;
        }
        if (!reviewConfirm) return;
        e.preventDefault();
        const form = e.currentTarget;
        if (checking) return;
        setFinished(null);
        const fd = new FormData(form);
        fd.set('dryRun', '1');
        // The question never carries the picture itself: a one-byte stand-in is enough for "a new file was chosen"
        for (const [k, v] of [...fd.entries()]) if (v instanceof File) fd.set(k, v.size > 0 ? new File([new Uint8Array(1)], v.name) : v);
        setChecking(true);
        action({}, fd)
          .then((r) => {
            if (r.ok === 'wouldReview') return window.confirm(reviewConfirm);
            if (r.ok && r.ok !== 'noReview' && !r.error && !r.problems?.length) { setFinished(r); return false; }
            return true;
          }, () => true)
          .then((go) => {
            setChecking(false);
            if (!go) return;
            checked.current = true;
            form.requestSubmit();
            checked.current = false; // the submit event ran synchronously; if native validation blocked it, the next submit asks again
          });
      }}
    >
      <div ref={result}>
      {state.error && <div className="error">{errorText?.[state.error] ?? state.error}</div>}
      {state.problems?.length ? (
        <div className="error">
          <ul className="fine-list">{state.problems.map((p) => <li key={p}>{p}</li>)}</ul>
        </div>
      ) : null}
      {state.ok && <div className="ok">{okText?.[state.ok] ?? state.ok}</div>}
      {typeof state.data?.inviteUrl === 'string' && inviteLabels && (
        <div className="ok">
          {typeof state.data.name === 'string' && <strong>{state.data.name}</strong>}
          <p style={{ margin: '6px 0' }}>{inviteLabels.text}</p>
          <CopyBox value={state.data.inviteUrl} label={inviteLabels.copy} />
        </div>
      )}
      </div>
      <SavesContext.Provider value={saves}>{children}</SavesContext.Provider>
      {!submitHidden && <SubmitButton label={submitLabel} variant={variant} busy={checking} />}
    </form>
  );
}

export function CopyBox({ value, label }: { value: string; label: string }) {
  return (
    <div className="field">
      <div className="code">{value}</div>
      <button type="button" className="secondary" style={{ marginTop: 6 }} onClick={() => navigator.clipboard?.writeText(value)}>
        {label}
      </button>
    </div>
  );
}
