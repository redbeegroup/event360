# Event Community (round 3 of 3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Opt-in per event: one profile per account, who's attending (opt-in or listed by default), companies, needs
and leads, seen only by usable-ticket holders. Events with the switch off stay exactly as today.

**Architecture:** Additive migration; private photos; visibility computed from listing + usable ticket; one issue-time
hook; organizer/admin moderation; a portal section; core models; buyer-app screens in the guide.

**Tech Stack:** NestJS + Prisma; Next.js; Flutter, Riverpod 3, go_router, gen-l10n (en, my).
**Spec:** `docs/superpowers/specs/2026-12-01-event-community-design.md`

## Global Constraints

- Must not happen (spec, verbatim): A person's phone number, or anything else they did not choose to show, reaching
  another attendee. The account's phone number is never part of a profile; a contact phone is a separate field the
  person types themselves. A person listed on an event's attendee list without either having joined it themselves, or
  having been told before they got their ticket that the event lists attendees by default. The attendee list, a
  profile's contact details or a post reaching anyone without a usable (VALID or CHECKED_IN) ticket for that event —
  not through the public event response, search, a share link, or a copy left on a phone after sign-out. Organizer
  staff of the event and platform admins can see them for moderation. Someone staying visible after they left the
  list, were removed, lost their ticket (refund, void, transfer), or deleted their profile. Their posts go with them.
  An organizer exporting or downloading the attendee list's contact details in bulk. An event with the community
  features off changing in any way.
- Migration `apps/api/prisma/migrations/20261201000000_event_community/`: additive only, hand SQL, `prisma generate`.
- Switch off: the event detail (public, organizer, admin) adds only `community: false`; every other response unchanged
  (tickets, attendees, `attendees.csv`, orders, inbox). The one edit to an existing test: add `'community'` to the two
  key snapshots in `apps/api/test/conference-guide.e2e-spec.ts` (the lines with `'conferenceGuide'`).
- Limits: headline 160; post 1–280; 5 open posts per person per event (not deleted, not removed); 3 contacts; 200
  companies; name 1–60 after trim, refused when phone-like (without spaces, `-.()` and a leading `+`: 6+ digits
  `0-9`/`၀-၉` and nothing else). Over a limit → 400 (posts 409 `POST_LIMIT`), nothing saved.
- No person or post in the public detail, its micro-cache, search, the saved copy or any cache; holder community and
  photo responses are `Cache-Control: private, no-store`. Photos under `<S3_PREFIX>/private/profile-photos/`, never via
  `GET /v1/media/*`, never in `cached_network_image` or on disk. No SMS; nothing sent to other attendees.
- Every new string in English and Myanmar (`app_en.arb`, `app_my.arb`, portal `lib/i18n.ts` `en` and `my`) and in
  `docs/i18n/seating-my-review.csv` (`where` = `user app` | `portal`); natural Myanmar, no uppercase styling. One gold
  button per screen or sheet; new screens and sheets join the 2.0× sweep (en, my, 390×844).
- `flutter analyze` zero warnings; all existing tests pass unchanged (core, ui, user_app, crew_app, organizer_app; API
  `npx tsc --noEmit && npx jest`); `apps/web` `npm run typecheck && npm run build`. Nothing changes under `mobile/apps/
  {organizer_app,crew_app}`, `apps/site`; core additive. Local test DB only; no secrets; no `dart format` on old files.
- Commit on `claude/relaxed-dirac-qj6kax`, `git add` of the task's own paths only, never push. Footer on every commit,
  exactly: `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`; no model names anywhere else.

## Review Focus

- A hidden field or the account phone reaching another attendee, incl. search by a hidden company. Pins: Task 2
  `hidden fields and the account phone are in no holder response`, `search never matches a hidden field`.
- Still visible (or posts, or photo) after refund, void, transfer, hide, removal, profile delete. Pins: Task 2 `losing
  the ticket hides the person, posts and photo at once`; Task 1 `profile delete clears every event`.
