# Clean-up after the two table projects — design

Date: 2026-12-03. Status: waiting for the owner's approval.

Table seating and sharing a table's tickets are live. This pass closes the leftovers recorded in those two
designs. One small new setting (the cut-off below); otherwise no new features.

## Not in this pass

A waiting list for whole tables; organizers drawing their own layouts; food and drinks; anything that changes who
can see what; the "no rollback" limit of the two releases.

## Must not happen

- Any change to check-in results, the offline decision at the door, or the upload of offline scans.
- A host stopped from SENDING a place they still hold, or from renaming a guest, by the new cut-off.
- The cut-off applying to events whose organizer has not switched it on, or changing ordinary passing-on.
- An organizer seeing another organization's payments, or a finance-only member losing today's read access.
- The text ceiling being raised or removed by anyone but the platform admin.
- Existing guest-ticket orders or tickets changing meaning for people (only an internal count changes).
- Maps saved before this pass loading or validating differently; a dragged table saved at a position the
  validator would refuse.

## Decision made with the owner

**The offline door gap: both remedies.** When a door device was offline, a guest whose place was taken back can
still get in on the old code, and the new guest too.
- **Always:** when the device reconnects and the server rejects a scan the device had accepted, door staff get a
  full-screen notice they must dismiss, naming the place, the name shown at the time, and why (for a place that
  changed hands: who holds it now). Today it is one line in the recent list.
- **Optional, per event:** the organizer can close changes before the start. From the chosen number of hours
  before the event starts, hosts can no longer take a place back or send it to someone else. Sending a place not
  yet sent, renaming a guest and giving a sent place away fully stay possible (none of them changes the code).
  Off by default.

## What gets fixed

### Server (`apps/api`)
1. **Cut-off.** `Event.placeChangesCloseHours` (null = off; 0–168), set with the other ticket settings by owners
   and managers, following exactly what the existing passing-on cut-off does for review and audit. Take-back and
   send-to refuse with 409 `PLACE_CHANGES_CLOSED` once `now >= startsAt - hours`. The places view returns
   `changesCloseAt` when set, and `canTakeBack` is false with that reason after it. Additive migration.
2. **Sync answers for the alert.** For an offline scan the server rejects, the answer already carries the reason
   and the ticket's current view; add `acceptedOffline: true` echo is not needed — the device knows. No server
   change unless the builder finds the current answer lacks the current holder for `changed_hands`; then add it.
3. **Payments received, per payment, for the organization.** `GET /v1/organizations/:orgId/payments-received`
   (owners, managers, finance): date, amount, reference, newest first. The payout summary is unchanged.
4. **Text ceiling as a setting.** `sharePlaceTextsDaily` in the stored SMS settings (0–5000, default 500; 0
   stops these texts), on the existing admin SMS settings endpoints, audited. Replaces the constant.
5. **Guest-ticket orders for table types count tables.** New guest-ticket orders for a `TABLE` type store the
   number of tables as the line quantity, as bought orders do; existing lines are corrected by the migration
   (quantity = number of distinct tables among the line's seats). Every reader of that quantity is checked
   (reports already leave guest tickets out of revenue).
6. **One "Guest of" rule for organizers.** For a guest ticket that was sent on, both organizer lists name the
   host as: the organizer's own guest name for that ticket, else the host's profile name, else the masked number.
   The door keeps its rule (profile name first).
7. **The unreliable test.** Run the suite repeatedly under load, find the test that failed once, and fix its
   cause (shared-database assumptions or timing), not its assertion.

### Portal (`apps/web`)
8. Event ticket settings: "Close changes to shared places" (off, or hours before the start), next to the
   passing-on settings, with a one-line explanation.
9. Organizer payout history: one line per payment made to Event 360 (date, amount, reference), replacing the
   single total line.
10. Admin SMS settings: "Texts for shared places per day (whole platform)".
11. Map editor: tables can be dragged in the preview (pointer and touch); positions snap to whole numbers; an
    overlap shows the existing problem message and the table's red mark, and Save stays disabled until fixed;
    typing positions keeps working; undo of the last move.

### Apps (`mobile/`)
12. **Door app:** the full-screen notice described above (in English and Myanmar; one notice listing every
    rejected scan of that sync; must be dismissed; the recent list keeps its marks). Nothing else at the door
    changes.
13. **Buyer app:** My places shows "Changes close <date, time>" when the event has a cut-off; after it, take
    back and send-to-someone-else are hidden with the reason; `PLACE_CHANGES_CLOSED` has its own sentence.
14. **Organizer app:** payouts show the per-payment lines; the event's ticket settings summary shows the
    cut-off read-only (settings stay in the portal).
15. **One copy of whole-table selection** for the two apps: a helper in `packages/ui` (which places a tap
    selects, when a table is selectable, how a selection is normalised) used by the buyer picker and the
    organizer Seats tab; the portal keeps its own copy, and both are checked against one shared list of cases
    (a JSON fixture) so they cannot drift.

### Housekeeping
16. Wording sheet: remove the exact duplicate rows left by earlier features; new strings added.
17. **Run-through on a local copy** of what was never walked by hand: the final send screen and its warnings,
    rename, the door app offline (accept offline, reconnect, the new notice), notices to hosts on a refund and on
    an event cancellation, the cut-off, dragging tables, large-text versions of the new screens. Screenshots in
    English and Myanmar; the outdated send-screen shots in `docs/design/table-ticket-sharing/` are replaced.

## Testing

API e2e for items 1, 3–6 (cut-off: off by default, each action before and after, sending and renaming still
allowed, release allowed; roles for the payments list; setting validation and audit; guest-ticket quantity for
new orders and the migration's correction on prepared rows; both lists' host name); portal typecheck, build and a
browser walk of 8–11 incl. dragging with an overlap; widget tests for 12–15 with the fake APIs, the shared
selection cases in both languages' implementations, large-text sweep; all existing suites unchanged unless a
test pins behaviour an item deliberately changes (each named in the report). Local database only; no real texts.

## Left to the builder

Names beyond those above, the editor's drag details, the notice's layout, how the unreliable test is hunted.
