# Sharing a table's tickets — design (project 2 of 3)

Date: 2026-12-02. Status: approved and built.

Changes during the build:
- **The text from Event 360** carries no host name and no event title: "Event 360: You were sent a place. Open:
  <link>". A host's display name and a draft event's title are free text that would have gone out in Event 360's
  name. Limits added: at most 2 texts a day to any one number across all hosts, and a platform-wide ceiling of
  500 a day (beyond it texts stop silently; sending places still works). A text goes only to the guest it was
  asked for, even if the place is re-sent in the same instant.
- **Taking a place back ends that guest's live viewing** of the event at once (a host could otherwise rotate one
  place between many viewers). The same on refunds, cancelled direct sales and removed guest tickets.
- **A host-typed number stays masked for the organizer after the place is given away fully**, and door search
  cannot be used to work out the hidden digits (for such guests it matches only the full number or the last 4).
  Organizer data sends no phone for these rows in the old field and the masked number in a new one, so older
  organizer apps show no number instead of dialling a wrong one.
- **A typed guest name cannot contain a phone number**; guests can be renamed ("Change name", the host retypes
  the number to confirm).
- **The host's own place is protected:** the send screen opens with nothing ticked, hints to keep one, and asks
  before sending every place.
- **Only the buyer of a table sees its price.** A guest sees their place and whose it is from, with no price.
- **Limits beyond the design:** the four actions share 10 a minute per person; take-backs and re-sends are capped
  at 100 a day per host; re-sending to the same guest is refused; take-back is refused on ended or cancelled
  events and when the guest's check-in was undone at the door.
- **Door:** a scan checks a ticket in only on the code that was scanned; the "N of M here" line is worked out
  after the check-in and can never fail it; an offline manual check-in dated before the place last changed hands
  is not applied; the door app shows staff any scan it accepted offline that the server then rejected; an
  out-of-date code says the place may have been given to someone else and shows "Now held by <name>". The door
  app's saved list stays on its two-minute refresh (one minute doubled mobile data), now with guards so an older
  list never replaces a newer one.
- **Notices:** when a refund, a cancelled direct sale or a removed guest ticket stops places working, every holder
  and host of them is told (inbox and push). The receiver of an ordinary passed-on ticket and the holder of a
  removed guest ticket are now told too.
- **A leftover attendee-list entry** from an earlier ticket does not reappear when a host sends that number a
  place.
- **Giving away a place the host has not sent yet** stays the ordinary "Send to someone" on the ticket; "Give away
  fully" on My places is for sent places.
- Two database changes: the host fields, and an index on sign-in records. The first has no lock timeout.
- Run-through on a local copy only, on the build from before the last fix rounds; screenshots in
  `docs/design/table-ticket-sharing/` show the earlier send screen and messages.

Known and left for later: at an offline door an old code can still be accepted and the place then used twice
(reported to staff after sync, not prevented); once places have been sent, the server cannot be rolled back to
the version before this one; the 500-a-day text ceiling can be used up by about 17 accounts; a host's display
name appears in the in-app notice to a typed number; guests on older apps never show as "opened"; a host on an
older app cannot manage places; the organizer's two "Guest of" lists order names differently for guest tickets;
earlier duplicate rows on the wording sheet (other features); Myanmar wording written during the build awaits
review; one server test failed once in a loaded run and could not be reproduced; not walked by hand: push
notices, offline door behaviour, notices to hosts on event cancel and refund, large-text screens, the final
send screen.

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

- A guest who lost a place (taken back, or given to someone else) still getting in with it at a door that is
  online; a place being used twice.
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
- The QR code stays the same when a place is sent and changes when it is taken back or given to someone else.
- A guest who already uses Event 360 gets a push notification.
- A ready-made message for the host always; a text from Event 360 only if the host asks, within an admin limit.

Calls made by the designer, for the owner to correct:
- Sharing works for any tickets a person owns outright for an event (a table, or several ordinary seats), paid,
  direct-sale or guest tickets. The table picture shows only for tables.
- No accept step. "Opened" means the guest's app has shown the ticket.
- Host-controlled sending is not limited by the organizer's passing-on switch, cut-off or the three-pass limit;
  it is allowed until the event ends. Giving away fully follows those rules exactly, and is never offered for
  guest (complimentary) tickets.
- The text limit is one platform setting: texts per place (0–3, default 2; 0 hides the option), and at most 30
  texts a day per host. A guest with the
  app's push gets no text.
- Sent places count toward the host's ticket limit, not the guest's. Given-away places count for the new owner,
  as passed-on tickets do today.