- Listed without being told (transfer, guest ticket, before the switch, checkout before and paid after, no name,
  existing row, switch back). Pins: Task 2 `default listing only for told self-buyers`; Task 3 `switch back hides…`.
- A private photo reachable without a ticket (public route, copied URL, cache header, old file). Pins: Task 1 `private
  photo never via the public route`, `replaced or deleted photo file is gone`; Task 2 `photo route follows visibility`.
- People or posts left on a phone or a public copy. Pins: Task 2 `no person or post in the public detail` (id and slug,
  twice); Task 5 `saved copy holds companies only`; Task 6 `sign-out leaves no person, post or photo`.

### Task 1: API — data, My profile, private photos
**Files:** Modify `apps/api/prisma/schema.prisma`, `src/modules/media/media.module.ts` (export `checkImage(file)`),
`src/app.module.ts`. Create the migration, `src/modules/community/{community.module,profile.controller,profile.service,
photo-store,profile.dto,names}.ts`. Test `test/community-profile.e2e-spec.ts` (photo store: in-memory override).
**Interfaces — Produces:**
- Schema (snake_case maps, cascades): enums `AttendeeListMode {OPT_IN DEFAULT_LISTED}`, `ListingState {LISTED HIDDEN
  REMOVED}`, `ListingSource {JOINED DEFAULT}`, `PostKind {NEED OFFER}`; `Event` + `community`, `companiesPublic`,
  `needsLeads` (false), `attendeeListMode` (OPT_IN), `attendeeListDefaultSince?`; `Profile {userId @unique, company?,
  jobTitle?, headline?, photoKey?, contacts Json "[]", showCompany, showJobTitle, showHeadline, showPhoto (false),
  updatedAt}`; `EventAttendeeListing {eventId, userId, state, source, createdAt, updatedAt}` unique `(eventId,
  userId)`; `EventCompany` (spec fields, `groupIds String[] @db.Uuid`, `sortOrder`); `EventPost {eventId, userId, kind,
  body, createdAt, removedAt?, removedById?}`; `EventPostReport {postId, userId, reason?, createdAt}` unique per both.
- `isPhoneLike(s)`, `cleanDisplayName(s)` (trim; 400 on empty, >60, phone-like). `ProfilePhotoStore` `put(buf, mime)
  → key`, `get(key) → {body, contentType}`, `delete(key)`. `ContactDto = { kind: 'EMAIL'|'PHONE'|'LINK'; value; label:
  string|null; show }` (email ≤120; phone `/^\+?[0-9 ()-]{3,30}$/`; `http(s)://` ≤200; label ≤40).
- `MyProfileDto = { displayName, company, jobTitle, headline, photoUrl, contacts, showCompany, showJobTitle,
  showHeadline, showPhoto, exists }` (`photoUrl` `/v1/me/profile/photo?v=<updatedAt ms>` or null; never the account
  phone or email). `GET /v1/me/profile`; `PUT` (missing keeps, `null` clears; `displayName` sets `User.displayName`,
  never cleared; company, jobTitle ≤80); `DELETE` → 204: row, photo file, listings except REMOVED, posts, reports.
- `PUT /v1/me/profile/photo` (multipart `file`, `checkImage`, 5 MB, `@Throttle` 20/min, old file deleted), `DELETE`
  → `MyProfileDto`; `GET` own bytes. For Tasks 2–3: `ProfileService.toPublicFields(user, profile)` → `{ name, company,
  jobTitle, headline, hasPhoto }` (null where not shown), `photoBytes(userId)`.
