# Sharing a table's tickets — design (project 2 of 3)

Date: 2026-12-02. Status: waiting for the owner's approval.

Project 1 put tables on the map and sold them. Whoever holds a table (bought in the app, received through a direct
sale, or given as a guest table) has every ticket on one phone, while the guests arrive separately. Today a ticket
can only be passed on one at a time, and once passed it is gone from the sender's view. This project lets the
holder act as the **host**: hand places out quickly, see who has theirs, and fix it when plans change.

Project 3 (food and drinks) is not in this design.

## Goals

- A host sends places to guests by phone number, several at once, and stays in charge of them.
- The host sees every place: not sent, sent, opened, arrived, or given away.
- The host can take a place back and give it to someone else until that guest is checked in.
- The host can choose, per place, to give it away fully (today's passing-on).
- A guest who uses Event 360 gets a push notice and an inbox notice; the host gets a ready-made message to send
  themselves; a text from Event 360 goes out only when the host asks and within a limit the admin sets.
- Door staff see how many of a table have arrived.

## Not in this project

- Handing the host role to another person; guests seeing each other; table chat; seating guests at specific
  places by drag and drop; anything about food and drinks; changing how tables are sold.

## Must not happen

- Two working QR codes for one place at a door that is online.
- A host losing control of a place without choosing "give away fully", or regaining a place they gave away.
- A guest passing on or cancelling a place they hold from a host.
- A place taken back after its guest was checked in.
- A text sent without the host asking, beyond the admin's limit, to a guest who got the push, or on a take-back.
- The host (or anyone) learning from the app whether a phone number is registered with Event 360.
- A host using the feature to text or probe many numbers (abuse).
- A place counted against the wrong person's ticket limit, or a host losing their access to the event's guide,
  notices or community because they sent all their places.
- Ordinary passing-on of tickets, the whole-table rule, check-in results, or the buyer's saved (offline) tickets
  for existing ticket holders changing.
- A guest's phone number, typed by a host, shown to the organizer in full.

## Decisions made with the owner

- The host stays in charge of sent places, with a per-place choice to give a place away fully (option 3).
- A guest who already uses Event 360 gets a push notification.
- A ready-made message for the host always; a text from Event 360 only if the host asks, within an admin limit.

Calls made by the designer, for the owner to correct:
- Sharing works for any tickets a person owns outright for an event (a table, or several ordinary seats), paid,
  direct-sale or guest tickets. The table picture shows only for tables.
- No accept step. "Opened" means the guest's app has shown the ticket.
- Host-controlled sending is not limited by the organizer's passing-on switch, cut-off or the three-pass limit;
  it is allowed until the event ends. Giving away fully follows those rules exactly, and is never offered for
  guest (complimentary) tickets.
- The text limit is one platform setting: texts per place (0–3, default 1; 0 hides the option). A guest with the
  app's push gets no text.
- Sent places count toward the host's ticket limit, not the guest's. Given-away places count for the new owner,
  as passed-on tickets do today.
- The host keeps access to the event's guide, notices, community and live stream even with every place sent; the
  guest has it too.
- Organizers see a guest's name and "guest of <host>"; the guest's phone number is masked for them. (Correction
  to what was said in conversation: organizers see ticket holders' full numbers in the portal today; that stays
  for buyers, but numbers typed by a host are masked.)
- Conference groups stay with the ticket when it is sent or taken back.

## Approaches considered

1. **A host next to the holder on each ticket (chosen).** Sending makes the guest the holder and records the
   host; taking back reverses it; giving away clears the host. Everything that works on ticket holders (my
   tickets, the door, offline tickets, notices) keeps working, because a sent place is a real ticket.
2. Invitations apart from tickets, the ticket staying with the host. Every holder-based screen and check would
   have to learn invitations. Rejected.
3. A table as a group that members join. Most new machinery; not needed for what was asked. Rejected.

## How it is built

### Data (API, additive migration)

- `Ticket`: `hostUserId` (null = owned outright by the holder), `shareName` (the name the host typed, optional),
  `sharedAt`, `openedAt`, `shareSmsCount` (texts sent for this place). Index on `hostUserId`.
- `TicketTransfer` gains `kind`: `TRANSFER` (default, today's rows), `SHARE`, `TAKE_BACK`, `RELEASE` — the history
  the host's view and support read.
- SMS setting: `sharePlaceTexts` (0–3, default 1) in the stored `sms` settings.

### Rules (API)

- **Who is a host.** Whoever holds a ticket with no host owns it outright and may send it. A person can host
  places and be a guest at the same event.
- **Send** `POST /v1/me/events/:eventId/places/send` `{ places: [{ ticketId, phone, name? }], alsoText? }`, up to
  24 at once: each ticket must be VALID, held by the caller with no host, of an event not cancelled, completed or
  past its end; not the caller's own number; no two places to… (the same number may receive several places). Per
  ticket, in one transaction: holder becomes the guest (account found or created by phone, inside the
  transaction, as direct sales do), `hostUserId` = caller, `shareName`, `sharedAt`, QR version +1 (the host's
  code stops working), `openedAt` cleared, a `SHARE` row. `transferCount` is not touched. All or nothing per
  request. The answer is the same whether or not a number is registered.
- **Take back** `POST …/places/:ticketId/take-back`: caller is the ticket's host; ticket VALID (a checked-in
  place is refused, also when a gate scan wins the race); holder becomes the host, host cleared, share fields
  cleared, QR version +1, `TAKE_BACK` row. **Send to someone else** is take-back plus send in one request.
- **Give away fully** `POST …/places/:ticketId/release`: caller is the host of a sent place — the place becomes
  the guest's outright (host cleared, `transferCount` +1, `RELEASE` row, QR unchanged); refused when today's
  passing-on would be refused (switch off, cut-off passed, three passes used, complimentary ticket, event state).
  A place not yet sent is given away with today's `transfer` route, unchanged.
- **Guest of a host**: `canTransfer` and `canCancel` are false; transfer and cancel routes refuse (`HOSTED_PLACE`).
- **My places** `GET /v1/me/events/:eventId/places`: every place the caller hosts or owns outright, plus places
  they gave away (from the history): ticket id, seat label, table key, state `NOT_SENT | SENT | OPENED | ARRIVED |
  GIVEN_AWAY`, guest name and masked phone (the number as typed is shown only until the request returns),
  whether it can be taken back / given away and why not, texts left; plus the table outlines needed to draw "my
  table", and `textsPerPlace`. `myTickets` keeps listing only what the caller holds; each hosted-in ticket carries
  `host { name }`, and the list carries a small `hosting` summary per event (places, sent) so the app can link to
  the places screen. New keys appear only when sharing is involved.
- **Opened.** The first time a guest's app fetches a sent ticket, `openedAt` is set (one conditional update).
- **Limits and access.** Holder-based ticket limits count a hosted place for its host, not its holder. "Has a
  ticket for this event" checks (guide info, announcements, community access, live stream) accept holder or
  host. Notices to "ticket holders" (event cancelled or changed, reminders, live now) and the cancel notices of
  a refund, a direct sale or guest tickets reach hosts as well as holders, once per person.
- **Notices.** New kinds `place_received` (to the guest: inbox + push, link to tickets) and `place_taken_back`
  (inbox + push). Giving away tells the guest the place is now theirs. No notice kind sends a text by itself.
- **Texts.** Only when `alsoText` is true, the setting is above 0 and SMS is enabled: for each place whose guest
  has no push device and whose `shareSmsCount` is below the limit, one short English text (one SMS part: host's
  first name, event title shortened, the app link), logged like other notice texts (number masked, no body);
  `shareSmsCount` +1. Never on take-back or release. The response says how many texts were sent, not to whom.
- **Abuse limits.** Per-person throttle on send (the existing per-user guard); a daily cap of distinct new
  numbers per host (60, the existing daily counters); 24 places per request; phone validation with Myanmar digits
  accepted. Refusals are in plain reason codes.
- **Audit.** Share, take-back and release are in the ticket's history rows (who, when, kind); no phone numbers
  in logs beyond the masked form.

### Door

- Scan and lookup answers add, for a ticket at a table, `table { label, labelMy, arrived, places }`; the holder
  line uses the profile name, else the host's typed name, else the masked number; and `hostName` when hosted.
  The saved (offline) list carries each ticket's table key so an offline scan can show the table and a count
  from what the device knows.
- **Offline doors.** A device with an older saved list would reject a just-sent place's new code as "out of
  date". The door app now accepts a correctly signed code that is **newer** than its saved list (it can only
  have come from the server) and still rejects older ones. An old code scanned at an offline door inside the
  refresh window can still get in; the sync flags it afterwards, as today.

