# Apps Catch-up Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Door staff see a holder's groups on scan and lookup, online and offline; an organizer at the venue sees and
changes groups and moderates the attendee list and posts from the phone; the "post reported" notice opens Posts.

**Architecture:** Two additive server changes (groups in the crew ticket view and manifest; a deep link on one notice).
The organizer app calls the portal's routes; community data is memory-only, keyed on session epoch, org, event.

**Tech Stack:** NestJS + Prisma; Flutter, Riverpod 3, go_router, gen-l10n (en, my).
**Spec:** `docs/superpowers/specs/2026-12-02-apps-catch-up-design.md`

## Global Constraints

- Must not happen (spec, verbatim): The organizer app showing or fetching more about people than the portal does: no
  hidden fields, no account phone, no contact details unless the person shows them, nothing about hidden people, no
  export or bulk fetch; the daily cap on opening profiles and the audit of staff views apply exactly as in the portal.
  Other people's community data kept on the phone: the attendee list, person pages and posts are fetched live and held
  in memory only, and dropped when the signed-in organizer or the selected organization changes. A finance-only member
  being able to change groups, remove or restore anyone, or remove a post (view only, as elsewhere in the app). Door
  staff with an event code seeing anything about a person beyond what they see today plus group names. Any change to
  check-in results, offline scanning or the sync of offline scans. Events without the conference guide or community
  changing in either app.
- Server changes additive only (keys gained, nothing renamed or removed); no migration. Older apps ignore new keys.
- Existing tests change only where an item deliberately changes what they pin (none expected; fixture additions named in
  the report). All suites pass: API tsc, jest, e2e; core, ui, user_app, crew_app, organizer_app.
- Shared label/chip widgets are reused, not restyled: the buyer's group label moves to ui model-free with identical
  rendering and keys; the buyer's `GroupChips` delegates (buyer tests unchanged). Should its rendering change at all,
  copy the minimal widget into the two apps instead and say so.