- [ ] **Step 1:** Tests (fail first): round trip; `09 123 456 789`, `+95 9 ၁၂၃ ၄၅၆ ၇၈၉`, 61 chars, `""` 400, `Ko Aung 2`
  ok; 4 contacts, headline 161 → 400; no account phone; `private photo never via the public route` (`/v1/media/<key>`
  404, `no-store`); `replaced or deleted photo file is gone`; `profile delete clears every event` (REMOVED kept); 401.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`. Commit `api: community profile`.

### Task 2: API — public additions, holder endpoints, default listing
**Files:** Modify `src/modules/{events/events,payments/payments,tickets/tickets,notifications/notify}.service.ts`, the
two key lines of `test/conference-guide.e2e-spec.ts`. Create `src/modules/community/{visibility,listing,companies,
community.controller,community.service,community.dto}.ts`. Test `test/community.e2e-spec.ts`.
**Interfaces — Consumes** Task 1. **Produces:**
- `details()`: `community` after the round-2 keys; when on `attendeeListMode, needsLeads, companiesPublic`, then
  `companies: CompanyDto[]` (`{ id, name, nameMy, logoKey, logoUrl, description, descriptionMy, website, label,
  labelMy, groupIds }`) if `companiesPublic` (staff: always, plus `attendeeListDefaultSince`).
- `visiblePeopleWhere(eventId)`: LISTED, non-empty name, a VALID or CHECKED_IN ticket of the event. `communityWindow(e,
  now)` → `{ readable: not CANCELLED and now < endsAt + 7d, postingOpen: readable and now < endsAt }`.
  `listByDefaultIfDue(tx, orderId)`: LISTED/DEFAULT only for channel APP or WEB, event on + DEFAULT_LISTED, since ≤
  the order's `createdAt`, holder named, no row; called inside `registerFree` and `issueTickets`, never for guest
  tickets or `transfer`. `buildTicketConfirmed` (on + DEFAULT_LISTED) adds "This event lists attendees by name to
  other attendees. You can hide yourself at any time." (and Myanmar) to the inbox body; no `sms`.
- `/v1/me/events/:eventId/…` (as `eventInfo`: unknown 404, no usable ticket 403; off 404 `COMMUNITY_OFF`; reads not
  `readable` 410 `COMMUNITY_CLOSED`; `@Throttle` per IP: reads 60/min, listing 20/min, posts and reports 10/min):
  - `GET community` → `{ listing: { state: 'NONE'|'LISTED'|'HIDDEN'|'REMOVED'; source: 'JOINED'|'DEFAULT'|null };
    canJoin; attendeeListMode; needsLeads; companiesPublic; readable; postingOpen; counts: { people; needs; offers };
    myOpenPosts; companies: CompanyDto[] }`. `PUT listing { listed }` → the same; true: no name 400 `NAME_REQUIRED`,
    REMOVED 403, else LISTED/JOINED; false: HIDDEN (also when closed).
  - `GET attendees?q=&cursor=` → `{ items: PersonDto[]; nextCursor }`, 50 by name; `q` on name, and company only
    where shown. `PersonDto = { userId; name; company; jobTitle; headline; photoUrl; listedByDefault }` (null when not
    shown). `GET attendees/:userId` adds shown `contacts: { kind; value; label }[]`, 404 when not visible; `/photo` too.
  - `GET posts?kind=NEED|OFFER&cursor=` → `{ items: PostDto[]; nextCursor }`, 30 newest, not removed, author visible;
    `PostDto = { id; kind; body; createdAt; author: PersonDto; mine; reportedByMe }`. `POST posts { kind, body }` 201
    (needsLeads off 404; not visible 403 `JOIN_FIRST`; 409 `POSTING_CLOSED`, `POST_LIMIT`); `DELETE posts/:id` own 204,
    else 404; `POST posts/:id/report { reason? ≤200 }` 200, twice 409, own 400.
- [ ] **Step 1:** Tests (fail first): off → keys = today's + `community`; `no person or post in the public detail`;
  join / hide / re-join; `default listing only for told self-buyers` (after the switch listed; before, checkout before
  and paid after, transfer, guest, no name → none; HIDDEN, REMOVED kept); `losing the ticket hides the person, posts
  and photo at once` (refund, void, transfer); `hidden fields and the account phone are in no holder response`; `search
  never matches a hidden field`; `photo route follows visibility`; 403/401/404; post limit, report once; 410 if closed.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`. Commit `api: community holder side`.

