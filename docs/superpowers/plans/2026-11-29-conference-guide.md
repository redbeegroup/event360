# Conference Guide (round 2 of 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Opt-in per event: groups per ticket holder, My programme, Programme and session pages with speakers, an Info
section with emergency and team contacts, offline and searchable. Events with the switch off stay exactly as today.

**Architecture:** Additive migration; gated read additions; organizer editors whose re-review compares what changed; a
portal section; core models and pure helpers; buyer-app sections in the round-1 section list, Programme, session page.

**Tech Stack:** NestJS + Prisma; Next.js; Flutter, Riverpod 3, go_router, gen-l10n (en, my).
**Spec:** `docs/superpowers/specs/2026-11-29-conference-guide-design.md`

## Global Constraints

- Must not happen (spec, verbatim): Holder-only information (Wi-Fi codes, staff phone numbers, any card not marked
  public) reaching anyone without a usable ticket for the event: not in the public event response, not in search on
  the public event page, not left on the phone after sign-out. A day-of correction (changing the Wi-Fi code, moving one
  person to another group) sending a published event back to review and taking it off sale. An event without the
  conference guide switched on changing in any way, in the app or in the API responses existing app versions read.
  Losing a session's live channel, or a session's speakers, because the organizer edited the line-up. Any change to
  buying, tickets, QR codes or check-in.
- Migration `apps/api/prisma/migrations/20261130010000_conference_guide/`: additive only (new tables and enum, nullable
  or defaulted columns; no drop, rename or type change); hand-written SQL, then `npx prisma generate`.
- Switch off: the event response adds only `conferenceGuide: false` (no other new key; organizer and admin responses
  too); tickets always carry `groups: []`; the info endpoint returns an empty list; attendee rows keep today's keys;
  guide editors answer 409; the buyer app is unchanged (round-1 tests pass untouched).
- Limits: 20 cards per event, 6 phones per card, one EMERGENCY, one CONTACT (never public), session kind label max 40,
  20 groups; over a limit → 400, nothing saved. Groups are labels, never access control. Yangon time = fixed +6:30.
- Every new string in English and Myanmar (`app_en.arb`, `app_my.arb`, portal `lib/i18n.ts` `en` and `my`) and in
  `docs/i18n/seating-my-review.csv` (`where` = `user app` | `portal`); natural Myanmar, no uppercase styling. One gold
  button per screen or sheet; new screens and sheets join the 2.0× sweep (en, my, 390×844).
- `flutter analyze` zero warnings; all existing tests pass unchanged (core, ui, user_app, crew_app, organizer_app; API
  `npx tsc --noEmit && npx jest`); `apps/web` `npm run typecheck && npm run build`. Nothing changes under
  `mobile/apps/{organizer_app,crew_app}`, `apps/site`; core changes additive. No SMS, push or inbox from guide edits.
  Local test DB only; no accounts on real environments; no secrets.
- No `dart format` on existing files. Commit on branch `claude/relaxed-dirac-qj6kax`, never push. Footer on every
  commit, exactly: `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`; no model names anywhere else.

## Review Focus

- Holder card text in the public detail (id and slug, twice for the micro-cache), public search, or a saved copy after
  a refund. Pins: Task 1 `holder cards never in the public detail`; Task 6 `refund then refresh drops holder cards…`.
- A day-of fix by an unverified organizer (Wi-Fi card, one person moved, type links, session doors/note/wear/groups,
  day note) taking the event off sale. Pin: Task 2 `day-of corrections keep the event on sale` (a sale after each).
- Portal saves: line-up rows without ids drop speaker links; empty strings are dropped, so an emptied extra must go as
  `null`. Pins: Task 2 `a line-up save with the same ids keeps…`, `null clears an extra…`; Task 7 Step 3.