- New strings in English and Myanmar (the app's `app_en.arb`, `app_my.arb`) and in `docs/i18n/seating-my-review.csv`
  (`where` = `organizer app` | `crew app`); natural Myanmar, no uppercase styling. New screens and sheets join the 2×
  text sweep (390×844, en and my). One gold button per screen or sheet; sheets use navy/outline for secondary actions.
  `flutter analyze` zero warnings; no `dart format` on old files. Web-safe Dart: no int shifts ≥ 31, no `dart:io` in
  shared code without a conditional import. No secrets; local test DB only; no SMS.
- Commit on `claude/relaxed-dirac-qj6kax`, `git add` of the task's own paths only, never push; no model names anywhere
  but the footer, which closes every commit exactly as:
  `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`

## Review Focus

- Community data of another session or org on screen or on disk. Pin: Task 4 `community data is memory-only…`.
- Person pages fetched by a list, retry or scroll (daily view + audit each). Pin: Task 4 `one person call per open`.
- Offline scanning broken by an old saved manifest, or offline results changed. Pin: Task 2 `old saved manifest`.
- Finance or event-code devices getting more. Pins: Task 3 `finance sees…`, Task 4 `tab only…`, Task 1 `event-code…`.
- The notice opening another org's event, or Posts without community. Pin: Task 4 `notice opens Posts in its org`.

### Task 1: API — groups for door staff; post-reported link
**Files:** `apps/api/src/modules/{checkin/checkin,notifications/notify}.service.ts`; test
`test/apps-catch-up.e2e-spec.ts`.
**Interfaces — Produces:**
- `ticketView(t, groups: GroupDto[])` gains `groups: { id, name, nameMy, color }[]` (`GroupDto`, `effectiveGroups` from
  `../events/conference-groups`): scan, sync, manual check-in, undo, `GET /v1/crew/events/:eventId/search`. Private
  `groupsFor(eventId, tickets)`: guide off → `[]`, no query; on → one batch.
- `GET /v1/crew/events/:eventId/manifest` gains `groups: GroupDto[]` (the event's, in order; `[]` with the guide off)
  and per ticket `groupIds: string[]` (effective). Same for every crew token.
- `postReported` link → `/event/${e.id}?org=${e.organizationId}&tab=community&view=posts`; all else as today.
- [ ] **Step 1:** Tests (fail first): `door staff see groups on scan, lookup and manifest` (by type, two in order; moved
  by hand; moved to none → `[]`; manual check-in, undo, sync the same); `guide off: groups empty, nothing else changes`
  (key sets = today's plus `groups` / `groupIds`); `event-code token gets group names and nothing more` (exact key sets;
  same as a member's); `post reported links to the event's posts` (exact link; an approval notice still `/event/<id>`).
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`, e2e. Commit `api: groups for door staff`.

### Task 2: Core, ui and door-staff app — group labels
**Files:** `mobile/packages/core/lib/src/{crew,models}.dart`, `ui/lib/{event360_ui,src/group_labels}.dart` (new),
`user_app/lib/widgets/group_chips.dart` (delegates),
`crew_app/lib/{app/checkin_controller,widgets/result_card,screens/lookup_screen}.dart`. Tests: core `crew_groups_test`,
ui `group_labels_test`, crew `groups_test`; `crew_test.dart` gains only `FakeCrewApi.withGroups` and sweep entries.
**Interfaces — Consumes** Task 1 shapes. **Produces:**
- ui: `typedef GroupLabel = ({String id, String text, String? color})`; `groupColor` (moved); `GroupLabels({Key? key,
  required List<GroupLabel> labels, Color? textColor})`: the buyer's chip exactly, keys `groupChip-<id>`.
- core: `extension EventGroupLabel on EventGroup { GroupLabel label(String lang) }` (`pickLang(lang, name, nameMy)`);
  `CrewTicket.groups`, `ManifestTicket.groupIds`, `CrewManifest.groups` (each missing → `[]`; `toJson` writes them);
  `CrewManifest.groupsOf(ManifestTicket) → List<EventGroup>` (manifest order, unknown ids skipped).
- Crew: `_ticketFromManifest` sets `groups`; labels under the ticket line of the result card (`textColor: ink`) and
  under the details of lookup rows, in the app language. No groups → renders as today.
- [ ] **Step 1:** Tests (fail first): core `a manifest without groups keys loads with none`, `round trip keeps groups
  and groupIds`, `groupsOf skips unknown ids`; ui `GroupLabels matches GroupChips` (sizes, colours, keys); crew `scan
  result shows the holder's groups` (en, my), `lookup rows show groups`, `offline scan shows groups from the saved
  manifest`, `old saved manifest still loads and scans offline` (prefs `crew_manifest_<eventId>` in today's format →
  ACCEPTED offline, queued, no chips; chips after a manifest refresh), `no groups: card and rows unchanged`; sweep
  entries.
- [ ] **Step 2–4:** Implement; analyze; test core, ui, user_app, crew_app. Commit `crew app: group labels`.

### Task 3: Core and organizer app — Guests tab groups
**Files:** `core/lib/src/{org,api}.dart`, `ui/lib/{event360_ui,src/select_chip}.dart` (new),
`user_app/lib/widgets/select_chip.dart` (re-export),
`organizer_app/lib/{app/providers,screens/event_screen,screens/event/guests_tab,screens/event/group_picker}.dart`, arb,
CSV. Tests `guest_groups_test`, core `org_groups_test`; FakeApi gains the four methods (guide, community off).
**Interfaces — Consumes** Task 2 (`GroupLabels`, `EventGroup.label`). **Produces:**
- core: `Attendee.groups` (missing → `[]`), `.groupsOverridden` (missing → false); `OrgEventDetail { bool
  conferenceGuide, community, needsLeads, companiesPublic; List<EventGroup> groups; String attendeeListMode }` from `GET
  /v1/organizations/:orgId/events/:id` (missing → false, `[]`, `'OPT_IN'`); `TicketGroups { String ticketId;
  List<EventGroup> groups; bool groupsOverridden }`. ui: `selectChip`, `selectFilterChip` moved verbatim.
- Api: `orgEventDetail(orgId, eventId)`; `attendeesInGroup(orgId, eventId, groupId)` (`attendees?group=`);
  `setTicketGroups(orgId, eventId, ticketId, List<String> groupIds)` (`PUT …/tickets/:ticketId/groups`, `{groupIds}`),
  `resetTicketGroups(orgId, eventId, ticketId)` (`DELETE`) → `TicketGroups`.
- `orgEventDetailProvider = FutureProvider.family<OrgEventDetail, EventKey>`; `groupAttendeesProvider =
  FutureProvider.autoDispose.family<List<Attendee>, ({EventKey k, String groupId})>` (`retry` null).
  `EventScreen._controllerFor` compares id lists. Detail loading or failed → both off.
- Guests tab, guide on only: labels on rows and in the sheet, with a "Set by hand" mark when overridden; a filter row
  (All + each group, `selectChip`) loading the server's list, header counts following it. `groupsEditable = canEdit &&
  guide on && status in DRAFT, SUBMITTED, REJECTED, PUBLISHED` (the server's editable set): "Change groups" (outline)
  opens `GroupPickerSheet` (ticks, gold Save); "Reset to ticket type" (outline, overridden only, no confirm). Then the
  answer shows and both providers are invalidated; 409 → `groupsNotEditable`, else `errorText`.
- [ ] **Step 1:** Tests (fail first): `guide off: no labels, filter or group controls`; `labels on rows and in the
  sheet, set by hand marked`; `filter uses the server` (id sent; All restores; counts follow); `change groups: ticks,
  Save, labels update`; `reset to ticket type`; `finance sees labels only` (filter yes, no change or reset); `ended or
  cancelled event: no change controls`; `a refused change says so in plain words` (en, my); sweep entries.
- [ ] **Step 2–4:** Implement; analyze; test core, ui, user_app, organizer_app. Commit `organizer app: guest groups`.

### Task 4: Core and organizer app — Community tab and the inbox link
**Files:** `core/lib/{event360_core,src/api,src/org_community}.dart`,
`organizer_app/lib/{main,app/{providers,errors,router,community_providers}}.dart`,
`organizer_app/lib/screens/{event_screen,inbox_screen,event/community_tab,event/person_sheet}.dart`, arb, CSV. Tests
`community_tab_test`, core `org_community_test`; FakeApi: staff methods, an `o2` notice.
**Interfaces — Consumes** Task 1 link, Task 3 `orgEventDetailProvider`, `selectChip`. **Produces:**
- core (not the buyer's `CommunityPerson` / `CommunityPost`): `StaffPerson { userId, name, company?, jobTitle?,
  headline?, photoUrl?, listedByDefault, state 'LISTED'|'REMOVED', source, visible, removedAt?, contacts }` (contacts
  only from the one-person call); `StaffPostAuthor` (the person fields + `state`; `canOpen => state == 'LISTED' &&
  name.isNotEmpty`); `StaffPost { id, kind, body, createdAt, author, removedAt?, deletedByAuthor, reportCount }`
  (reasons not parsed) with `isLive`; `StaffListing { userId, state, source }`.
- Api on `…/events/$eventId/community`: `staffPeople(…, {q, cursor}) → CommunityPage<StaffPerson>`; `staffPerson(…,
  userId)`; `staffRemovePerson` / `staffRestorePerson(…, userId) → StaffListing` (`POST …/remove`, `…/restore`);
  `staffPosts(…, {cursor}) → CommunityPage<StaffPost>`; `staffRemovePost(…, postId) → StaffPost`; `staffPhoto(path) →
  Uint8List` (only that route's `…/attendees/<uuid>/photo?v=` paths).
- `sessionEpochProvider` (int, +1 in `SessionNotifier._dropCachedData`); `typedef CommunityKey = ({int epoch, String
  orgId, String eventId})`; auto-dispose families on it: `staffPeopleProvider` (Notifier: `search`, `loadMore`,
  `refresh`, `markRemoved`, `dropRestored`; an empty page with a cursor fetches on, up to 5 in a row, then "Load more"),
  `staffPostsProvider` (`loadMore`, `refresh`, `replace`), `staffPersonProvider`, `staffPhotoProvider` (both `retry`
  null: a retry spends a daily view). `communityGuardProvider` (read in `main.dart`) invalidates all four when the epoch
  or the current org id changes. Nothing goes to disk.
- Tab `community` after `guests` when `detail.community && org.canEdit` (finance: no tab; its routes answer 403).
  `CommunityTab({k, detail, initialView})`: read-only settings + "changed in the portal"; People / Posts switch. People:
  server search (350 ms); rows with name, shown company/title, "listed by default" mark; removed rows bare with Restore
  (no confirm; the row leaves). `StaffPersonSheet`: what the person shows, photo, contacts; outline Remove (confirm) or
  Restore. Posts in server order: kind, body, author (sheet only if `canOpen`), report count, deleted/removed marks,
  Remove (live only; confirm).
- `communityErrorText(t, e)`: 404 → `communityGone` + list refresh; `VIEW_LIMIT` → `reasonViewLimit`; 429 without code →
  `tooManyRequests`; `COMMUNITY_OFF` / `_CLOSED` → `reasonCommunityOff` / `…Closed`; else `errorText`.
  `/event/:id?org=&tab=&view=` → `EventScreen({eventId, orgId?, initialTab?, communityView?})`: a member's org is
  selected first (spinner meanwhile), else `notAvailable`; Posts only if the tab exists, else Overview.
- [ ] **Step 1:** Tests (fail first): `tab only for community-on events, owners and managers`; `settings read-only`;
  `People pages on the cursor; an empty page with a cursor keeps paging`; `search goes to the server`; `one person call
  per open` (list and scroll open none; contacts only in the sheet; a 500 → one call); `remove asks first, then a bare
  row with Restore`; `restore needs no confirmation`; `each refusal in plain words` (404 + refresh, VIEW_LIMIT, 429,
  off, closed; en, my); `Posts: marks, report count, remove asks first`; `author opens the sheet only when listed`;
  `notice opens Posts in its org` (o1 selected, o2 event); `community data is memory-only and dropped` (prefs keys
  unchanged but `org_selected`; after sign-out, expiry, org switch old names never show, even reloading); sweep entries.
- [ ] **Step 2–4:** Implement; analyze; test core and organizer_app. Commit `organizer app: community moderation`.

### Task 5: Run-through on a local copy
- [ ] **Step 1–2:** Local API (test DB), `apps/api/scripts/sample-conference.ts` and `sample-community.ts` (guide-on,
  community-on, plain events; crew code; owner, manager, finance). Both apps' web builds, Playwright 390×844, en and my:
  scans with groups online and offline, lookup; guests labels, filter, picker; Community, People, sheet, confirm, Posts;
  notice; finance; plain event.
- [ ] **Step 3:** Screenshots to `docs/design/apps-catch-up/` (`NN-name-en.png`, `-my.png`); commit `docs(design): apps
  catch-up run-through` (never push); list problems found.
