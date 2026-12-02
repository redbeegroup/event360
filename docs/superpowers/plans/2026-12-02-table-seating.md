# Table Seating (project 1 of 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Venue maps hold round and rectangular tables (2–24 places) next to rows and standing areas; each table is
sold whole (a `TABLE` ticket type) or by the seat (a `SEAT` type); buyers buy online, organizers record direct sales
(bank transfer, cash, other) with an admin-set fee on the listed price; every place is one ticket with its own QR.

**Architecture:** A table is a row of real `EventSeat`s (row label = table label, seats `1..places`) in a new
`TABLES` section kind; the layout maths learns tables identically in API, portal and Dart (one shared fixture).
Selling rules sit on `TicketType.unit`; one server helper enforces the whole-table rule in every route that moves
seats. Direct sales are `CONFIRMED` orders with channel `DIRECT` plus a `DirectSale` row; only their fee touches the
ledger. Older apps keep working because table places come after every row seat in the public seat strings, and
table-only types are listed apart from the types they read.

**Tech Stack:** NestJS + Prisma (PostgreSQL); Next.js 15 portal; Flutter, Riverpod 3, go_router, gen-l10n (en, my).
**Spec:** `docs/superpowers/specs/2026-12-02-table-seating-design.md` (incl. "Settled after the builder check").

## Plan decisions (left to the builder by the spec; decided here)

1. **Geometry.** Round: places on a circle of radius `R = max(24, places·24/2π)`, place 1 at the top, clockwise; table
   radius `R − 14`. Rect: `ceil(n/2)` places along the top (left→right), `floor(n/2)` along the bottom (right→left),
   both centred, 24 apart, 14 from the table edge; table `ceil(n/2)·24 × 24`. Place offsets rotate by the table's
   `rotation` about its centre, then by the section's about the section origin (as rows). One rule, three copies.
2. **Overlap check:** two tables of one section overlap when the distance between centres is below the sum of their
   reaches (round `R + 9`; rect `hypot(w/2, h/2 + 14) + 9`). Conservative and the same in every copy.
3. **Table `attrs`** apply to every place of the table.
4. **Myanmar label:** "<section> · စားပွဲ <label> · ခုံ <n>" (English "<section> · Table <label> · Seat <n>"); final
   wording on the review sheet.
5. **No table column on `event_seats`.** A place is a table place when its section is `TABLES`; a table is
   `(sectionKey, rowLabel)`. The whole-table rule keys off the seat's current ticket type `unit`.
6. **Expanded fixture as the shared reference:** `__fixtures__/ballroom.expanded.json` is written by the API's
   `expandSeats`; portal (through an API jest spec importing `apps/web/app/lib/seat-layout.ts`) and Dart compare
   against it. Theatre gets a `theatre.expanded.json` taken before any code changes, to pin "unchanged".
7. **Older apps and types:** the public seat list puts types whose every seat is a table place (all `TABLE` types and
   table-only `SEAT` types) in a new `tableTypes` array, indexed in `seatTypes` after `types`. Today's apps never see
   them in their legend or best-available sheet; new apps read `[...types, ...tableTypes]`. Key present only when
   non-empty.
8. **New response keys appear only when tables or direct sales are involved** (`unit` only when `TABLE`,
   `wholeTable` / `directSale` only on such tickets, `tables` only on table lines, `directSales` only when there are
   any), so every response of an event without them is byte-for-byte today's and the key-snapshot tests
   (`conference-guide.e2e-spec.ts:136`, `event-guide.e2e-spec.ts:179`) stay unchanged.
9. **Unit-rule refusal:** 409 `{ message, reasonCode: 'WHOLE_TABLE', tables: string[] }` (table keys
   `"<section>:<label>"`), no `takenSeats` (so no client mistakes it for a race).
10. **48 / 20:** `seats` accepts up to 48 keys; places not of a `TABLE` type stay capped at 20 (400).
11. **Per-person table limit** counts `quantity` of the person's `TABLE` order items in APP/WEB orders that are
    `PAID`, `CONFIRMED` or live `PENDING_PAYMENT`. Today's per-seat count (`ownedOrPending`, `registerFree`) also
    leaves out tickets from `DIRECT` orders, so a company that bought directly can still buy online.
12. **Direct-sale fee preview** uses the `?dryRun=1` convention (`DryRunQuery`, `@DryRunnable()`), answering
    `{ dryRun: true, reReviewRequired: false, places, tables, listedPriceMmk, feeBp, feeMmk }`. The save must echo
    `expectedFeeMmk`; a different fee (rate or price changed meanwhile) is 409 `FEE_CHANGED`, nothing saved.
13. **Fee maths:** `feeMmk = round_half_up(listedPriceMmk · feeBp / 10000)`; listed = current price (price steps in
    force) per place for `SEAT` types and per table for `TABLE` types; seats without a ticket type are refused (400).
14. **Ledger refTypes:** `direct_sale_fee` (debit `organizer_payable:<org>`, credit `platform_commission`),
    `direct_sale_fee_void` (the reverse), `org_payment` (debit `payouts_cash`, credit payable). `orgFigures` reports
    `directSaleFeesMmk` and `receivedMmk` apart from `earnedMmk`; `owedMmk = earned − fees − paidOut + received`;
    `reconciled` compares `eventsNet − fees` with earned.
15. **No payout while negative:** `PayoutsService.record` refuses 409 `BALANCE_NEGATIVE` when `owedMmk < 0` *before*
    recording (over-paying from zero stays allowed, as `payouts.e2e-spec.ts:261` pins). A payment received is refused
    (409 `MORE_THAN_OWED`) above what the organizer owes; it cannot be voided in this project.
16. **Direct-sale data:** `DirectSale` row (1:1 with the order) holds method, note, buyer name, frozen listed price,
    rate and fee, recorder, cancel time, actor and outcome (`ON_SALE | ON_HOLD`). Cancel keeping seats uses
    `GUEST_HOLD` with hold label "Direct sale cancelled".
17. **Buyer's own lists:** `myOrders` and admin `finance/orders` leave out `DIRECT` orders (no payment to act on);
    tickets still show in My tickets.
18. **Whole-table guest revoke:** `POST …/comps/:ticketId/revoke` with body `{ wholeTable: true }` revokes every comp
    of that table at once; without it a comp on a `TABLE`-type table is refused (`WHOLE_TABLE`).
