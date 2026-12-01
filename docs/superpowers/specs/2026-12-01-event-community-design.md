# Event community — design (round 3 of 3)

Date: 2026-12-01. Status: approved and built.

Changes during the build:
- **Told before buying is checked, not assumed.** A person is listed by default only when the app that took the
  order showed the notice on the confirming screen and said so with the order. Buyers on an older app version are
  never listed by default; they get the invitation.
- **Switching community back on always starts as opt-in.** Listed-by-default returns only when the organizer
  chooses it again through the warning; people who were only listed by default are hidden when it is switched away.
- **Organizers can remove only someone who is visible on the list now, or the author of a live post.** A removed
  person shows to staff as a name with Restore and nothing else. (An organizer cannot block someone in advance.)
- **Daily limits against harvesting and spam**, per person per event: 300 views of other people's pages (attendees
  and staff alike), 20 new posts. Each staff view of a person's contact details and each moderation action is
  logged. Limits per minute are counted per person, so a venue's shared Wi-Fi does not exhaust them.
- **Photos have hidden data removed on upload** (location, device details); only what is needed to display the
  picture is kept. Photos are also reduced in size before upload.
- **Names**: a stored name that looks like a phone number is never shown to other attendees, including names saved
  before this feature; staff invitations refuse such names too.
- **Reported posts are kept for moderation** when their author deletes them or deletes their profile. Owners and
  managers get an in-app notice on a post's first report (no SMS).
- **An admin can reset a display name** (the person is then on no list until they set a new one).
- **Nothing about other people is kept on the phone**, and everything the app holds in memory about them is tied
  to the signed-in account, so a second account on the same phone cannot read it.
- Contact details: links must be http(s) without embedded credentials; phone numbers may be typed in Myanmar digits.
- Two database indexes were added for ticket lookups (needed for large events).
- Run-through on a local copy only.