### Buyer app (`mobile/apps/user_app`, `core`)

- Tickets list: under an event where the person owns more than one place outright or hosts any, a card "Your
  places · 6 of 10 sent" opens **My places**: for a table, the table picture with each place coloured by state;
  a list of places with state, guest name and actions.
- **Send places**: pick places, then one row per place (phone, optional name; a pasted list of numbers fills the
  rows), the "Also text guests who don't have the app" tick when the admin allows texts (with how many are
  left), Send. Afterwards a sheet offers the ready-made message through the phone's share menu (event, place
  count, a link to get the app), in the app's language.
- Per place: Take back (confirm), Send to someone else, Give away fully (a warning that it cannot be undone,
  only when allowed, with the reason when not).
- A guest's ticket shows "From <host>'s table / places"; no pass-on or cancel.
- A place the host sent disappears from their tickets list and saved copy at the next refresh, as passed-on
  tickets do today; the places screen needs a connection. Saved-copy and owner-tag rules are unchanged.
- English and Myanmar strings on the wording sheet; new screens in the large-text sweep; one gold button per
  screen.

### Portal, organizer app, admin

- Guest lists (portal, organizer app, CSV): a hosted place shows the guest's name, "guest of <host>" and a masked
  number. No new actions for organizers.
- Admin SMS settings: "Texts per shared place" (0–3).

### Older installed apps

A guest on an older app sees a hosted place as an ordinary ticket that cannot be passed on or cancelled (the
server says so). A host on an older app cannot send places and sees sent places leave their list; nothing breaks.
Older door apps keep rejecting a code newer than their saved list until updated.

## Testing

- API e2e: send (several, all or nothing, same answer for registered and unknown numbers, own number refused,
  limits); QR of the host stops and the guest's works; opened; take back (and refused after check-in, and in a
  race with a scan); send to someone else; release (each refusal of today's passing-on, never for guest
  tickets); guest cannot pass on or cancel; limits counted for the host; access for host and guest; notices to
  hosts on event cancel, refund, direct-sale cancel and guest-ticket removal; push without text, text only when
  asked and within the limit, none on take-back; daily cap and throttle; table arrived counts on scan and
  lookup; ordinary transfer tests unchanged; every existing suite unchanged.
- Apps: widget tests with the fake API for the places screen, send flow, each action and refusal, the guest's
  ticket; saved-copy tests unchanged; door app accepts a newer code offline and rejects an older one; large-text
  sweep in both languages.
- Portal: typecheck, build, guest list and the setting walked in a browser.
- Run-through on a local copy with screenshots in English and Myanmar. Local database only; no real texts.

## Left to the builder

Field, route and reason-code names beyond those above, the exact text of the SMS and ready-made message, the
places screen layout, how the offline table count is computed, exact Myanmar wording.
