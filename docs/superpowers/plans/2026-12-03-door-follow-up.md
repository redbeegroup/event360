# Door app follow-up Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan.

**Goal:** Close four door-app leftovers without touching the door decision, queue item, upload body or notice.

**Architecture:** Focus handling stays in `scan_screen.dart`; mark retention in `checkin_controller.dart` keyed to the generation time of the saved ticket list.

**Tech Stack:** Flutter (crew_app), Riverpod, shared_preferences.

**Spec:** docs/superpowers/specs/2026-12-03-door-follow-up-design.md

## Global Constraints

- Only `mobile/apps/crew_app` (and crew rows of `docs/i18n/seating-my-review.csv` if a string changes).
- `_offlineScan`, the queue item map in `_acceptOffline`, and the upload call body stay textually identical.
- Test first: each new test is run and seen failing for the stated reason before the fix.
- `flutter analyze` no warnings/errors; `flutter test` all pass (196 before this plan).

## Review Focus

- A phone that never typed in the field must not get a keyboard after any tap.
- Lookup screen pushed on top: its field keeps focus; back on the scan screen the input is in use again only if it was.
- Marks kept across an upload must not double the arrived count (`offlineArrived`, attendance figure).
- Marks kept must still be cleared eventually (list saved after the upload), also across a restart and a rebuilt controller.
- An undo of a check-in on the server followed by re-entry must not be refused forever by a stale mark.

### Task 1: Typed codes are never lost

**Files:** Modify `lib/screens/scan_screen.dart`; Test `test/door_notice_test.dart` (or a new `test/scan_focus_test.dart`).

- [ ] Test: with the input in use, a mouse click on the camera area while an ACCEPTED card shows leaves the input focused; text typed then + Enter is handled after the card (not dropped). Fails today: focus false.
- [ ] Test: input never used → click anywhere → input not focused.
- [ ] Test: lookup screen opened → its field focused; back → scan input focused only if it was in use.
- [ ] Implement: `onTapOutside` on the manual input does nothing while `_inputInUse`, default unfocus otherwise. A code submitted while a card is showing replaces the card as a camera scan does (check `_handle`); while the notice is up it is still ignored as today.
- [ ] Run tests, commit.

### Task 2: Marks stay until a newer list is saved

**Files:** Modify `lib/app/checkin_controller.dart`; Test `test/door_notice_test.dart` or the controller's existing test file.

- [ ] Test: offline accept of ticket X → sync answers → `refreshManifest` fails (network) → scanning X offline again answers already checked in (not accepted). Fails today: accepted twice.
- [ ] Test: after a list generated after the upload is saved, X's mark is gone from state and storage, and X reads as checked in from the list.
- [ ] Test: arrived count for X's table and the attendance figure count X once before and after.
- [ ] Test: restart from disk between the upload and the new list keeps the mark; a later list clears it.
- [ ] Test: a mark for a ticket the newer list shows as VALID (check-in undone on the server) is cleared too, so re-entry is possible.
- [ ] Implement: batch marks are kept with the upload's answer time; `refreshManifest` clears marks whose upload time is before the saved list's `generatedAt`. Persist the upload times beside the marks under the same event key family, written through `_write`. Uploaded-but-kept marks are not counted as pending accepted items.
- [ ] Run tests, commit.

### Task 3: Device name

**Files:** find first (`lib/screens/login_screen.dart`, `setup_screen.dart`, `lib/app/providers.dart`, API `crew/redeem`).

- [ ] Reproduce in a test where a typed name becomes "Crew device"; fix at the cause; commit. If it cannot be reproduced, report the code path.

### Task 4: Screen reader (time-boxed 2 h)

- [ ] With the web build and semantics on, find why focus leaves the input after a typed scan; fix if in our code with a test; otherwise write the finding into the report.
