# Door-staff and organizer apps catch up — design

Date: 2026-12-02. Status: approved and built.

Changes during the build:
- **Finance-only members do not get the Community tab** (the design said view-only): moderation on the server is
  for owners and managers only, as in the portal. On the Guests tab they see labels and can filter.
- **The "post reported" notice** now reads "Open Community to review it." and carries where to open; a notice for
  another organization opens a fresh screen in that organization.
- **An open profile, confirmation or sheet closes itself when the selected organization changes**, even when
  another screen is on top of it (found in the final review).
- **Door-staff result card:** the result and the holder's name stay visible at large text and the rest scrolls;
  on "already checked in" the when / gate / who details come first; group labels on the coloured card are solid
  white so they stay readable. At about double text size the seat scrolls with the details.
- **Guests tab:** the event's groups are refreshed on pull-down and after a refusal; a filter on a deleted group
  falls back to All; Save is disabled until something changes; group changes are hidden on ended events.
- **Community lists keep their place** after removing or restoring someone (no jump back to the top).
- Bad group data from the server or a saved list is skipped and never breaks a scan.
- Run-through on a local copy only.

Known and left for later: syncing queued offline scans after reconnecting and the daily cap on opening profiles
were not exercised by hand (automated tests only); scanning with a real camera was not exercised (QR text was
typed in); restoring a person returns them as hidden, so their row leaves the list; a small indent difference on
the "Set by hand" mark; the Myanmar top bar clips slightly at very large text in the door-staff app.

The conference guide and the event community are live, entered and moderated in the portal. The two phone apps
used at the venue know nothing about them. This pass brings them up to date.

## Goals

- Door staff see a ticket holder's groups when they scan or look someone up, online and offline.
- An organizer at the venue can, from the phone: see and change a person's groups, see who is on the attendee
  list, remove or restore a person, and remove a post — and gets taken there by the "post reported" notice.

## Not in this pass

- Any settings or content editing in the organizer app (community and guide switches, list mode, companies,
  groups, sessions, info cards stay in the portal). So no review warning is needed in the app.
- Filtering, counting or restricting check-in by group at the door.
- Anything in the buyer app.

## Must not happen

- The organizer app showing or fetching more about people than the portal does: no hidden fields, no account
  phone, no contact details unless the person shows them, nothing about hidden people, no export or bulk fetch;
  the daily cap on opening profiles and the audit of staff views apply exactly as in the portal.
- Other people's community data kept on the phone: the attendee list, person pages and posts are fetched live and
  held in memory only, and dropped when the signed-in organizer or the selected organization changes.
- A finance-only member being able to change groups, remove or restore anyone, or remove a post (view only, as
  elsewhere in the app).
- Door staff with an event code seeing anything about a person beyond what they see today plus group names.
- Any change to check-in results, offline scanning or the sync of offline scans.
- Events without the conference guide or community changing in either app.

## Decisions made with the owner

- Organizer app scope: moderation and groups only (option 1). Settings and content stay in the portal.

Calls made by the designer, for the owner to correct:
- Door staff see groups as labels only.
- The organizer app shows the current community settings read-only (on/off, list mode, needs and leads,
  companies public or not) at the top of the Community tab, with a line saying they are changed in the portal.
- Remove asks for confirmation; Restore does not. Removing a post asks for confirmation.
- The Community tab appears only when the event has community switched on; the group column, filter and control
  on the Guests tab appear only when the conference guide is on.

## Approaches considered

1. **Reuse the staff endpoints the portal uses (chosen).** The organizer app calls the same community staff routes
   and per-ticket group routes; the server needs only two small additions (groups for door staff, and a deep-link
   target on the notice). Limits, audit and privacy rules are already enforced there.
2. **New app-specific endpoints.** Would let the app fetch everything in one call, but duplicates privacy rules in
   a second place. Rejected.

## What gets built

### Server (`apps/api`, additive)

- Door staff: the scan result, manual lookup result and the offline manifest gain each ticket's effective groups
  (`groups: [{ id, name, nameMy, color }]`; in the manifest as group ids per ticket plus the event's group list
  once). Empty for events with the guide off. Nothing else in those responses changes; older crew app versions
  ignore the new keys.
- The `org_post_reported` notification carries what the app needs to open the right place (event id and the
  posts view); existing notifications are unchanged.
- No other server change: the organizer attendees list already returns groups and accepts `group=`; per-ticket
  group set/reset, the community staff list, person, remove, restore and posts routes exist.

### Door-staff app (`mobile/apps/crew_app`, `mobile/packages/core`)

- Scan result card and manual lookup rows show the holder's groups as coloured labels (the buyer app's label
  style), in English or Myanmar.
- The offline manifest stores the groups; an offline scan shows them from it. Manifests saved by the current
  version still load (no groups shown until the next refresh).

### Organizer app (`mobile/apps/organizer_app`, `mobile/packages/core`)

- **Guests tab** (guide-on events): group labels on each row and in the guest sheet; a group filter chip row
  (All + each group) using the server filter; in the guest sheet, for owners and managers, "Change groups"
  (tick list, Save) and "Reset to ticket type", with the "Set by hand" mark. Finance sees labels only.
- **Community tab** (community-on events), with two views switched at the top, People and Posts:
  - settings summary (read-only) on top;
  - People: the staff attendee list, paged on the server's cursor (an empty page with a cursor keeps paging),
    search by name through the server; rows show name, shown company/title, "listed by default" mark, state;
    tap opens the person sheet (what the person shows; contacts only there) with **Remove** (confirm) for a
    listed person; a removed person is a bare row with **Restore**;
  - Posts: reported first, with kind, body, author name, report count, "deleted by the author" and "removed"
    marks; **Remove** (confirm) on a live post; tap the author opens their sheet when they are visible.
  - Server refusals shown in the app's language: not found / no longer removable (neutral message + refresh),
    the daily view limit, too many requests, community off or closed.
- **Inbox**: tapping a "post reported" notice opens that event's Community tab on Posts.
- Strings in English and Myanmar on the wording review sheet; new screens join the 2× text sweep; one gold button
  per screen; sheets use navy/outline for secondary actions.

## Testing

- API e2e: groups on scan, lookup and manifest for guide-on events (type groups, individually moved, several
  groups), empty for guide-off; an event-code crew token gets group names and nothing more; existing check-in
  tests pass unchanged; the notification's link fields.
- Crew app: widget and unit tests — labels on scan and lookup; offline scan from a saved manifest with groups; an
  old saved manifest still loads; existing tests unchanged.
- Organizer app: widget tests with the fake API — guests labels, filter, change and reset, finance view-only;
  Community tab hidden when off; People paging incl. an empty page with a cursor, search, person sheet, remove and
  restore incl. each refusal; Posts list, remove; inbox notice opens Posts; nothing of the community lists is
  written to disk and all of it is dropped on sign-out and on switching organization; 2× sweep in both languages.
- Run-through on a local copy with screenshots in English and Myanmar.

## Left to the builder

Widget and provider structure, exact Myanmar wording, how the filter chips scroll, cursor handling details.
