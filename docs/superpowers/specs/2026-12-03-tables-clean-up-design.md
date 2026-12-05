# Clean-up after the two table projects — design

Date: 2026-12-03. Status: approved and built (on dev; prod when the owner asks).

Table seating and sharing a table's tickets are live. This pass closes the leftovers recorded in those two
designs ("Known and left for later"). One small new setting (the cut-off below); otherwise no new features.

## Not in this pass

A waiting list for whole tables; organizers drawing their own layouts; food and drinks; anything that changes who
can see what; the "no rollback" limit of the two releases; the host's display name appearing in the notice to a
typed number (a guest needs to know who invited them); the fact that about 17 accounts can use up the daily text
ceiling (the ceiling becomes adjustable, which is the remedy available).

Dropped after the builder check: **changing how guest-ticket orders for tables are counted.** It would rewrite
existing records on prod, change what order lists show for a guest table (1 instead of 10), and fix nothing
anyone sees, since stock is counted from seats and guest tickets are outside revenue.

## Must not happen

- Any change to check-in results, the offline decision at the door, or the upload of offline scans.
- A host stopped from SENDING a place they still hold, or from renaming a guest, by the new cut-off.
- The cut-off applying to events whose organizer has not switched it on, or changing ordinary passing-on.
- Anyone seeing an organization's payments who cannot see its payouts today (owners and finance only).
- The text ceiling being changed by anyone but the platform admin.
- A false alarm at the door: the full-screen notice shown for a scan that was in fact fine (for example a resend
  after a dropped connection), or lost because the app was restarted before it was dismissed.
- Maps saved before this pass loading or validating differently; a dragged table saved at a position the
  validator would refuse; dragging changing how the map behaves on any other screen.

## Decision made with the owner

**The offline door gap: both remedies.** When a door device was offline, a guest whose place was taken back can
still get in on the old code, and the new guest too.
- **Always:** when the device reconnects and the server rejects a scan the device had accepted, door staff get a
  full-screen notice they must dismiss.
- **Optional, per event:** the organizer can close changes before the start. Off by default.

Calls made by the designer, for the owner to correct:
- The cut-off counts from the event's start (the first day of a multi-day event) and stays closed for the whole
  run. It stops take-back and send-to-someone-else only. Sending a place not yet sent, renaming a guest and giving
  a sent place away fully stay possible, because none of them changes the code. Changing the setting is not sent
  to review and not specially logged, exactly like the passing-on settings next to it.
- The notice covers scans the device accepted that came back not valid, cancelled, refunded or passed on. A scan
  that came back "already checked in" stays in today's banner and list (two doors scanning one ticket, or a
  resend after a dropped connection, are common and harmless).
- Payments an organizer made to Event 360 are listed for the people who can see payouts today (owners and
  finance), without the admin's internal note.
- Undo in the map editor covers the last move only.

## What gets fixed

### Server (`apps/api`)
1. **Cut-off.** `Event.placeChangesCloseHours` (null = off; 0–168) with the other ticket settings (owners and
   managers). Take-back and send-to refuse with 409 `PLACE_CHANGES_CLOSED` once `now >= startsAt - hours`,
   checked after `EVENT_ENDED` and `ALREADY_CHECKED_IN`. A rename (send-to with the same number) is decided
   before this check and stays allowed. The places view returns `changesCloseAt` when set and a separate
   `canRename`; `canTakeBack` is false with that reason after the cut-off. Additive migration with a lock timeout.
2. **Door notice: no server change.** A rejected sync answer already carries the reason and the ticket as it is
   now, including who holds it now. The device keeps what it showed at the time.
3. **Payments received, per payment.** The existing organization payouts summary (and its download) gains
   `received[]`: date, amount, reference, newest first. Same roles as today; no new route.
4. **Text ceiling as a setting.** `platformPlaceTextsDaily` in the stored SMS settings (0–5000, default 500; 0
   stops these texts) on the existing admin SMS settings endpoints, recorded in the settings audit entry.
   Replaces the constant; tests keep their own override.
5. **One "Guest of" rule for organizers.** For a guest ticket that was sent on, the attendee list, the guest-ticket
   list and the attendee download all name the host as: the organizer's own guest name for that ticket, else the
   host's profile name, else the masked number. The door keeps its rule (profile name first).
6. **The unreliable test.** A time-boxed hunt: run the suite repeatedly under load to find the test that failed
   once; fix its cause (shared-database assumptions or timing), not its assertion. If it does not reappear in
   the time box, say so and stop.

### Portal (`apps/web`)
7. Event ticket settings: "Close changes to shared places" (off, or hours before the start), next to the
   passing-on settings, with one line saying what stays possible.
8. Organizer payout history: one line per payment made to Event 360, replacing the single total line.
9. Admin SMS settings: "Texts for shared places per day (whole platform)".
10. Map editor: tables can be dragged in the preview with mouse or touch. While dragging, the preview shows the
    layout as it is being changed, with the red mark on tables that overlap; Save stays disabled until fixed.
    Positions snap to whole numbers and stay inside the canvas. Dragging is switched on only in the editor (the
    shared map view keeps panning everywhere else) and a drag is not also a click. Typing positions keeps
    working. "Undo move" restores the last moved table.

