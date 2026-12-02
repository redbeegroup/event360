# Guide Rounds Clean-up Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the leftovers of the event guide, conference guide and event community rounds: a 60-second sign-in
grace, fewer needless re-reviews, a review warning before saving, review and guest-list gaps, app polish. No features.

**Architecture:** One additive migration (two refresh-token columns); conditional row updates on the database clock;
the same row lock for approval and settings; a `dryRun` query on the editors that re-review; one holder endpoint.

**Tech Stack:** NestJS + Prisma; Next.js; Flutter, Riverpod 3, go_router, gen-l10n (en, my).
**Spec:** `docs/superpowers/specs/2026-12-02-guide-rounds-clean-up-design.md`

## Global Constraints

- Must not happen (spec, verbatim): The sign-in change making a stolen sign-in key usable for longer than the grace
  period, or more than once. Any change to who can see what in the community features. An event taken off sale by a
  save that changed nothing, or left on sale after a real change by an unverified organizer that today goes to review.
  Existing app versions breaking against the changed server.
- Migration `apps/api/prisma/migrations/20261202000000_refresh_token_grace/`: additive only, hand SQL, `prisma
  generate`. No other migration. Response shapes only gain keys or endpoints; nothing removed or renamed.
- Existing tests change only where an item deliberately changes the behaviour they pin; each is named below and again
  in the implementer's report. All other suites pass unchanged (API `npx tsc --noEmit && npx jest` plus e2e; core, ui,
  user_app, crew_app, organizer_app; `apps/web` `npm run typecheck && npm run build`).
- Every new string in English and Myanmar (`app_en.arb`, `app_my.arb`, portal `lib/i18n.ts` `en` and `my`) and in
  `docs/i18n/seating-my-review.csv` (`where` = `user app` | `portal`); natural Myanmar, no uppercase styling. One gold
  button per screen or sheet. `flutter analyze` zero warnings; no `dart format` on old files.
- No secrets; local test DB only; no SMS. Nothing changes under `mobile/apps/{organizer_app,crew_app}`, `apps/site`.
- Commit on `claude/relaxed-dirac-qj6kax`, `git add` of the task's own paths only, never push. Footer on every commit,
  exactly: `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>` and
  `Claude-Session: https://claude.ai/code/session_01CsYsPiiALYTiE9YyJ6GZPD`; no model names anywhere else.

## Review Focus

- A stolen or replayed sign-in key working twice, after 60 s, after theft was detected, after sign-out, or for another
  user; a race giving two grace pairs; pod clock skew stretching the window. Pins: Task 1 `grace works once`, `replay
  after 60 s ends every session`, `no grace after a reuse or a sign-out`, `concurrent double refresh`, `grace is per
  token, never across users`.
- A published event left on sale after a real FAQ, gallery or line-up change, or a dry run that writes. Pins: Task 2
  `a real change still re-reviews`, `dry run writes nothing and drops no cache`.
- Approval racing a community mode change. Pin: Task 2 `approve waits for a settings save on the same row`.
- "Where I am listed" exposing another person, or an event without a usable ticket. Pin: Task 2 `my listings: own
  state only, usable tickets only`.
- The app retrying a lost refresh more than once (which ends every session). Pin: Task 4 `a lost refresh reply is
  retried once with the same token, never twice`.

### Task 1: API — sign-in grace period (item 1)
**Files:** Modify `apps/api/prisma/schema.prisma`, `src/modules/auth/auth.service.ts`, `auth.service.spec.ts` (its
prisma mock gains the raw conditional updates). Create the migration. Test `test/auth-grace.e2e-spec.ts`.
**Interfaces — Produces:**
- `RefreshToken` + `rotatedAt DateTime? @map("rotated_at")`, `graceUsedAt DateTime? @map("grace_used_at")`
  (`TIMESTAMP(3)`, nullable, no default). `export const REFRESH_GRACE_SECONDS = 60` in `auth.service.ts`.
- `POST /v1/auth/refresh` unchanged in shape (`TokenPair`, 401 `Invalid refresh token` / `Refresh token reused`).
  Unknown, expired or inactive → 401 as today. Rotation: conditional update `revoked_at IS NULL` → `revoked_at` and
  `rotated_at` = `now()`; one row changed → new pair. Else grace: conditional update `rotated_at > now() - 60 s AND
  grace_used_at IS NULL` → `grace_used_at = now()`; one row → new pair (first swap's pair stays valid). Else today's
  reuse rule: revoke every unrevoked token of the user, set `grace_used_at = now()` on all the user's rows where null,
  401 `Refresh token reused`. Only the database clock (`$executeRaw`, `now()`); the window is strictly under 60 s.
- `logout()` also sets `grace_used_at = now()` on the user's rows rotated within the last 60 s (a key replaced just
  before sign-out cannot revive the session). A token revoked by logout or reuse has `rotated_at` null → no grace.
- Deliberately changed: `auth.service.spec.ts` `rotates refresh tokens and revokes the family on reuse` — the first
  replay now succeeds; the second replay rejects `reused`, then both later tokens reject.