19. **Capability header:** the Dart client sends `X-E360-Caps: tables` on every request; the API reads nothing from
    it yet (CORS already reflects request headers, `src/common/cors.ts`).
20. **Waitlist and tables:** joining a `TABLE` type is 409 `NO_WAITLIST_FOR_TABLES`; `reserveFreedSeats` and
    `reserveAvailableSeats` skip `TABLE` types.

## Global Constraints

- Must not happen (spec, verbatim): Part of a whole-only table sold, held, refunded or returned to sale on its own, by
  any route (app, direct sale, guest tickets, refund, cancel, waiting list, late payment). Two buyers ending up with
  the same place, or a table sold online and directly at the same time. The amount of a direct sale entering online
  revenue, or the money Event 360 owes the organizer. (Only its fee, where the admin has set one, touches the
  organizer's balance and the commission, on its own line.) A direct-sale fee that the organizer can lower by typing
  a smaller amount, a fee charged to an organizer the admin has not switched on, or a fee the organizer did not see
  before saving. A fee kept after its direct sale is cancelled, or charged twice. A direct sale or its cancel done by
  anyone but an owner or manager, or left out of the audit log. An installed older app crashing, drawing a wrong map,
  or selecting the wrong seat at an event with tables. Existing maps, events and tickets (rows, standing) changing in
  any way. An SMS sent to the buyer of a direct sale (inbox and push only, as with guest tickets).
- Migration `apps/api/prisma/migrations/20261202030000_table_seating/`: additive only (new enums, columns with
  defaults, new tables), hand SQL, then `npx prisma generate`. No column renamed, dropped or retyped.
- Existing seating and payments tests (`layout.spec.ts`, `best-available.spec.ts`, `pricing.spec.ts`, `fee.spec.ts`,
  `promo.spec.ts`, `test/seating.e2e-spec.ts`, `payments.e2e-spec.ts`, `payouts.e2e-spec.ts`, `waitlist.e2e-spec.ts`,
  `org-orders.e2e-spec.ts`, `orgtools.e2e-spec.ts`) and every other suite pass unchanged; new cases go in new `it`s
  or new files. No task here needs to edit an existing test; one that does must name the test and why.
- Local test DB only: `DATABASE_URL=postgresql://event360:pw@localhost:5432/event360`, schema built with
  `npx prisma db push`. No real SMS (`OTP_DEV_ECHO=true`, SMS provider unset); `PAYMENTS_MOCK=true`. No accounts or
  data on dev or prod; no secrets in files.
- API: `npx tsc --noEmit && npx jest` (unit + e2e with the DB). Portal: `npm run typecheck && npm run build` in
  `apps/web`. Flutter: `flutter analyze` zero warnings and `flutter test` in core, ui, user_app, crew_app,
  organizer_app. Web-safe Dart (no `dart:io` in shared code, no int shifts ≥ 31); no `dart format` on old files.
- Every new string in English and Myanmar (`app_en.arb` / `app_my.arb` per app, portal `lib/i18n.ts` `en` and `my`,
  prefix `tb`) and in `docs/i18n/seating-my-review.csv` (`where` = `user app` | `organizer app` | `crew app` |
  `portal` | `all`); natural Myanmar, no uppercase styling. One gold button per screen or sheet; new screens and
  sheets join the 2.0× text sweep (390×844, en and my).
- Commit on `claude/relaxed-dirac-qj6kax`; implementers `git add` only their task's own paths and never push. No
  model names anywhere but the footer, which closes every commit exactly as:
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`

## Review Focus

Each "Must not happen" line and its pinning tests:
- Part of a whole table moved alone. Pins: Task 5 `no route moves part of a whole table` (one case per route);
  Task 6 `hold expiry frees the whole table`, `late payment after expiry re-claims the whole table or goes to review`,
  `admin refund returns the whole table`; Task 7 `revoking one guest ticket of a whole table is refused`; Task 8
  `a direct sale of part of a whole table is refused`.
- Same place twice / online and direct at once. Pins: Task 6 `two buyers racing for one table: exactly one wins`,
  `by-the-seat table bought by two buyers`; Task 8 `a direct sale and a checkout racing for one table: one wins`.
- Direct-sale amount in revenue or money owed. Pin: Task 8 `direct-sale amounts are in no revenue, payout or daily
  figure` (eventSales, dashboard, daily summary, checkSales, orgFigures/balances/summary, orgOrders, adminOrders,
  myOrders, promo stats, attendee CSV price; each asserted).
- Fee lowered, not switched on, unseen. Pins: Task 8 `fee is the rate on the listed price, whatever is typed`,
  `no fee and no ledger row for a free organizer`, `a save without the previewed fee is refused`.
- Fee kept or charged twice. Pin: Task 8 `cancel writes the reverse entry once; a repeated record charges nothing`.
- Wrong roles / no audit. Pins: Task 8 `only owners and managers record or cancel; each leaves an audit row`,
  `only the admin sets the rate`.
- Older apps. Pins: Task 1 `row seats keep their index; table places come after`; Task 3 `today's parser reads a map
  with tables`; Task 4 `table-only types are listed apart`; Task 6 `a client without the capability header gets the
  same answers`; Task 11 `today's ticket parser reads table and direct-sale tickets`.
- Existing maps/events/tickets changed. Pins: Task 1 `theatre expands exactly as before`; Task 4 `migration leaves
  every existing row as it was`; Task 6 `responses without tables keep today's keys`.
- SMS to a direct-sale buyer. Pin: Task 8 `direct-sale buyer gets inbox and push, never SMS`.

### Task 1: API — `TABLES` section kind, geometry, ordering, ballroom fixture
**Files:** Modify `apps/api/src/modules/seating/{layout,layout.spec,event-seats.service}.ts`. Create
`apps/api/src/modules/seating/__fixtures__/{ballroom.json,ballroom.expanded.json,theatre.expanded.json}`,
`apps/api/scripts/expand-layout.ts` (prints `expandSeats` + `expandTables` of a layout file as JSON).
**Interfaces — Produces:**
```ts
export type TableShape = 'ROUND' | 'RECT';
export interface LayoutTable { label: string; shape: TableShape; places: number; x: number; y: number; rotation?: number; attrs?: SeatAttr[] }
// LayoutSection.kind: 'SEATED' | 'STANDING' | 'TABLES'; LayoutSection.tables?: LayoutTable[]  (x/y relative to the section)
// ExpandedSeat.tableKey?: string   // "<section>:<table>", present only on table places (rows' objects unchanged)
export interface TableOutline { key: string; sectionKey: string; label: string; shape: TableShape; cx: number; cy: number; w: number; h: number; rotation: number; places: number }
export const TABLE_PLACE_GAP = 14; export const TABLE_MIN_PLACES = 2; export const TABLE_MAX_PLACES = 24;
export function tablePlaceOffsets(t: Pick<LayoutTable, 'shape' | 'places'>): { dx: number; dy: number }[];
export function expandTables(l: Layout): TableOutline[];   // layout order; w = h = 2·radius for ROUND
export function expandSeats(l: Layout): ExpandedSeat[];    // every SEATED row seat first (layout order), then table places
// EventSeatsService.labelFor: TABLES sections give "<name> · Table <t> · Seat <n>" / "<nameMy|name> · စားပွဲ <t> · ခုံ <n>"
```
Ballroom fixture: stage; section `T` "Ballroom"/"ခန်းမ" (`TABLES`, first in the file) with tables `1`–`10` ROUND 10,
`11` RECT 4, `12` ROUND 10; section `S` "Stalls" (`SEATED`, 2 rows × 10); `B` "Bar" `STANDING` 50; section `V` "VIP"
(`TABLES`, rotation 90) with `A` RECT 6 (rotation 15, `attrs: ['WHEELCHAIR']`) and `B` RECT 5. 145 places.
- [ ] **Step 1:** Before touching code, write `theatre.expanded.json` with the unchanged `expandSeats` through
  `scripts/expand-layout.ts`. Tests (fail first) in `layout.spec.ts`: `theatre expands exactly as before` (deep
  equal to the snapshot, no `tableKey` key anywhere); `row seats keep their index; table places come after`
  (ballroom `[0]` `S:1:1`, `[19]` `S:2:10`, `[20]` `T:1:1`, `[144]` `V:B:5`); `T:12:3` label
  `Ballroom · Table 12 · Seat 3`, labelMy `ခန်းမ · စားပွဲ 12 · ခုံ 3`, `tableKey` `T:12`; round 10: place 1 straight
  above the centre at distance `max(24, 240/2π)`, places 24 apart within 1e-9 of the chord; rect 5: 3 top, 2 bottom;
  `V:A:*` carry `WHEELCHAIR`; `expandTables` gives 14 outlines with the decided sizes; validation: 1 and 25 places,
  duplicate table label, `:` in a label, unknown shape, two overlapping tables, a `TABLES` section without tables →
  one problem each; a layout without `TABLES` validates exactly as before (all existing cases untouched).
- [ ] **Step 2:** Run `npx jest src/modules/seating/layout.spec.ts` (fails).
- [ ] **Step 3:** Implement the signatures; write `ballroom.expanded.json` from the new code and check it by eye
  against the decisions (place 1 at the top, clockwise).
- [ ] **Step 4:** `npx tsc --noEmit && npx jest` (all green; `seating.e2e-spec.ts` untouched). Commit
  `api: table sections in seat layouts`.

### Task 2: Portal — layout copy and drawing tables
**Files:** Modify `apps/web/app/lib/seat-layout.ts`, `apps/web/app/components/SeatMapView.tsx`. Create
`apps/api/test/seat-layout-parity.spec.ts` (no DB; imports `../../web/app/lib/seat-layout`).
**Interfaces — Consumes** Task 1 fixtures. **Produces:** the same types and functions as Task 1 in the portal copy
(header comment names `ballroom.json` too). `SeatMapViewProps` gains `onTableClick?: (sectionKey: string, tableLabel:
string) => void`; tables draw as an outline (circle, or rotated rectangle) with the label in the middle, places as
seats around it; a click on a table's outline (not on a place) calls `onTableClick`; row labels are not drawn for
table rows.
- [ ] **Step 1:** Test (fails first): `portal layout matches the API on both fixtures` — keys, labels, labelMy, x, y
  (1e-9), `tableKey`, and `expandTables` deep-equal to `ballroom.expanded.json` / `theatre.expanded.json`; the
  portal's `validateLayout` gives the same problem count as the API's for the Task 1 bad layouts.
- [ ] **Step 2–3:** Run (fails); implement.
- [ ] **Step 4:** API `npx jest test/seat-layout-parity.spec.ts`; `npm run typecheck && npm run build` in `apps/web`;
  the admin venue page renders a ballroom draft (import JSON) without errors. Commit `portal: draw table sections`.

### Task 3: Dart ui — layout, painter, view
**Files:** Modify `mobile/packages/ui/lib/src/{seat_layout,seat_map_painter,seat_map_view}.dart`,
`lib/event360_ui.dart`. Create `mobile/packages/ui/test/fixtures/{ballroom.json,ballroom.expanded.json}` (copies),
`test/legacy/seat_layout_v1.dart` (verbatim copy of today's `seat_layout.dart`, test-only),
`test/table_layout_test.dart`; add to `test/seat_map_view_test.dart` only new `testWidgets`.
**Interfaces — Produces:**
```dart
enum TableShape { round, rect }
class MapTable { final String key, sectionKey, label; final TableShape shape; final Offset centre;
  final double width, height, rotation; final List<int> places; /* seat indexes, place order */ }
// MapSeat gains: final String? tableKey; bool get isTablePlace => tableKey != null;
// MapSection gains: final bool tables;  (bounds from its places)
// SeatLayout gains: final List<MapTable> tables; MapTable? tableAt(Offset p); MapTable? tableByKey(String key);
// SeatLayout.seats: every SEATED row seat first, then table places (same order as the API strings)
// SeatMapPainter: draws each table outline + label under its places; SeatMapView gains
//   final void Function(MapTable table)? onTableTap;  // zoomed in: a place → onSeatTap, else inside an outline → onTableTap
```
- [ ] **Step 1:** Tests (fail first): `ballroom parity with the API` (145 seats; every key, label, labelMy, position
  within 1e-9 and every outline vs `ballroom.expanded.json`); theatre group in `seat_layout_test.dart` still passes
  untouched; `today's parser reads a map with tables` (legacy `SeatLayout.fromJson(ballroom)`: no throw, 20 seats,
  indexes 0–19 equal the new parser's keys, 4 sections, no seat inside any table outline); `tableAt` hits inside an
  outline and misses between tables; `seatAt` on a place returns the place, not the table; widget: zoomed in, a tap
  on a table's centre calls `onTableTap` with `T:12` and not `onSeatTap`; a tap on place `T:12:3` calls `onSeatTap`
  with its index; painter golden-free check: `shouldRepaint` unchanged for equal inputs.
- [ ] **Step 2–4:** Run (fails); implement; `flutter analyze`; `flutter test` in ui, user_app, organizer_app,
  crew_app. Commit `ui: tables on the seat map`.

### Task 4: API — schema, `TicketType.unit`, assignments, counters, public types
**Files:** Modify `apps/api/prisma/schema.prisma`, `src/modules/seating/event-seats.service.ts`,
`src/modules/events/{events.service,events.dto}.ts`, `src/modules/tickets/tickets.service.ts` (`registerFree`),
`src/modules/payments/payments.service.ts` (quantity lines). Create the migration,
`test/table-seating.e2e-spec.ts` (bootstrap as `seating.e2e-spec.ts`, ballroom map).
**Interfaces — Produces:**
- Schema: `enum TicketUnit { SEAT TABLE }`; `TicketType.unit TicketUnit @default(SEAT)`; `Organization.directSaleFeeBp
  Int @default(0) @map("direct_sale_fee_bp")`; `enum DirectSaleMethod { BANK_TRANSFER CASH OTHER }`; `DirectSale { id,
  orderId @unique, eventId, buyerName, method, note?, listedPriceMmk BigInt, feeBp Int, feeMmk BigInt, recordedById,
  createdAt, cancelledAt?, cancelledById?, cancelOutcome String? }` (`direct_sales`, index `(eventId, createdAt)`);
  `OrgPaymentReceived { id, organizationId, amountMmk BigInt, receivedAt, reference, note?, createdById, createdAt }`
  (`org_payments_received`, index `(organizationId, receivedAt)`). `Order.channel` comment gains `DIRECT`.
- `TicketTypeDto.unit?: 'SEAT' | 'TABLE'` (create; default maxPerOrder 2 when `TABLE`). Update: a unit change is 409
  `UNIT_LOCKED` once the type has seats, sold or held anything, or has WAITING/OFFERED entries. `toDto` ticket types
  add `unit: 'TABLE'` only for table types (`remaining` then counts tables).
- `validateRules`: `TABLES` sections take a section rule or a row rule whose `rowLabel` is a table label; a `TABLE`
  type only on `TABLES` sections (400 `TABLE_TYPE_NEEDS_TABLES`); `TABLES` counts as seated for `MAX_SEATED_TYPES` and
  the "sold without seats" guard. `setAssignments` compares each table's effective type (row rule, else section rule)
  before and after; a change is 409 `{ reasonCode: 'TABLE_IN_USE', tables }` while any place of it is
  `CHECKOUT_HOLD`, `GUEST_HOLD`, `WAITLIST_HOLD` or `SOLD` (comps included). Rows behave as today.
- `recountTicketTypes`: for `TABLE` types quota/held/offered/sold count distinct `(section_key, row_label)`; rows as
  today. `overview` counts gain `tables?: { available, held, guest, sold, comp, total }` for table types.
- `placeTotals(db, eventId): Promise<{ soldPlaces: number; capacityPlaces: number }>` (seated types from
  `event_seats`, comps excluded as in the recount; standing/unseated from counters) for Tasks 6 and 8.
- `loadAvailability`: `types` keeps types with any row seat; types whose every seat is a table place go to
  `tableTypes` (same item shape + `unit` when `TABLE` + `places` per table), `seatTypes` chars index into
  `[...types, ...tableTypes]`; `tableTypes` key only when non-empty.
- Quantity sales refuse `TABLE` types: `registerFree` and `createOrder` `items` → 400 `TABLE_NEEDS_SEATS`.
- [ ] **Step 1:** Tests (fail first): `migration leaves every existing row as it was` (types `SEAT`, orgs fee 0,
  `seating.e2e` fixtures' counters unchanged after `db push`); `TABLE type only on tables`; `TABLE type counts tables`
  (quota 12 for section `T` rule, sold 1 after one whole table sold by direct DB claim + recount, held likewise);
  `type change refused while held or sold` (guest hold, checkout hold, sold, comp, waitlist hold each → 409
  `TABLE_IN_USE`; a row change in the same save is not refused alone); `unit cannot change once used` (seats, sold,
  waitlist); `table-only types are listed apart` (rows-and-tables event: `types` ids = row types, `tableTypes` = the
  rest, `seatTypes` length 145, first 20 chars equal to a rows-only copy of the map); `a TABLE type is never sold by
  quantity` (registerFree, items line); new `TABLE` type defaults to 2 per order.
- [ ] **Step 2–4:** Run (fails); migration SQL by hand, `npx prisma generate`, `npx prisma db push` on the local DB;
  implement; `npx tsc --noEmit && npx jest`. Commit `api: table ticket types and counters`.

### Task 5: API — the whole-table rule in every route that moves seats
**Files:** Create `src/modules/seating/{tables,tables.spec,table-rule}.ts`. Modify
`src/modules/seating/{guests.service,event-seats.service}.ts`, `src/modules/payments/payments.service.ts`,
`src/modules/tickets/tickets.service.ts`, `src/modules/waitlist/{waitlist.service,waitlist-stock}.ts`; tests in
`test/table-seating.e2e-spec.ts`.
**Interfaces — Produces:**
```ts
// tables.ts (pure)
export const tableKeyOf = (s: { sectionKey: string; rowLabel: string }) => `${s.sectionKey}:${s.rowLabel}`;
export type UnitSeat = { seatKey: string; sectionKey: string; rowLabel: string; unit: 'SEAT' | 'TABLE' | null };
export function wholeTableViolations(keys: string[], tableSeats: UnitSeat[]): { table: string; missing: string[] }[];
// table-rule.ts (inside the caller's transaction, after its event lock; reads the seats' current types)
export async function assertWholeTables(tx: Prisma.TransactionClient, eventId: string, seatKeys: string[]): Promise<void>;
export const wholeTableRefusal = (tables: string[]) => new ConflictException({ message: 'A whole table is sold as one', reasonCode: 'WHOLE_TABLE', tables });
```
Routes that change `EventSeat.status`, each with its guard: `createOrder` (claim; before `claimSeats`), `settle` late
re-claim (all-or-none claim of the order's own keys, which were whole when ordered — asserted, not re-checked),
`releaseHold` / `sweep` / buyer `cancel` (order-scoped: whole by construction), `refundOrder` (order-scoped),
`TicketsService.cancel` (`cancelBlock` refuses a seat whose type is `TABLE`: "A place at a whole table can't be
cancelled on its own"; `canCancel` false), `GuestsService.hold` / `release` / `issue` (assert),
`GuestsService.revoke` (Task 7), `setAssignments` (Task 4 refusal), waitlist `join` (409 `NO_WAITLIST_FOR_TABLES`),
`reserveFreedSeats` / `reserveAvailableSeats` / `assignSeated` (skip `TABLE` types), direct sale record and cancel
(Task 8), `setMap` / `clearMap` (only when nothing is held or sold, as today).
- [ ] **Step 1:** Tests (fail first): `tables.spec.ts` violations (none / whole / partial / two tables / by-the-seat
  ignored); e2e `no route moves part of a whole table`: createOrder with 3 of 10 places → 409 `WHOLE_TABLE`
  `tables: ['T:12']`, nothing held; hold 1 place → 409, release 1 of a held table → 409, issue on 2 of 10 held
  → 409; free ticket cancel of a table place → 409 and `canCancel` false; waitlist join on the table type → 409
  `NO_WAITLIST_FOR_TABLES`; a released whole table with people waiting for another type goes back whole; each
  refusal leaves seat statuses and counters exactly as before (snapshot of `event_seats` for the event).
  By-the-seat table: hold/buy one place works.
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest`. Commit `api: whole-table rule`.

### Task 6: API — checkout, limits, discounts, best available, tickets
**Files:** Modify `src/modules/payments/{payments.service,payments.module,pricing,pricing.spec}.ts` (new `it`s only),
`src/modules/seating/{tables,tables.spec,event-seats.service,seating.module}.ts`,
`src/modules/tickets/tickets.service.ts`; tests in `test/table-seating.e2e-spec.ts`.
**Interfaces — Consumes** Tasks 4–5. **Produces:**
```ts
export type SeatLine = { ticketTypeId: string; quantity: number; seatKeys: string[]; wholeTable: boolean };
export function groupSeatLines(seats: (UnitSeat & { ticketTypeId: string })[]): SeatLine[]; // TABLE: quantity = tables, seatKeys = all places; SEAT: quantity = places
export function bestTables(states: SeatState[], tables: TableOutline[], stage: { x: number; y: number }, ticketTypeId: string, quantity: number): string[] | null; // whole free tables, nearest centre first, then label order
export const MAX_ORDER_PLACES = 48; export const MAX_ROW_PLACES = 20;
// chooseDiscount(lines: { unitPriceMmk; quantity; wholeTable?: boolean }[], tiers, promoMmk): whole-table lines out of threshold and base
async function tablesBoughtOrPending(tx, userId: string, ticketTypeId: string, now: Date): Promise<number>; // decision 11
```
- `createOrder`: seats grouped by `groupSeatLines` (one order line per table type: quantity = tables, `unitPriceMmk`
  = current table price, `seatKeys` = all places); `maxPerOrder` and the per-person limit count tables for `TABLE`
  types (`tablesBoughtOrPending`); `seats` ≤ 48 (DTO `@ArrayMaxSize(48)` in `CreateOrderDto`, `PromoCheckDto`), non-
  `TABLE` places ≤ 20 (400). Commission and ledger on the total as today; one ticket per place.
- `previewPromo` groups exactly as checkout (same helper, same lines to `applyPromo` and `chooseDiscount`).
- `bestSeats`: `TABLE` type → `bestTables` (quantity = tables, ≤ `maxPerOrder`); `SEAT` type on tables: today's
  algorithm, whose row = one table, so places together at one table win.
- `orderView` items: for table lines add `unit: 'TABLE'`, `tables: { key, label, labelMy, places }[]`.
- `myTickets`: a place of a `TABLE`-type line gets `ticketType.priceMmk: 0` and `wholeTable: { key, label, labelMy,
  places, priceMmk }` (keys only on such tickets). Cancel refusal is Task 5's; direct-sale specifics come in Task 8.
- [ ] **Step 1:** Tests (fail first): `buy a whole table` (one line, quantity 1, `unitPriceMmk` = table price,
  10 tickets, commission on the total, ledger balances); `two buyers racing for one table: exactly one wins` (20
  parallel, one 201, others 409, 10 SOLD); `hold expiry frees the whole table` (`expireHold`); `late payment after
  expiry re-claims the whole table or goes to review` (free → 10 tickets; one place taken meanwhile → review, nothing
  issued, all 10 back); `admin refund returns the whole table`; `by-the-seat table bought by two buyers` (5 + 5);
  `mixed order` (2 row seats + 1 table: 2 lines); `limits count tables` (3 tables with default 2 → 400; 2 then 1 more
  → 409; transfer of places changes nothing; 49 keys → 400; 21 row seats → 400; 20 row + 1 table (30 places) ok);
  `group discount ignores whole tables` (tier at 4: 1 table + 3 seats → no tier; 4 seats + table → 10 % of the seats
  only); promo preview = checkout total for a table; `best available offers whole tables nearest the stage` (`T:…`
  nearest, quantity 2 → 20 places of 2 tables; none free → 409); `a place at a whole table is never cancelled alone`
  (free table type, and 100 % promo); ticket shows `wholeTable` and price 0; `responses without tables keep today's
  keys` (row event: order, ticket, event, seats bodies' key sets as before); `a client without the capability header
  gets the same answers` (each call above with and without `X-E360-Caps: tables`: equal bodies, no refusal).
  `pricing.spec.ts`: whole-table lines out of threshold and base.
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest`. Commit `api: buying tables`.

### Task 7: API — guest holds and guest tickets on whole tables
**Files:** Modify `src/modules/seating/{guests.service,seating.module}.ts`; tests in `test/table-seating.e2e-spec.ts`.
**Interfaces — Consumes** Task 5. **Produces:** `revoke(orgId, eventId, ticketId, wholeTable = false)`; DTO `RevokeDto {
wholeTable?: boolean }` on `POST …/comps/:ticketId/revoke` (old callers send no body: unchanged). With `wholeTable`
every VALID comp of that table (same order) becomes VOID and its places go back to `GUEST_HOLD` together; any
checked-in place → 409 `GUEST_ALREADY_CHECKED_IN`, nothing changed. `list()` rows gain `tableKey` only for table
places. `issue()` on a whole table: one call, one phone, every place (Task 5 assert).
- [ ] **Step 1:** Tests (fail first): `guest hold, issue and revoke on a whole table` (hold 10, issue 10 to one phone,
  inbox + push, no SMS row, recount: comps out of sold, `tables.comp` 1); `revoking one guest ticket of a whole table
  is refused` (409 `WHOLE_TABLE`); whole revoke returns 10 to `GUEST_HOLD`; whole revoke with one checked in → 409,
  all still VALID; release of the whole held table → AVAILABLE under the current rule; by-the-seat table: single
  revoke works as today.
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest`. Commit `api: guest tickets on tables`.

### Task 8: API — direct sales, fee, balances, reports
**Files:** Create `src/modules/seating/direct-sales.service.ts`, `test/direct-sales.e2e-spec.ts`. Modify
`src/modules/seating/seating.module.ts` (controller), `src/modules/payments/{fee,fee.spec,payouts.service,
payments.service,payments.module}.ts`, `src/modules/organizations/organizations.module.ts`,
`src/modules/notifications/notify.service.ts`, `src/modules/orgtools/orgtools.module.ts`,
`src/modules/tickets/tickets.service.ts`.
**Interfaces — Consumes** Tasks 4–6. **Produces:**
```ts
export function directSaleFee(listedMmk: bigint, feeBp: number): bigint;   // fee.ts, round half up, 0 for 0
class DirectSaleDto { seats: string[] /*1..200*/; phone: string; buyerName: string /*1..200*/; amountMmk: number /*0..1e9*/;
  method: 'BANK_TRANSFER' | 'CASH' | 'OTHER'; note?: string /*≤200*/; expectedFeeMmk?: number }
class CancelDirectSaleDto { outcome: 'ON_SALE' | 'ON_HOLD' }
type DirectSaleView = { orderId: string; status: 'CONFIRMED' | 'CANCELLED'; buyer: { name: string; phone: string /*masked*/ };
  seats: { seatKey: string; label: string; labelMy: string | null }[]; places: number; tables: number; amountMmk: number;
  amountTyped: true; method: string; note: string | null; listedPriceMmk: number; feeBp: number; feeMmk: number;
  recordedBy: { id: string; name: string | null }; createdAt: Date; cancelledAt: Date | null; cancelOutcome: string | null }
DirectSalesService.record(orgId, eventId, dto, actorId, dryRun): Promise<DirectSaleView | DirectSalePreview>;
DirectSalesService.cancel(orgId, eventId, orderId, outcome, actorId): Promise<DirectSaleView>;
DirectSalesService.list(orgId, eventId): Promise<DirectSaleView[]>;
OrganizationsService.setDirectSaleFee(id, feeBp: number /*0..10000*/, actorId): Promise<{ id; directSaleFeeBp }>;
PayoutsService.recordReceived(orgId, { amountMmk, receivedAt, reference, note? }, actorId); listReceived(orgId);
NotifyService.directSaleIssued(orderId); directSaleCancelled(orderId, holderUserIds: string[]);
```
- Routes: `POST /v1/organizations/:orgId/events/:id/seating/direct-sales` (`@DryRunnable()`, ORG_EDITORS),
  `POST …/direct-sales/:orderId/cancel` (ORG_EDITORS), `GET …/direct-sales` (ORG_VIEWERS);
  `PUT /v1/admin/organizations/:id/direct-sale-fee`; `POST|GET /v1/admin/finance/organizations/:orgId/payments-received`.
- Record (event FOR UPDATE like guests; event not CANCELLED/COMPLETED, any sales window; seats AVAILABLE or
  GUEST_HOLD, each with a type; `assertWholeTables`; order limits not applied): order `CONFIRMED`, channel `DIRECT`,
  totals = typed amount, commission 0, items grouped by `groupSeatLines` with `unitPriceMmk` 0; one ticket per place
  to the buyer's account (`upsertUserByPhone`), not complimentary; seats SOLD; recount; `DirectSale` row with frozen
  listed price, rate, fee; fee > 0 → `direct_sale_fee` journal; audit `direct_sale.record`; `directSaleIssued` (inbox
  + push via `toUsers`); `checkSales(eventId, false)`. Never `listByDefaultIfDue`.
- Cancel: any ticket CHECKED_IN → 409 `ALREADY_CHECKED_IN`; already cancelled → 409; tickets VOID with `qrVersion+1`;
  `ON_SALE` → `returnSeatsToSale`, `ON_HOLD` → `GUEST_HOLD` label "Direct sale cancelled" (type by current rules);
  order `CANCELLED`; fee > 0 → `direct_sale_fee_void`; audit `direct_sale.cancel`; current holders told.
- `cancelBlock` and `canCancel`: `DIRECT` orders refused (any amount); `myTickets` direct tickets get price 0 and
  `directSale: true` (and `wholeTable.priceMmk: null`). Admin refund: `DIRECT` is never `PAID` → 409 as today.
- Exclusions and lines: `eventSales` + `directSales: { count, places, amountMmk }`; `dashboard` (channel not in
  COMP/DIRECT for revenue, orders, series; `ticketsSold`/`capacity` from `placeTotals`; + `directSales`);
  `sendDailySummaries` (DIRECT out; tickets in places); `buildCheckSales` (`placeTotals`, direct places count as
  sold); `orgFigures` (decision 14) and `balances()` rows + `directSales: { count, amountMmk, listedPriceMmk, feesMmk
  }`; `summary()` + `directSaleFeesMmk`, `receivedMmk`; CSVs append columns after today's; `myOrders`,
  `adminOrders` leave DIRECT out; attendee CSV `price_mmk` empty for direct and whole-table tickets.
  `PayoutsService.record` refuses `BALANCE_NEGATIVE` (decision 15).
- [ ] **Step 1:** Tests (fail first) in `direct-sales.e2e-spec.ts` (ballroom event, owner O, manager M, finance F,
  crew C, admin A): `record, list and cancel` (fields, both outcomes, label "Direct sale cancelled", old QR rejected
  by crew scan); `cancel refused after check-in`; `0 Ks is allowed`; outside the sales window ok, ended or cancelled
  event 409; `only owners and managers record or cancel; each leaves an audit row` (F, C, buyer 403; F lists 200);
  `a direct sale of part of a whole table is refused`; `a direct sale and a checkout racing for one table: one wins`;
  `direct-sale tickets transfer like bought tickets, are never complimentary and never listed by default`;
  `a place of a direct sale is never cancelled by its holder` (also 0 Ks); `direct-sale buyer gets inbox and push,
  never SMS` (`smsLog` count 0, `toUsers` spy); holders after a transfer told on cancel; `no fee and no ledger row for
  a free organizer`; `fee is the rate on the listed price, whatever is typed` (bp 500: 2 row seats at 10,000 + table
  at 300,000 typed 1 Ks → listed 320,000, fee 16,000; free type adds 0; a price step in force counts; table type per
  table); `the dry run shows the fee and saves nothing`; `a save without the previewed fee is refused` (missing
  → 400 when fee > 0, different → 409 `FEE_CHANGED`); `cancel writes the reverse entry once; a repeated record charges
  nothing` (second cancel 409; resent record 409 seats; ledger net 0); `rate change does not touch earlier sales`;
  `only the admin sets the rate` (O/M/F 403; org profile write ignores the field; audit `org.direct_sale_fee`);
  `balance goes negative, shows as owed, recovers through an online sale` (summary/balances `owedMmk` < 0; payout
  409 `BALANCE_NEGATIVE`; recording another direct sale still works; a paid order brings it back; then payout ok); `admin records a payment received` (raises
  owed, audit, refused above the debt); `direct-sale amounts are in no revenue, payout or daily figure` (every query
  listed under Exclusions, before/after equal for revenue fields, direct lines present); admin finance per organizer:
  count, typed amount, listed price, fees. `fee.spec.ts`: rounding, 0 bp, 10,000 bp.
- [ ] **Step 2–4:** Run (fails); implement; `npx tsc --noEmit && npx jest`. Commit `api: direct sales`.

### Task 9: Portal — admin map editor "Add tables"
**Files:** Modify `apps/web/app/components/SeatMapEditor.tsx`, `lib/i18n.ts`, `docs/i18n/seating-my-review.csv`.
**Interfaces — Consumes** Tasks 1–2. **Produces:** exported `buildTables(count: number, places: number, shape:
TableShape, start: number, columns: number): LayoutTable[]` (grid, spacing from the largest reach + 24, labels
`start…`); panel "Add tables" (zone key, name, nameMy, how many, places each, round or rectangular, numbering start,
columns) creating a `TABLES` section; per table: move (x/y), renumber (label), places (2–24), rotation, remove;
validation problems show as today; JSON import/export carries `tables`. Labels `tb*`.
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build`. **Step 3:** Against the local API:
  add 12 round tables of 10 in 4 columns, renumber one to 12, resize one to 4, remove one, save, publish; an
  overlap shows the API's problem; export → import round-trips. Commit `portal: add tables in the map editor`.

### Task 10: Portal — organizer seats, ticket types, direct sales, sales, finance
**Files:** Modify `apps/web/app/components/{SeatsManager,SeatMapView}.tsx`,
`organizer/[orgId]/events/[id]/{seats/page,page,dashboard/page}.tsx`, `organizer/[orgId]/payouts/page.tsx`,
`organizer/actions.ts`, `admin/{finance/page,organizations/[id]/page,actions}.tsx|ts`, `lib/{i18n,types}.ts`, CSV.
Create `components/DirectSales.tsx`.
**Interfaces — Consumes** Tasks 4–8. **Produces:** actions `previewDirectSaleAction(orgId, eventId, body)` (dry
run), `recordDirectSaleAction`, `cancelDirectSaleAction(orgId, eventId, orderId, outcome)`, admin
`setDirectSaleFeeAction`, `recordPaymentReceivedAction` (FormState). Seats page: clicking a table (or a zone for all
its tables) targets its rule like a row; a table shows "Whole table" / "By the seat" from its type; selection for
hold, release, guest tickets and direct sale takes every place of a whole table; counts "3 of 12 tables". Ticket
type form: "This is a price per table" (sends `unit: 'TABLE'`, disabled once `UNIT_LOCKED`). `DirectSales`: "Record
a direct sale" from the selection (phone, buyer or company, amount, method, note), a check step showing listed
price, rate and fee before Save (sends `expectedFeeMmk`); list with buyer, seats, amount ("typed by the organizer"),
method, note, who and when; Cancel asks "back on sale" or "keep on hold" then confirms. Event sales and dashboard:
"Paid outside Event 360" line (count, places, amount). Payouts: fees line; "Owes Event 360" when negative, no payout
text. Admin finance: per organizer direct count, typed amount, listed price, fees; "Owes Event 360"; payment
received form when negative; payout form hidden while negative. Admin organizer page: direct-sale fee rate (percent).
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build`. **Step 3:** Against the local API
  (test DB): assign whole / by-the-seat, hold and release a whole table, issue guests, record (fee shown first),
  cancel both ways, finance sees list read-only, admin sets 5 % then sees the lines; en and my. Commit
  `portal: tables and direct sales`.

### Task 11: Buyer app — core models, picker, order summary, tickets
**Files:** Modify `mobile/packages/core/lib/src/{models,orders,pricing}.dart` (+ tests),
`mobile/apps/user_app/lib/screens/{seat_picker_screen,checkout_screen,ticket_screen,tickets_screen}.dart`, arb, CSV.
Create `mobile/packages/core/test/tables_models_test.dart`, `mobile/packages/core/test/legacy/my_ticket_v1.dart`
(today's `MyTicket.fromApi` copied, test-only), `mobile/apps/user_app/test/table_picker_test.dart`.
**Interfaces — Consumes** Tasks 3, 6. **Produces:**
```dart
// SeatTypeInfo.unit ('SEAT' default) and .places (per table, TABLE only); SeatMapData.types = [...types, ...tableTypes]
// TicketType.unit ('SEAT' default); OrderLine.unit, OrderLine.tables: List<({String key, String label, String? labelMy, int places})>
// MyTicket.wholeTable: ({String key, String label, String? labelMy, int places, int? priceMmk})?; MyTicket.directSale (false)
// (toJson / fromJson carry both; a saved copy without them loads)
// user_app, top level in seat_picker_screen.dart (core and ui do not depend on each other):
List<int> selectionFor(SeatLayout l, List<SeatTypeInfo> types, List<int?> typeOf, int seatIndex); // MapTable.places when its type is TABLE, else [seatIndex]
// resolveDiscount(...) is called with by-the-seat places only
```
Picker: a tap on a place or on a whole-only table (`onTableTap`) selects all its places; a second tap unselects;
a sheet line "Table 12 · 10 places · 500,000 Ks"; by-the-seat tables place by place; caps: tables ≤ `maxPerOrder`,
places ≤ 48, row/by-the-seat places ≤ 20; group discount from seat places only; Best available for a `TABLE` type
asks for tables. Order summary and checkout list each table type as one line ("2 tables · 20 places"). Tickets
list and ticket screen show "Table 12 · Seat 3" (from the label) and "Whole table · 500,000 Ks"; direct-sale
tickets show no price.
- [ ] **Step 1:** Tests (fail first): core `today's ticket parser reads table and direct-sale tickets` (legacy
  `fromApi` on Task 6/8 bodies: no throw); models with and without new keys; saved ticket round trip;
  user_app: `selectionFor`; `whole table select and unselect` (tap a place → 10 selected, line text; again → 0);
  `tap on the table selects it`; `by-the-seat table picks one place`; `table cap` (third table → limit snack);
  `summary shows one line per table type`; `group discount leaves tables out`; `ticket shows table and seat, whole
  table price; direct sale no price`; sweep entries (picker with a table selected, checkout, ticket; en, my).
- [ ] **Step 2–4:** Implement; analyze; test core, ui, user_app. Commit `user app: buy tables`.

### Task 12: Organizer app — seats tab tables, direct sales, sales lines
**Files:** Modify `mobile/packages/core/lib/src/{org,api}.dart`, `mobile/apps/organizer_app/lib/screens/event/
{seats_tab,sales_tab,overview_tab}.dart`, `screens/payouts_screen.dart`, `app/providers.dart`, arb, CSV. Create
`screens/event/direct_sale_sheet.dart`, `screens/event/direct_sales_view.dart`, `test/direct_sales_test.dart`.
**Interfaces — Consumes** Tasks 3, 7, 8, 11. **Produces:**
```dart
class DirectSalePreview { int places, tables, listedPriceMmk, feeBp, feeMmk; }
class DirectSale { String orderId, status, buyerName, buyerPhone, method; String? note; int places, tables, amountMmk,
  listedPriceMmk, feeBp, feeMmk; List<({String seatKey, String label, String? labelMy})> seats; String? recordedBy;
  DateTime createdAt; DateTime? cancelledAt; String? cancelOutcome; }
// Api: previewDirectSale(orgId, eventId, {seats, phone, buyerName, amountMmk, method, note}) (?dryRun=1);
//   recordDirectSale(..., expectedFeeMmk) ; directSales(orgId, eventId); cancelDirectSale(orgId, eventId, orderId, outcome)
// SeatCounts.tables (nullable); EventSales.directSales / EventDashboard.directSales: ({int count, int places, int amountMmk})?;
// PayoutSummary.directSaleFeesMmk, receivedMmk; revokeGuestTicket(…, {bool wholeTable = false})
```
Seats tab: tables drawn and selectable (place or table tap selects the whole table when whole-only); hold, release,
guest tickets under the rule (whole revoke from the guest list); "Record a direct sale" in the selection bar
(owners, managers) → sheet: buyer phone, name or company, amount, method, note → check step with listed price,
rate, fee → gold Save; view switch Map / Guests / Direct sales (finance: list only); cancel asks outcome, confirms.
Sales tab and overview: "Paid outside Event 360" line, "3 of 12 tables"; payouts: "Owes Event 360" when negative.
- [ ] **Step 1:** Tests (fail first): `whole table selected as one`; `record a direct sale shows the fee first`
  (fake API: preview then save with `expectedFeeMmk`; 409 `FEE_CHANGED` → shows the new fee, nothing saved);
  `cancel asks back on sale or keep on hold`; `finance sees the list only`; `refusals in plain words` (WHOLE_TABLE,
  ALREADY_CHECKED_IN, TABLE_IN_USE; en, my); `sales line and owes`; old `seats_tab_test.dart` untouched and green;
  sweep entries (sheet, check step, list).
- [ ] **Step 2–4:** Implement; analyze; test core, ui, organizer_app. Commit `organizer app: tables and direct sales`.

### Task 13: Crew label, wording sheet, capability header
**Files:** Modify `mobile/packages/core/lib/src/api.dart` (+ `test/api_caps_test.dart`),
`mobile/apps/crew_app/test/` (new `tables_test.dart`), `docs/i18n/seating-my-review.csv`.
**Interfaces — Produces:** `const kClientCaps = 'tables'`; the request interceptor sets `X-E360-Caps: tables` on
every request (auth or not). CSV `TERM:` rows: table, whole table, by the seat, places, direct sale, paid outside
Event 360, owes Event 360, direct-sale fee, payment received, listed price.
- [ ] **Step 1:** Tests (fail first): core `every request carries the capability header` (fake adapter: public,
  signed-in, refresh retry); crew `scan shows "Table 12 · Seat 3"` (online result card, lookup row, offline from the
  saved manifest; en, my); a check that every `tb*` portal key and every new arb key of Tasks 9–12 has a CSV row
  (script in the step, not committed).
- [ ] **Step 2–4:** Implement; analyze; test core and crew_app. Commit `apps: capability header, table labels`.

### Task 14: Run-through on a local copy
- [ ] **Step 1:** `apps/api/scripts/sample-tables.ts` (as `sample-community.ts`: localhost only, `--serve`, `--out`):
  admin publishes the ballroom map; unverified organizer with owner, manager, finance; event G (rows + tables: two
  whole-table types of 10 and 4, one by-the-seat type, a row type); event H tables only; org fee 5 %; buyers P1–P4.
- [ ] **Step 2:** Portal: editor (add tables), assignments, hold/guest/revoke a table, direct sale (fee shown, saved,
  cancelled both ways), sales and finance lines, admin rate and payment received. Playwright 390×844 user and
  organizer web builds, en and my: picker (whole table select/unselect, by-the-seat, summary), checkout with the mock
  wallet, tickets "Table 12 · Seat 3", organizer seats tab and direct sale sheet; crew scan of a table ticket.
- [ ] **Step 3:** Older-app check: in a separate `git worktree` at the commit before Task 3, build the user and
  organizer apps for web against the same API; open G and H: row seats and standing as before, H an empty map, no
  error, no table type in the legend or Best available.
- [ ] **Step 4:** Screenshots to `docs/design/table-seating/` (`NN-name-en.png`, `-my.png`); commit
  `docs(design): table seating run-through` (never push); list every visual problem seen.
