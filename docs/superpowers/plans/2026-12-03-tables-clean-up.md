# Tables Clean-up Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close what the table seating and table ticket sharing projects left for later. One small new setting: an
organizer may close take-back and send-to-someone-else a number of hours before the start (off by default). Door
staff get a full-screen notice when the server rejects a scan their offline device had accepted. Organizers see one
line per payment they made to Event 360; the admin sets the platform's daily ceiling of place texts; the three
organizer lists name a guest's host by one rule; the map editor lets tables be dragged; whole-table selection follows
one list of cases in the portal and both apps; the wording sheet loses its duplicates; and what was never walked by
hand is walked on a local copy.

**Architecture:** The cut-off is one nullable column `events.place_changes_close_hours` and two pure helpers in
`tickets/hosting.ts` (`changesCloseAt`, `changesClosed`), checked in `PlacesService.takeBack` / `sendTo` after the
existing `EVENT_ENDED` and `ALREADY_CHECKED_IN` checks, both before the transaction and again under the event lock; the
rename branch of `sendTo` (places.service.ts:327) returns before it. New response keys appear only when the setting is
on. The door notice is device-only: a saved offline scan keeps what the card showed (stripped before upload, like
`_accepted`), and rejected sync answers are stored on the device until dismissed. Payments received are read from
`org_payments_received` into the existing summary. The text ceiling moves from a constant into the stored `sms`
setting. The drag lives in the editor; `SeatMapView` gains one opt-in callback. Whole-table selection gets a pure
helper in `event360_ui` and a pure portal copy in `apps/web/app/lib/table-selection.ts`, both run against one JSON list
of cases (and the server's `wholeTableViolations`).

**Tech Stack:** NestJS + Prisma (PostgreSQL); Next.js 15 portal; Flutter, Riverpod 3, go_router, gen-l10n (en, my),
shared_preferences; Playwright for the run-through.
**Spec:** `docs/superpowers/specs/2026-12-03-tables-clean-up-design.md` (binding). Background:
`2026-12-02-table-seating-design.md`, `2026-12-02-table-ticket-sharing-design.md` ("Known and left for later").

## Plan decisions (left to the builder by the spec; decided here)

1. **Names.** Column `place_changes_close_hours` (`Event.placeChangesCloseHours Int?`), migration
   `20261203010000_place_changes_close_hours`; reason code `PLACE_CHANGES_CLOSED` (spec). Strings prefix `tc*` in the
   portal and every arb. Reason: one prefix per pass, as `sh*` / `tb*` before.
2. **New keys only when the cut-off is on.** The staff event view adds `placeChangesCloseHours` only when not null (the
   public detail never); the places view adds top-level `changesCloseAt` and, on every place, `canRename` and
   `takeBackBlock` (`'PLACE_CHANGES_CLOSED' | null`) only when the event has a cut-off. Apps read a missing `canRename`
   as `canTakeBack` (today's rule: rename is allowed exactly when take-back is). Reason: key sets are pinned at
   `sharing.e2e-spec.ts:851/893/895/910` and `table-seating.e2e-spec.ts:1053`; they stay untouched.
3. **Refusal order.** The new check comes after both existing ones; between those two, today's order stays: a
   checked-in place answers `ALREADY_CHECKED_IN` from `hosted()` (places.service.ts:135–137) before `EVENT_ENDED`
   (:303). Reason: the spec only places the new check after both; reordering the old two would change answers today's
   tests and apps rely on.
4. **Comparison.** `changesClosed(e, now) = hours !== null && now >= startsAt − hours·3600e3`, the same `>=` as
   `TicketsService.transferBlock` (tickets.service.ts:216). `transfer`'s own `>` (tickets.service.ts:306) is ordinary
   passing-on and stays as it is. Reason: spec value; passing-on must not change.
5. **Payments received** in the summary: `received: { id, receivedAt, amountMmk, reference }[]`, newest first
   (`receivedAt desc, createdAt desc`, as `listReceived`); no `note`, no `createdById`. The CSV gains a trailing section
   `received_at,amount_mmk,reference` only when there is at least one. Reason: files of organizations without payments
   stay byte-identical (`payouts.e2e-spec.ts:166–169`, `direct-sales.e2e-spec.ts:680`).
6. **Text ceiling.** `platformPlaceTextsDaily` (0–5000, unset = `PLATFORM_DAILY_PLACE_TEXTS` = 500) in `StoredSms`,
   `SmsConfig`, `smsView`, `updateSms` and its audit entry. `NotifyService.placeTextsCeiling` becomes
   `number | undefined` (a test's own ceiling; `undefined` = the setting); the key override stays. Reason: "tests keep
   their own override"; the two lines that pinned the old default are named in Task 2.
7. **"Guest of" helper** `guestOfName(t, host)` in `tickets/hosting.ts`: `(t.isComplimentary && t.guestName) ||
   host.displayName || maskPhone(host.phone) || ''`, used by `EventsService.attendees`, `GuestsService.list` and
   `OrgToolsService.attendeesCsv`. `CheckinService.hostName` is not touched. Reason: one rule, door keeps its own.
8. **Unreliable-test hunt:** 8 full runs or 3 hours wall clock, whichever ends first, each with a concurrent load (a
   second jest process looping two DB-heavy suites, plus two CPU burners); failing names captured per run (Task 3).
9. **Door notice.** Results that raise it: `INVALID`, `VOID`, `REFUNDED`, `TRANSFERRED` (`noticeAfterSync`); never
   `ALREADY_CHECKED_IN`. Today's banner and recent list (`conflicts`, `notValidAfterSync`) stay exactly as they are.
   Stored under `crew_rejected_<eventId>` as JSON, written before the pending queue is shortened, de-duplicated by
   `clientId`. Shown by a gate in `MaterialApp.router`'s `builder` over every screen while nothing holds it: a result
   card on the scan screen (`state.last != null`) or the lookup screen's card dialog (`holdNotice` / `releaseNotice`).
   One button dismisses everything shown. A saved scan keeps `_shown: { name, seat, seatMy }` (absent when the card
   showed no ticket); the upload strips every key starting with `_`. Reason: no server change (spec item 2), the queue
   and upload unchanged.
10. **Drag in the editor.** `SeatMapView` gains `onTableDrag?(tableKey, p, phase)` (layout coordinates; phases
    `move` / `end` / `cancel`); absent, nothing changes. A drag starts on a table's outline only (places keep their
    clicks), after the existing 6 px threshold, and suppresses the click like a pan does; outlines get `touchAction:
    'none'` only while the callback is set. The editor applies `moveTable` (pure, `lib/table-drag.ts`): into the
    section's own coordinates (inverse section rotation), `Math.round`, clamped so every place of the table (centre
    distance + `SEAT_RADIUS`) stays inside `0..width × 0..height`. The preview shows the live layout whenever the only
    problems are overlaps (red stroke `#d92d20` on the named tables), else the last valid one as today. Undo restores
    the position before the last completed drag (one level). Reason: spec item 10; validator files untouched.
11. **Whole-table rule** (the shared cases): a tap on a place selects every place of its table when *that place's*
    type is priced per table, else the place; the group toggles as one (all of it selected → all off, else all on);
    after a refresh a group stays only while every place of it is available, and a lone place of a table that became
    whole grows to the whole table. The portal's `isWhole` (any place of the table, SeatsManager.tsx:171) and its
    "tapped key selected → remove" toggle (SeatsManager.tsx:267–270) follow the apps' rule. Availability checks stay in
    each app. Reason: spec item 14 wording; the two apps already agree.
12. **Shared cases file** `apps/api/src/modules/seating/__fixtures__/table-selection.cases.json` (on `ballroom.json`),
    with a byte-identical copy in `mobile/packages/ui/test/fixtures/`; the parity spec fails when they differ. Reason:
    Dart tests read fixtures from their own package (as `table_layout_test.dart`).
13. **Payment lines in both payout histories** interleave payouts and payments received by date, newest first; an
    older API without `received` keeps today's single total row. Reason: one history, safe during deploy.
14. **Wording sheet rows are written once, by Task 11**, from the keys each task lists in its report. Reason: the CSV
    (and `apps/web/app/lib/i18n.ts`, see lanes) would otherwise be edited by parallel implementers at once.

## Global Constraints

- Must not happen (spec, verbatim): Any change to check-in results, the offline decision at the door, or the upload of
  offline scans. A host stopped from SENDING a place they still hold, or from renaming a guest, by the new cut-off. The
  cut-off applying to events whose organizer has not switched it on, or changing ordinary passing-on. Anyone seeing an
  organization's payments who cannot see its payouts today (owners and finance only). The text ceiling being changed
  by anyone but the platform admin. A false alarm at the door: the full-screen notice shown for a scan that was in fact
  fine (for example a resend after a dropped connection), or lost because the app was restarted before it was
  dismissed. Maps saved before this pass loading or validating differently; a dragged table saved at a position the
  validator would refuse; dragging changing how the map behaves on any other screen.
- Check-in results, the offline decision, the queue and the upload of offline scans are untouched: no change in
  `apps/api/src/modules/checkin/`; in the crew app only what is stored beside a saved scan and what is shown after a
  sync change (`_offlineScan`'s decisions, `_acceptOffline`'s queue item keys sent to the server, `refresh` / `_sync`
  order and timers stay as they are).
- Migration: additive only, one new folder `apps/api/prisma/migrations/20261203010000_place_changes_close_hours/`
  (after `20261202060000`), hand SQL with a header comment, `SET lock_timeout = '5s';` before the `ALTER`, then `npx
  prisma generate`; never edit an existing migration. Drift check with a throw-away shadow database: `psql
  postgresql://event360:pw@localhost:5432/postgres -c 'CREATE DATABASE e360_shadow_cu'`, `npx prisma migrate diff
  --from-migrations prisma/migrations --to-schema-datamodel prisma/schema.prisma --shadow-database-url
  postgresql://event360:pw@localhost:5432/e360_shadow_cu --exit-code` (must exit 0), then `DROP DATABASE
  e360_shadow_cu`.
- `apps/api/src/modules/seating/layout.ts`, `apps/web/app/lib/seat-layout.ts`, `apps/site/**` and the seating
  fixtures `ballroom*.json` / `theatre*.json` are not edited.
- Every existing suite passes unchanged unless a task names the test and why (named: `sharing-texts.e2e-spec.ts:481`
  and `:499` in Task 2; `crew_app/test/sync_results_test.dart` helper `syncedWith` in Task 9; the unreliable test, if
  found, in Task 3). Responses keep today's keys when the new setting is off; the ticket key pins
  `conference-guide.e2e-spec.ts:136` and `event-guide.e2e-spec.ts:179` and the pins listed in decision 2 stay green.
- Local test DB only: `DATABASE_URL=postgresql://event360:pw@localhost:5432/event360`, schema by `npx prisma db push`,
  shared by every suite (`maxWorkers: 1`): assert on your own rows only, phones from `uniquePhone()`
  (`test/unique-phone.ts`), fixtures from `test/sharing-fixture.ts`. Never read, write or delete the real platform
  text counter (`place_texts:platform`): use `NotifyService.placeTextsKey` with a key of your own. A test that writes
  the `sms` platform setting restores the row it found. No real SMS (`SmsService.settingsConfig` / `send` spied, as
  `sharing-texts.e2e-spec.ts`); `OTP_DEV_ECHO=true`, `PAYMENTS_MOCK=true`. No accounts or data on dev or prod; no
  secrets in files.
- Real TDD: write each new test, run it and see it fail for the expected reason before the change.
- API: `npx tsc --noEmit && npx jest`. Portal: `npm run typecheck && npm run build` in `apps/web`. Flutter: `flutter
  analyze` with zero warnings and `flutter test` in each touched package/app (core, ui, user_app, crew_app,
  organizer_app); `flutter gen-l10n` after arb edits (the generated files are committed). Web-safe Dart. No `dart
  format` on existing files.
- Every new string in English and Myanmar (`app_en.arb` / `app_my.arb`, portal `lib/i18n.ts` `en` and `my`); natural
  Myanmar, no uppercase styling; `docs/i18n/seating-my-review.csv` ends with exactly one row per key and app (Task 11).
  One gold button per screen or sheet; new screens and sheets join the 2.0× text sweep (390×844, en and my).
- Commit on the current branch; implementers `git add` only their task's own paths, never push, never `git stash`,
  report once (including the new string keys, for Task 11). No model names anywhere but the footer, which closes every
  commit exactly as:
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`

## Review Focus

Each "Must not happen" line and its pinning tests:
- Check-in results, offline decision, upload. Pins: Task 9 `the upload is unchanged` (sync bodies carry exactly
  today's keys, no `_shown`), `the offline decision is unchanged` (same results as before for valid, stale, void,
  repeat and not-in-list codes); existing `crew_test.dart`, `sync_results_test.dart` assertions, `sharing.e2e-spec.ts`
  `existing check-in results are unchanged`, `crew.e2e-spec.ts`, `sharing-door.e2e-spec.ts` untouched (no checkin
  module change).
- Host stopped from sending or renaming. Pins: Task 1 `after the cut-off a host still sends, renames and gives away`;
  Task 8 `after the cut-off rename stays`.
- Cut-off when off / ordinary passing-on. Pins: Task 1 `the cut-off is off by default and changes nothing`,
  `ordinary passing-on ignores the cut-off`; hosting unit `changesClosed is false without a setting`.
- Payments seen by others. Pins: Task 2 `payments received: owners and finance only`.
- Ceiling changed by others. Pins: Task 2 `only the platform admin sets the text ceiling`.
- False alarm / lost notice. Pins: Task 9 `no notice for already checked in` (a resend after a dropped connection),
  `an accepted answer raises no notice`, `the notice survives a restart`, `the notice waits for the result card`.
- Maps and dragging. Pins: Task 5 `a saved map is unchanged until a table is dragged`, `a dropped table is whole
  numbers and inside the canvas`, `an overlap is marked and refused by both validators`, `other screens keep panning`
  (code check + browser walk); `seat-layout-parity.spec.ts` untouched and green.

Spec values pinned: 0–168 and null = off (Task 1 `owners and managers set it; 0–168 or null`); `PLACE_CHANGES_CLOSED`
and the refusal order (Task 1 `refusals keep their order`); `>=` (hosting unit `the cut-off is inclusive`); 0–5000,
default 500, 0 stops (Task 2); owners + finance (Task 2); whole numbers (Task 5).

Parallel lanes: API Task 1 → 2 → 3. Portal Task 4 (after 1–2 interfaces; walked after 2) → Task 5 (both edit
`lib/i18n.ts`); Task 6 any time (no strings). Dart Task 7 after 6; Task 8 and Task 10 after 7 and 1–2 interfaces;
Task 9 any time (crew app only). Task 11 after 4–10; Task 12 last.

### Task 1: API — cut-off for changes to shared places
**Tree:** `apps/api` only (no portal, no mobile). **Files:** Modify `prisma/schema.prisma` (Event, next to
`transferCutoffHours`), `src/modules/events/{events.dto,events.service}.ts` (`CreateEventDto` field; `toDto` staff
key), `src/modules/tickets/{hosting,places.service}.ts`. Create
`prisma/migrations/20261203010000_place_changes_close_hours/migration.sql`, `test/tables-clean-up.e2e-spec.ts`; new
cases in `src/modules/tickets/hosting.spec.ts`. Must not touch `checkin/`, `tickets.service.ts`, existing tests.
**Interfaces — Produces:**
```ts
// schema: Event + placeChangesCloseHours Int? @map("place_changes_close_hours") // null = off; take-back and send-to close this many hours before the start
// migration.sql: header comment; SET lock_timeout = '5s'; ALTER TABLE "events" ADD COLUMN "place_changes_close_hours" INTEGER;
// events.dto.ts (CreateEventDto, so UpdateEventDto too):
@ApiPropertyOptional({ nullable: true, minimum: 0, maximum: 168 }) @IsOptional() @IsInt() @Min(0) @Max(168) placeChangesCloseHours?: number | null;
// EventsService.toDto: ...(opts.staff && e.placeChangesCloseHours !== null ? { placeChangesCloseHours: e.placeChangesCloseHours } : {})
// not in REVIEWED_FIELDS; no audit row (as transfersEnabled)
// hosting.ts
export function changesCloseAt(e: { startsAt: Date; placeChangesCloseHours: number | null }): Date | null;
export function changesClosed(e: { startsAt: Date; placeChangesCloseHours: number | null }, now?: Date): boolean; // now >= startsAt − h·3600e3
export const changesClosedError: () => ConflictException; // 409 { message, reasonCode: 'PLACE_CHANGES_CLOSED' }
// places.service.ts: EventState + 'placeChangesCloseHours'; lock() selects it.
//   takeBack: after hosted(strict) and ended → changesClosed → throw; in tx after ended and everIn → again.
//   sendTo: rename branch (holder?.phone === phone, :327) returns BEFORE the check; then the same two checks.
//   send, release, view's canSend / canRelease: unchanged.
// PlaceView + canRename?: boolean; takeBackBlock?: 'PLACE_CHANGES_CLOSED' | null   (both only when the event has a cut-off)
// PlacesView + changesCloseAt?: Date                                              (only when set)
//   canRename = hosted && state !== 'ARRIVED' && !isEnded && !everIn   (today's canTakeBack)
//   canTakeBack = canRename && !closed; takeBackBlock = canRename && closed ? 'PLACE_CHANGES_CLOSED' : null
//   GIVEN_AWAY rows: canRename false, takeBackBlock null
```
- [ ] **Step 1:** Tests (fail first). `hosting.spec.ts`: `changesClosed is false without a setting` (null, any time
  → false; `changesCloseAt` null); `the cut-off is inclusive` (h = 2: at `startsAt − 2h` exactly → true; 1 ms earlier →
  false); `0 closes at the start`; `it stays closed for the whole run` (now between `startsAt` and `endsAt`, and after
  `endsAt` → true). e2e `tables-clean-up.e2e-spec.ts` (describe `Clean-up: changes close before the start`, using
  `bootSharing()`): `the cut-off is off by default and changes nothing` (new table event: column null; staff event
  view and public detail have no `placeChangesCloseHours` key; `startsAt` moved to 1 minute from now: take-back 200,
  send-to 200; `GET …/places` top keys and every place's keys exactly as `sharing.e2e-spec.ts` pins them);
  `owners and managers set it; 0–168 or null` (PATCH 24 → staff view 24; 0 and 168 ok; 169, −1, 1.5 → 400 and the
  stored value unchanged; null → column null and the key gone; manager 200; finance and crew 403; a published event of
  an unverified organization stays PUBLISHED with `reReviewRequired` false; `auditLog` rows for the event unchanged);
  `take-back and send-to close at the cut-off` (h = 2, `startsAt` = now + 2 h + 5 min: take-back of P1 200; `startsAt`
  = now + 2 h − 5 min: take-back of P2 and send-to of P3 to a new number → 409 `PLACE_CHANGES_CLOSED`; P2, P3 rows
  (holder, host, `qrVersion`, `shareName`) unchanged, no new `TicketTransfer` row, no account made for the new number,
  `place_changes:all:<host>` counter unchanged); `after the cut-off a host still sends, renames and gives away`
  (closed: send of an unsent place 200; send-to the same guest's number with a new name 200 → `shareName` changed,
  `qrVersion` same; release 200 with `transferCutoffHours` 0; view: `changesCloseAt` = `startsAt − 2 h` (ISO), a sent
  place `canTakeBack` false, `takeBackBlock` `PLACE_CHANGES_CLOSED`, `canRename` true; an unsent place `canSend` true);
  `refusals keep their order` (closed and ended → `EVENT_ENDED`; closed and checked in → `ALREADY_CHECKED_IN`; closed
  and a check-in undone → `ALREADY_CHECKED_IN`; closed only → `PLACE_CHANGES_CLOSED`; for take-back and send-to; a
  checked-in place's view: `canRename` false, `takeBackBlock` null); `the cut-off holds for the whole run`
  (`startsAt` yesterday, `endsAt` tomorrow, h = 0 → 409 `PLACE_CHANGES_CLOSED`); `ordinary passing-on ignores the
  cut-off` (h = 168, `transferCutoffHours` 0: a ticket of a paid event bought by B → `POST /v1/me/tickets/:id/transfer`
  200, `myTickets` `canTransfer` true; release of a sent place still answers only its own codes, e.g.
  `TRANSFER_CUTOFF` once `transferCutoffHours` covers now).
- [ ] **Step 2:** Run `npx jest src/modules/tickets/hosting.spec.ts test/tables-clean-up.e2e-spec.ts` (fails).
- [ ] **Step 3:** Migration by hand, `npx prisma generate`, `npx prisma db push` (local DB); drift check (Global
  Constraints); implement the signatures above.
- [ ] **Step 4:** `npx tsc --noEmit && npx jest` (all green; `sharing*.e2e-spec.ts`, `table-seating` untouched).
  Commit `api: close changes to shared places before the start`.

### Task 2: API — payments received, the text ceiling setting, one "Guest of" rule
**Tree:** `apps/api` only. **Files:** Modify `src/modules/payments/{payouts.service,payments.module}.ts` (`summary`,
`OrgPayoutsController.summaryCsv`), `src/modules/notifications/{settings.service,notify.service,
notifications.module}.ts`, `src/modules/tickets/hosting.ts` (`guestOfName`), `src/modules/events/events.service.ts`
(`attendees` ~665), `src/modules/seating/guests.service.ts` (`list` ~173), `src/modules/orgtools/orgtools.module.ts`
(`attendeesCsv` ~184). Tests: new describes in `test/tables-clean-up.e2e-spec.ts`; new describe in
`test/sharing-texts.e2e-spec.ts`; that file's lines 481 and 499 change (named below). Must not touch `checkin/`, routes
or roles (`ORG_PAYOUT_VIEWERS`, `@Auth('PLATFORM_ADMIN')` stay).
**Interfaces — Consumes** Task 1 (test file). **Produces:**
```ts
// PayoutsService.summary(orgId) adds: received: { id: string; receivedAt: Date; amountMmk: number; reference: string }[] // newest first
// summary.csv: after today's last line, only when received.length: '', 'received_at,amount_mmk,reference', rows (esc as today)
// settings.service.ts
export const MAX_PLATFORM_PLACE_TEXTS = 5000; // default: PLATFORM_DAILY_PLACE_TEXTS (500, tickets/hosting.ts, documented as the setting's default)
// StoredSms / SmsConfig / SmsSettingsInput + platformPlaceTextsDaily?: number; smsView() and smsConfig() fill it (unset → 500);
// updateSms keeps it when absent; audit data + platformPlaceTextsDaily
// notifications.module.ts SmsSettingsDto + @IsOptional() @IsInt() @Min(0) @Max(MAX_PLATFORM_PLACE_TEXTS) platformPlaceTextsDaily?: number
// NotifyService: placeTextsCeiling: number | undefined = undefined;  // a test's own ceiling; undefined = the setting
//   sendPlaceTexts: const ceiling = this.placeTextsCeiling ?? cfg.platformPlaceTextsDaily ?? PLATFORM_DAILY_PLACE_TEXTS; (0 → nothing sent)
// hosting.ts
export function guestOfName(t: { isComplimentary: boolean; guestName: string | null }, host: { displayName: string | null; phone: string | null }): string;
```
- Existing test changes (named): `sharing-texts.e2e-spec.ts:481` `expect(ctx.notify.placeTextsCeiling).toBe(PLATFORM_
  DAILY_PLACE_TEXTS)` → `.toBeUndefined()` and `:499` reset `= undefined`: the field is now an override, not the
  default (decision 6). Nothing else in that test changes.
- [ ] **Step 1:** Tests (fail first). `tables-clean-up.e2e-spec.ts` describe `Clean-up: payments received`: a new
  organization made as `payouts.e2e-spec.ts` does (owner O, finance F, manager M, crew C invited), two
  `org_payments_received` rows written with `prisma.orgPaymentReceived.create` (the list reads this table; dates a day
  apart, notes `internal`): `payments received are listed newest first` (O: `received` = both rows, newest first, each
  key set exactly `['amountMmk', 'id', 'receivedAt', 'reference']`, no `internal` anywhere in the body; an organization
  without rows: `received` `[]`); `payments received: owners and finance only` (F 200 with the same list; M, C, a
  buyer and the owner of another organization → 403 on `summary` and `summary.csv`); `the download lists each payment`
  (CSV ends with `received_at,amount_mmk,reference` and the two rows newest first, no note; an organization without
  rows: the file has no such header). Describe `Clean-up: Guest of`: `all three lists name the host by one rule` (comp
  table issued to a guest named "Daw Mya" whose account has the profile name "Real Host", sent on with a typed name: the
  attendee row `guestOf`, the CSV `guest_of` cell and the guest list `hostName` are all "Daw Mya"; a direct-sale table
  whose host has a profile name: all three that name; a host with neither: all three `maskPhone(host.phone)`; the door
  scan of the comp still shows `hostName` "Real Host"). `sharing-texts.e2e-spec.ts` new describe `Clean-up: the
  platform ceiling is a setting` (its own `placeTextsKey`, `placeTextsCeiling` left `undefined`): `the ceiling comes
  from the setting` (`smsCfg.platformPlaceTextsDaily` 3, own counter at 2: one asked place texts, the next asked place
  of another guest does not; requests 200); `0 stops these texts` (setting 0: asked → no `send` call, the host's counts
  still go up as today); `only the platform admin sets the text ceiling` (PUT 1200 → GET 1200, `smsConfig()` 1200,
  audit `data` has `platformPlaceTextsDaily: 1200` and `changed` lists it; 5001, −1, 1.5, `'500'` → 400 and the value
  unchanged; a body without the key keeps it; 0 and 5000 accepted; a stored row without the key reads 500 in GET and
  `smsConfig()`; O, a consumer and crew → 403 on GET and PUT; the test restores the `sms` row it found).
- [ ] **Step 2:** Run the two files (fails); apply the two named edits.
- [ ] **Step 3:** Implement the signatures.
- [ ] **Step 4:** `npx tsc --noEmit && npx jest` (`payouts`, `direct-sales`, `sms`, `orgtools`, `sharing-door`
  untouched and green). Commit `api: payments received lines, text ceiling setting, one guest-of rule`.

### Task 3: API — hunt the unreliable test (time-boxed)
**Tree:** `apps/api` (test files only, and only if a cause is found). Must not touch product code unless the cause is
there (then say so in the report), never loosen an assertion, never add retries.
- [ ] **Step 1: Loaded runs.** After Tasks 1–2 are committed, with `SCRATCH` = the session scratchpad: for
  `i` in 1..8, start (a) a load loop `while true; do npx jest test/sharing.e2e-spec.ts test/table-seating.e2e-spec.ts
  --silent >/dev/null 2>&1; done &` and (b) two CPU burners `node -e 'for(;;){}' &`; run `npx jest --json
  --outputFile=$SCRATCH/run-$i.json > $SCRATCH/run-$i.log 2>&1`; kill the load; append the full names of failed tests
  (`testResults[].assertionResults[]` with `status === 'failed'`, plus suites that failed to run) with the run number
  to `$SCRATCH/failures.txt`. Stop after 8 runs or 3 hours wall clock, whichever first. Nothing is committed from here.
- [ ] **Step 2: Static pass while runs go** (notes only): assertions on counts or lists not scoped to the test's own
  rows; fixed sleeps or `setTimeout` races; times near a Myanmar-day boundary (`countToday` keys) or `Date.now()` read
  twice; shared platform rows (`sms`, counters) read or written without restore.
- [ ] **Step 3: If a test failed:** run its file alone 10 times under the same load; read the failure; find the cause
  (shared-database assumption or timing) with superpowers:systematic-debugging; first write a check that makes the
  cause visible, then fix the cause (scope a query to own rows, wait on a condition, freeze the clock) without changing
  what is asserted. Name the test and why it changed. Then 3 more loaded runs, all green. Commit `api: fix unreliable
  test <file> <test name>`.
- [ ] **Step 4: If nothing failed:** commit nothing; report the number of runs, their durations, that no test failed,
  and the suspects from Step 2 (unchanged). Stop.

### Task 4: Portal — cut-off setting, payment lines, text ceiling
**Tree:** `apps/web` only. **Files:** Modify `app/organizer/EventFields.tsx` (~93–103, next to passing-on),
`app/organizer/actions.ts` (payload ~60, change check ~121), `app/lib/types.ts`, `app/organizer/[orgId]/payouts/page.tsx`
(`Summary`, history table ~95–130), `app/admin/settings/page.tsx` (`SmsView`, field after `sharePlaceTexts`),
`app/admin/actions.ts` (`saveSmsSettingsAction` ~89), `app/lib/i18n.ts` (`en` and `my`). Must not touch
`components/Seat*`, the CSV.
**Interfaces — Consumes** Tasks 1–2 shapes. **Produces:**
- `EventDetail.placeChangesCloseHours?: number | null`. Form: checkbox `placeChangesClose` "Close changes to shared
  places" (`tcCloseChanges`) and number `placeChangesCloseHours` min 0 max 168, default 24 when first ticked
  (`tcCloseChangesHours` "Hours before the start"), hint (`tcCloseChangesHint`): "Taking a place back and sending it to
  someone else stop then. Sending places not yet sent, changing a guest's name and giving a place away fully stay
  possible." Saved inside the existing `transferSettings` branch as `placeChangesCloseHours: ticked ?
  Number(hours) : null`; the change check compares `v` with `stored.placeChangesCloseHours ?? null` (unticked and
  never set → not sent).
- Payouts: `Summary.received?: { id: string; receivedAt: string; amountMmk: number; reference: string }[]`; history
  rows interleaved by date (decision 13), a payment row: date, amount, `tbPaymentToE360`, reference, empty note,
  `data-testid="received-row-<id>"`; without `received` and `receivedMmk > 0`: today's total row.
- Admin SMS: `SmsView.platformPlaceTextsDaily?: number`; number input 0–5000 step 1 "Texts for shared places per day
  (whole platform)" (`tcPlatformTextsDaily`), hint `tcPlatformTextsDailyHint` "0 stops these texts. Default 500.";
  saved as `platformPlaceTextsDaily: Number(…)` when not empty. `shTextLimits` (en, my) drops "500 a day for the whole
  platform" (now the setting above); named in the report.
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build`.
- [ ] **Step 3:** Browser walk against the local API (Task 12 sample data or `npx ts-node` sample from Task 12 Step 1
  if ready, else a local organizer made by hand): tick the cut-off, save 24, reload shows 24; untick, save, reload
  shows off; a finance member cannot open the form (as today); payout history of an organization with two payments
  shows two lines, newest first; admin saves 0 and 1200 and sees them again; en and my. Commit `portal: changes
  cut-off, payment lines, text ceiling`.

### Task 5: Portal — drag tables in the map editor
**Tree:** `apps/web` plus one new unit spec in `apps/api/test/`. **Files:** Modify `app/components/SeatMapView.tsx`
(props, `Gesture` ~200, pointer handlers ~212–296, table outlines ~360), `app/components/SeatMapEditor.tsx` (state
~108–150, preview ~566), `app/lib/i18n.ts`. Create `app/lib/table-drag.ts`, `apps/api/test/table-drag.spec.ts`. Must
not touch `lib/seat-layout.ts`, `api/src/modules/seating/layout.ts`, other users of `SeatMapView`.
**Interfaces — Produces:**
```ts
// SeatMapView: onTableDrag?: (tableKey: string, p: { x: number; y: number } /*layout coords of the table centre*/, phase: 'move' | 'end' | 'cancel') => void;
//   Gesture + { kind: 'table'; key: string; cx: number; cy: number; ox: number; oy: number /*pointer − centre*/; moved: boolean }
// lib/table-drag.ts
export function moveTable(l: Layout, tableKey: string, to: { x: number; y: number }): Layout; // decision 10; input not mutated
export function overlappingTables(problems: string[]): Set<string>; // table keys named by `Section "K": tables "a" and "b" overlap`
export function onlyOverlaps(problems: string[]): boolean;
// SeatMapEditor: lastMove: { tableKey: string; x: number; y: number } | null; "Undo move" (tcUndoMove) disabled when null;
//   drag 'cancel' restores the position from the start of that drag; Save / Publish disabled while problems (as today)
```
- [ ] **Step 1:** Tests (fail first) in `apps/api/test/table-drag.spec.ts` (imports `../../web/app/lib/table-drag`
  and both validators): `a saved map is unchanged until a table is dragged` (ballroom: deep copy equal after
  `moveTable` returns; web and API `validateLayout(ballroom)` both ok, as before); `a dropped table is whole numbers and
  inside the canvas` (T:1 to (123.4, 456.6) → integer `x`, `y`; to (−500, 99 999) → every place of T:1 from
  `expandSeats` within 0..1400 × 0..1000); `a rotated section moves under the pointer` (V:A to P → its `expandTables`
  centre within 1 of P); `an overlap is marked and refused by both validators` (T:2 onto T:1: web and API
  `validateLayout` not ok, `onlyOverlaps` true, `overlappingTables` = {T:1, T:2}; moved back → both ok).
- [ ] **Step 2:** Run `npx jest test/table-drag.spec.ts` in `apps/api` (fails); implement; run again (passes;
  `seat-layout-parity.spec.ts` green and unchanged).
- [ ] **Step 3:** `npm run typecheck && npm run build`; code check `other screens keep panning`: `rg -n onTableDrag
  apps/web/app` lists only `SeatMapView.tsx` and `SeatMapEditor.tsx`.
- [ ] **Step 4:** Browser walk (Playwright, desktop mouse and a `hasTouch` 390×844 context): drag a table with mouse
  and with touch; the preview follows, ends on whole numbers; drop onto another table → both outlined red, Save and
  Publish disabled, problem listed; Undo move → back, Save enabled; a drag does not also select the table or a place;
  a plain click still picks the table; typing x / y still moves it; the organizer seats tab and the event preview still
  pan by drag and select by click. Commit `portal: drag tables in the map editor`.

### Task 6: Shared whole-table cases and the portal's copy
**Tree:** `apps/api/src/modules/seating/__fixtures__/`, `apps/api/test/`, `apps/web/app/lib/`,
`apps/web/app/components/SeatsManager.tsx`, `mobile/packages/ui/test/fixtures/` (one data file). Must not touch Dart
code or other portal components.
**Interfaces — Produces:**
```jsonc
// table-selection.cases.json (layout: ballroom.json). unit of a place = units[seatKey] ?? units[tableKey] ?? null ('TABLE' | 'SEAT' | null)
{ "layout": "ballroom.json", "cases": [
  { "name": "…", "units": { "T:12": "TABLE" }, "selected": [], "tap": "T:12:3", "expect": ["T:12:1", "…", "T:12:10"] },
  { "name": "…", "units": { … }, "selected": [ … ], "unavailable": [ … ], "tidy": true, "expectKept": [ … ], "expectLost": [ … ] } ] }
```
```ts
// apps/web/app/lib/table-selection.ts
export type Unit = 'SEAT' | 'TABLE' | null;
export interface SelectionMap { tableOf(seatKey: string): string | undefined; placesOf(tableKey: string): string[]; unitOf(seatKey: string): Unit }
export function selectionMapOf(layout: Layout, unitOf: (seatKey: string) => Unit): SelectionMap;
export function wholeTableGroup(m: SelectionMap, seatKey: string): string[];
export function toggleWholeTable(m: SelectionMap, selected: ReadonlySet<string>, seatKey: string): Set<string>;
export function tidyWholeTables(m: SelectionMap, selected: Iterable<string>, available: (seatKey: string) => boolean): { kept: Set<string>; lost: Set<string> };
// SeatsManager: expand() and toggle() use these (decision 11); toggleTable (outline click) and every availability check unchanged
```
Cases (at least): a by-seat place toggles alone; a per-table place selects all 10 of T:12; any place of a selected
whole table clears all of it; a lone selected place of a table that became whole, tapped → the whole table; a row seat
(`S:1:1`) is itself whatever T's units; the rotated V:A (6 places) per table; a mixed table (tapped place SEAT, others
TABLE → itself; tapped TABLE → all); an untyped place → itself; tidy: lone place grows; tidy: one place of a whole
table unavailable → whole group lost; tidy: by-seat selection with one unavailable → only it lost; tidy: TABLE became
SEAT → all places kept singly.
- [ ] **Step 1:** Tests (fail first) `apps/api/test/table-selection-parity.spec.ts`: `the cases file and the apps'
  copy are identical` (bytes of the two JSON files equal); per case `portal: <name>` (sets equal to `expect` /
  `expectKept` / `expectLost`); per tap case `server: <name> never splits a whole table` (`wholeTableViolations(expect,
  seats)` = `[]`, seats from the API `expandSeats(ballroom)` with the case's units).
- [ ] **Step 2:** Run (fails); write the cases, the copy, the portal lib; switch `SeatsManager` to it; run (passes).
- [ ] **Step 3:** `npm run typecheck && npm run build`; browser: organizer seats tab guests mode, a whole table
  selects and clears as one, a by-seat table place by place. Commit `seating: one list of whole-table selection cases`.

### Task 7: Dart core and ui — new fields, payment lines, the shared selection helper
**Tree:** `mobile/packages/{core,ui}` only. **Files:** Modify `core/lib/src/{places,org}.dart`,
`ui/lib/event360_ui.dart` (export). Create `ui/lib/src/table_selection.dart`, `ui/test/table_selection_test.dart`,
`core/test/tables_clean_up_models_test.dart`. Must not touch the apps.
**Interfaces — Consumes** Task 6 (cases copy), Tasks 1–2 shapes. **Produces:**
```dart
// places.dart
//   PlacesView.changesCloseAt (DateTime?; from j['changesCloseAt'])
//   PlaceItem.canRename (bool; j['canRename'] is bool ? it : canTakeBack), PlaceItem.takeBackBlock (String?)
// org.dart
class ReceivedPayment { const ReceivedPayment({required this.id, required this.amountMmk, required this.receivedAt, required this.reference});
  final String id, reference; final int amountMmk; final DateTime receivedAt; factory ReceivedPayment.fromJson(Map<String, dynamic> j); }
//   PayoutSummary.received (List<ReceivedPayment>, default const []); final bool hasReceivedLines (true when the body had 'received')
// table_selection.dart (indexes of SeatLayout.seats; soldWhole(i) = the place's type is priced per table)
List<int> wholeTableGroup(SeatLayout l, int index, bool Function(int index) soldWhole);
List<int> toggleWholeTable(SeatLayout l, List<int> selected, int index, bool Function(int index) soldWhole); // order kept, new appended
({List<int> kept, List<int> lost}) tidyWholeTables(SeatLayout l, List<int> selected, bool Function(int index) soldWhole, bool Function(int index) available);
```
- [ ] **Step 1:** Tests (fail first). core: `a places view without a cut-off reads as before` (Task 1 off body:
  `changesCloseAt` null, `canRename` == `canTakeBack`, `takeBackBlock` null); `a places view with a cut-off` (on body:
  time parsed, `canRename` true with `canTakeBack` false, `takeBackBlock` `PLACE_CHANGES_CLOSED`); `payment lines`
  (`received` parsed in order; a summary without the key → `[]`, `hasReceivedLines` false). ui `the shared cases`
  (loads `test/fixtures/table-selection.cases.json` and `ballroom.json`; each case by name, compared as sets).
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in core, ui, user_app, organizer_app (unchanged apps
  still green). Commit `core: cut-off fields, payment lines, whole-table helper`.

### Task 8: Buyer app — cut-off line, rename, PLACE_CHANGES_CLOSED, picker on the shared helper
**Tree:** `mobile/apps/user_app` only. **Files:** Modify `lib/screens/places_screen.dart` (row actions ~279–292,
header), `lib/app/places_text.dart` (`placeReasonText`), `lib/screens/seat_picker_screen.dart` (`selectionFor` ~32
delegates; tidy ~206–240), `lib/l10n/app_{en,my}.arb` (+ `flutter gen-l10n`). Create `test/places_cutoff_test.dart`.
**Interfaces — Consumes** Task 7. **Produces:**
- `String changesCloseText(L10n t, DateTime at, String lang)` in `places_text.dart`: `tcChangesClose` "Changes close
  {when}" with `formatDay` + `formatTime` (Myanmar time, `toYangon`).
- Places screen: the line under the event header when `view.changesCloseAt != null`; past it (any place with
  `takeBackBlock == 'PLACE_CHANGES_CLOSED'`) `tcChangesClosed` "Taking back and sending to someone else are closed.
  You can still change a guest's name." Row: Take back and Send to someone else shown only when `canTakeBack`; Change
  name when `sentOut && canRename`; give away as today.
- `placeReasonText`: `'PLACE_CHANGES_CLOSED' => t.tcErrChangesClosed` ("Changes to sent places are closed for this
  event."); on that code from take-back or send-to the screen shows it and reloads (`ref.invalidate(eventPlacesProvider
  (eventId))`).
- `selectionFor(l, types, typeOf, i)` keeps its signature and returns `wholeTableGroup(l, i, soldWhole)`; the refresh
  tidy uses `tidyWholeTables`; availability checks, limits and messages unchanged.
- [ ] **Step 1:** Tests (fail first) with the fake API: `no cut-off: today's screen` (no line; actions as before);
  `changes close line` (en "Changes close …" with Yangon time of a fixed instant; my); `after the cut-off rename stays`
  (`canTakeBack` false + `takeBackBlock`: Take back and Send to someone else absent, Change name present and works,
  the closed line shown); `an older API without canRename` (`canTakeBack` true → rename shown); `PLACE_CHANGES_CLOSED
  has its own sentence and reloads` (fake take-back throws 409 with the code: the sentence shown in en and my, the view
  fetched again); `the picker follows the shared rule` (tap a per-table place → whole table; tap a mixed table's
  by-seat place → itself); existing `table_picker_test.dart`, `places_test.dart`, `places_fixes_test.dart`,
  `tickets_saved_first_test.dart` untouched and green; sweep entries (places screen with the cut-off line, en, my,
  2.0×).
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in user_app. Commit `user app: changes cut-off`.

### Task 9: Crew app — saved scans remember what was shown; the door notice
**Tree:** `mobile/apps/crew_app` only. **Files:** Modify `lib/app/checkin_controller.dart` (`notValidAfterSync` ~26
stays; `CheckinState`; `_sync` ~190; `_acceptOffline` ~258; `build` ~107), `lib/main.dart` (router `builder`),
`lib/screens/lookup_screen.dart` (~81 hold/release around the card dialog), `lib/l10n/app_{en,my}.arb` (+ gen-l10n).
Create `lib/widgets/door_notice.dart`, `test/door_notice_test.dart`. Must not touch `_offlineScan`'s decisions, the
timers (~119–120), `scan()`'s online path, `result_card.dart`'s outcomes, the core crew models.
**Interfaces — Produces:**
```dart
const noticeAfterSync = {'INVALID', 'VOID', 'REFUNDED', 'TRANSFERRED'}; // never ALREADY_CHECKED_IN
@immutable class RejectedScan { const RejectedScan({required this.clientId, required this.result, this.reason, this.shownName, this.shownSeat, this.shownSeatMy, this.holderNow, required this.scannedAt});
  final String clientId, result; final String? reason, shownName, shownSeat, shownSeatMy, holderNow; final DateTime scannedAt;
  Map<String, dynamic> toJson(); factory RejectedScan.fromJson(Map<String, dynamic> j); }
// CheckinState + rejected (List<RejectedScan>, from prefs 'crew_rejected_<eventId>'), noticeHolds (int)
// pending item + '_shown': {'name', 'seat', 'seatMy'} when the accepted card showed a ticket
// _sync: upload = [for (s in batch) Map.of(s)..removeWhere((k, _) => k.startsWith('_'))]; new rejected (accepted + noticeAfterSync,
//   holderNow = answer.ticket?.holderName when reason is 'outdated_qr' | 'changed_hands' or result 'TRANSFERRED' and it differs from shownName)
//   saved to prefs before the pending queue; deduped by clientId; conflicts exactly as today
void dismissNotice(); void holdNotice(); void releaseNotice();
bool get noticeDue => rejected.isNotEmpty && last == null && noticeHolds == 0;
class DoorNoticeGate extends ConsumerWidget { const DoorNoticeGate({super.key, required this.child}); }
// full screen over every screen while noticeDue: title, each scan (place, "Shown: {name}", why (syncWhy* words), "Now with {holderNow}"), one gold "I've told the door team" button
```
Strings: `dnTitle` "Check-ins not valid after sync", `dnIntro` "These people were let in while this phone was offline.
The server did not accept their tickets.", `dnShown` "Shown: {name}", `dnHoldsNow` "Now with {name}", `dnNoName`
"Name not saved", `dnDismiss` "I've told the door team" (en and my).
- Existing test change (named): `sync_results_test.dart` `syncedWith` dismisses the door notice when one is shown
  (one tap on `dnDismiss` after its `pumpAndSettle`), because the new notice covers the screen by design; every
  expectation in that file stays as it is.
- [ ] **Step 1:** Tests (fail first) in `door_notice_test.dart` with `FakeCrewApi`: `the upload is unchanged` (offline
  accept then sync: `api.synced.single.keys` equal today's set — `clientId, qr, method, deviceId, scannedAt` (+ `gate`
  when set) — no `_shown`, no `_accepted`); `the offline decision is unchanged` (valid, stale version, VOID in the list,
  repeat, not in list: same `result` / `reason` as before); `a saved scan keeps what was shown` (prefs pending item has
  `_shown.name` "Aung Aung" and the seat); `a rejected scan raises the notice` (sync answers INVALID `changed_hands`
  with ticket holder "Ko New": full-screen notice with the seat, "Shown: Aung Aung", the changed-hands reason, "Now
  with Ko New"; also VOID, REFUNDED, TRANSFERRED); `no notice for already checked in` (the server answers
  ALREADY_CHECKED_IN, as for a resend after a dropped connection: no notice; today's banner shown); `an accepted answer
  raises no notice`; `the notice waits for the result card` (a non-accepted card open: no notice; close it → notice;
  lookup card dialog open → no notice until it closes); `the notice collects everything not yet dismissed` (two syncs
  → one notice with both); `the notice survives a restart` (new `ProviderContainer` on the same prefs → notice shown;
  after dismiss and restart → none); `an older saved scan without what was shown` (`dnNoName`); en and my; sweep entry
  (notice with two scans, 2.0×).
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in crew_app (`crew_test.dart`, `sharing_test.dart`,
  `tables_test.dart`, `groups_test.dart` untouched and green). Commit `crew app: door notice after sync`.

### Task 10: Organizer app — payment lines, Seats tab on the shared helper
**Tree:** `mobile/apps/organizer_app` only. **Files:** Modify `lib/screens/payouts_screen.dart` (history ~105),
`lib/screens/event/seats_tab.dart` (`_groupKeys` ~140, refresh keep ~128–136), `lib/l10n/app_{en,my}.arb` (+
gen-l10n). Create `test/payouts_lines_test.dart`, `test/seats_shared_rule_test.dart`.
**Interfaces — Consumes** Task 7. **Produces:** history interleaves `_PayoutRowTile` and `_ReceivedRowTile` (key
`payoutReceived-<id>`: date, amount, `tcPaymentToE360` "Payment to Event 360", reference) by date, newest first; the
`receivedMmk` tile stays; an older API (`hasReceivedLines` false) shows today's screen. `_groupKeys` returns the seat
keys of `wholeTableGroup`; the refresh keep uses `tidyWholeTables`; `_selectable`, `tableNotAvailable` and `_tapTable`
unchanged.
- [ ] **Step 1:** Tests (fail first): `payment lines in the history` (two payments and one payout interleaved by date;
  reference shown; en, my); `no payments: today's history`; `the Seats tab follows the shared rule` (per-table place →
  whole table; mixed table by-seat place → itself; a table that becomes whole on refresh keeps only a fully free
  group); existing `payouts_screen_test.dart`, `seats_tab_test.dart` untouched and green; sweep entry (history with
  lines, 2.0×).
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in organizer_app. Commit `organizer app: payment
  lines, shared whole-table rule`.