- Old app versions: switch-off responses keep today's keys; round-1 caches load. Pins: Task 1 `switch off: key
  snapshot identical`; Task 4 `round-1 saved copy and ticket cache load`.
- Ownership: two tickets → union; a transfer gives the receiver the type's groups. Pins: Task 1 `transfer resets a
  hand-set ticket`; Task 5 `two tickets union, transfer away shrinks My programme`.

### Task 1: API — data and the holder/public read side
**Files:** Modify `apps/api/prisma/schema.prisma`, `src/modules/events/events.service.ts` (`fullInclude`, `details()`),
`src/modules/tickets/tickets.service.ts` (`myTickets`, `transfer`), `src/modules/notifications/inbox.controller.ts`.
Create the migration, `src/modules/events/conference-groups.ts`. Test `test/conference-guide.e2e-spec.ts` (bootstrap as
`event-guide.e2e-spec.ts`; guide rows written with `prisma`).

**Interfaces — Produces:**
- Schema (snake_case maps, cascades): `Event.conferenceGuide @default(false)`; `EventGroup {id, eventId, name, nameMy?,
  color?, sortOrder}`; joins `TicketTypeGroup`, `SessionGroup`, `TicketGroup`; `Ticket.groupsOverridden
  @default(false)`; `EventSession` + `kind?, kindMy?, dressCode?, dressCodeMy?, doorsAt?, note?, noteMy?`;
  `SessionPerformer {sessionId, performerId, sortOrder}`; `EventDayNote {id, eventId, day @db.Date, title?, titleMy?,
  body, bodyMy?}` unique `(eventId, day)`; `enum InfoCardKind {CARD EMERGENCY CONTACT}`; `EventInfoCard {id, eventId,
  kind, icon, title, titleMy?, body?, bodyMy?, phones Json @default("[]"), isPublic @default(false), sortOrder}`.
- `conference-groups.ts`: `GroupDto = { id; name; nameMy; color }`; `InfoCardDto = { id; kind; icon; title; titleMy;
  body; bodyMy; phones: { label; labelMy; number }[]; isPublic }`; `toInfoCardDto(row)`; `effectiveGroups(prisma,
  tickets: {id, ticketTypeId, groupsOverridden}[]): Promise<Map<string, GroupDto[]>>` (two queries for any number;
  overridden → own links, else the type's).
- Event detail (`toDto(…, {full: true})`, sessions loaded): `conferenceGuide`; only when true: `groups: GroupDto[]`;
  per session `kind, kindMy, dressCode, dressCodeMy, doorsAt, note, noteMy, groupIds: string[], performerIds: string[]`
  (link order); `dayNotes: { day: 'YYYY-MM-DD'; title; titleMy; body; bodyMy }[]`; `infoCards` (public only).
- `GET /v1/me/tickets` items gain `groups: GroupDto[]` (`[]` when the switch is off). `GET /v1/me/events/:eventId/info`
  → `InfoCardDto[]` by `sortOrder` (switch off → `[]`), access copied from the announcements route (401; unknown event
  404 first; no VALID or CHECKED_IN ticket 403). `transfer` also sets `groupsOverridden: false` and deletes the
  ticket's `TicketGroup` rows in its transaction.
- [ ] **Step 1:** Tests (fail first): `switch off: key snapshot identical` (no guide rows, and rows with the switch
  off): detail keys = today's list written in the test + `conferenceGuide`, session/performer keys unchanged, ticket
  keys = round-1 list + `groups` (`[]`), info `[]`. Switch on: every new key, in order, public cards only; `holder
  cards never in the public detail` (body text; id and slug, twice). Tickets: type groups; hand-set overrides; hand-set
  with none → `[]`; two tickets each their own; deleted group gone everywhere; `transfer resets a hand-set ticket`.
  Info: holder 200 (nine keys, in order); no ticket, refunded-only, VOID-only 403; unknown 404; signed out 401; comp
  holder 200.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`. Commit `api: conference guide data`.

### Task 2: API — organizer editors and re-review
**Files:** Create `apps/api/src/modules/events/conference.{dto,service}.ts` (`ConferenceGuideService`). Modify
`events.module.ts`, `events.dto.ts` (`SessionItemDto`, `PerformerItemDto`), `events.service.ts` (`replaceSessions`,
`replacePerformers`, `attendees`, staff view of `toDto`). Test `test/conference-guide-organizer.e2e-spec.ts`.

**Interfaces — Consumes** Task 1. **Produces** under `/v1/organizations/:orgId/events/:id`, ORG_EDITORS; writes return
the staff event detail + `reReviewRequired`, as the list editors do:
- `PUT /conference-guide` `{ enabled }`. `PUT /groups` `{ items: { id?; name (1–60); nameMy?; color? (#rrggbb);
  ticketTypeIds: uuid[] }[] }` (≤20), matched by id; a foreign group or ticket-type id → 400.
