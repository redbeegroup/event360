# Table seating — design (project 1 of 3)

Date: 2026-12-02. Status: approved and built.

Changes during the build:
- **Cancelling a direct sale.** An organizer can cancel one only before the event starts, or when the event itself
  was cancelled before its start (the design allowed it until someone was checked in). Otherwise guests could
  enter unscanned and the fee be taken back afterwards. The platform admin can cancel any direct sale at any time
  (the design said owners and managers only); it is the way out for a mistake found after the event, and the log
  says an admin did it. Events cancelled before this release have no recorded cancel time, so only the admin can
  cancel their direct sales after the start date.
- **Recording a direct sale** is refused once the event's end time has passed.
- **Fee avoidance stays possible and is made visible.** The fee is on the listed price, as decided; an organizer
  can lower the listed price first (a free type, a temporary price on an unpublished event). The admin sees each
  direct sale typed above its listed price marked, and a count per organizer.
- **Whole or by the seat is the ticket type's unit**, as designed; the "price per table" tick shows only when the
  event's map has tables, and the number of tables of a table type comes from the tables assigned to it.
- **The public website** was missing from the design: it now draws tables and says "per table".
- **Older installed apps** show the name of a tables area over empty space and list a table ticket type on the
  event page without "per table"; they cannot buy tables. No wrong seat is possible (row seats keep their place
  in the seat list). A table ticket type not yet placed on any table reads as sold out everywhere.
- **Limits:** up to 48 places per order when whole tables are in it, 20 otherwise; "pick for me" never offers
  more tables than one order can hold.
- **Door staff:** scanning the old QR of a cancelled ticket now says the ticket is cancelled instead of "out of
  date" (also for removed guest tickets). A QR that is old because the ticket was passed on still says out of date.
- **Guest tickets on a whole table** show as one row with one "Revoke whole table".
- **Notices about the event** (cancelled, changed) text every ticket holder as before, direct-sale buyers
  included; the direct sale itself sends no text.
- **Tables are moved in the editor by typing their position**, not by dragging.
- A second database change records when an event was cancelled and adds an index for the whole-table check.
- Run-through on a local copy only; screenshots in `docs/design/table-seating/`.

Known and left for later: once a table or direct sale exists, the server cannot be rolled back to the version
before this one (fix forward); the organizer's payout history shows payments made to Event 360 as one total, not
one line each; whole-table selection logic exists three times (portal, buyer app, organizer app); guest-ticket
orders for table types count places where bought orders count tables; drag-to-move tables in the editor; a
waiting list for whole tables; the Myanmar wording written during the build awaits review (wording sheet); not
walked by hand: finance-only views, large-text screens, "pick for me" with tables, refunds and promo codes with
tables, the older organizer app, scanning with a real camera.

The owner's events are not only rows of seats. Galas, dinners and some concerts seat people at round or
rectangular tables of 4, 10 or any other size. Organizers mostly sell a whole table, often directly to a company
or sponsor, and sometimes groups buy places. This project puts tables on the seat map and sells them.

Two follow-up projects build on it and are **not** in this design:
2. Sharing a table's tickets ("my table", sending places to guests in one go, who has accepted, table at the door).
3. Food and drinks (menus, pre-orders, orders during the event, a screen for the venue).

## Goals

- A venue map can hold tables (round or rectangular, 2–24 places each) next to rows of seats and standing areas.
- The organizer sets each table to **whole table only** (one price for the table) or **sold by the seat**.
- A buyer can buy a whole table, or places at a by-the-seat table, in the app and pay online.
- The organizer can record a table (or any seats) sold directly — bank transfer, cash, invoice — so the buyer gets
  the tickets in the app and the sale is counted.
- Every place is still one ticket with its own QR code, so people can enter separately.

## Not in this project

- Anything from projects 2 and 3.
- Organizers drawing their own maps (maps stay drawn by the platform admin, as today).
- Invoicing organizers, reminders about money owed, or limits on direct sales.
- Waiting lists for whole tables; merging or splitting tables; moving a buyer to another table.
- Minimum-spend or deposit tables.

## Must not happen

- Part of a whole-only table sold, held, refunded or returned to sale on its own, by any route (app, direct sale,
  guest tickets, refund, cancel, waiting list, late payment).