### Task 11: Wording sheet and strings check
**Tree:** `docs/i18n/seating-my-review.csv`; arb / `i18n.ts` only to fix a gap found here.
- [ ] **Step 1:** Remove duplicates so each (key, where) has one row. Today: `seatsSelected`, `releaseConfirm`,
  `issueConfirmText`, `seatsViewGuests`, `ticketsIssued`, `ticketCount` (organizer app; rows ~402/511, 407/512,
  413/513, 432/510, 434/514, 505/515) and `profileIntro` (user app; ~673/888); keep the row whose Myanmar equals the
  app's current `app_my.arb` value (e.g. `{countText}` over `{count}`), drop the other.
- [ ] **Step 2:** Add rows for every key Tasks 4, 5, 8, 9, 10 report (`where` = `portal`, `user app`, `crew app`,
  `organizer app`), update `shTextLimits` (portal) to its new text; `TERM:` row "changes close" / "close changes to
  shared places".
- [ ] **Step 3:** Check (script in the step, not committed): every `tc*` key in `apps/web/app/lib/i18n.ts` (`en` and
  `my`) and every arb key added in this pass has a row with both columns filled; no (key, where) twice; no exact
  duplicate row; no `my` value equal to its `en` value except numbers and names. Fix gaps; `flutter analyze`; `npm run
  typecheck`. Commit `i18n: tables clean-up wording, duplicates removed`.