### Apps (`mobile/`)
11. **Door app.** A saved offline scan also keeps the name and place shown when it was accepted (kept on the
    device, not sent). After a sync, scans the server rejected (not valid for any reason, cancelled, refunded,
    passed on) are stored on the device until dismissed and shown in one full-screen notice: the place, the
    name shown at the time, why, and for a place that changed hands who holds it now. The notice waits until any
    open result card is closed, collects everything not yet dismissed, and survives an app restart. English and
    Myanmar. The offline decision, the queue and the upload are untouched.
12. **Buyer app.** My places shows "Changes close <date, time>" (Myanmar time) when the event has a cut-off;
    after it, take back and send-to-someone-else are hidden with the reason, rename stays; `PLACE_CHANGES_CLOSED`
    has its own sentence and reloads the view.
13. **Organizer app.** Payouts show the per-payment lines.
14. **One rule for whole-table selection.** A helper in `packages/ui` for the two apps (tapping a place whose
    ticket type is priced per table selects the whole table; how a selection is tidied when types change); each
    app keeps its own availability checks. The portal keeps its own copy, and all three are checked against one
    shared list of cases so they cannot drift.

### Housekeeping
15. Wording sheet: remove exact duplicate rows left by earlier features; new strings added.
16. **Run-through on a local copy** of what was never walked by hand: the final send screen and its warnings,
    rename, the door app offline (accept offline, reconnect, the new notice), notices to hosts on a refund and on
    an event cancellation, the cut-off, dragging tables, large-text versions of the new screens. Screenshots in
    English and Myanmar; the outdated send-screen shots in `docs/design/table-ticket-sharing/` are replaced.

## Testing

API e2e for items 1, 3–5 (cut-off off by default; each action before and after; send, rename and release still
allowed; order of refusals; roles for the payments list; setting validation and audit; all three lists' host
name); portal typecheck, build and a browser walk of 7–10 incl. dragging into an overlap and undo; widget tests
for 11–14 with the fake APIs (notice held during a result card, survives restart, no notice for "already checked
in"); the shared selection cases run against all three implementations; large-text sweep; all existing suites
unchanged unless a test pins behaviour an item deliberately changes (each named in the report). Local database
only; no real texts.

## Left to the builder

Names beyond those above, the editor's drag details, the notice's layout, how the unreliable test is hunted.

## Built: what changed during the build

Plan: `docs/superpowers/plans/2026-12-03-tables-clean-up.md`. Screenshots: `docs/design/tables-clean-up/`
(English and Myanmar; the outdated send-screen shots in `docs/design/table-ticket-sharing/` were replaced).

Changes and additions against the design above:
- **New events keep their ticket settings.** A cut-off (and the two passing-on settings) chosen on the create form
  were silently dropped by the server; create now saves all three.
- **Door app, beyond the notice.** Review of the notice led into the door app's saving and upload code. Fixed there:
  a rejected scan lost when the phone failed to save it; fine scans re-sent after a failed save; a dismissed notice
  returning after a crash; one event's data written into another event's storage when staff switch event during an
  upload; the same batch uploaded twice after switching away and back; an offline check-in dropped when accepted
  while an earlier batch finished uploading (older fault); failed saves now show the "could not save" banner and
  are retried; an upload gives up after 60 seconds. The valid/invalid decision, the queue item and the upload body
  are unchanged. This goes past "the queue is untouched" in the design: the designer's call, told to the owner.
- **Door app, typed codes.** Tapping outside the code field (for example on a result card) took the typing focus
  away and later typed or wedge-scanned codes were silently lost (older fault). The field now gets its focus back
  after a card closes or the notice is dismissed, when staff had been using it.
- **Buyer app** decides "changes are closed" from the server's answer, not the phone clock, when the server gives one.
- **Run-through fixes:** large-text layout in the buyer and organizer apps; Change name sheet (error clears while
  typing, unchanged name just closes); map editor (real seat total during an overlap, overlap message in the
  portal's language, problems box below the map, a table name with a double quote no longer sticks the drag);
  the refund notice to a host says that sent places are no longer valid; the "more than owed" message shows the
  amount owed.
- The shared whole-table list has 36 cases. The wording sheet gained the new strings; three older phrases were
  aligned between portal and apps.
- **The unreliable test** was found in the final checks, after eight loaded hunt runs had not shown it: the door
  search dropped a leading 0 from the typed digits, so a three-digit piece of a number starting with 0 found
  nothing. The test numbers carry the process id, so about one run in ten hit it. Fixed in the search, with a test
  that pins it.

## Known and left for later

- People on the OLD buyer app lose the rename button after the cut-off on an event that uses it (the new app
  keeps it). The cut-off is off by default.
  Owner's decision, 5 Dec: leave as it is.
- Door: the notice waits for a gap between scans; if the connection drops right after an upload, the same ticket
  can be accepted offline once more (shown later as "already checked in"); a code typed in the instant after
  tapping outside the field while a result card is showing is still lost; with a screen reader on the web version
  the code field loses focus after each typed scan; a device's typed name sometimes shows as "Crew device".
- Payouts page: lines and total can differ for a moment if a payment is recorded while the page loads.
- The map editor's drag and the door fixes were walked in a browser, not on real phones or handheld scanners.
- New Myanmar wording (cut-off hint, overlap message, refund sentence, door notice) is the builders' draft, in
  `docs/i18n/seating-my-review.csv` for review.
- Installed apps need new builds to get any of the app changes.
