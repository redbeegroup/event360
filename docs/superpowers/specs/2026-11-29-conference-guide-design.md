# Conference guide — design (round 2 of 3)

Date: 2026-11-29. Status: approved and built.

Changes during the build:
- Saving the speaker list on a conference-guide event sends a published event back to review only when the list
  really changed; a save with no change keeps it on sale. (Events without the guide keep the old rule.)
- The guide's refresh (pull down, return to the app, the five-minute timer) also reloads the holder's tickets, so
  a group change made by the organizer shows without restarting the app.
- A session that expires on its own no longer erases saved announcements and info cards from the phone; they are
  hidden and kept, like tickets. This also corrects round 1's announcements.
- The attendee export gains a groups column on conference-guide events.
- The guest list shows group labels per person; the control to change them opens for one person at a time.
- With the guide switched off the portal shows one extra card holding the switch; nothing else changes.
- Public day introductions outside the event's dates are not shown; the portal lists them for removal.
- Limits chosen by the builder: 20 groups per event; 12 icons; five starter cards.
- Run-through on a local copy only.

Known and left for later: the admin review page does not show guide content, and an unverified organizer is not
warned before a save that will send the event to review; door staff do not see groups; no filter by group in the
guest list; search results for sessions, speakers and FAQ may show an excerpt in the other language; other list
editors (FAQ, gallery, speakers on events without the guide) still re-review on a save with no change.