- `PUT /sessions` items gain `kind?, kindMy?` (≤40), `dressCode?, dressCodeMy?` (≤200), `note?, noteMy?` (≤1000),
  `doorsAt?` (not after `startsAt`): `null` clears, missing keeps; `groupIds?`, `performerIds?`: missing keeps, `[]`
  clears, a foreign id → 400. Switch off: extras and id lists ignored. `PUT /performers` items gain `id?`: matched by
  id (kept with links), others created, missing ones deleted with their links; re-review rule unchanged.
- `PUT /day-notes` `{ items: { day: 'YYYY-MM-DD'; title?, titleMy? (≤120); body (1–1000); bodyMy? }[] }`; a day outside
  the event's Yangon dates, or twice → 400. `PUT /info-cards` `{ items: { id?; kind; icon; title (1–80); titleMy?;
  body?, bodyMy? (≤2000); phones: { label (1–40); labelMy?; number /^\+?[0-9 ()-]{3,30}$/ }[]; isPublic }[] }`, icon in
  `INFO_ICONS = ['wifi','arrival','hotel','dress','info','food','map','parking','schedule','star','emergency','team']`.
- `PUT /tickets/:ticketId/groups` `{ groupIds }` → `{ ticketId, groups, groupsOverridden: true }`; `DELETE` → the
  type's groups, `groupsOverridden: false`; another event's ticket → 404. Guide editors with the switch off → 409.
- `GET /attendees` (ORG_VIEWERS, as today), switch on: rows add `groups: GroupDto[]`, `groupsOverridden`. Staff view
  (organizer, admin), switch on: groups add `ticketTypeIds`, `infoCards` lists all cards.
- Re-review (PUBLISHED, unverified org): switching on when any group, day note, public card, or session extra, group
  or speaker link exists; switching off never. Sessions (switch on): only a session added or removed, or title,
  titleMy, description, descriptionMy, location, startsAt, endsAt or performerIds changed (switch off: today's rule).
  Groups: added, removed, name, nameMy or color changed. Cards: a public card added, edited (phones too), removed or
  moved among public cards, or `isPublic` flipped. Never: day notes, ticket groups, type links, holder-only cards.
- [ ] **Step 1:** Tests (fail first): each route round trip, ids kept; `a line-up save with the same ids keeps session
  links and the live channel`; removing a speaker removes only their links; `null clears an extra, a missing key keeps
  it`; `groupIds` missing keeps, `[]` clears, foreign 400; switch off ignores extras; each limit → 400, nothing saved;
  day note on the last Yangon date of an event ending 00:30 Yangon ok, next day 400; ticket set/reset; deleted group
  leaves a hand-set ticket with none; switch-off attendee keys = today's; finance 403 on ticket groups; 409s; re-review
  table (triggers → SUBMITTED, others PUBLISHED, verified never); `day-of corrections keep…`; no Notification/SmsLog.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`. Commit `api: conference guide editors`.

### Task 3: Portal — Conference guide section
**Files:** Modify `apps/web/app/organizer/[orgId]/events/[id]/page.tsx`, `apps/web/app/organizer/actions.ts`,
`apps/web/app/components/ListEditor.tsx` (additive), `apps/web/app/lib/{types,i18n}.ts`, CSV. Create
`apps/web/app/components/{GroupsEditor,InfoCardsEditor,TicketGroupsControl}.tsx`, `lib/conference-starters.ts`.

**Interfaces:** Consumes Task 2. Produces actions `setConferenceGuideAction`, `saveGroupsAction`, `saveDayNotesAction`,
`saveInfoCardsAction`, `setTicketGroupsAction`, `resetTicketGroupsAction` (FormState, `ok: 'saved' | 'rereview'`);
`FieldDef.type` adds `'multi'` (`options`; value = comma-joined ids) and `'select'`; `STARTERS: { key: 'wifi'|
'arrival'|'hotel'|'dress'|'about'; icon; title; titleMy; body; bodyMy }[]`; i18n keys prefixed `cg`.
Behaviour: section after the line-up, with the switch. On: Groups (name en/my, colour from `DEFAULT_SEAT_COLORS`, type
ticks); sessions editor adds type, groups (none = "Everyone"), speakers, what to wear, doors, note and posts `guide=1`,
so `saveListAction` sends `groupIds`/`performerIds` arrays and `null` for emptied extras (without it: unchanged).
Line-up rows always carry `id`; removing a speaker with sessions asks first. One day-introduction row per event day.
Info: starters, icon, en/my, "Visible to everyone" (not on the team card), Emergency and Event team cards with up to 6
phones, add disabled at 20. Guest list: Groups column, "Set by hand"; owners and managers pick or reset.
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build` in `apps/web`. **Step 3:** Against the
  local API each editor saves and reloads; switch off hides editors and keeps data. Commit `portal: conference guide`.

### Task 4: Core (Dart) — models, API, helpers, cache
**Files:** Modify `mobile/packages/core/lib/src/{models,api,event_cache,guide}.dart`, `lib/event360_core.dart`. Create
`lib/src/conference.dart`. Test `test/{conference_test,models_conference_test}.dart`, cache and guide test additions.

**Interfaces — Produces:**
```dart
class EventGroup { final String id, name; final String? nameMy, color; }   // fromJson/toJson on all four
class InfoPhone { final String label, number; final String? labelMy; }
class InfoCard { final String id, kind /* CARD|EMERGENCY|CONTACT */, icon, title; final String? titleMy, body, bodyMy;
  final List<InfoPhone> phones; final bool isPublic; }