### Task 3: API — organizer and admin side, re-review
**Files:** Create `src/modules/community/{community-staff.controller,community-staff.service,admin-community.controller,
companies.dto}.ts`. Modify `events/events.service.ts` (`approve`). Test `test/community-organizer.e2e-spec.ts`.
**Interfaces — Consumes** Tasks 1–2. **Produces** under `/v1/organizations/:orgId/events/:id`, ORG_EDITORS (finance
403); writes return the staff detail + `reReviewRequired`:
- `PUT /community { enabled?, attendeeListMode?, needsLeads?, companiesPublic? }` (`editableForLists`). Since = now when
  the event becomes on + DEFAULT_LISTED without review, null when it stops; under review it stays null and `approve()`
  sets it. DEFAULT_LISTED → OPT_IN: LISTED/DEFAULT rows → HIDDEN. Off keeps rows; on restores. `PUT /companies { items:
  { id?; name (1–120); nameMy?; logoKey? (own image key); description?, descriptionMy? (≤2000); website? (http(s)
  ≤200); label?, labelMy? (≤40); groupIds? }[] }` ≤200, by id; off 409.
- Moderation (any status, never re-review): `GET /community/attendees?q=&state=&cursor=` (PersonDto + `state, source,
  visible`; no contacts); `GET /community/attendees/:userId` (+ contacts), `/photo`; `POST …/:userId/remove` (row made
  if none), `…/restore` (→ HIDDEN); `GET /community/posts` (removed too, reported first, `reports: { count; reasons }`);
  `POST /community/posts/:postId/remove`. No CSV.
- Admin `/v1/admin/community`: `GET reports?cursor=`, `POST posts/:postId/remove`, `GET profiles/:userId` (+ `/photo`),
  `POST profiles/:userId/clear { photo?, text? }` (text = company, jobTitle, headline, contacts; photo file deleted).
- Re-review (PUBLISHED, unverified): switching on; mode change; flipping `companiesPublic` with companies; a company
  change while public. Never: off, `needsLeads`, holders-only edits, moderation.
- [ ] **Step 1:** Tests (fail first): each route; `switch back hides the default-listed, keeps the joined`; since null
  while SUBMITTED, set by approve; off/on restores; 201 companies, foreign group or logo 400; re-review table (verified
  never); removed re-join 403, restore then join ok; no contacts in the list; `attendees.csv` unchanged; finance 403.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`. Commit `api: community moderation`.

### Task 4: Portal — Community section and admin views
**Files:** Modify `apps/web/app/organizer/[orgId]/events/[id]/page.tsx`, `organizer/actions.ts`, `components/
ListEditor.tsx` (additive `max?`), `lib/{types,i18n}.ts`, `admin/layout.tsx`, CSV. Create `CommunityModeration.tsx`,
`admin/community/page.tsx`, photo proxies (`no-store`) `…/events/[id]/community/photo/[userId]/route.ts`, `admin/…`.
**Interfaces:** Consumes Task 3. Produces `setCommunityAction`, `saveCompaniesAction` (logos as in `saveListAction`;
emptied optional fields → `null`), `removeAttendeeAction`, `restoreAttendeeAction`, `removePostAction`,
`adminRemovePostAction`, `adminClearProfileAction` (FormState, `ok: 'saved' | 'rereview'`); i18n prefix `cm`. Section
after the Conference guide (owners, managers): switch; mode with the warning under "listed by default" ("Everyone who
gets a ticket from now on is shown by name to other ticket holders unless they hide themselves; people who already
have one are only invited"), confirm when published; needs and leads; companies "Visible to everyone" and
`ListEditor` (name en/my, logo, label en/my, website, description en/my, groups if the guide is on; add off at 200).
`?community=people|posts` opens moderation on demand (search, state, "Listed by default", Remove / Restore, posts
reported first); no download. Admin "Community": reports, profile, clear photo / text.
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build` in `apps/web`. **Step 3:** Against the
  local API each control saves and reloads; switch off hides the editors, data kept. Commit `portal: community`.