- [ ] **Step 1:** Tests (fail first): `grace works once` (rotate, replay → 200 and a new pair; the first swap's pair
  refreshes too; replay again → 401 and every token of the user revoked); `replay after 60 s ends every session`
  (`rotated_at` set to `now() - 61 s` in the DB → 401, all revoked; `- 59 s` → 200); `no grace after a reuse or a
  sign-out` (theft detected, then a token rotated 5 s earlier → 401; logout of the new token, then the old → 401);
  `concurrent double refresh` (two parallel refreshes of one token → both 200, both pairs refresh; a third → 401);
  `grace is per token, never across users` (user B's replays never touch user A); security logout test unchanged.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`, e2e. Commit `api: refresh grace`.

### Task 2: API — review, lock, dry run, admin, guest filter, my listings (items 2–7)
**Files:** Modify `src/modules/events/{events.service,events.module,conference.service,events.dto}.ts`,
`src/modules/community/{community-staff.service,community-staff.controller,community.service,community.module}.ts`.
Create `src/modules/community/my-listings.controller.ts`, `src/common/dry-run.ts`. Tests: `test/clean-up.e2e-spec.ts`;
edits named below in `test/conference-guide-organizer.e2e-spec.ts`.
**Interfaces — Consumes** nothing from Task 1. **Produces:**
- Item 2: `approve(id)`, `submit()` (verified path) run in one `$transaction` that first takes `SELECT … FROM events
  WHERE id = … FOR UPDATE` (the lock `lockEditable` takes), re-reads the event inside it, then applies `onPublish`.
- Item 3: `replaceFaqs`, `replaceMedia` (guide on or off) and `replacePerformers` (guide off too) re-review only when
  the list differs: count, order, or a field (`""` = null). FAQ: `question, questionMy, answer, answerMy`; media: `key,
  caption, captionMy`; performers: the guide-on comparison. Sessions with the guide off keep "any save re-reviews".
- Item 4: `DryRunQuery { dryRun?: boolean }` (`'1'`/`'true'`) on `PATCH :id` and `PUT :id/{sessions,performers,media,
  faqs,groups,day-notes,info-cards,companies}`. Validation runs as usual (400/404/409); then 200 `{ reReviewRequired:
  boolean }` and nothing written, no cache dropped, no notification.
- Item 5: `GET /v1/admin/events?status=` already returns the staff detail (sessions with `kind…noteMy, doorsAt,
  groupIds, performerIds`; `groups`, `dayNotes`, every `infoCards` with `isPublic`; `community, attendeeListMode,
  needsLeads, companiesPublic, companies`). No shape change; pinned by a test.
- Item 6: `GET /v1/organizations/:orgId/events/:id/attendees?group=<uuid>`: only tickets whose effective groups
  include it; guide off 409; a group of another event 400; no `group` → today's response.
- Item 7: `GET /v1/me/listings` (`@Auth`, `PerUserThrottleGuard`, `limit(60)`, `Cache-Control: private, no-store`) →
  `{ items: { eventId; title; titleMy; startsAt; endsAt; state: 'NONE'|'LISTED'|'HIDDEN'|'REMOVED'; source:
  'JOINED'|'DEFAULT'|null }[] }` for each event with community on, `communityWindow().readable`, and a VALID or
  CHECKED_IN ticket held by the caller. Not ended first (soonest start), then ended (latest end). No cap.
- Deliberately changed: `the line-up re-reviews with the switch off on any save, and with it on on a real change`
  (guide off now sends a rename) and the last line of `line-up with the guide on: only a real change re-reviews; with
  it off every save does` (now `[false, 'PUBLISHED']`).
- [ ] **Step 1:** Tests (fail first): `approve waits for a settings save on the same row` (`lockGate` on the event row,
  `queued`, mode → DEFAULT_LISTED inside the gate; after release `attendeeListDefaultSince` is set); same for verified
  submit; `a no-op FAQ, gallery or line-up save keeps the event on sale`; `a real change still re-reviews` (edit,
  `questionMy`, reorder, add, remove, caption, new image; verified never); `dry run writes nothing and drops no cache`
  (rows, status, `submittedAt` unchanged; answer equals the real save's); `admin review carries guide and community`;
  `group filter` (by type, by hand, override without it excluded; 409; 400); `my listings: own state only, usable
  tickets only` (exact keys; refunded, transferred, ended + 7 d, cancelled, community off → absent; another person's
  row never appears); 401; per-person 429.
- [ ] **Step 2–4:** Run (fails), implement, `npx tsc --noEmit && npx jest`, e2e. Commit `api: review clean-up`.

### Task 3: Portal — review page, review warning, guest list (items 9–11)
**Files:** Modify `apps/web/app/admin/events/page.tsx`, `app/components/{ActionForm,ListEditor,
TicketGroupsControl}.tsx`, `app/organizer/actions.ts`, `app/organizer/[orgId]/events/[id]/page.tsx`, `app/lib/
{types,i18n}.ts`, CSV.
**Interfaces — Consumes** Task 2 (`?dryRun=1` → `{ reReviewRequired }`, `attendees?group=`, admin list keys).
**Produces:**
- Admin review card: when `conferenceGuide`, groups (colour, en/my), session extras, day introductions, public cards
  (holder-only counted, not shown); when `community`, list mode, needs and leads, companies public, public companies.
- `ActionForm` prop `reviewConfirm?: string`: on submit it calls the same action with `dryRun=1` in the FormData; on
  `ok: 'wouldReview'` it asks `reviewConfirm` (cancel keeps every typed value), then submits. `FormState.ok` gains
  `'wouldReview' | 'noReview'`. `updateEventAction`, `saveListAction`, `saveGroupsAction`, `saveDayNotesAction`,
  `saveInfoCardsAction`, `saveCompaniesAction` honour `dryRun` (no upload: a new file answers `wouldReview`). The page
  passes it only when `e.status === 'PUBLISHED'` and the organization is not KYC-approved. i18n `reviewConfirm`.
- Guest list: `?group=<id>` select above the table when the guide is on (All groups / each group), CSV link unfiltered.
  `TicketGroupsControl` is keyed by ticket id only, so "Saved" stays after a change until the next edit or close.
- Sessions `ListEditor` key leaves out `performerIds`; options changing drop only ticks of speakers no longer listed.
- [ ] **Step 1:** Implement. **Step 2:** `npm run typecheck && npm run build`. **Step 3:** Against the local API: each
  editor's no-op save goes straight through, a real change asks, cancel keeps the form; filter by group; "Saved"
  visible; remove a speaker with typed session edits → edits kept, ticks gone. Commit `portal: review clean-up`.

### Task 4: Core and buyer app (items 12–16)
**Files:** Modify `mobile/packages/core/lib/src/{guide,api,community,models}.dart`, `lib/event360_core.dart`,
`mobile/packages/ui/lib/src/seat_layout.dart` (additive), `mobile/apps/user_app/lib/{app/community_providers.dart,
screens/{event_guide,home,event_detail,seat_picker,my_profile}_screen.dart}`, arb, CSV. Tests: core `guide_test`,
`api_test`, `community_test`; user_app `community_final_test`, `guide_polish_test`; ui `seat_layout_test` additions.
**Interfaces — Consumes** Task 1 (one replay accepted within 60 s), Task 2 (`GET /v1/me/listings`). **Produces:**
- `class EventListing { String eventId, title, state; String? titleMy, source; DateTime startsAt, endsAt; }`;
  `Api.myListings() → Future<List<EventListing>>`. `myListingsProvider` → `MyListings` of the `LISTED` ones, one
  request, no per-event fetch; `MyListings.moreEvents`, `maxListedEvents`, `profileMoreEvent(s)` removed.
- `_refresh`: a failure that may have reached the server (not never-sent, not a 4xx answer, not a token-save failure)
  retries once at once with the same token; that retry's result is final (failure clears as today).
- `startsIn` rounds to the nearest: minutes `m = max(1, round)`; `m < 60` → minutes; `h = round(m / 60) < 24` →
  hours; else days `round(h / 24)` (2 h 40 → 3 hours, 59 m 59 s → 1 hour, 23 h 40 → 1 day).
- `searchEvent`: sessions, speakers and FAQ snippets use the `matchPairs` rule (app language when that text exists).
- `remaining` arb placeholder `n` becomes `String` (`formatCount`); `MapSeat` gains `bool seatNumbered` and `String
  labelMyNative` (number from `n` in Myanmar digits, typed labels as typed); the seat picker shows it in Myanmar.
- Guide on a cancelled event: "Show ticket" `OutlinedButton` (`E360Buttons.outline`). Home "+N more": `bodySmall`,
  no padding above it, tap target still 48.
- Deliberately changed: core `startsIn` `units, rounded down` and `exactly 24 hours is 1 day…` (59 m 59 s);
  `community_final_test` group `where you are listed` (three tests); `api_test` refresh-count assertions only.
- [ ] **Step 1:** Tests (fail first): `a lost refresh reply is retried once with the same token, never twice` (reply
  lost then 200 → signed in; lost twice → signed out once, two refresh calls); rounding table; snippets in en/my for
  each group; `N left` and picker seat numbers in Myanmar digits, typed labels unchanged; cancelled guide has no gold
  button; "+N more" style; ten listed events all named, one listings request; offline says connect.
- [ ] **Step 2–4:** Implement; analyze; test core, ui and the three apps. Commit `user app: guide clean-up`.

### Task 5: Run-through on a local copy
- [ ] **Step 1:** Local API (test DB) with `apps/api/scripts/sample-community.ts` and `sample-conference.ts`; an
  unverified organizer's published guide-on and guide-off events with FAQ, gallery, line-up and groups.
- [ ] **Step 2:** Portal: admin review page, each review warning, group filter, "Saved", speaker removal. Playwright
  390×844 user web build, en and my: guide (cancelled event), home banner, event page counts, seat picker, My profile.
  Refresh replay by hand with curl: once ok, twice ends the session.
- [ ] **Step 3:** Screenshots to `docs/design/guide-clean-up/` (`NN-name-en.png`, `-my.png`); commit; list problems.
