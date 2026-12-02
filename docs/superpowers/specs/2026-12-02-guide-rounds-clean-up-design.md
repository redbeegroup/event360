# Clean-up after the three guide rounds — design

Date: 2026-12-02. Status: approved and built.

Changes during the build:
- **Sign-in grace period.** The two sign-ins that come out of a grace period exclude each other (see the decision
  below; changed after the security review). The app had to change too: it retries a lost renewal once, only when
  the server has announced that it supports the grace period, and it never presents the same key a third time.
  Honest cost: if a thief uses a stolen key first and the owner's app presents it within 60 seconds, the theft is
  caught at the next renewal (up to about 15 minutes) instead of at once.
- **"Check only" requests** are refused on every route that does not support them, so a check can never save.
- **Saves and approvals take turns** on an event, so a change saved during an approval goes back to review.
- **Seat numbers were left alone.** Only "N tickets left" uses Myanmar digits; tickets and the seat picker keep
  showing the same seat labels.
- **Countdown:** minutes and hours round to the nearest unit; days are calendar days in Myanmar time.
- The event details form sends only what changed, and line breaks are normalised, so a save with no edits never
  asks for review.
- Run-through on a local copy only.

Known and left for later: the seat map editor still decides on review without taking its turn with approvals; a
change saved just before an approval is published with it (would need the review page to check a version); the
portal can still sign a staff member out everywhere if three or more of its requests renew at the same instant
(was already so; two no longer do it); sign-in records are never cleaned up; the index on sign-in records is built
in one step (fine while that table is small); a small gap under "+N more" on the home banner.

The event guide, the conference guide and the event community are live. This pass closes the leftovers recorded in
those three designs. No new features.

## Not in this pass

Door staff seeing groups and organizers moderating from their phone; auto-hiding reported posts; go-live
preparation; anything that changes what attendees or organizers can do.

## Must not happen

- The sign-in change making a stolen sign-in key usable for longer than the grace period, or more than once.
- Any change to who can see what in the community features.
- An event taken off sale by a save that changed nothing, or left on sale after a real change by an unverified
  organizer that today goes to review.
- Existing app versions breaking against the changed server.

## Decision made with the owner

**Unexpected sign-outs: a short grace period.** For 60 seconds after a sign-in key is swapped, the server accepts
the previous key once more and issues a fresh pair.

How it works: a refresh token row records when it was swapped and whether its grace was used. Presenting a swapped
token within 60 seconds, with grace unused, returns a new pair and marks the grace used; the pair issued by the
first swap and the pair issued by the retry then exclude each other: as soon as one of them is renewed, the other
stops working, and presenting it ends every session of that user. Presenting the swapped key again, or after
60 seconds, is treated exactly as today: every session of that user is ended.

(Changed during the build after the security review: letting both pairs live on would have given someone with a
stolen key a session that is never detected. With the pairs excluding each other, a stolen key used in the grace
period is caught at the next renewal, as it was before this change.)

Correction to what was said in conversation: the server cannot tell which phone presents a key (sign-in keys are
not tied to a device), so the rule is "once", not "from the same phone". The cost is unchanged: someone holding a
stolen key can use it once within 60 seconds of the owner's app renewing.

## What gets fixed

### Server (`apps/api`)
1. The grace period above (additive migration: two columns on refresh tokens). Tests: lost-reply retry succeeds
   once; a second retry and a retry after 60 s end all sessions; the pair from the first swap still works;
   concurrent double refresh ends up with working sessions.
2. Approving or publishing an event reads its community settings under the same row lock the settings save uses,
   so a mode change during approval cannot leave listed-by-default with no start date.
3. The FAQ, gallery and line-up editors on events without the conference guide send a published event of an
   unverified organizer back to review only when the list actually changed (same comparison the guide editors
   use). A real change still goes to review.
4. A dry-run answer for the editors that can trigger review: the portal can ask "would this save send the event
   to review?" without saving. (Or the same comparison exposed in the staff detail — builder's choice.)
5. The admin review responses include the event's conference-guide content (groups, session extras, day
   introductions, public info cards) and community settings (on/off, list mode, companies public or not, the
   public companies), so they can be shown for review.
6. Attendees list: filter by group (`group=<id>`), for events with the conference guide on.
7. "Where I am listed": one endpoint returning the signed-in person's own listing state for each event they hold
   a usable ticket to (event id, title, state, source) — replaces the app's per-event fetching.
8. Ticket and seat counts sent as numbers stay numbers; no server change for digits (the apps format them).

### Portal (`apps/web`)
9. Admin review page shows the conference-guide content and community settings from item 5.
10. Before a save that will send a published event to review, the organizer sees a confirm step saying so (from
    item 4). Saves that will not trigger review are unchanged.
11. Guest list: filter by group. The "Saved" message on the per-person group control stays visible after a
    change. Removing a speaker who is on sessions no longer discards unsaved edits in the sessions form (the
    form keeps its typed values and only drops the removed speaker's ticks).

### App (`mobile/packages/core`, `mobile/apps/user_app`)
12. Search results show the excerpt in the app's language when that text exists, for sessions, speakers and FAQ
    (already so for day introductions, groups and info cards).
13. Myanmar screens show Myanmar digits for "N tickets left" and for seat row and seat numbers where the label is
    built by the app (labels typed by the organizer are shown as typed).
14. Round-one visual items: on a cancelled event's guide "Show ticket" is an outline button, not gold; the
    "+N more" line on the home banner uses the normal caption size in Myanmar with no gap; the countdown rounds
    to the nearest unit ("Starts in 3 hours" at 2 h 40 min) instead of always down.
15. "Where you are listed" on My profile uses the new endpoint (item 7) and names every event, with no "and N
    more".
16. The app's sign-in renewal needs no change for the grace period; a test pins that a retry after a lost reply
    keeps the person signed in against the new server behaviour.

## Testing

API e2e for items 1–7; portal typecheck, build and a browser walk of items 9–11 against a local server; unit and
widget tests for items 12–16; existing suites pass (existing tests changed only where an item deliberately changes
the behaviour they pin, each named in the report). Run-through on a local copy with screenshots of the changed
screens. Local test database only.

## Left to the builder

Column and endpoint names, the dry-run mechanism, layout of the admin review additions, exact Myanmar wording.