### Task 5: Core (Dart) — models, API, cache, search
**Files:** Modify `mobile/packages/core/lib/src/{models,api,event_cache,guide}.dart`, `lib/event360_core.dart`. Create
`lib/src/community.dart`. Test `test/{community_test,models_community_test}.dart`, cache and guide test additions.
**Interfaces — Produces** (final fields, fromJson/toJson, as the Task 1–2 DTOs; not `Attendee`, which organizers use):
```dart
class EventCompany { String id, name; String? nameMy, logoUrl, description, descriptionMy, website, label, labelMy;
  List<String> groupIds; } class ProfileContact { String kind /* EMAIL|PHONE|LINK */, value; String? label; bool show; }
class MyProfile { String? displayName, company, jobTitle, headline, photoUrl; List<ProfileContact> contacts;
  bool showCompany, showJobTitle, showHeadline, showPhoto, exists; }
class CommunityPerson { String userId, name; String? company, jobTitle, headline, photoUrl; bool listedByDefault;
  List<ProfileContact> contacts; }                       // contacts from the person route only
class CommunityState { String listingState, attendeeListMode; String? listingSource; bool canJoin, needsLeads,
  companiesPublic, readable, postingOpen; int people, needs, offers, myOpenPosts; List<EventCompany> companies; }
class CommunityPost { String id, kind, body; DateTime createdAt; CommunityPerson author; bool mine, reportedByMe; }
class CommunityPage<T> { List<T> items; String? nextCursor; }    bool isPhoneLike(String s);  // the API's rule
// Additive (missing → false / 'OPT_IN' / []): EventSummary.{community, attendeeListMode, needsLeads, companiesPublic,
// companies}; SavedEvent.companies; EventCache.write(…, {companies = const []}); ApiException.isGone (410). Api:
// myProfile, saveProfile(Map), deleteProfile, uploadProfilePhoto(bytes, filename), deleteProfilePhoto, community,
// privatePhoto(path) → Uint8List (bearer, never cached), setListed(eventId, listed), communityPeople(eventId,
// {q, cursor}), communityPerson, communityPosts(eventId, kind, {cursor}), createPost, deletePost, reportPost.
Uri? contactUri(ProfileContact c); List<String> companyLabels(List<EventCompany> c, String lang); // mailto/tel/http(s)
// searchEvent(…, {List<EventCompany>? companies}) (null → event.companies): GuideHit group 'company'.
```
- [ ] **Step 1:** Tests (fail first): models with and without new keys; `round-2 saved copy loads`; `saved copy holds
  companies only` (no person, post or community state); `clearAll`; `isPhoneLike` as the API's table; `contactUri` per
  kind, `javascript:` → null; search by company name, label, description (en, my); `companies: []` finds none.
- [ ] **Step 2–4:** Run (fails); implement; analyze; test core and the three apps. Commit `core: community`.