- Two buyers ending up with the same place, or a table sold online and directly at the same time.
- The amount of a direct sale entering online revenue, or the money Event 360 owes the organizer. (Only its
  fee, where the admin has set one, touches the organizer's balance and the commission, on its own line.)
- A direct-sale fee that the organizer can lower by typing a smaller amount, a fee charged to an organizer the
  admin has not switched on, or a fee the organizer did not see before saving.
- A fee kept after its direct sale is cancelled, or charged twice.
- A direct sale or its cancel done by anyone but an owner or manager, or left out of the audit log.
- An installed older app crashing, drawing a wrong map, or selecting the wrong seat at an event with tables.
- Existing maps, events and tickets (rows, standing) changing in any way.
- An SMS sent to the buyer of a direct sale (inbox and push only, as with guest tickets).

## Decisions made with the owner

- Each table is "whole table only" or "sold by the seat", chosen by the organizer per table.
- Tables are sold both in the app and directly by the organizer.
- Direct sales are counted per organizer in the admin reports.
- **The Event 360 admin decides per organizer whether direct sales are free or charged** (changed by the owner
  after the first draft, which had them always free). A charged organizer pays a percentage, set per organizer
  by the admin, **of the listed price** of the seats or table — not of the amount the organizer types.

Calls made by the designer, for the owner to correct:
- Maps with tables are drawn by the admin; the editor gets an "add tables" tool. Organizers don't draw.
- A whole table's price belongs to its ticket type: a "table" ticket type's price is the price of one table,
  whatever its number of places. Tables of 4 and of 10 at different prices are two ticket types.
- For table ticket types, the per-order and per-person limits count tables, not places (default 2 per order).
  Whole tables don't count toward group discounts; promo codes apply to them as to any order.
- People with an older installed app do not see tables until they update; the web app always shows them.
- A buyer cannot cancel one place of a whole table; a refund of a whole table is all of it.
- A direct sale works for any seats, not only tables. Its tickets can be transferred like bought tickets.
- Cancelling a direct sale asks whether the seats go back on sale or stay on hold for the organizer.
- Labels read "Table 12 · Seat 3" (Myanmar equivalent on the wording sheet).

## Approaches considered

1. **A table is a group of real seats on the existing map (chosen).** Each place is an `EventSeat`; the table adds
   shape, name and the whole-table rule. Holds, payment, tickets, check-in, guest seats and transfers keep working
   on seats. Cost: the layout code exists in three places (API, portal, Dart) and all learn tables.
2. A table as a capacity block with no numbered places. Less work; no choosing a place, no seat on the ticket.
   Rejected: by-the-seat tables and separate entry need places.
3. Tables as a system beside the seat map. Rejected: duplicates holds, payment and check-in.

## How it is built

### Map layout (API `seating/layout.ts`, portal `lib/seat-layout.ts`, Dart `seat_layout.dart`)

- A new section kind `TABLES`: a zone holding tables.
  `LayoutSection{kind:'TABLES', key, name, nameMy?, x, y, rotation?, tables: LayoutTable[]}`,
  `LayoutTable{label, shape:'ROUND'|'RECT', places: 2..24, x, y, rotation?, attrs?}` (x/y relative to the section).
- **A table expands as a row**: row label = the table's label, seat labels `1..places`. So the seat key stays
  `section:table:place`, `EventSeat.rowLabel` holds the table label, and per-row ticket-type rules become per-table
  rules with no new rule shape. Expanded seats carry a marker that they are table places, and each table's
  outline (shape, centre, size) is exposed for drawing and hit-testing.
- Place positions are computed, not stored: round — evenly around a circle; rectangular — along the two long
  sides. One deterministic rule, identical in the three implementations, pinned by a shared fixture
  (`__fixtures__/ballroom.json`) next to the theatre one.
- Validation: label rules as for rows; table labels unique in a section; 2–24 places; tables must not overlap
  each other within a section. Layouts without `TABLES` validate and expand exactly as today.
- Labels: "<section> · Table <label> · Seat <n>" where today's say "Row … Seat …"; `labelFor` and the Dart and
  web label builders follow. Stored ticket labels of existing tickets are untouched.

### Selling rules (API, additive migration)

- `TicketType.unit`: `SEAT` (default, today's behaviour) or `TABLE`. A `TABLE` type's price (and price steps) is
  per table. A `TABLE` type can be assigned only to tables (whole-table rule: a row rule on a `TABLES` section, or
  a section rule on a `TABLES` section); a `SEAT` type can be assigned to anything, including tables — that is a
  by-the-seat table. So "whole or by the seat" is the organizer's choice of ticket type per table; no extra
  switch.
- Quota, sold and held for a `TABLE` type count tables. `maxPerOrder` and the per-person limit count tables
  (default for a new `TABLE` type: 2 per order).
- **Whole-table unit rule, enforced on the server in one place** used by every route that moves seats: for a seat
  whose current type is `TABLE`, the set of seats being claimed, held, released, sold, voided or returned must
  contain all places of that table or none. Changing a table's type is refused while any of its places is held
  or sold.
- Checkout: `createOrder` accepts seats as today. Seats of `TABLE` types are grouped per table: one order line per
  table type with quantity = number of tables, `unitPriceMmk` = table price, `seatKeys` = all their places. Tickets
  are issued one per place. Commission and the ledger work on the order total as today.
- Group discount counts only places bought by the seat. Promo codes apply to the order total as today.
- Best available: for a `TABLE` type it offers free whole tables (nearest the stage first); for by-the-seat
  tables it prefers places together at one table.
- Ticket cancel by the buyer is refused for a place of a whole table. Admin refund already refunds whole orders.
- Waiting list: not offered for `TABLE` types in this project.
- Guest holds and guest tickets work on tables under the unit rule (a whole-only table is held, issued and revoked
  as one; guest tickets for it go to one phone number, to be shared in project 2).
- Older apps (installed versions send nothing that tells the server what they understand, and show only a
  generic error on a refusal, so a refusal is not used): the public seat list keeps every row seat first, in
  today's order, and puts table places after them. An older app then keeps working for row seats and standing
  areas and simply does not show tables; at a tables-only event it shows an empty map. Buying a table needs the
  updated app or the web app. New apps send a capability header from now on, for future use. The same ordering
  rule is part of the shared fixture. The older organizer app's Seats tab gets the same treatment.

### Settled after the builder check

- **Counters.** For a `TABLE` type, quota / sold / held / offered count tables; a table counts as sold (or held)
  only when all its places are, which the unit rule guarantees. Any total that adds across ticket types (dashboard,
  daily sales notice, capacity) is in places, taken from seats. Organizer screens say "3 of 12 tables" for a
  table type. Direct-sale places count as sold seats (they are taken) but never as revenue.
- **Limits.** The order request accepts up to 48 places when whole tables are in it (20 stays for by-the-seat
  picks); the limit that matters for tables is tables per order (default 2). The per-person limit for a `TABLE`
  type counts tables bought online by that person (paid or pending orders), not tickets currently held, so
  passing places on changes nothing. Direct sales and guest tickets do not count toward it.
- **Price on a ticket.** A place at a whole table never shows the table price as its own. The ticket shows
  "Whole table · <table price>" in the new app; the value older apps read as the ticket's price is left empty or
  zero for these places (builder checks what installed versions tolerate). Direct-sale tickets show no price.
- **Cancelling.** A buyer cannot cancel a single ticket when its seat's type is `TABLE` or its order is a direct
  sale, including free ones (0 Ks direct sale, 100 % promo).
- **Guest tickets on a whole table** are revoked as a whole table; revoking one of them is refused.
- **Assignments.** Saving ticket-type assignments compares each table's effective type before and after; a change
  is refused while any place of that table is on any hold, sold or issued as a guest ticket. A ticket type's
  unit cannot be changed once it is assigned to seats, has sold anything or has people on its waiting list. A
  `TABLE` type cannot be sold by quantity without seats (free registration and quantity orders refuse it). The
  rule validation and the "sold without seats" guard learn the `TABLES` kind.
- **Discounts.** Whole tables are left out of both the group-discount threshold and the amount the group
  discount is taken from. The promo preview groups table places exactly as checkout does.
- **Direct sales.** Order status and channel are chosen so that every revenue, payout, dashboard and
  daily-notice query leaves their amounts out (the fee reaches balances only through its own ledger entry) (each such query is listed and tested); allowed on any event that is not
  cancelled or ended, inside or outside the sales window; order limits do not apply; 0 Ks is allowed; a cancel
  that keeps the seats on hold labels the hold "Direct sale cancelled"; everyone holding a ticket of a cancelled
  direct sale (after transfers too) is told by inbox and push; the admin refund does not apply to them (there is
  no payment); buyers of a direct sale are never put on an attendee list by default (they saw no notice) but can
  join it themselves.

### Direct sales (API + portal + organizer app)

- `POST organizations/:orgId/events/:id/seating/direct-sales` (owners and managers): seats (available or on the
  organizer's hold), buyer phone (Myanmar), buyer name or company, amount in Ks (0 or more), method
  (`BANK_TRANSFER | CASH | OTHER`), note (optional, e.g. invoice number). Creates a confirmed order with channel
  `DIRECT`, the stated amount as its total, no payment, no commission, no ledger entry; issues one ticket per
  place to the buyer's account (created by phone if new); notifies by inbox and push.
- `POST …/direct-sales/:orderId/cancel` (owners and managers; body says back on sale or keep on hold): refused if
  any ticket of the order has been checked in; voids the tickets (old QR codes stop working) and frees the seats.
- `GET …/direct-sales`: list with buyer, seats, amount, method, note, who recorded it and when.
- Audit log entries for record and cancel. Direct-sale amounts are organizer-typed figures and are labelled so.
- Reports: organizer sales and dashboard show direct sales on their own line ("Paid outside Event 360": count,
  places, amount), never inside online revenue, commission or the amount owed. Admin finance shows, per
  organizer, the number and amount of direct sales next to online sales.
- **Fee.** `Organization.directSaleFeeBp` (default 0 = free), set only by the platform admin on the organizer's
  admin page, audited; a change applies to direct sales recorded afterwards. The fee is that rate applied to the
  listed price: the current price of each seat's ticket type (for a `TABLE` type, the table price per table),
  whatever amount is typed; a free ticket type gives no fee. The seats must have a ticket type. The form shows
  the listed price, the rate and the fee before saving (a check-only request), and the saved sale freezes them
  on the order. When the fee is above zero it is written to the ledger: taken from what Event 360 owes the
  organizer and added to commission, marked as a direct-sale fee. Cancelling the sale writes the reverse entry.
- **Balance below zero.** If the fees exceed what the organizer is owed, the balance is negative and shows as
  "Owes Event 360" on the admin finance page and on the organizer's payout page; later online sales pay it down
  automatically; no payout is offered while it is negative. The admin can record a payment received from the
  organizer (amount, reference), which raises the balance, as payouts are recorded today. Recording direct sales
  is not blocked while money is owed.
- Admin finance shows per organizer: direct-sale count, typed amount, listed price and fees, so an organizer who
  always types low is visible.
- Tickets from a direct sale are normal tickets (transferable, checked in as usual), not complimentary.

### Portal (`apps/web`)

- Admin map editor: "Add tables" — how many, places each, round or rectangular, numbering start, columns — laid
  out as a grid, then each table can be moved, renumbered, resized (places) or removed. Tables draw with their
  places around them. JSON import/export carries tables.
- Organizer seats page: tables are selectable like rows (click a table, or a zone for all its tables) to assign a
  ticket type; a table shows "whole table" or "by the seat" from its type; ticket type form gains "This is a
  price per table". Hold, release and guest tickets act on whole tables where the unit rule applies.
- Direct sales: from selected seats or tables, "Record a direct sale" form; a list with cancel (confirm step).
- Sales pages and admin finance: the lines described above.

### Apps (`mobile/packages/ui`, `core`, `user_app`, `organizer_app`, `crew_app`)

- Shared map view draws tables (shape plus places) and reports taps on a table as well as on a place.
- Buyer seat picker: tapping a whole-only table selects all its places and shows "Table 12 · 10 places · price";
  a second tap unselects it. By-the-seat tables work place by place as rows do. Sold, held and selected states as
  today. Order summary lists whole tables as one line. Tickets list and ticket screen show the table and seat.
- Organizer app Seats tab: tables shown and selectable; hold, release and guest tickets under the unit rule;
  direct sales: record, list, cancel (owners and managers; finance sees the list).
- Crew app: no new screen; the label on scan and lookup now reads "Table … Seat …" (from the ticket).
- English and Myanmar strings on the wording review sheet; new screens join the large-text sweep.

## Testing

- Shared fixture: API, portal and Dart expand `ballroom.json` to identical keys, labels and positions; the theatre
  fixture's results are unchanged.
- API e2e: buy a whole table (one line, N tickets, table price, commission on total); partial selection of a
  whole table refused; two buyers racing for one table — exactly one wins; hold expiry frees the whole table;
  late payment after expiry re-claims the whole table or goes to review; by-the-seat table bought by two buyers;
  mixed order (row seats + table); limits count tables; group discount ignores whole tables; cancel of one place
  refused; guest hold/issue/revoke on a whole table; type change refused while held or sold; direct sale record,
  list, cancel (both outcomes), cancel refused after check-in, roles, audit rows, report lines; no ledger rows for a free organizer; for a
  charged one the fee on listed price (typed amount ignored, table type, free type, price step in force), the
  check-only preview, ledger entry and its reversal on cancel, balance going negative and recovering through an
  online sale, no payout while negative, admin records a payment received, rate change not touching earlier
  sales, only the admin can set the rate;
  older clients get the same answers as today for rows and standing areas; every existing seating test unchanged.
- Portal: typecheck, build, browser walk of editor, assignment, direct sale.
- Flutter: painter/hit-test unit tests, picker widget tests (whole table select/unselect, by-the-seat, summary),
  organizer direct-sale flow with the fake API, large-text sweep in both languages.
- Run-through on a local copy with screenshots in English and Myanmar. Local test database only.

## Left to the builder

Exact geometry and sizes, field and endpoint names beyond those above, how clients declare table support, the
editor's interaction details, exact Myanmar wording, how the unit rule is factored.