- The host keeps access to the event's guide, notices, community and live stream even with every place sent; the
  guest has it too.
- Organizers see a guest's name and "guest of <host>"; the guest's phone number is masked for them. (Correction
  to what was said in conversation: organizers see ticket holders' full numbers in the portal today; that stays
  for buyers, but numbers typed by a host are masked.)
- Conference groups from the ticket type stay with the ticket; a per-ticket change made by the organizer is
  reset when the place is sent, as passing-on does.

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
- SMS setting: `sharePlaceTexts` (0–3, default 2) in the stored `sms` settings.

### Rules (API)

- **Who is a host.** Whoever holds a ticket with no host owns it outright and may send it. A person can host
  places and be a guest at the same event.
- **Send** `POST /v1/me/events/:eventId/places/send` `{ places: [{ ticketId, phone, name? }], alsoText? }`, up to
  24 at once: each ticket must be VALID, held by the caller with no host, of an event not cancelled, completed or
  past its end; not the caller's own number (one number may receive several places). The whole request is one
  transaction, each ticket changed by a conditional update (still VALID, still held by the caller, no host, same
  QR version), so a refund, a removal or a door scan landing at the same moment makes the request fail cleanly: holder becomes the guest (account found or created by phone, inside the
  transaction, as direct sales do), `hostUserId` = caller, `shareName`, `sharedAt`, `openedAt` cleared, a `SHARE` row; per-ticket group
  overrides set by the organizer are reset, as passing-on does. The QR version is not changed (see "The QR code
  when a place changes hands"). `transferCount` is not touched. All or nothing per
  request. The answer is the same whether or not a number is registered.
- **Take back** `POST …/places/:ticketId/take-back`: caller is the ticket's host; ticket VALID (a checked-in
  place is refused, also when a gate scan wins the race); holder becomes the host, host cleared, name and opened
  time cleared, QR version +1, `TAKE_BACK` row. **Send to someone else** is take-back plus send in one request.
- **Give away fully** `POST …/places/:ticketId/release`: caller is the host of a sent place — the place becomes
  the guest's outright (host cleared, `transferCount` +1, `RELEASE` row, QR unchanged); refused when today's
  passing-on would be refused (switch off, cut-off passed, three passes used, complimentary ticket, event state).
  A place not yet sent is given away with today's `transfer` route, unchanged.
- **Guest of a host**: `canTransfer` and `canCancel` are false; transfer and cancel routes refuse (`HOSTED_PLACE`).
- **My places** `GET /v1/me/events/:eventId/places`: every place the caller hosts or owns outright, plus places
  they gave away (from the history): ticket id, seat label, table key, state `NOT_SENT | SENT | OPENED | ARRIVED |
  GIVEN_AWAY`, the name the host typed (never the guest's profile name, so a number cannot be used to look a person up) and
  the masked phone,
  whether it can be taken back / given away and why not, texts left; plus the table outlines needed to draw "my
  table", and `textsPerPlace`. `myTickets` keeps its shape (a plain list of what the caller holds, so older apps and the saved copy are
  untouched); a hosted-in ticket carries `host { name }` and no table price. `GET /v1/me/places` lists the events
  where the caller hosts or owns several places (event, places, sent), which is also what gives a host with every
  place sent their way into the event's guide in the app. New keys appear only when sharing is involved.
- **Opened.** The guest's app tells the server when it shows the ticket screen for a sent place
  (`POST /v1/me/tickets/:id/opened`); nothing is written while reading lists. A guest on an older app stays "sent".
- **Limits and access.** Holder-based ticket limits count a hosted place for its host, not its holder. "Has a
  ticket for this event" checks (guide info, announcements, community access, live stream) accept holder or
  host. Notices to "ticket holders" (event cancelled or changed, reminders, live now) and the cancel notices of
  a refund, a direct sale or guest tickets reach hosts as well as holders, once per person.
- **Notices.** New kinds `place_received` (to the guest: inbox + push, link to tickets) and `place_taken_back`
  (inbox + push). Giving away tells the guest the place is now theirs. No notice kind sends a text by itself.
- **Texts.** Only when `alsoText` is true, the setting is above 0 and SMS is enabled: for each place whose guest
  has no push device and whose `shareSmsCount` is below the limit, one short English text of one SMS part (the app link; the event title and host's first name only when they are
  plain Latin letters and fit), logged like other notice texts (number masked, no body). `shareSmsCount` goes up
  for every place the host asked a text for, whether or not one was needed, and survives a take-back, so the
  app can show "texts left" without revealing who has the app; the response never says how many were sent. A
  host can ask for at most 30 texts a day. Never on take-back or release. Push counts as available only when the
  platform's push is switched on.