### Task 12: Run-through on a local copy
**Tree:** `apps/api/scripts/`, `docs/design/tables-clean-up/`, `docs/design/table-ticket-sharing/` (replaced files
only).
- [ ] **Step 1:** `apps/api/scripts/sample-clean-up.ts` (as `sample-community.ts`: refuses a non-localhost
  `DATABASE_URL`, boots the API in-process, `--serve`, `--out`): ballroom event with a whole-table type and a cut-off of
  24 h, a second event starting in 2 h with the cut-off on (closed); host H with table 12 (direct sale) and places sent
  to G1 (signed in) and G2; a comp table; organizer O with two payments received rows and a payout; crew C; SMS
  settings in test mode with SMSPoh `fetch` stubbed in-process (no real text), `platformPlaceTextsDaily` 500.
- [ ] **Step 2:** Playwright 390×844 on the user, crew and organizer web builds and the portal, en and my: the final
  send screen and its warnings (empty rows, own number, a name with a number, paste list, also-text tick), the message
  sheet, rename; My places with "Changes close …", and after the cut-off (rename only, the closed line, the
  `PLACE_CHANGES_CLOSED` sentence); host notices on a refund and on an event cancellation (inbox); the crew app offline
  (`context.setOffline(true)`): accept G1's place offline, take it back as H through the API, reconnect → the
  full-screen notice (held while a card is open), restart the page → still there, dismiss; a resend case answering
  "already checked in" shows the banner only; portal: the cut-off setting, payout lines, admin ceiling, dragging tables
  (mouse and touch) into an overlap and Undo move; organizer app payout lines; 2.0× text versions of the places screen
  with the cut-off line, the door notice and the payout history.
- [ ] **Step 3:** Screenshots to `docs/design/tables-clean-up/` (`NN-name-en.png`, `-my.png`). Replace in
  `docs/design/table-ticket-sharing/` the send-screen and message shots taken before the last fix rounds:
  `03-send-choose-4-places`, `04-send-paste-list`, `05-send-rows-filled`, `06-message-sheet`,
  `30-message-sheet-one-place-en`, `31-send-validation-empty-rows-en`, `62-send-also-text-tick`,
  `62-send-also-text-ticked-en`, `70-own-number-refused`, `27-name-with-phone-refused` (same names, en and my where
  they exist); open each other file of that folder and list any that no longer matches the app. Commit
  `docs(design): tables clean-up run-through` (never push); list every visual problem seen.