Known and left for later: no automatic hiding of a post after several reports (owner's decision); the admin
review page does not show community settings; "where you are listed" on My profile names at most 8 events; stored
photo files orphaned by a crash are not swept; the per-person daily limits are fixed numbers, not settings;
organizers are not shown a staff badge; picking a profile photo on a real phone and the offline messages were
tested by automated tests only.

Rounds 1 (event guide) and 2 (conference guide) are live. This round adds the community side of an event: who's
attending, a company directory, and needs and leads.

## Why

Everything a ticket holder sees in an event today comes from the organizer. At a conference or trade event the
other attendees and the companies present are half the reason to come. The owner reviewed a companion app that
shows who is attending, lists the companies, and lets members post what they need and what they can offer, and
wants the same for Event 360 events that need it.

This is the first time one attendee sees anything about another, and the first time attendees write content. The
platform today knows only a display name and a phone number per person.

## Goals

- A ticket holder can see who else is attending — among those who are listed — and how to reach them.
- A person controls what others see about them, per event, and can leave the list at once.
- An organizer can publish the companies at their event.
- Attendees can post what they are looking for and what they can offer.
- Opt-in per event. Events that do not switch it on are unchanged.

## Not in this round

- Messaging inside the app, meeting scheduling, connection requests, "who viewed my profile".
- Organizers adding or uploading people to the attendee list.
- Attendee lists or posts visible to the public or to people without a ticket.
- Photos or attachments on posts; comments or replies on posts.
- The crew app and the organizer phone app (organizer tools are in the portal).

## Must not happen

- A person's phone number, or anything else they did not choose to show, reaching another attendee. The account's
  phone number is never part of a profile; a contact phone is a separate field the person types themselves.
- A person listed on an event's attendee list without either having joined it themselves, or having been told
  before they got their ticket that the event lists attendees by default.
- The attendee list, a profile's contact details or a post reaching anyone without a usable (VALID or CHECKED_IN)
  ticket for that event — not through the public event response, search, a share link, or a copy left on a phone
  after sign-out. Organizer staff of the event and platform admins can see them for moderation.
- Someone staying visible after they left the list, were removed, lost their ticket (refund, void, transfer), or
  deleted their profile. Their posts go with them.
- An organizer exporting or downloading the attendee list's contact details in bulk.
- An event with the community features off changing in any way.

## Decisions made with the owner

- Scope: who's attending, companies, needs and leads; opt-in per event.
- Attendee list: each person opts in (default). The organizer may instead set an event to **list attendees by
  default, with an opt-out**.
- Contact: each person chooses which contact details to share; others use them outside the app. No in-app chat.

Calls made by the designer, for the owner to correct:

*Listed-by-default safeguards*
- By default only the person's **display name** is shown. Company, job title, photo, the short line and every
  contact detail appear only when the person has added them to their profile and chosen to show them.
- The event page and the checkout / registration step say, before the person gets a ticket: "This event lists
  attendees by name to other attendees. You can hide yourself at any time." The same line is in the confirmation.
- Only tickets issued **after** the setting was switched on are listed automatically. People who already held a
  ticket get the ordinary invitation to join instead (they were never told).
- A person with no display name is not listed (the phone number is never used as a name).
- Hiding oneself is one tap from the list, the guide and the profile screen, and is remembered for that event.
- Switching an event between the two modes on a published event goes to review for an unverified organizer.

*Everything else*
- One profile per account (filled in once), a separate show/hide choice per event.
- Tickets bought for other people: the list is per person (account), not per ticket. Whoever holds the ticket in
  their account is the one who can be listed.
- The company list is public or holders-only, chosen per event by the organizer.
- Posts need the author to be on the attendee list, show the author's listed name, are visible to ticket holders
  at once, can be deleted by the author, reported by anyone who can see them, and removed by the organizer or an
  admin. Posting closes when the event ends; posts stay readable for 7 days after, like the guide.
- Limits: profile line 160 characters; a post 280 characters; 5 open posts per person per event; 3 contact
  details per profile; 200 companies per event.
- A profile photo is an image the person uploads (same size limits and checks as organizer images; private —
  see below). The organizer
  can remove a person from their event's list; an admin can clear a profile's photo or text.
- Deleting the profile removes it from every event at once.

*Settled after the builder's read*
- Listed by default applies only to tickets a person gets for themselves through checkout or registration in the
  app or web app (waitlist offers included). Someone who receives a ticket by **transfer** or as a **guest
  ticket** never saw the notice, so they are not listed automatically; they get the invitation to join.
- A person with no name when their ticket is issued gets no listing at all (and so the invitation), not a
  listing that appears later.
- People can set and change their **name** in "My profile". It is the account's one name, so organizers see it
  too (guest list, check-in, orders) and it appears in transfer messages. At most 60 characters; a value that
  looks like a phone number is refused.
- **Profile photos are private**: stored apart from the public images, served only to a signed-in person with a
  usable ticket for an event where the owner is listed (and to that event's staff and admins), and the stored
  file is deleted when replaced, cleared or when the profile is deleted. Company logos are ordinary public images.
- Switching an event from listed-by-default back to opt-in hides everyone who was listed by default and never
  confirmed it themselves. The default starts counting from when the switch takes effect (after approval, when a
  review was needed).
- Deleting the profile deletes the person's listings and posts everywhere, except that an organizer's removal is
  remembered (deleting and re-creating a profile does not let a removed person re-join that event).
- An organizer can undo a removal; the person comes back as hidden and may join again themselves.
- The list, people's pages and posts are readable until 7 days after the event ends, and close at once when the
  event is cancelled.
- Search only looks at fields a person shows.
- When a person hides, is removed or loses their ticket, their posts are not shown; they return if the person is
  listed again. "5 open posts" counts posts that are neither deleted nor removed.
- Switching community off hides everything and keeps the data; switching it on again restores it.
- The listed-by-default line is shown on the in-app confirmation screen and in the inbox message, not by SMS.

## Approaches considered

1. **An account profile plus a per-event listing record (chosen).** `Profile` holds what a person may show;
   `EventAttendeeListing` holds, per event and person, whether they are shown and how they got there (joined,
   listed by default, hid themselves, removed by the organizer). The list is always computed from listing + a
   usable ticket, so losing the ticket hides the person with no extra step.
2. **A profile per event.** Simpler to reason about per event, but people re-enter the same details at every
   event and nothing carries over. Rejected.
3. **Derive the list from tickets with a "hidden" flag on the user.** Almost no schema, but it cannot express
   per-event choices, opt-in, or "told before buying". Rejected.

## What gets built

### Data (additive migration, `apps/api`)

- `Event.community` (boolean, default false); `Event.attendeeListMode` (`OPT_IN` default | `DEFAULT_LISTED`);
  `Event.attendeeListDefaultSince` (set when DEFAULT_LISTED is switched on; cleared when switched back);
  `Event.companiesPublic` (boolean, default false); `Event.needsLeads` (boolean, default false).
- `Profile` (one per user): `company, jobTitle, headline (160), photoKey, contacts (list of at most 3
  { kind: EMAIL | PHONE | LINK, value, label? })`, each of company / jobTitle / photo / headline / contacts with
  its own "show" flag. The display name stays on the user.
- `EventAttendeeListing`: `eventId, userId, state (LISTED | HIDDEN | REMOVED), source (JOINED | DEFAULT),
  updatedAt`; unique per event and user. HIDDEN = the person's own choice; REMOVED = by the organizer or an admin
  (the person cannot re-join that event).
- `EventCompany`: `id, eventId, name, nameMy, logoKey, description, descriptionMy, website, label, labelMy,
  groupIds (round-2 groups, optional), sortOrder`.
- `EventPost`: `id, eventId, userId, kind (NEED | OFFER), body (280), createdAt, removedAt, removedById`;
  `EventPostReport`: `postId, userId, reason (optional, 200), createdAt`; unique per post and user.

### Server

- Public event detail: `community`; and when on: `attendeeListMode`, `needsLeads`, `companiesPublic`, and
  `companies` only when `companiesPublic`. Never any person or post.
- Holder endpoints (same access rule as the round-1 announcements endpoint: unknown event 404, no usable ticket
  403), all under `/v1/me/events/:eventId/`:
  - `GET community` — my listing state, counts (people listed, open posts), and the companies when they are
    holders-only.
  - `GET attendees?cursor=&q=` — listed people with a usable ticket, 50 a page, ordered by name; search by name
    and company; each with only the fields they show. Contacts are in `GET attendees/:userId`, not in the list.
  - `PUT listing { listed: boolean }` — join or hide. Joining needs a display name. A REMOVED person gets 403.
  - `GET posts?kind=&cursor=`, `POST posts`, `DELETE posts/:id` (own), `POST posts/:id/report`.
- `GET/PUT /v1/me/profile` (also sets the account's display name), `DELETE /v1/me/profile`; photo upload and
  serving through a private path (see the decisions above), not the public image route.
- Default listing: when a ticket is issued through checkout or registration (paid settle, free registration;
  not guest tickets, not transfers) for an event in DEFAULT_LISTED mode
  after `attendeeListDefaultSince`, and the holder has no listing row for it, one is created as LISTED / DEFAULT.
  An existing row (HIDDEN, REMOVED, LISTED) is never changed by this.
- Rate limits on listing reads and posts; the attendees endpoint is not cached across users.
- Organizer (portal, owners and managers): community switch and the three settings; companies editor; attendee
  list view (as a holder sees it, plus who was listed by default) with **Remove**; posts list with reported-first
  sorting and **Remove**. No export of the list or of contact details.
- Admin: clear a profile's photo or text; see reports across events.
- Re-review (unverified organizer, published event): switching community on, changing the list mode, and public
  company changes follow the existing rule; holders-only company edits and moderation actions never do.
- Notifications: none are sent to other attendees in this round (no "X joined", no "new post").

### Portal (`apps/web`, event page)

A "Community" section: the switch; attendee list mode with a plain-language warning on "listed by default";
needs and leads on/off; companies editor (with public / holders-only); the attendee list and posts moderation
views. English and Myanmar.

### App (`mobile/packages/core`, `mobile/apps/user_app`)

- **Profile**: the account screen gains "My profile" (photo, company, job title, short line, contact details,
  a show/hide tick on each) and "Delete my profile".
- **Guide** (events with community on): a "Community" section after Info with three entries, each only when
  switched on and non-empty: Who's attending (count), Companies, Needs and leads (count).
- **Who's attending**: a card at the top with my own state — "Join the list" (opens what will be shown, with a
  link to edit the profile) or "You are listed · Hide me". Searchable list; a person's page shows what they chose
  to show, with contact details that open mail / dialler / browser.
- **Listed-by-default events**: the notice line on the event page, at checkout and registration, and in the
  guide ("You are listed by name · Hide me").
- **Companies**: list with logo, name and label, filter by label; company page with description and website. On
  the public event page too when the organizer made them public.
- **Needs and leads**: two tabs (Looking for / Offering), newest first, author name and company, tap the author
  to see their page; "Post" (gold) for people on the list — others are invited to join the list first; delete own;
  report.
- **Offline**: companies are saved with the event. The attendee list and posts are **not** saved on the phone
  (other people's details do not belong in an offline copy); offline they show "Connect to see this".
- Search within the event covers companies; it does not cover people or posts.
- Strings in English and Myanmar on the wording review sheet; new screens join the 2× text sweep; one gold button
  per screen.

## Testing

- API e2e: community off → responses unchanged; opt-in join / hide / re-join; default listing only for tickets
  issued after the switch, never overriding HIDDEN or REMOVED, never without a display name; a refund, void or
  transfer hides the person and their posts at once; fields not marked "show" never appear in any response;
  the account phone never appears; contacts only on the person endpoint; no usable ticket → 403 on every holder
  endpoint, signed out → 401; removed person cannot re-join; post limits, delete own, report once, organizer and
  admin remove; posting closed after the end; profile delete removes listings and posts; companies public vs
  holders-only; re-review rules; no person or post in the public event response or its cache.
- Unit / widget: profile editing and show flags; join and hide flows in both modes; the default-listed notice on
  event page and checkout; lists, person page, company page, posts tabs, post / delete / report; offline states;
  nothing of the list or posts in the saved event copy; sign-out leaves nothing behind; community-off guide
  unchanged (earlier tests pass untouched); 2× sweep in both languages.
- Portal: typecheck and build; editors and moderation exercised in the run-through.
- Run-through on a local copy with screenshots in English and Myanmar: one opt-in event and one listed-by-default
  event, several buyers, including one who bought before the default was switched on.

## Left to the builder

Table, column and endpoint names beyond those above, cursor encoding, the label filter UI, widget and provider
structure, exact Myanmar wording, the notice's exact placement at checkout, how the portal lays out moderation.

## For the owner, outside the build

The platform's privacy notice and terms should mention attendee lists, profiles and posts before this is used at
a real event (the legal details are already on the go-live list).
