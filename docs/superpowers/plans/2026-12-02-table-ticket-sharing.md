# Table Ticket Sharing (project 2 of 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Whoever holds several places of an event outright (a table, or several seats; paid, direct-sale or guest
tickets) acts as the **host**: sends places to guests by phone number (up to 24 at once), sees each place as not
sent / sent / opened / arrived / given away, takes a place back or sends it to someone else until its guest is checked
in, and may give a sent place away fully. Guests get inbox and push; the host gets a ready-made message; a text from
Event 360 only when the host asks, within the admin's limit. Door staff see how many of a table have arrived.

**Architecture:** A sent place is a real ticket: the guest becomes `holderUserId` and the host is recorded in a new
`Ticket.hostUserId`; take-back reverses it (QR version +1), release clears the host. Everything that reads holders
keeps working; the places that must also accept the host (limits, access checks, notices) go through two helpers in
`tickets/hosting.ts`: "counted owner" = `COALESCE(host, holder)` and "holder or host". Every change of hands is a
conditional update (still VALID, same holder/host, same QR version), and a door check-in is tied to the QR version
that was scanned, so a place changing hands at the same instant cannot be checked in on the wrong code. History is
`TicketTransfer` rows with a new `kind`. Texts are a separate, opt-in step after the commit, counted per place and per
host per day. New response keys appear only when sharing is involved.

**Tech Stack:** NestJS + Prisma (PostgreSQL); Next.js 15 portal; Flutter, Riverpod 3, go_router, gen-l10n (en, my),
share_plus.
**Spec:** `docs/superpowers/specs/2026-12-02-table-ticket-sharing-design.md` (incl. "Settled after the builder check"
and "The QR code when a place changes hands").

## Plan decisions (left to the builder by the spec; decided here)

1. **Routes.** `POST /v1/me/events/:eventId/places/send` `{ places: [{ ticketId, phone, name? }] (1..24), alsoText? }`;
   `POST …/places/:ticketId/take-back`; `POST …/places/:ticketId/send-to` `{ phone, name?, alsoText? }` (send to
   someone else); `POST …/places/:ticketId/release`; `GET /v1/me/events/:eventId/places`; `GET /v1/me/places`;
   `POST /v1/me/tickets/:id/opened` (204). New controller `PlacesController` in `TicketsModule`. Reason: one prefix,
   the existing `me/tickets` controller keeps today's routes untouched.
2. **Action answers** are small and identical for every number: send `{ ok: true, places: n }`, the others
   `{ ok: true }`; the app re-reads `GET …/places`. Reason: nothing in an answer can depend on whether a number is
   registered.
3. **Reason codes** (all `{ message, reasonCode }`): 400 `INVALID_PHONE`, `OWN_NUMBER`, `DUPLICATE_PLACE`; 404
   `PLACE_NOT_FOUND` (not yours / not your guest's); 409 `PLACE_NOT_SENDABLE` (not VALID, hosted, not held by you),
   `PLACE_CHANGED` (a conditional update missed: refund, removal, scan or another request won), `EVENT_ENDED`,
   `ALREADY_CHECKED_IN` (take-back / send-to), `HOSTED_PLACE` (guest transfer / cancel), release: `GUEST_TICKET`,
   `TRANSFERS_OFF`, `TRANSFER_CUTOFF`, `TRANSFER_LIMIT`, `EVENT_ENDED`; 429 `DAILY_PLACES_LIMIT`,
   `DAILY_TEXTS_LIMIT`. Reason: plain codes the apps translate.
4. **Counted owner** (limits): `COALESCE(host_user_id, holder_user_id)`; **access** ("has a ticket"): holder or host,
   status VALID or CHECKED_IN. Both in `src/modules/tickets/hosting.ts`, used everywhere instead of ad-hoc wheres.
5. **Place states:** `ARRIVED` = CHECKED_IN (sent or not); `OPENED` = hosted, VALID, `openedAt` set; `SENT` =
   hosted, VALID; `NOT_SENT` = held outright, VALID; `GIVEN_AWAY` = the latest `RELEASE` or `TRANSFER` row from the
   caller for a ticket of this event that the caller neither holds outright nor hosts now (one row per ticket, no
   name, the receiver's masked number). REFUNDED / VOID places are left out.
6. **Lock order in send** (spec: person, then event): guest accounts are inserted in phone order with
   `lockUserByPhone` (the direct-sale `lockBuyer`, moved to `auth/phone.ts` unchanged), then every user row of the
   request (caller and guests) `FOR NO KEY UPDATE` in id order, then `shareLockEvent` for a seated event (as `cancel`
   does), then the tickets `ORDER BY id` by conditional updates. Take-back / release / send-to lock the caller (and
   the new guest) the same way. Reason: same order as checkout, direct sales and guest tickets.
7. **Groups:** send resets per-ticket overrides (`groupsOverridden = false`, its `TicketGroup` rows deleted, as
   `transfer` does); take-back, send-to (the take-back half) and release leave groups as they are, so type groups
   always stay. Reason: reconciles "groups stay with the ticket" with "overrides are reset, as passing-on does".
8. **Release** clears `hostUserId`, `shareName`, `sharedAt`, `openedAt`; keeps `shareSmsCount`; `transferCount + 1`;
   QR unchanged; refusals by a shared `TicketsService.transferBlock()` (same rules and order as `transfer`; `transfer`
   itself keeps its messages). The guest gets an inbox + push `ticket_received` "the place is now yours".
9. **Notices live with the routes (Task 2)**, texts with Task 5. Reason: each API task stays testable on its own.
10. **Daily counters** reuse `community_daily_counters` through `countToday(db, key, by = 1)` (new optional `by`;
    default behaviour unchanged) with cross-event keys `places_sent:all:<userId>` (100) and
    `place_texts:all:<userId>` (30), counted inside the request's transaction (a refused request rolls back).
11. **Throttle:** `PerUserThrottleGuard` + `@PerUserLimit(10)` on send, send-to, take-back, release (10 per minute
    per person), loose per-IP `@Throttle` 600/min as the backstop (as `ProfileController`).
12. **Texts:** asked places = places of the request when `alsoText`, `textsPerPlace > 0`, SMS enabled and
    `shareSmsCount < textsPerPlace`; each asked place gets `shareSmsCount + 1` and counts 1 against today's 30 (more
    than left → 429 `DAILY_TEXTS_LIMIT`, nothing sent). After commit, an asked place whose guest has no `user_app`
    push device (or the platform push is off) gets one text through `SmsService.send(phone, text, 'notify')`. Text
    (ASCII, ≤ 160): `Event 360: {First} sent you a place for {Title}. Open: {APP_URL}/#/tickets`, dropping the title,
    then the name, when either is not plain Latin letters/digits/space/`.,'&-` or the text would pass 160.
    `APP_URL` env, default `https://app.event360.app` (as `apps/site/app/lib/config.ts:4`).
13. **"Ever signed in"** = the user has any `refresh_tokens` row (rows are never deleted). Event cancelled / changed
    texts skip a user whose every live ticket at the event is hosted-in and who has no refresh token; inbox and push
    unchanged.
14. **Cancel notices:** refund → `ticket_cancelled` to every holder and host of the refunded tickets except the buyer
    (who keeps `order_refunded`); direct-sale cancel → its holders plus hosts; guest-ticket revoke → holders and
    hosts of the revoked tickets. Inbox + push, never SMS.
15. **Door:** `table { key, label, labelMy, arrived, places }` on scan / lookup / undo answers only for a ticket at a
    table; `arrived` = CHECKED_IN tickets on that table's seats. Holder line for a hosted ticket: profile name, else
    `shareName`, else `•••• 1234`; `hostName` (host's profile name, else the comp's guest name, else masked) only when
    hosted. Manifest: `tableKey` on table tickets and `tables: [{ key, label, labelMy, places }]` only when non-empty;
    offline `arrived` = manifest tickets of that key CHECKED_IN or checked in on this device.
16. **Organizer views:** hosted rows add `shareName` and `guestOf` (host name) and mask the holder's phone; the
    attendees CSV gets a trailing `guest_of` column only when the event has a hosted ticket (the header is pinned at
    `orgtools.e2e-spec.ts:188`); the comps list / print use the typed name for a sent comp and add `hostName`.
17. **My table picture:** `GET …/places` carries `tables: TableOutline[]` (API `expandTables`, only the caller's
    tables) and each table place its `tableKey` and `place` number; `event360_ui` gains a `TablePicture` that draws one
    outline with its places (public `tablePlaceOffsets`, same maths as the map). Reason: no full-map download.
18. **`GET /v1/me/places`** lists events not ended more than 7 days ago where the caller hosts any place or owns two
    or more outright: `{ eventId, slug, title, titleMy, startsAt, endsAt, status, coverImageUrl, places, sent }`.
19. **Opened:** `POST /v1/me/tickets/:id/opened` sets `openedAt` once (conditional on hosted, VALID, null); 204 for
    any of the caller's tickets (also when nothing changed), 404 otherwise. The ticket screen calls it once per
    session for a hosted ticket.
20. **Guest's ticket:** `host: { name }` (host's profile name, else masked number); `wholeTable.priceMmk: null`;
    `canTransfer` / `canCancel` false. Strings prefix: portal `sh*`, arb `sh*`.