Round 1 (event guide, offline, search) is live. Round 3 (who's attending, companies, needs and leads) is designed
later. Nothing here should make round 3 harder.

## Why

Round 1 gave every ticket holder a guide built from what organizers already enter. For a conference or a multi-day
programme that is thin: a holder cannot see which stream they are in, a session is a title and a time with no
speakers, and things like the Wi-Fi code, the emergency number or "business casual for the dinner" have nowhere to
go. The owner reviewed a conference companion app that does these well and wants the same for Event 360 events
that need it.

## Goals

- A ticket holder sees their own programme: the sessions for everyone plus those of their groups.
- A session page worth opening: speakers, what to wear, doors time, a note.
- An info section the organizer shapes for the event, with emergency and event-team contacts one tap away.
- Opt-in per event. Events that do not switch it on look and behave exactly as today.
- Works offline and is searchable, like the round-1 guide.

## Not in this round

- Attendees choosing their own track or sessions; personal agendas; reminders; ratings.
- Groups as access control. A group decides what "My programme" shows; it does not hide sessions, restrict
  check-in or gate streams. Every session stays visible in the full programme.
- The crew app (door staff do not see groups yet) and the organizer phone app (entry is in the portal).
- The public website (`apps/site`): it keeps showing the schedule as today.
- Who's attending, companies, needs and leads (round 3).

## Must not happen

- Holder-only information (Wi-Fi codes, staff phone numbers, any card not marked public) reaching anyone without a
  usable ticket for the event: not in the public event response, not in search on the public event page, not left
  on the phone after sign-out.
- A day-of correction (changing the Wi-Fi code, moving one person to another group) sending a published event back
  to review and taking it off sale.
- An event without the conference guide switched on changing in any way, in the app or in the API responses
  existing app versions read.
- Losing a session's live channel, or a session's speakers, because the organizer edited the line-up.
- Any change to buying, tickets, QR codes or check-in.

## Decisions made with the owner

- Round 2 scope: groups/tracks per ticket holder, a richer info section, fuller session pages; opt-in per event.
- Groups come from the ticket type (option 1), and the organizer can move individual people.
- Re-review on conference-guide events: for an unverified organizer, changes to a session's what-to-wear, doors
  time, note, type label and groups, and to day introductions, never send a published event back to review.
  Changing a session's title, times, description, location or speakers, or adding or removing a session, still
  does, as today.

Calls made by the designer, for the owner to correct:
- A ticket (and so a person) can be in several groups, so "Day 1 stream" and "Day 2 route" both work.
- The info section is built from cards the organizer writes (with ready-made starters), not from fixed fields.
- Cards are for ticket holders only unless marked public.
- Entry is in the portal only.
- Holder-only cards and group membership can be edited on a published event without re-review; public content
  (session titles, times and speakers, public cards, groups) follows the re-review rule; day introductions and the
  small session details do not (owner's decision below).
- A ticket that is transferred goes back to its ticket type's groups (an individual move does not follow it).
- The event-team card is always for ticket holders only; the emergency card may be made public.
- Someone holding several tickets for the event (bought for colleagues) sees the union of those tickets' groups in
  My programme; each ticket row shows its own groups.
- Switching the guide off keeps everything entered; switching it on with public guide content re-reviews for an
  unverified organizer (that content was never public before).
- The session extras (type, what to wear, doors, note, groups, speakers) and day introductions are entered and
  shown only while the switch is on.
- Round 1's "Good to know" (practical info and FAQ) stays, below the new Info section, which sits after Venue.

## Approaches considered

1. **Groups as their own records, linked to ticket types, tickets and sessions (chosen).** A small set of new
   tables; "my groups" is computed on the server and sent with the ticket, so it is saved offline with it. Handles
   several groupings at once and individual moves.
2. **One "track" text field on the ticket type and on the session.** Almost no schema, but one track per person,
   no individual moves, and renaming a track means editing every session. Rejected: the reviewed app already needs
   two groupings (stream and route).
3. **Fixed info fields on the event (Wi-Fi, emergency, arrival, hotel…).** Simple to enter, but every event needs
   a different set and each new idea is a schema change. Rejected in favour of cards with starters.

## What gets built

### Data (additive migration, `apps/api`)

- `Event.conferenceGuide` (boolean, default false).
- `EventGroup`: `id, eventId, name, nameMy, color (optional, from the existing ticket-type palette), sortOrder`.
- Ticket type ↔ group links; session ↔ group links (a session with none is for everyone); ticket ↔ group links
  plus `Ticket.groupsOverridden` (false = the ticket follows its type's groups; true = it uses its own links, which
  may be none).
- `EventSession` gains, all optional: `kind`/`kindMy` (free label, e.g. "Keynote", max 40), `dressCode`/
  `dressCodeMy`, `doorsAt`, `note`/`noteMy`.
- Session ↔ performer links with an order. Performers keep their ids across edits (today the line-up is deleted
  and recreated on every save; it becomes matched by id, like sessions already are).
- `EventDayNote`: `eventId, day (the date in Yangon time), title, titleMy, body, bodyMy`; one per day.
- `EventInfoCard`: `id, eventId, kind (CARD | EMERGENCY | CONTACT), icon (one of a fixed set of names), title,
  titleMy, body, bodyMy, phones (list of { label, labelMy, number }, at most 6), isPublic, sortOrder`. At most 20
  cards per event; at most one EMERGENCY and one CONTACT card.

Deleting a group removes its links. A session that loses its last group becomes "for everyone" (groups are not
access control, so nothing is exposed).

### Server

- Public event detail (`GET /v1/events/:idOrSlug`): `conferenceGuide`; and only when it is true: `groups`
  (`id, name, nameMy, color`), per session `kind, kindMy, dressCode, dressCodeMy, doorsAt, note, noteMy, groupIds,
  performerIds`, per performer `id`, `dayNotes`, and `infoCards` where `isPublic`. With the switch off see "Saves" below; existing fields are unchanged.
- `GET /v1/me/tickets`: each ticket gains `groups: [{ id, name, nameMy, color }]` — its effective groups, empty
  when the event has the guide off.
- `GET /v1/me/events/:eventId/info` — same access rule as the round-1 announcements endpoint (unknown event 404;
  no VALID or CHECKED_IN ticket 403): all of the event's info cards, public or not, in order.
- Organizer (owners and managers; `apps/api` events module, same guards as the other event editors):
  - switch the conference guide on or off;
  - replace groups (matched by id) together with each group's ticket types;
  - sessions and line-up editors accept the new fields, group ids and performer ids;
  - replace day notes; replace info cards;
  - attendees list returns each ticket's groups and whether they were set by hand; set one ticket's groups, or
    reset it to follow its ticket type.
- Re-review (unverified organizer, published event): triggered only when public content actually changes — for the
  info cards that means a public card added, edited, removed or reordered, or a card switched between public and
  holder-only; for groups, a name or colour change. Ticket-type links, individual moves and holder-only cards
  never change the event's status. The sessions editor follows the owner's decision above (it compares what changed); the line-up
  editor keeps its current rule.
- Saves: in the sessions editor a missing `groupIds`/`performerIds` means keep, an empty list means clear, an id
  that is not on this event is a 400. The line-up editor gains item ids; removing a speaker removes their session
  links (the portal warns first).
- With the switch off: the event response adds only `conferenceGuide: false` (no other new key); tickets always
  carry `groups: []`; the info endpoint returns an empty list.
- Day introductions must fall within the event's dates (Yangon time). The Programme screen's day tabs are the days
  that have sessions plus any day with an introduction.
- Changing a person's groups is for owners and managers; the guest list stays readable by everyone who can read it
  today.
- When the info endpoint answers 403 (ticket refunded or transferred away) the event is saved without holder
  cards, as round 1 does for announcements.
- A transfer clears `groupsOverridden` and the ticket's own links.

### Portal (`apps/web`, event page)

A "Conference guide" section with the switch. When on:
- **Groups**: name (both languages), colour, and which ticket types belong to it.
- **Programme**: the existing sessions editor gains type, groups ("Everyone" or a selection), speakers (picked
  from the line-up), what to wear, doors time, note. A short introduction per day.
- **Info**: card list with add-from-starter (Wi-Fi, Arrival and transfers, Hotel and venues, What to wear, About
  the event), icon, text in both languages, "visible to everyone" tick; the emergency card and the event-team card
  with phone numbers.
- **Guest list**: a groups column and a control to change one person's groups or reset them.
English and Myanmar, as the rest of the portal.

### App (`mobile/packages/core`, `mobile/apps/user_app`)

Only for events with the conference guide on; the round-1 guide's section list gains or replaces sections:

- **Your tickets**: each ticket row shows its groups as small coloured labels; the ticket screen shows them too.
- **My programme** replaces "Now and next": the same now/next logic over the sessions for everyone plus the
  sessions of any of the holder's groups (the union over their usable tickets for the event). A holder with no
  groups sees the everyone-sessions and a link to the full programme.
- **Programme screen** (replaces "Full schedule"): day tabs; the day's introduction on top; a "My programme / All
  sessions" switch, opening on My programme; each row shows time, type label, title, location, group labels.
- **Session page**: type, title, time, doors time, location, groups, what to wear, note, description, speakers
  (photo, name, role; tap opens the performer sheet), Watch when live. The performer sheet lists that person's
  sessions.
- **Info**: emergency and event-team buttons on top (each opens its card; phone numbers dial on tap, selectable
  text on the web preview), then the cards as a two-column grid; tap opens the card. Shown in the guide to
  holders (all cards) and on the public event page (public cards only).
- **Search** also covers session type, note and what-to-wear, day introductions, group names and info cards
  (holder-only cards only inside the guide).
- **Offline**: all of it is part of the saved event (the holder's cards are saved and removed with it, under the
  round-1 rules); groups on tickets are saved with the tickets.
- The public event page of a conference-guide event shows the richer session rows, speakers per session and the
  public cards; nothing personal.
- Strings in English and Myanmar on the wording review sheet; new screens join the 2× text sweep; one gold button
  per screen.

## Testing

- API e2e: switch off → responses identical to today; groups by ticket type; individual move and reset; transfer
  resets; several tickets with different groups; deleting a group; info endpoint access (holder, no ticket 403,
  refunded-only 403, signed out 401) and that holder-only cards never appear in the public response; performer ids
  stable across line-up edits and session links kept; live channel kept; re-review triggered by public edits and
  not by membership or holder-only card edits; limits (20 cards, 6 phones, one emergency, one contact).
- Unit: my-programme selection (no groups, several groups, sessions for everyone, overlapping); search over the
  new fields in both languages; day grouping in Yangon time.
- Widget: guide with the switch off is unchanged (round-1 tests pass untouched); group labels on tickets; My
  programme vs All sessions; session page with and without each optional field; info grid, emergency and contact;
  public page shows only public cards; offline from the saved copy; sign-out removes holder cards; 2× sweep in
  both languages.
- Portal: typecheck and build; editors exercised in the run-through.
- Run-through on a local copy with screenshots in English and Myanmar, using a sample conference with two
  groupings.

## Left to the builder

Table and column names, endpoint shapes for the organizer editors, the icon set, starter card texts, widget and
provider structure, exact Myanmar wording, how the portal lays out the session editor's extra fields.