- **Abuse limits.** Per-person throttle on send (the existing per-user guard); a daily cap of 100 places sent per host
  (the existing daily counters); 24 places per request; phone validation with Myanmar digits
  accepted. Refusals are in plain reason codes.
- **Audit.** Share, take-back and release are in the ticket's history rows (who, when, kind); no phone numbers
  in logs beyond the masked form.

### Door

- Scan and lookup answers add, for a ticket at a table, `table { label, labelMy, arrived, places }`; the holder
  line uses the profile name, else the host's typed name, else the masked number; and `hostName` when hosted.
  The saved (offline) list carries each ticket's table key so an offline scan can show the table and a count
  from what the device knows.
- **Offline doors** keep their strict check (the code must match the saved list). Sending a place does not change its code, so offline doors are unaffected by sending; a place taken
  back and re-sent can be refused offline until the device refreshes its list. The door app refreshes its list
  every minute instead of every two.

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
Door apps need no update for sending to work.

## Settled after the builder check

- **Door check-in is tied to the code that was scanned.** A scan only checks a ticket in if the ticket still has
  the QR version that was read, so a place changing hands at the same instant cannot be checked in on the wrong
  person's code. Send, take-back and release are conditional updates for the same reason.
- **Host or holder, everywhere.** Also covered: the host's place on the attendee list and their posts (kept while
  they host a place), "where I am listed", the waiting-list limit, door search (matches the typed name), the
  door's name line and the organizer's guest lists and guest-ticket printouts for sent guest tickets (the typed
  name, not the original guest name), and the buyer app's guide access for a host with every place sent.
- **Cancel notices.** When a refund or a guest-ticket removal makes places stop working, every other holder and
  host of those places gets an inbox and push notice (today only the buyer is told about a refund, and nobody
  about a removed guest ticket).
- **Event texts and typed numbers.** The existing "event cancelled / changed" texts go to a hosted guest only if
  that person has ever signed in; an account that exists only because a host typed a number gets no text. The
  host is told as a ticket holder.
- **A mistyped number** gives a stranger a working place, as passing-on does today; the host sees it stay
  "sent, not opened" and can take it back.
- **Guests do not see the table's price.**
- **Phone entry** accepts Myanmar digits (converted before checking).
- **Organizer guest list:** a hosted row masks the guest's number; a person's own bought tickets show as today.
- **Lock order** follows direct sales and guest tickets (person, then event); guest accounts are created inside
  the transaction the way direct sales do it.

## The QR code when a place changes hands (decided with the owner)

Each place has one QR code with a version, and a ticket can be checked in once whatever happens. **The code does
not change when a place is sent**: the host's copy and the guest's are the same code, and whoever is scanned first
uses the place. **It changes when a place is taken back or given to someone else**, so a guest who lost a place
cannot get in with a saved code. Giving a sent place away fully leaves the code as it is. Reason: changing it on
every send would make offline or slow door devices turn just-invited guests away, and would kill guest tickets
the organizer already printed. Accepted cost: a host can let someone in on a place they have sent by showing
their own copy; the guest it was sent to is then refused. An offline door can wrongly refuse only a place that
was just taken back and re-sent.

## Testing

- API e2e: send (several, all or nothing, same answer for registered and unknown numbers, own number refused,
  limits); the QR code is unchanged by a send and changes on a take-back (the old code is then refused); opened; take back (and refused after check-in, and in a
  race with a scan); send to someone else; release (each refusal of today's passing-on, never for guest
  tickets); guest cannot pass on or cancel; limits counted for the host; access for host and guest; notices to
  hosts on event cancel, refund, direct-sale cancel and guest-ticket removal; push without text, text only when
  asked and within the limit, none on take-back; daily cap and throttle; table arrived counts on scan and
  lookup; ordinary transfer tests unchanged; every existing suite unchanged.
- Apps: widget tests with the fake API for the places screen, send flow, each action and refusal, the guest's
  ticket; saved-copy tests unchanged; door app shows the table count and typed name; offline check unchanged; large-text
  sweep in both languages.
- Portal: typecheck, build, guest list and the setting walked in a browser.
- Run-through on a local copy with screenshots in English and Myanmar. Local database only; no real texts.

## Left to the builder

Field, route and reason-code names beyond those above, the exact text of the SMS and ready-made message, the
places screen layout, how the offline table count is computed, exact Myanmar wording.