21. **The host's copy after a send works until one copy is scanned.** The spec's Testing list (line 215: "QR of the
    host stops and the guest's works") predates the owner's QR decision (lines 201–210: the code does not change on
    send; whoever is scanned first uses the place). The plan follows the decision; the test is `one place, two copies:
    the first scan wins`, and "stops" is tested for take-back and send-to.

## Global Constraints

- Must not happen (spec, verbatim): A guest who lost a place (taken back, or given to someone else) still getting in
  with it at a door that is online; a place being used twice. A host losing control of a place without choosing "give
  away fully", or regaining a place they gave away. A guest passing on or cancelling a place they hold from a host. A
  place taken back after its guest was checked in. A text sent without the host asking, beyond the admin's limit, to a
  guest who got the push, or on a take-back. The host (or anyone) learning from the app whether a phone number is
  registered with Event 360. A host using the feature to text or probe many numbers (abuse). A place counted against
  the wrong person's ticket limit, or a host losing their access to the event's guide, notices or community because
  they sent all their places. Ordinary passing-on of tickets, the whole-table rule, check-in results, or the buyer's
  saved (offline) tickets for existing ticket holders changing. A guest's phone number, typed by a host, shown to the
  organizer in full.
- Migration `apps/api/prisma/migrations/20261202050000_table_ticket_sharing/` (after `20261202040000`): additive only
  (new enum, nullable columns or columns with defaults, indexes, one FK), hand SQL, then `npx prisma generate`. Never
  edit an existing migration; no column renamed, dropped or retyped.
- Every existing suite passes unchanged (`tickets`, `table-seating`, `direct-sales`, `seating`, `payments`,
  `waitlist`, `crew`, `community*`, `notifications`, `sms`, `streaming`, `orgtools`, `conference-guide*`,
  `event-guide`, all unit specs; Flutter `tickets_saved_first_test.dart`, `crew_test.dart`, `tables_test.dart`,
  `guests_tab_test.dart`, …). No task here edits an existing test; one that must names the test and why.
- Ordinary `transfer` behaviour unchanged (QR +1, `transferCount + 1`, its messages, account made outside the
  transaction) except the new `HOSTED_PLACE` refusal for a hosted ticket. Responses without sharing involved keep
  today's keys exactly (`conference-guide.e2e-spec.ts:136`, `event-guide.e2e-spec.ts:179` pin ticket keys); `myTickets`
  stays a plain array.
- Local test DB only: `DATABASE_URL=postgresql://event360:pw@localhost:5432/event360`, schema by `npx prisma db
  push`; shared by every suite (run one at a time, `maxWorkers: 1`): assert only on your own rows, phones from
  `uniquePhone()` (`test/unique-phone.ts`). No real SMS: stub `SmsService.settingsConfig` / `send` (or `fetch` to
  SMSPoh as `sms.e2e-spec.ts`); a test that writes the `sms` platform setting restores the row it found. Push faked as
  `notifications.e2e-spec.ts:61` (`PushSettingsService.config` spy + `FcmClient` stub). `OTP_DEV_ECHO=true`,
  `PAYMENTS_MOCK=true`. No accounts or data on dev or prod; no secrets in files.
- API: `npx tsc --noEmit && npx jest`. Portal: `npm run typecheck && npm run build` in `apps/web`. Flutter: `flutter
  analyze` zero warnings and `flutter test` in core, ui, user_app, crew_app, organizer_app. Web-safe Dart; no `dart
  format` on existing files.
- Every new string in English and Myanmar (`app_en.arb` / `app_my.arb` per app, portal `lib/i18n.ts` `en` and `my`)
  with a row in `docs/i18n/seating-my-review.csv` (`where` = `user app` | `organizer app` | `crew app` | `portal` |
  `all` | `sms`); natural Myanmar, no uppercase styling. One gold button per screen or sheet; new screens and sheets
  join the 2.0× text sweep (390×844, en and my).
- Commit on the current branch; implementers `git add` only their task's own paths, never push, never `git stash`,
  report once. No model names anywhere but the footer, which closes every commit exactly as:
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`

## Review Focus

Each "Must not happen" line and its pinning tests:
- Lost place gets in online; a place used twice. Pins: Task 1 `a scan only checks in the QR version it read`; Task 2
  `a guest who lost a place is refused at an online door` (take-back and send-to: old QR `INVALID` `outdated_qr`, new
  guest's QR accepted), `one place, two copies: the first scan wins`.
- Host losing control / regaining a given-away place. Pins: Task 2 `only the host acts on a sent place` (guest and
  stranger: take-back, send-to, release → 404 `PLACE_NOT_FOUND`), `a released place cannot be taken back or sent by its
  old host`.
- Guest passes on or cancels. Pin: Task 2 `a guest cannot pass on or cancel a hosted place` (transfer, cancel → 409
  `HOSTED_PLACE`; send → 409 `PLACE_NOT_SENDABLE`; `canTransfer`/`canCancel` false).
- Taken back after check-in. Pins: Task 2 `take-back is refused after check-in`, `take-back racing a scan: exactly one
  wins`.
- Texts. Pins: Task 5 `no text unless asked`, `a guest with push gets no text`, `texts stop at the place limit and at
  30 a day`, `no text on take-back or release`, `setting 0 or SMS off: no text and no count`.
- Registration probing. Pins: Task 2 `the answer is the same for registered and unknown numbers`; Task 3 `places show
  the typed name, never the profile name`; Task 5 `texts left is the same whoever has the app`.
- Abuse. Pins: Task 2 `24 places per request`, `100 places a day per host`, `send is limited per person`; Task 5
  `texts stop at the place limit and at 30 a day`.
- Wrong limit / lost access. Pins: Task 4 `a sent place counts for the host, not the guest` (registerFree, checkout,
  waitlist), `a host with every place sent keeps guide info, announcements, community and live stream`, `the guest
  has access too`, `a host stays listed while hosting`; Task 9 `a host with every place sent opens the guide`.
- Existing behaviour unchanged. Pins: Task 2 `ordinary transfer is unchanged`, `sending places of a whole table moves
  no seat`; Task 1 `existing check-in results are unchanged`; Task 3 `responses without sharing keep today's keys`;
  Task 8 `today's ticket parser reads a hosted ticket`; saved-copy and offline door tests untouched (Tasks 9, 10).
- Typed number shown in full. Pins: Task 6 `organizers see a hosted guest's number masked` (attendees, CSV, comps
  list, print data); Task 7 browser check.

Parallel lanes: API Tasks 1 → 2 → 3 → 4 → 5, Task 6 after 4; portal Task 7 after Task 1 (codes against the
interfaces below, walked after 5–6); Dart Task 8 any time, then 9 and 10 in parallel; 11 after 7, 9, 10; 12 last.

### Task 1: API — migration, hosting helpers, check-in tied to the scanned QR version
**Tree:** `apps/api`. **Files:** Modify `prisma/schema.prisma`, `src/modules/auth/phone.ts`,
`src/modules/seating/direct-sales.service.ts` (use the moved `lockUserByPhone`), `src/modules/community/daily-limit.ts`,
`src/modules/checkin/checkin.service.ts`. Create
`prisma/migrations/20261202050000_table_ticket_sharing/migration.sql`, `src/modules/tickets/{hosting,hosting.spec}.ts`,
`src/modules/auth/phone.spec.ts` (new cases only if it exists), `test/sharing-fixture.ts`, `test/sharing.e2e-spec.ts`.
**Interfaces — Produces:**
```ts
// schema: enum TicketTransferKind { TRANSFER SHARE TAKE_BACK RELEASE }
// Ticket + hostUserId String? @map("host_user_id") @db.Uuid; host User? @relation("TicketHost", fields: [hostUserId], references: [id])
//        + shareName String? @map("share_name"); sharedAt DateTime? @map("shared_at"); openedAt DateTime? @map("opened_at")
//        + shareSmsCount Int @default(0) @map("share_sms_count"); @@index([hostUserId])
// User + hostedTickets Ticket[] @relation("TicketHost")
// TicketTransfer + kind TicketTransferKind @default(TRANSFER); @@index([fromUserId, kind])
// hosting.ts
export const PLACES_PER_REQUEST = 24; export const DAILY_PLACES_SENT = 100; export const DAILY_PLACE_TEXTS = 30;
export type PlaceState = 'NOT_SENT' | 'SENT' | 'OPENED' | 'ARRIVED' | 'GIVEN_AWAY';
export const countedFor = (userId: string): Prisma.TicketWhereInput => ({ OR: [{ holderUserId: userId, hostUserId: null }, { hostUserId: userId }] });
export const heldOrHosted = (userId: string): Prisma.TicketWhereInput => ({ OR: [{ holderUserId: userId }, { hostUserId: userId }] });
export const COUNTED_OWNER_SQL = (t: Prisma.Sql) => Prisma.sql`COALESCE(${t}.host_user_id, ${t}.holder_user_id)`;
export function placeState(t: { status: string; hostUserId: string | null; openedAt: Date | null }): Exclude<PlaceState, 'GIVEN_AWAY'> | null; // null for REFUNDED/VOID/TRANSFERRED
// phone.ts
export function toLatinDigits(s: string): string;                 // U+1040–U+1049 → 0–9
export async function lockUserByPhone(tx: Prisma.TransactionClient, phone: string): Promise<string>; // was DirectSalesService.lockBuyer, body unchanged
// daily-limit.ts
export async function countToday(db: Db, key: string, by = 1): Promise<number>;
// checkin.service.ts: checkIn(actor, ticketId, input, guide, known?, qrVersion?: number)
//   QR scans (scan, sync with qr) pass claims.v; the update is `WHERE id AND status='VALID' AND qr_version = v`;
//   a miss on a VALID ticket whose version moved answers { result: 'INVALID', reason: 'outdated_qr', ticket }.
// test/sharing-fixture.ts
export async function bootSharing(): Promise<SharingCtx>; // app, http, prisma, notify, admin A, org O (owner), crew C, login(phone?) → { token, user }
// SharingCtx.tableEvent(): Promise<{ eventId; orgId; host: H; places: string[] /*10 ticket ids of T:12, direct sale to H*/ }>  (ballroom fixture)
// SharingCtx.freeEvent(maxPerOrder = 4): Promise<{ eventId; ttId }>; SharingCtx.paidEvent(): Promise<{ eventId; ttId; buy(h: H, n: number): Promise<string /*orderId, PAID via PAYMENTS_MOCK*/> }>; SharingCtx.compTable(phone): guest hold + issue of T:11 (4 places)
```
Migration SQL: `CREATE TYPE "TicketTransferKind" …`; `ALTER TABLE "ticket_transfers" ADD COLUMN "kind" … NOT NULL
DEFAULT 'TRANSFER'`; `ALTER TABLE "tickets" ADD COLUMN "host_user_id" UUID, "share_name" TEXT, "shared_at"
TIMESTAMP(3), "opened_at" TIMESTAMP(3), "share_sms_count" INTEGER NOT NULL DEFAULT 0`; the two indexes; FK
`tickets_host_user_id_fkey` → `users(id)` ON DELETE RESTRICT ON UPDATE CASCADE. Header comment as `20261202040000`.
- [ ] **Step 1:** Tests (fail first). `hosting.spec.ts`: `placeState` for VALID/no host → `NOT_SENT`, hosted →
  `SENT`, hosted + openedAt → `OPENED`, CHECKED_IN (hosted or not) → `ARRIVED`, VOID / REFUNDED → null; constants
  `24`, `100`, `30`. `phone.spec.ts`: `toLatinDigits('၀၉၇၈၁၂၃၄၅၆၇') === '09781234567'` and `normalizeMyanmarPhone` of
  that is `'+959781234567'`; Latin text passes through unchanged. e2e `sharing.e2e-spec.ts` (describe `Sharing:
  data and door`): `migration leaves every existing row as it was` (a transfer made through today's route has `kind
  TRANSFER`; existing tickets `hostUserId` null, `shareSmsCount` 0); `countToday counts by` (key with `by` 5 → 5,
  then 1 → 6); `a scan only checks in the QR version it read` (ticket at v1; `checkIn(…, 1)` after a direct DB bump to
  v2 → `INVALID` `outdated_qr`, status still VALID, no `checkins` row; with 2 → `ACCEPTED`); `existing check-in
  results are unchanged` (fresh QR ACCEPTED, repeat ALREADY_CHECKED_IN with a duplicate row, VOID QR → VOID, manual
  check-in by id still works without a version, offline `sync` of a stale QR → INVALID).
- [ ] **Step 2:** Run `npx jest src/modules/tickets/hosting.spec.ts test/sharing.e2e-spec.ts` (fails).
- [ ] **Step 3:** Migration by hand, `npx prisma generate`, `npx prisma db push` (local DB); implement signatures.
- [ ] **Step 4:** `npx tsc --noEmit && npx jest` (all green; `direct-sales.e2e-spec.ts` untouched). Commit
  `api: ticket host fields and check-in by QR version`.

### Task 2: API — send, take back, send to someone else, give away fully; guests cannot pass on
**Tree:** `apps/api`. **Files:** Create `src/modules/tickets/{places.service,places.controller,places.dto}.ts`.
Modify `src/modules/tickets/{tickets.module,tickets.service}.ts`, `src/modules/notifications/notify.service.ts`
(kinds and two builders only); tests in `test/sharing.e2e-spec.ts` (new describe `Sharing: sending`).
**Interfaces — Consumes** Task 1. **Produces:**
```ts
class PlaceToSendDto { @IsUUID() ticketId: string; @IsString() @Length(6, 30) phone: string; @IsOptional() @IsString() @MaxLength(60) name?: string }
class SendPlacesDto { @ArrayMinSize(1) @ArrayMaxSize(24) @ValidateNested({ each: true }) places: PlaceToSendDto[]; @IsOptional() @IsBoolean() alsoText?: boolean }
class SendPlaceToDto { phone: string; name?: string; alsoText?: boolean }
PlacesService.send(userId: string, eventId: string, dto: SendPlacesDto): Promise<{ ok: true; places: number }>;
PlacesService.takeBack(userId: string, eventId: string, ticketId: string): Promise<{ ok: true }>;
PlacesService.sendTo(userId: string, eventId: string, ticketId: string, dto: SendPlaceToDto): Promise<{ ok: true }>;
PlacesService.release(userId: string, eventId: string, ticketId: string): Promise<{ ok: true }>;
// hook for Task 5 (Task 2: a no-op returning 0 asked): 
PlacesService.askTexts(tx, userId: string, ticketIds: string[], alsoText: boolean): Promise<string[] /*asked ticket ids*/>;
TicketsService.transferBlock(t, e): { reasonCode: 'GUEST_TICKET' | 'TRANSFERS_OFF' | 'EVENT_ENDED' | 'TRANSFER_CUTOFF' | 'TRANSFER_LIMIT'; message: string } | null; // `transfer` keeps its own messages
// NotificationKind + 'place_received' | 'place_taken_back'
NotifyService.placeReceived(guestIds: string[], hostId: string, eventId: string): void;   // inbox + push, link '/tickets'
NotifyService.placeTakenBack(guestIds: string[], hostId: string, eventId: string): void;  // inbox + push, link '/tickets'
NotifyService.placeReleased(guestId: string, hostId: string, eventId: string): void;      // kind 'ticket_received', "now yours"
```
- Send: phones `toLatinDigits` then `normalizeMyanmarPhone` (400 `INVALID_PHONE`), caller's own number 400
  `OWN_NUMBER`, a ticket twice 400 `DUPLICATE_PLACE`, event CANCELLED / COMPLETED / ended 409 `EVENT_ENDED`; every
  check before any write (no account made for a refused request). Transaction (decision 6): `countToday(tx,
  'places_sent:all:<caller>', n)` > 100 → 429 `DAILY_PLACES_LIMIT`; per ticket `updateMany({ id, holderUserId: caller,
  hostUserId: null, status: 'VALID', qrVersion: <read>, ticketType: { eventId } }, { holderUserId: guest, hostUserId:
  caller, shareName: name ?? null, sharedAt: now, openedAt: null, groupsOverridden: false })` — a miss → 409
  `PLACE_CHANGED` (or `PLACE_NOT_SENDABLE` when the read row was already not sendable), all rolled back; delete its
  `TicketGroup` rows; `TicketTransfer { kind: 'SHARE', fromUserId: caller, toUserId: guest }`; `askTexts`. After
  commit: `placeReceived` per guest. QR version and `transferCount` untouched.
- Take-back: hosted by caller (else 404), CHECKED_IN → 409 `ALREADY_CHECKED_IN`; conditional on `{ hostUserId: caller,
  status: 'VALID', qrVersion }` → `{ holderUserId: caller, hostUserId: null, shareName: null, sharedAt: null, openedAt:
  null, qrVersion: +1 }`; a miss re-reads: CHECKED_IN → `ALREADY_CHECKED_IN`, else `PLACE_CHANGED`; row `TAKE_BACK`
  (from guest to host); `placeTakenBack`. Send-to = take-back + send of that ticket in one transaction (daily count 1,
  QR +1 once). Release: hosted by caller; `transferBlock` refusal codes; conditional update → host and share fields
  cleared, `transferCount + 1`, QR unchanged; row `RELEASE` (from host to guest); `placeReleased`.
- Logs and audit: history rows only (who, when, kind); any log line names a number only through `maskPhone`.
- `TicketsService`: `transfer` and `cancel` refuse a hosted ticket first with 409 `{ reasonCode: 'HOSTED_PLACE' }`
  (`cancelBlock` gains the `hostUserId` check, so `canCancel` follows); `canTransfer` also requires `hostUserId ===
  null`. Everything else in `transfer` byte-for-byte as today.
- [ ] **Step 1:** Tests (fail first), host H with table places P1–P10 (fixture), guests G1, G2, stranger S:
  `send several places, all or nothing` (3 places to G1, G2, G2: holder = guest, `hostUserId` H, `shareName`, rows
  kind `SHARE`, `qrVersion` and `transferCount` unchanged; then a request whose third ticket is VOID → 409, the first
  two unchanged); `the answer is the same for registered and unknown numbers` (one send to a signed-in G1 and one to a
  fresh `uniquePhone()`: equal status and body; unknown number gets an account with a PHONE identity); `own number is
  refused` (400 `OWN_NUMBER`, also typed in Myanmar digits); `Myanmar digits are accepted`; `24 places per request`
  (25 → 400, nothing changed); `100 places a day per host` (counter pre-set to 99 with `countToday(…, 99)`: 2 places →
  429 `DAILY_PLACES_LIMIT`, nothing changed, counter still 99; 1 place → 200); `send is limited per person`
  (`THROTTLE_INTERNAL=true`: 11th action in a minute → 429; another person unaffected); `refused on an ended or
  cancelled event`; `a refund racing a send: one wins cleanly` (parallel refund of a paid order and send: either
  REFUNDED and send 409 with nothing changed, or sent then REFUNDED); `one place, two copies: the first scan wins`
  (host's saved QR scanned → ACCEPTED; guest's same QR → ALREADY_CHECKED_IN); `take back` (holder H again, QR v+1,
  share fields null, row `TAKE_BACK`); `a guest who lost a place is refused at an online door` (G1's old QR after
  take-back → INVALID `outdated_qr`; after send-to G2: G1's QR INVALID, G2's QR ACCEPTED); `take-back is refused
  after check-in` (409 `ALREADY_CHECKED_IN`, nothing changed); `take-back racing a scan: exactly one wins` (20 rounds
  in parallel: either ACCEPTED + 409, or 200 + INVALID; never both, never neither); `only the host acts on a sent
  place` (G1 and S: take-back, send-to, release → 404 `PLACE_NOT_FOUND`); `give away fully` (`transferCount + 1`, QR
  unchanged, host cleared, row `RELEASE`, guest's QR still ACCEPTED later); `a released place cannot be taken back or
  sent by its old host` (404); `release follows today's passing-on rules` (switch off → 409 `TRANSFERS_OFF`, inside the
  cut-off → `TRANSFER_CUTOFF`, three passes used → `TRANSFER_LIMIT`, comp → `GUEST_TICKET`, cancelled →
  `EVENT_ENDED`); `a guest cannot pass on or cancel a hosted place` (transfer, cancel → 409 `HOSTED_PLACE`; send → 409
  `PLACE_NOT_SENDABLE`; `myTickets` `canTransfer` / `canCancel` false); `guest tickets can be sent, never released`
  (comp table: send ok, release 409 `GUEST_TICKET`); `ordinary transfer is unchanged` (unsent place: QR +1,
  `transferCount + 1`, kind `TRANSFER`, same answer and messages); `sending places of a whole table moves no seat`
  (`event_seats` of the event identical before and after send, take-back, release); `a guest gets inbox and push`
  (`place_received` / `place_taken_back` rows for the guest, link `/tickets`; `toUsers` spy: no `sms` field);
  `conference overrides are reset on send only` (override set on P1 → send: `groupsOverridden` false; type groups
  still listed; take-back leaves groups).
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest`. Commit `api: send and take back places`.

### Task 3: API — my places, the guest's ticket, opened
**Tree:** `apps/api`. **Files:** Modify `src/modules/tickets/{places.service,places.controller,tickets.service,
tickets.module}.ts`, `src/modules/seating/event-seats.service.ts`; tests in `test/sharing.e2e-spec.ts` (describe
`Sharing: views`).
**Interfaces — Consumes** Tasks 1–2. **Produces:**
```ts
type PlaceView = { ticketId: string; seatLabel: string | null; seatLabelMy: string | null; tableKey?: string; place?: number;
  ticketType: { id: string; name: string; nameMy: string | null }; state: PlaceState; name: string | null /*typed only*/;
  phone: string | null /*maskPhone*/; canSend: boolean; canTakeBack: boolean; canRelease: boolean;
  releaseBlock: string | null /*reason code*/; textsLeft: number; isComplimentary: boolean };
type PlacesView = { event: { id; slug; title; titleMy; startsAt; endsAt; status }; places: PlaceView[]; tables: TableOutline[];
  textsPerPlace: number /*0 when SMS is off*/; textsLeftToday: number };
type PlacesEvent = { eventId; slug; title; titleMy; startsAt; endsAt; status; coverImageUrl: string | null; places: number; sent: number };
PlacesService.view(userId: string, eventId: string): Promise<PlacesView>;   // 404 when the caller has no place there
PlacesService.events(userId: string): Promise<PlacesEvent[]>;              // decision 18, soonest first
TicketsService.opened(userId: string, ticketId: string): Promise<void>;     // decision 19
EventSeatsService.tableOutlinesOfEvent(eventId: string): Promise<TableOutline[]>; // cached layout `outlines`
// myTickets: hosted-in ticket adds `host: { name: string }`; its wholeTable.priceMmk is null. No other key changes.
```
Places listed in seat order (`naturalCompare` of the label), then unseated by id; `textsPerPlace`, `textsLeft` and `textsLeftToday`
are 0 until Task 5 fills them (`textsLeft = max(0, textsPerPlace − shareSmsCount)`).
- [ ] **Step 1:** Tests (fail first): `my places shows every state` (10 places: 6 not sent, 1 sent, 1 opened (after
  G's `opened`), 1 arrived (scanned), 1 released → `GIVEN_AWAY` with masked phone, no name; a REFUNDED one absent;
  exact key set of a place); `places show the typed name, never the profile name` (G1 has a profile name "Real Name":
  the place shows the typed "Ko Aung"; without a typed name `name` null; G1's full number never in the body);
  `can and why not` (sent VALID: `canTakeBack` true; arrived: false; comp sent: `canRelease` false, `releaseBlock
  GUEST_TICKET`); `my table outlines` (`tables` has `T:12` only, sizes as `expandTables`; a place carries `tableKey`
  `T:12` and `place` 3 for `T:12:3`); `events with places` (`GET /v1/me/places`: H with every place sent still listed,
  `places` 10 `sent` 10; a buyer of one ticket not listed; ended 8 days ago not listed); `opened` (G1 → 204,
  `openedAt` set once (second call keeps the first time); H's own ticket → 204, nothing written; S → 404; reading
  `myTickets` writes nothing); `the guest's ticket` (`host: { name }` = H's profile name; `wholeTable.priceMmk` null;
  `ticketType.priceMmk` 0; QR present); `responses without sharing keep today's keys` (buyer with no sharing: every
  `myTickets` key set equal to `[...TICKET_KEYS…]` as the two pinning suites; the host's own unsent tickets too; a
  table buyer's tickets keep the keys `table-seating.e2e-spec.ts` expects); `stranger sees nothing` (S: `GET …/places` → 404).
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest`. Commit `api: my places`.

### Task 4: API — host or holder everywhere; notices to hosts; cancel notices
**Tree:** `apps/api`. **Files:** Modify `src/modules/payments/payments.service.ts` (`ownedOrPending`, `refundOrder`
notice), `src/modules/tickets/tickets.service.ts` (`registerFree`), `src/modules/waitlist/waitlist.service.ts`
(~154), `src/modules/notifications/{notify.service,inbox.controller}.ts`, `src/modules/community/{community.service,
visibility}.ts`, `src/modules/streaming/streaming.service.ts` (~497), `src/modules/seating/{guests.service,
direct-sales.service}.ts`. Create `test/sharing-access.e2e-spec.ts`.
**Interfaces — Consumes** Tasks 1–2. **Produces:**
```ts
// limits: counted owner (decision 4) in ownedOrPending (SQL: COUNTED_OWNER_SQL(t) = $user), registerFree `already`, waitlist `held`
// access: heldOrHosted(userId) in inbox eventAnnouncements / eventInfo, CommunityService.access + myListings,
//         visiblePeopleOn (EXISTS … (t.holder_user_id = u.id OR t.host_user_id = u.id)), StreamingService.assertEntitled
NotifyService.holders(eventId): Promise<string[]>;                       // holders ∪ hosts, distinct
NotifyService.holderAudience(eventId): Promise<{ ids: string[]; textIds: string[] }>; // decision 13
NotifyService.deliver(userIds: string[], n: NoticeText, opts?: { smsUserIds?: string[] }): Promise<number>;
NotifyService.placesStopped(ticketIds: string[], exceptUserIds: string[], cause: 'refund' | 'removed'): void; // kind ticket_cancelled, inbox + push
// direct-sales cancel: RETURNING holder_user_id, host_user_id → both told (directSaleCancelled unchanged otherwise)
// guests.revoke: after commit placesStopped(revoked ids, [], 'removed')
```
- [ ] **Step 1:** Tests (fail first) in `sharing-access.e2e-spec.ts`: `a sent place counts for the host, not the
  guest` (free type, 4 per person: H registers 4, sends 2 to G; H registers 1 more → 409; G registers 4 → ok; paid
  type through checkout: same with `ownedOrPending`; waitlist join of a sold-out type by H counts the 2 sent → 409
  `LIMIT`, by G not); `a host with every place sent keeps guide info, announcements, community and live stream` (H
  sends all: `GET /v1/me/events/:id/info` 200, `…/announcements` 200, community `access` read 200, `myListings`
  contains the event, `watchToken` for a live channel 200); `the guest has access too`; `a host stays listed while
  hosting` (H listed, sends all: still in the attendee list and their post still shows; after every place is taken
  back and refunded, gone); `notices reach hosts once` (event changed: H (all sent) and G1 get one inbox row each; H
  who also holds a place: one row; announcement recipients count H once); `event texts skip typed-in accounts never
  signed in` (event changed with SMS spy: G-fresh (account from the send, no refresh token) gets inbox, no text;
  G-signed-in gets text; H gets text; an ordinary transfer recipient who never signed in still gets text, as today);
  `a refund tells every holder and host` (paid order of 4 tickets of H, 3 sent: refund → G's get `ticket_cancelled`,
  H gets `order_refunded` only, once); `a direct-sale cancel tells hosts too`; `removing a guest ticket tells its
  holder and host` (comp sent by its guest: revoke → both get `ticket_cancelled`; no SMS row).
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest` (all `community*`, `streaming`,
  `notifications`, `waitlist`, `payments`, `direct-sales` untouched and green). Commit `api: hosts keep their access`.

### Task 5: API — texts when the host asks; admin setting
**Tree:** `apps/api`. **Files:** Create `src/modules/tickets/place-texts.ts` (+ `place-texts.spec.ts`). Modify
`src/modules/tickets/places.service.ts` (`askTexts`, `view` text fields), `src/modules/notifications/{settings.service,
notifications.module,notify.service}.ts`. Create `test/sharing-texts.e2e-spec.ts`.
**Interfaces — Consumes** Tasks 2–4. **Produces:**
```ts
// StoredSms / SmsConfig / SmsSettingsInput + sharePlaceTexts (0..3, default 2); smsView() returns it; audit lists it
// SmsSettingsDto + @IsOptional() @IsInt() @Min(0) @Max(3) sharePlaceTexts?: number
export function placeText(hostFirstName: string | null, eventTitle: string, appUrl: string): string; // decision 12, ≤160 ASCII
export const isPlainLatin = (s: string) => /^[A-Za-z0-9 .,'&-]+$/.test(s);
NotifyService.placeTexts(ticketIds: string[]): void; // background: per asked place, its guest without a user_app push device (or push off) gets one text
PlacesService.textsPerPlace(): Promise<number>;      // setting, 0 when SMS is not enabled
```
`askTexts` (decision 12) runs in the send / send-to transaction after the updates; `NotifyService.placeTexts(asked)`
after commit. Take-back and release never call it. The response is unchanged (`{ ok, places }`).
- [ ] **Step 1:** Tests (fail first). `place-texts.spec.ts`: English text with name and title ≤ 160, one GSM part;
  Myanmar title → no title; Myanmar name → no name; 150-character title → dropped; never longer than 160. e2e
  (`settingsConfig` spied enabled, `sms.send` spied, push faked; `alsoText` on a guest G-push with a `user_app`
  device and G-none without): `no text unless asked` (send without `alsoText`: 0 `send` calls, counts 0); `a guest with
  push gets no text` (asked: G-none gets one text with `/#/tickets`, G-push none; both places `shareSmsCount` 1);
  `push off: every asked place is texted`; `texts left is the same whoever has the app` (view: both places
  `textsLeft` 1 with setting 2); `texts stop at the place limit and at 30 a day` (setting 2: third ask for the same
  place → no text, count stays 2, still 200; daily counter at 29: two asked → 429 `DAILY_TEXTS_LIMIT`, nothing sent,
  no account made); `a take-back keeps the place's count` (send-to after take-back starts from the old count); `no
  text on take-back or release` (0 `send` calls); `setting 0 or SMS off: no text and no count` (view `textsPerPlace`
  0, counts unchanged); `the admin sets texts per place` (PUT 3 → GET 3; 4 → 400; −1 → 400; missing → 2; non-admin
  403; audit lists `sharePlaceTexts`; the test restores the `sms` row it found); `texts are logged masked` (`smsLog`
  `to` = `loggedSmsNumber`, purpose `notify`, no body column).
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest` (`sms.e2e-spec.ts` untouched). Commit
  `api: texts for shared places`.

### Task 6: API — door and organizer views
**Tree:** `apps/api`. **Files:** Modify `src/modules/checkin/{checkin.service,checkin.module}.ts` (import
`SeatingModule`), `src/modules/events/events.service.ts` (`attendees`), `src/modules/orgtools/orgtools.module.ts`
(`attendeesCsv`), `src/modules/seating/guests.service.ts` (`list`, `printable`). Create `test/sharing-door.e2e-spec.ts`.
**Interfaces — Consumes** Tasks 1–4. **Produces:**
```ts
// ticketInclude + host: { select: { displayName: true, phone: true } }; event_seats of the ticket for its table
// ticketView adds, only when present: table?: { key: string; label: string; labelMy: string; arrived: number; places: number }; hostName?: string
// holderLine: hosted → displayName ?? shareName ?? '•••• 1234' (comps keep " · Complimentary · <label>")
// search also matches t.share_name ILIKE
// manifest tickets add tableKey? ; manifest adds tables?: { key; label; labelMy; places }[] (only when non-empty)
// stats.recent holderName uses the same holder line
// attendees rows (hosted only): shareName: string | null; guestOf: string; holder.phone masked
// attendeesCsv: holder = displayName ?? shareName; trailing guest_of column only when the event has a hosted ticket
// guests.list rows (sent comp): guestName = shareName; hostName: string; printable: guestName = shareName ?? ''
```
- [ ] **Step 1:** Tests (fail first): `scan shows the table count` (4 of `T:12` scanned: the 5th scan answers `table {
  key 'T:12', label '12', arrived 5, places 10 }`; lookup and undo answers agree; a row-seat ticket has no `table`
  key); `the door's name line for a sent place` (no profile name: typed name; with a profile name: it; neither:
  `•••• 1234`; `hostName` = H's name; an unsent ticket's view keys exactly as before); `door search finds the typed
  name`; `manifest carries table keys` (`tableKey` on table tickets only, `tables` list; an event without tables:
  manifest keys as before); `organizers see a hosted guest's number masked` (attendees: hosted row `holder.phone` =
  `maskPhone`, `shareName`, `guestOf`; H's own row full number as today; CSV: `guest_of` column with H's name and
  masked phone; an event without sharing: header exactly today's; comps list of a sent comp: `guestName` typed,
  `hostName` original guest, phone masked; print data `guestName` typed).
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest` (`crew.e2e-spec.ts`, `orgtools`,
  `conference-guide-organizer`, `table-seating` untouched). Commit `api: shared places at the door and for organizers`.

### Task 7: Portal — guest lists and the texts setting
**Tree:** `apps/web`. **Files:** Modify `app/organizer/[orgId]/events/[id]/page.tsx` (Attendee interface ~77, list
~961), `app/components/SeatsManager.tsx` (`GuestRow`, guest list), `app/admin/settings/page.tsx` (`SmsView`, field),
`app/admin/actions.ts` (`saveSmsSettingsAction`), `app/lib/i18n.ts` (`sh*`), `docs/i18n/seating-my-review.csv`.
**Interfaces — Consumes** Tasks 5–6 shapes. **Produces:** `Attendee.shareName?: string | null; guestOf?: string`; name
cell `displayName || shareName || guestName`, a muted second line "Guest of {name}" (`shGuestOf`); phone cell shows
what the API sends (masked for hosted). `GuestRow.hostName?: string` with the same line. Admin SMS: "Texts per shared
place" select 0–3 (`shTextsPerPlace`, hint `shTextsPerPlaceHint`: "0 hides the option in the app"), saved as
`sharePlaceTexts: Number(…)`.
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build`. **Step 3:** Against the local API (after
  Tasks 5–6, sample data of Task 12 Step 1): attendee list and guest list show typed names, "Guest of", masked
  numbers; the setting saves 0 and 3 and shows again; en and my. Commit `portal: shared places in guest lists`.