class DayNote { final String day /* YYYY-MM-DD */, body; final String? title, titleMy, bodyMy; }
// Additive, missing keys → null / [] / false. ScheduleItem: kind(My), dressCode(My), note(My), DateTime? doorsAt,
// groupIds, performerIds. Performer: id. MyTicket: List<EventGroup> groups (fromApi, toJson, fromJson). EventSummary:
// conferenceGuide, groups, dayNotes, infoCards. SavedEvent.infoCards; EventCache.write(…, {infoCards = const []}).
Future<List<InfoCard>> eventInfo(String eventId);                                  // GET /me/events/$eventId/info
Set<String> holderGroupIds(Iterable<MyTicket> usableTickets);                      // union
List<ScheduleItem> myProgramme(List<ScheduleItem> sessions, Set<String> groupIds); // no groupIds = for everyone
String yangonDay(DateTime t);                                                      // YYYY-MM-DD in Yangon time
class ProgrammeDay { final String day; final DayNote? note; final List<ScheduleItem> sessions; }
List<ProgrammeDay> programmeDays(List<ScheduleItem> sessions, List<DayNote> notes); // session ∪ note days, ascending
List<ScheduleItem> sessionsOfPerformer(List<ScheduleItem> s, String performerId);  // by start
List<EventGroup> groupsOf(List<String> ids, List<EventGroup> groups);              // event order, unknown skipped
// searchEvent(event, q, {lang, List<InfoCard>? cards}) (null → event.infoCards): new GuideHit groups 'dayNote' |
// 'group' | 'card' (index into dayNotes / groups / cards searched); sessions also match kind, note, dressCode.
```
- [ ] **Step 1:** Tests (fail first): new models with and without the new keys, round trips; `round-1 saved copy and
  ticket cache load` (no groups, no cards, `conferenceGuide` false); cache with cards, `clearAll` drops them.
  `myProgramme`: no groups → everyone sessions; several groups → everyone + each group's, no duplicates, overlaps in
  start order. `programmeDays`: 23:30 and 00:30 Yangon on two days; a session crossing midnight on its start day; a
  note-only day appears; empty → `[]`. Search: en and my hits on each new field; `cards: []` finds no holder card.
- [ ] **Step 2–4:** Run (fails); implement; analyze; test core, user_app, organizer_app, crew_app. Commit `core: guide`.

### Task 5: Buyer app — group chips, My programme, Programme screen, session page
**Files:** Create `mobile/apps/user_app/lib/screens/{programme_screen,session_screen}.dart`, `widgets/group_chips.dart`.
Modify `event_guide_screen.dart`, `tickets_screen.dart`, `ticket_screen.dart`, `event_detail_screen.dart`,
`widgets/event_sections.dart`, `app/router.dart`, arb, CSV. Test `test/conference_guide_test.dart` (reuse `GuideApi`,
`pumpGuide`, `eventJson`, `ticketJson` from `event_guide_test.dart`), sweep entries.

**Interfaces:** Consumes Task 4. Produces routes `/event/:id/guide/programme`, `/event/:id/guide/session/:sessionId`
(guide redirect, `guideProvider` data) and `/event/:id/session/:sessionId` (public, `eventProvider`, nothing personal);
`GroupChips({groups, lang})`; `showPerformerSheet(context, p, lang, {sessions = const [], onSession})`. With
`event.conferenceGuide`, `GuideSection('nowNext')` is replaced in place by `GuideSection('myProgramme')`; otherwise the
list is unchanged. Keys: `ticketGroups-<ticketId>`, `ticketScreenGroups`, `guideMyProgramme` (keeps `guideNow`,
`guideNext`), `guideFullProgramme`, `programmeDayTab-<day>`, `programmeDayNote`, `programmeMine`, `programmeAll`,
`programmeRow-<id>`, `session{Doors,Groups,DressCode,Note,Watch}`, `sessionSpeaker-<performerId>`,
`performerSession-<id>`. Programme opens on My programme; rows: time, type, title, location, chips. Session page: Watch
is its gold button, only while live. English: `myProgramme` "My programme", `allSessions` "All sessions", `doorsAt`
"Doors {time}", `whatToWear` "What to wear", `speakers` "Speakers".
- [ ] **Step 1:** Tests (fail first), `nowProvider` pinned: switch off → the round-1 festival guide has `guideNowNext`
  and no new keys; chips on ticket rows and the ticket screen; no groups → everyone sessions + programme link; `two
  tickets union, transfer away shrinks My programme`; Programme: tabs = session days + note days, note on top,
  mine/all, All has every session; session page with every field and with none; speaker → sheet with their sessions;
  Watch only while live; public rows show type and speakers; never two gold buttons.
- [ ] **Step 2–4:** Implement; sweep My programme, both tabs, session page; analyze; test. Commit `user app: programme`.

### Task 6: Buyer app — Info section, saved cards, search, strings
**Files:** Create `mobile/apps/user_app/lib/widgets/info_cards.dart`. Modify `app/guide_providers.dart`,
`event_guide_screen.dart`, `event_detail_screen.dart`, `widgets/event_search.dart`, arb, CSV. Test
`test/conference_info_test.dart`, sweep entries.

**Interfaces:** Consumes Tasks 4–5. Produces `GuideData.infoCards`, `GuideContext.infoCards`; `guideProvider` and
`EventSaver` call `eventInfo` only when `event.conferenceGuide`, store `[]` on 401/403/404 (dropping earlier holder
cards), treat network errors as for announcements; `GuideSection('conferenceInfo')` right after `venue`;
`InfoSection({cards, lang})` (outlined Emergency and Event team buttons, then a two-column grid), `showInfoCardSheet`;
`showEventSearch(context, event, {List<InfoCard>? cards})` (guide passes its cards, public page none). Keys:
`guideConferenceInfo`, `eventInfoCards`, `info{Emergency,Contact,CardSheet}`, `infoCard-<id>`, `infoPhone-<cardId>-<i>`,
`searchGroup-dayNote|group|card`. Phones open `tel:` via `urlOpenerProvider` (`SelectableText` on web). English:
`infoTitle` "Info", `emergency` "Emergency", `eventTeam` "Event team", `searchDayNotes` "Day introductions".
- [ ] **Step 1:** Tests (fail first): guide shows all cards, public page public ones only; emergency and team open their
  cards, a phone tap opens `tel:`; offline from the saved copy shows cards; sign-out removes them; `refund then
  refresh drops holder cards from the saved copy`; switch off → no info request (FakeApi counter); search finds a
  holder card in the guide, not on the public page; each new hit kind opens the right sheet or page.
- [ ] **Step 2–4:** Implement; sweep info grid, card sheet, search; analyze; test all five. Commit `user app: info`.

### Task 7: Run-through on a local copy
- [ ] **Step 1:** `apps/api/scripts/sample-conference.ts` (boots like the e2e bootstrap; refuses unless `DATABASE_URL`
  is localhost) creates via HTTP a 2-day conference of an unverified organizer: groupings Stream (Business, Tech) and
  Route (A, B), passes linking one of each, full sessions, speakers, day notes, five starters, emergency and team
  cards; buyer A two passes, buyer B moved by hand, buyer C no ticket.
- [ ] **Step 2:** Portal: every editor once. Playwright 390×844 user web build, en and my: Tickets, guide, both
  Programme tabs, session page, sheets, search; public page as buyer C (captured responses hold no holder card text).
- [ ] **Step 3:** Save line-up and sessions from the portal twice: speaker links, live channel and status unchanged;
  edit the Wi-Fi card and move buyer B: still PUBLISHED. **Step 4:** Screenshots to `docs/design/conference-guide/`
  (`NN-name-en.png`, `-my.png`), commit; list every visual problem seen.