### Task 6: Buyer app A — My profile, Community section, Who's attending, the notice
**Files:** Create `mobile/apps/user_app/lib/screens/{my_profile,attendees,person}_screen.dart`, `widgets/
{community_section,listed_notice,private_photo}.dart`, `app/community_providers.dart`. Modify `pubspec.yaml`
(`image_picker`), screens `profile`, `event_detail` (+ `_RegisterSheet`), `event_guide`, `seat_picker`, `checkout`,
`app/{router,guide_providers,providers}.dart`, arb, CSV. Test `test/community_people_test.dart` (reuse `GuideApi`).
**Interfaces:** Consumes Task 5. Produces routes `/profile/me`, `/event/:id/guide/attendees`, `/event/:id/guide/
attendee/:userId` (guide redirect); `GuideSection('community')` after `conferenceInfo`, else after `venue`, only with
`event.community` (else `guideSectionsFor` unchanged); `GuideData`/`GuideContext` gain `community` (never saved) and
`companies` (saved), fetched only when on, empty on 401/403/404/410. `privatePhotoProvider` (memory, cleared on
sign-out), `PrivatePhoto(path)`, `ListedNotice(event)` (the inbox line), `CommunitySection`. My profile: name
(phone-like refused), photo, company, job title, short line, 3 contacts, a show tick each (unticked by default), Save
gold, delete asks. Join sheet shows exactly what will be shown (no name → asks for one); "You are listed · Hide me"
("You are listed by name · Hide me" when by default), one tap from the list, the guide and My profile.
- [ ] **Step 1:** Tests (fail first): off → round-1/2 guides have no new key, no community request; profile ticks;
  phone-like name refused; join and hide in both modes; removed sees no join; search; person page full and empty;
  contacts open `mailto:`/`tel:`/`https:`; the notice on event page, register sheet, seat picker, checkout and
  confirmation only when listed by default; offline "Connect to see this"; `sign-out leaves no person, post or photo`.
- [ ] **Step 2–4:** Implement; sweep My profile, join sheet, list, person; analyze; test. Commit `user app: people`.

### Task 7: Buyer app B — Companies, Needs and leads, strings
**Files:** Create `mobile/apps/user_app/lib/screens/{companies,company,needs}_screen.dart`, `widgets/post_sheet.dart`.
Modify `event_detail_screen.dart`, `widgets/{community_section,event_search}.dart`, `app/router.dart`, arb, CSV. Test
`test/community_posts_test.dart`, sweep entries.
**Interfaces:** Consumes Tasks 5–6. Produces routes `/event/:id/guide/{companies,needs}`,
`/event/:id/guide/company/:companyId`, public `/event/:id/companies`, `/event/:id/company/:companyId` (only when
`companiesPublic`); `showEventSearch(context, event, {cards, companies})`. Companies: logo, name, label, label filter;
page with description, website. Needs: tabs "Looking for" / "Offering", newest first, author (tap → person); "Post"
(gold) only for listed people while open, else the join invitation; 280 counter; limit at 5; delete own; report once.
- [ ] **Step 1:** Tests (fail first): companies in the guide and, when public, on the event page (else none); filter;
  company page; tabs, post, delete, report once, limit, closed after the end; a hidden author's posts gone; offline;
  search: companies in the guide, on the public page only when public, never a person or post.
- [ ] **Step 2–4:** Implement; sweep the new screens and sheets; analyze; test all five. Commit `user app: companies`.

### Task 8: Run-through on a local copy
- [ ] **Step 1:** `apps/api/scripts/sample-community.ts` (as `sample-conference.ts`: localhost only, `--serve`, `--out`;
  photos in a local folder) builds via HTTP, unverified organizer: A opt-in, holders-only companies, needs; B listed by
  default, public companies; on B P1 before the switch, P2 (name only), P3 (full profile) after, P4 no name, P5 by
  transfer, P6 guest ticket; P7 no ticket.
- [ ] **Step 2:** Portal: every control, moderation, admin clear. Playwright 390×844 user web build, en and my: My
  profile, guide Community, attendees (join, hide), person, companies, needs (post, report), the notice on B and at
  checkout; P7 sees nothing (captured responses hold no name or post). **Step 3:** On B only P2, P3 listed; P1, P5, P6
  invited; refund P3 → gone with posts; B back to opt-in → P2 hidden. **Step 4:** Screenshots to
  `docs/design/event-community/` (`NN-name-en.png`, `-my.png`), commit; list every visual problem seen.