### Task 8: Dart core and ui — models, API client, table picture
**Tree:** `mobile/packages/{core,ui}`. **Files:** Modify `core/lib/src/{models,api,crew,org}.dart`,
`ui/lib/src/seat_layout.dart` (public `tablePlaceOffsets`), `ui/lib/event360_ui.dart`. Create
`core/lib/src/places.dart` (exported), `core/test/places_models_test.dart`, `core/test/legacy/my_ticket_v2.dart`
(today's `MyTicket.fromApi`/`fromJson` copied, test-only), `ui/lib/src/table_picture.dart`,
`ui/test/table_picture_test.dart`.
**Interfaces — Produces:**
```dart
// models.dart: MyTicket.hostName (String?; from j['host']?['name']); bool get isHosted => hostName != null; toJson/fromJson carry 'host'
// places.dart
enum PlaceState { notSent, sent, opened, arrived, givenAway } // from 'NOT_SENT' … ; unknown → sent
class PlaceItem { final String ticketId; final String? seatLabel, seatLabelMy, tableKey, name, phone, releaseBlock; final int? place;
  final String ticketTypeName; final String? ticketTypeNameMy; final PlaceState state; final bool canSend, canTakeBack, canRelease, isComplimentary; final int textsLeft; }
class PlacesTable { final String key, sectionKey, label; final String shape; final double cx, cy, w, h, rotation; final int places; }
class PlacesView { final String eventId, eventSlug, eventTitle; final String? eventTitleMy; final DateTime startsAt, endsAt; final String eventStatus;
  final List<PlaceItem> places; final List<PlacesTable> tables; final int textsPerPlace, textsLeftToday;
  int get sentCount; int get total; }
class PlacesEvent { final String eventId, slug, title, status; final String? titleMy, coverImageUrl; final DateTime startsAt, endsAt; final int places, sent; }
typedef PlaceToSend = ({String ticketId, String phone, String? name});
// api.dart
Future<List<PlacesEvent>> myPlaces();                       // GET /me/places
Future<PlacesView> eventPlaces(String eventId);              // GET /me/events/:id/places
Future<int> sendPlaces(String eventId, List<PlaceToSend> places, {bool alsoText = false});
Future<void> takeBackPlace(String eventId, String ticketId);
Future<void> sendPlaceTo(String eventId, String ticketId, String phone, {String? name, bool alsoText = false});
Future<void> releasePlace(String eventId, String ticketId);
Future<void> ticketOpened(String ticketId);                   // errors swallowed by the caller
// crew.dart: CrewTicket.table ({String key, String label, String? labelMy, int arrived, int places})?; CrewTicket.hostName;
//   ManifestTicket.tableKey; CrewManifest.tables Map<String, ({String label, String? labelMy, int places})> (toJson carries both)
// org.dart: Attendee.shareName, Attendee.guestOf; GuestTicket.hostName; bool get phoneMasked => phone contains '•'
// ui
List<Offset> tablePlaceOffsets(TableShape shape, int places); // wraps today's private _placeOffsets
class TablePicture extends StatelessWidget { const TablePicture({super.key, required this.shape, required this.places,
  required this.placeColors, this.label, this.highlight, this.size = 240}); final TableShape shape; final int places;
  final List<Color> placeColors /*index = place − 1*/; final String? label; final int? highlight; final double size; }
```
- [ ] **Step 1:** Tests (fail first): core `today's ticket parser reads a hosted ticket` (legacy copy on a Task 3
  guest body: no throw); `MyTicket` with and without `host`, saved round trip (a cache written before this task loads,
  `hostName` null); `PlacesView.fromJson` on a Task 3 body (every state, `place`, `tables`); unknown state →
  `sent`; api tests with the fake adapter: paths, bodies (`alsoText` only when true; `name` only when given), 429
  `DAILY_TEXTS_LIMIT` surfaces `reasonCode`; crew models with and without the new keys; a manifest saved before this
  task loads. ui `table picture places match the map` (`tablePlaceOffsets` equal to the offsets in
  `ballroom.expanded.json` for `T:12` and `T:11`), `table picture colours each place` (10 places, colour of place 3
  painted at its offset; `highlight` ring).
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in core, ui, user_app, crew_app, organizer_app.
  Commit `core: places models and client`.

### Task 9: Buyer app — My places, send flow, guest ticket, guide access
**Tree:** `mobile/apps/user_app`. **Files:** Create `lib/app/{places_providers,places_text}.dart`,
`lib/screens/{places_screen,send_places_screen}.dart`, `test/places_test.dart`. Modify `lib/app/{router,
guide_providers}.dart`, `lib/screens/{tickets_screen,ticket_screen,event_guide_screen,notifications_screen}.dart`,
`lib/l10n/app_{en,my}.arb`, `docs/i18n/seating-my-review.csv`.
**Interfaces — Consumes** Task 8. **Produces:**
```dart
final myPlacesProvider = FutureProvider.autoDispose<List<PlacesEvent>>(…);           // [] when signed out or on error
final eventPlacesProvider = FutureProvider.autoDispose.family<PlacesView, String>(…);
List<String> parsePhoneList(String pasted);       // splits on newlines, commas, semicolons; latinDigits; keeps 09…/+959…/959… shapes
String placesMessage(L10n t, PlacesView v, int count, String lang); // event, count, '$webBase/#/tickets' (as shareText)
String placeStateText(L10n t, PlaceState s);
Color placeStateColor(PlaceState s, ColorScheme c);
// routes: '/event/:id/places' → PlacesScreen(eventId); '/event/:id/places/send?t=<id,id>' → SendPlacesScreen(eventId, ticketIds)
// guideAccessOf(..., List<PlacesEvent> places = const []): no usable ticket but a PlacesEvent for idOrSlug with places > 0 → allowed (tickets [])
```
Tickets list: under an event group, a card "Your places · {sent} of {total} sent" (`shYourPlaces`) when
`myPlaces` lists it; an event only in `myPlaces` (every place sent) gets its own group with the header and this card.
Places screen (needs a connection; error → retry view): `TablePicture` per table (colours by state), legend, list of
places (seat, state chip, typed name, masked phone), per row actions: Take back (confirm), Send to someone else (one
row form), Give away fully (warning "can't be undone"; disabled with the reason text when `releaseBlock`). Gold
button "Send places" (only with sendable places). Send screen: pick places, one row per place (phone, optional name),
"Paste numbers" fills rows, tick "Also text guests who don't have the app ({n} left)" only when `textsPerPlace > 0`,
gold Send; afterwards a sheet with the ready-made message through `SharePlus.instance.share`. Refusals in plain words
for every Task 2/5 reason code. Ticket screen: a hosted ticket shows "From {host}'s places" (`shFromHost`), no
transfer or cancel buttons, and calls `ticketOpened` once per session. Notifications: icons for `place_received`
(`Icons.event_seat_outlined`) and `place_taken_back` (`Icons.undo`). Saved copy and owner tag untouched.
- [ ] **Step 1:** Tests (fail first) with the fake API in `places_test.dart`: `places card shows sent count`; `an event
  with every place sent still shows its card`; `places screen shows each state` (5 states, colours, typed names, no
  phone digits beyond the mask); `send places` (pick 3, fill rows, paste "၀၉၇၁၁၁၁၁၁၁၁, 09722222222" fills two rows
  with Latin digits, Send → API called once with 3 places and no `alsoText`; message sheet opens with event title and
  count); `the text tick shows only when allowed` (`textsPerPlace` 0 → absent; 2 → "… (30 left)" from
  `textsLeftToday`); `take back asks first`; `send to someone else`; `give away fully warns, or says why not`
  (`GUEST_TICKET` text); `refusals in plain words` (OWN_NUMBER, INVALID_PHONE, DAILY_PLACES_LIMIT,
  DAILY_TEXTS_LIMIT, ALREADY_CHECKED_IN, PLACE_CHANGED; en, my); `a guest's ticket` (host line, no transfer / cancel,
  `ticketOpened` called once); `a host with every place sent opens the guide` (`guideAccessOf` unit + widget route);
  `notification kinds have icons`; `tickets_saved_first_test.dart` and the other existing tests untouched and green;
  sweep entries (places screen, send screen, message sheet, guest ticket; en, my, 2.0×).
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in user_app (and core). Commit
  `user app: my places`.

### Task 10: Crew app and organizer app
**Tree:** `mobile/apps/{crew_app,organizer_app}`. **Files:** Modify `crew_app/lib/app/checkin_controller.dart` (~106:
`Duration(minutes: 1)`; offline table count), `crew_app/lib/widgets/result_card.dart`,
`crew_app/lib/screens/lookup_screen.dart`, `organizer_app/lib/screens/event/guests_tab.dart`, both apps' arb, CSV.
Create `crew_app/test/sharing_test.dart`, `organizer_app/test/guests_sharing_test.dart`.
**Interfaces — Consumes** Task 8. **Produces:** `int offlineArrived(CrewManifest m, Map<String, DateTime>
localChecked, String tableKey)` (top level in `checkin_controller.dart`); result card and lookup row line "Table 12 ·
5 of 10 here" (`shTableArrived`) and "Guest of {host}" (`shGuestOf`); offline scans show the line from the manifest.
Organizer guests tab: hosted row shows the typed name, "Guest of {host}", masked number and no Call button
(`phoneMasked`).
- [ ] **Step 1:** Tests (fail first): crew `scan shows the table count and typed name` (online card and lookup row;
  en, my); `offline scan counts from the saved list` (manifest with 3 of `T:12` checked in + one local → "4 of 10");
  `the list refreshes every minute` (fake async: two manifest fetches in 2 minutes 5 s after start); `offline check
  unchanged` (existing `crew_test.dart` offline cases untouched and green; a stale code still refused offline);
  organizer `hosted guest row` (typed name, "Guest of", masked number, no call button; an ordinary row keeps its Call).
  Sweep entries for the result card with a table line.
- [ ] **Step 2–4:** Implement; `flutter analyze`; `flutter test` in crew_app and organizer_app. Commit
  `apps: shared places at the door and in guest lists`.

### Task 11: Wording sheet and strings check
**Tree:** `docs/i18n`, arb files (fixes only). **Files:** `docs/i18n/seating-my-review.csv`.
- [ ] **Step 1:** `TERM:` rows: host, guest, place, send places, take back, give away fully, opened, arrived, texts
  per shared place, ready-made message; `sms` row with the English text pattern of decision 12 (Myanmar column "—
  English only").
- [ ] **Step 2:** Check (script in the step, not committed): every `sh*` key in `apps/web/app/lib/i18n.ts` (`en` and
  `my`) and every arb key added by Tasks 9–10 has a CSV row with both columns filled; no `my` value equal to its `en`
  value except numbers and names. **Step 3:** Fix gaps; `flutter analyze`; `npm run typecheck`. Commit `i18n: table
  ticket sharing wording`.

### Task 12: Run-through on a local copy
**Tree:** `apps/api/scripts`, `docs/design/table-ticket-sharing/`.
- [ ] **Step 1:** `apps/api/scripts/sample-sharing.ts` (as `sample-community.ts`: refuses a non-localhost
  `DATABASE_URL`, `--serve`, `--out`): ballroom event with a whole-table type, host H with table 12 (direct sale) and
  a comp table, guests G1 (signed in, push device row), G2 (new number), organizer O, crew C; SMS settings with test
  mode and `fetch` to SMSPoh stubbed in-process (no real text); `sharePlaceTexts` 2.
- [ ] **Step 2:** Playwright 390×844 on the user and crew web builds, en and my: tickets list card, My places (table
  picture, every state), send flow with pasted numbers and the text tick, message sheet, take back, send to someone
  else, give away (allowed and refused), G1's ticket "From H's places", guide opened by H with every place sent; crew
  scan of a sent place ("Table 12 · 5 of 10 here", typed name, guest of), lookup by typed name. Portal: attendee list,
  guest list, CSV, admin texts setting.
- [ ] **Step 3:** Older-app check: `git worktree` at the commit before Task 8, user app web build against the same API:
  G1 sees the hosted ticket as an ordinary ticket without pass-on or cancel; H sees sent places leave the list; no
  error.
- [ ] **Step 4:** Screenshots to `docs/design/table-ticket-sharing/` (`NN-name-en.png`, `-my.png`); commit
  `docs(design): table ticket sharing run-through` (never push); list every visual problem seen.
