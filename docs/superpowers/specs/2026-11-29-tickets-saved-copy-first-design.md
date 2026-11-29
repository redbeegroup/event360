# Tickets: saved copy first — design (small change)

Date: 2026-11-29. Status: approved and built.

Change during the build: a session check that fails for any reason other than "signed out" (for example venue Wi-Fi
answering with its login page) now keeps the buyer signed in on the saved copy, as being offline already did; and the
"Happening today" card also shows from the saved copy while the update is pending.

## Why

At the door, on a weak signal, the buyer app waits for the server twice (who am I, then my tickets) before it falls
back to the tickets saved on the phone — up to about a minute — and a server error (5xx) gives no fallback at all.

## What changes (buyer app only, `mobile/apps/user_app`; no server change)

1. **Saved tickets show at once.** When the tickets list starts loading and the phone holds a saved copy that
   provably belongs to the signed-in person, that copy is shown immediately, before the session check and the
   tickets request finish. "Provably": a sign-in token is stored, the user id is known without the network (the
   token's `sub`, else the id stored at the last sign-in), and the saved copy's owner tag equals that id. An
   untagged copy, a copy with an unknown owner, or an unknown user id gets no early display (the existing, slower
   path still applies to them exactly as today).
2. **Quiet update.** While the live answer is pending a small "Updating…" line shows on the Tickets tab. The fresh
   list replaces the saved one when it arrives and is written to the cache as today.
3. **Any failure keeps the saved copy.** Timeouts, no connection, 5xx and any other non-401 error fall back to the
   saved copy with the existing "Saved copy" label (today only network errors do). When the session turns out to
   be signed out (401 / session resolves to null) the list is dropped as today. When the session resolves to a
   different user than the early copy's owner, the early list is dropped before anything else is shown.
4. The ticket screen (QR) and the event guide work from the early list too: opening them during the pending
   update must not show a spinner or an error when the early copy contains the ticket.

## Must not happen

- A saved copy shown to anyone but its owner (round-one rules stay; the early display is stricter than the fallback).
- The early copy overwriting a fresh answer, or the cache being written from the early copy.
- A fetch that fails after the account changed relabelling the new account's list (existing `current()` guard).
- The "Updating…" line staying forever, or a failed update leaving neither tickets nor a retry.

## Approaches

1. **Early display inside the tickets notifier (chosen).** Smallest change; session logic untouched.
2. Make the session itself resolve from the token first and confirm in the background. Speeds up every screen but
   changes sign-in state for the whole app; too wide for this fix.

## Testing

Widget/unit tests with the fake API: early display before a slow `me()`/`myTickets()` completes; fresh list
replaces it; 5xx and timeout keep the copy with the label; 401 drops it; copy tagged for another user, untagged
copy and unknown user id get no early display; session resolving to a different user drops the early list; ticket
screen and guide open from the early list; the Updating line appears and goes; cache not written from the early
copy. Existing account-isolation and guide tests pass unchanged.
