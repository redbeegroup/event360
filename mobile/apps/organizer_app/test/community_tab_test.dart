import 'dart:async';
import 'dart:io';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:organizer_app/app/community_providers.dart';
import 'package:organizer_app/app/providers.dart';
import 'package:organizer_app/app/router.dart';
import 'package:organizer_app/l10n/app_localizations.dart';
import 'package:organizer_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widget_test.dart' hide main;

/// Opens the event of org o1 on its Community tab (community on, listed by default, needs and leads on) unless [tab] is false.
Future<FakeApi> open(WidgetTester tester, {String role = 'ORG_OWNER', String lang = 'en', bool on = true, bool tab = true, void Function(FakeApi)? setup}) async {
  final api = await pumpApp(tester, role: role, lang: lang, eventOpen: true, configure: (a) {
    a.communityOn = on;
    a.listMode = 'DEFAULT_LISTED';
    a.needsLeadsOn = true;
    setup?.call(a);
  });
  await tester.tap(find.text('Inya Lake Live o1'));
  await tester.pumpAndSettle();
  if (tab && find.byKey(const Key('tabCommunity')).evaluate().isNotEmpty) {
    await tester.ensureVisible(find.byKey(const Key('tabCommunity')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabCommunity')));
    await tester.pumpAndSettle();
  }
  return api;
}

ProviderContainer containerOf(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(OrganizerApp)));

int count(FakeApi a, String prefix) => a.calls.where((c) => c.startsWith(prefix)).length;

/// Scrolls the community list until the widget is built and on screen.
Future<void> reveal(WidgetTester t, String key) async {
  await t.scrollUntilVisible(find.byKey(Key(key)), 150, scrollable: find.descendant(of: find.byKey(const Key('communityList')), matching: find.byType(Scrollable)).first);
  await t.pumpAndSettle();
}

Future<void> tapKey(WidgetTester t, String key) async {
  if (find.byKey(const Key('communityList')).evaluate().isNotEmpty && find.byKey(Key(key)).hitTestable().evaluate().isEmpty) {
    await reveal(t, key);
  } else {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

Future<void> openPerson(WidgetTester t, String id) => tapKey(t, 'communityRow-$id');

Future<void> toPosts(WidgetTester t) => tapKey(t, 'communityViewPosts');

String textOf(WidgetTester t, String key) => t.widget<Text>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).first).data!;

Future<L10n> strings(String lang) => L10n.delegate.load(Locale(lang));

/// A push client whose tapped notices the test sends by hand.
class LinkPush extends FakePush {
  final links = StreamController<String>.broadcast();
  @override
  Stream<String> get onOpenLink => links.stream;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets('tab only for community-on events, owners and managers', (tester) async {
    var api = await open(tester);
    expect(find.byKey(const Key('tabCommunity')), findsOneWidget);
    expect(count(api, 'people:'), 1);
    await tester.pumpWidget(const SizedBox());

    api = await open(tester, role: 'ORG_MANAGER');
    expect(find.byKey(const Key('tabCommunity')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    api = await open(tester, on: false);
    expect(find.byKey(const Key('tabGuests')), findsOneWidget);
    expect(find.byKey(const Key('tabCommunity')), findsNothing, reason: 'community is off for the event');
    expect(count(api, 'people:') + count(api, 'posts:'), 0);
    await tester.pumpWidget(const SizedBox());

    api = await open(tester, role: 'ORG_FINANCE');
    expect(find.byKey(const Key('tabGuests')), findsOneWidget);
    expect(find.byKey(const Key('tabCommunity')), findsNothing, reason: 'finance: the routes are owners and managers only');
    expect(count(api, 'people:') + count(api, 'posts:') + count(api, 'person:'), 0);
    await tester.pumpWidget(const SizedBox());

    api = await open(tester, setup: (a) => a.detailError = ApiException(500, 'down'));
    expect(find.byKey(const Key('tabCommunity')), findsNothing, reason: 'unknown settings read as off');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('settings read-only, changed in the portal', (tester) async {
    final api = await open(tester);
    expect(find.byKey(const Key('communitySettings')), findsOneWidget);
    final t = await strings('en');
    expect(find.text(t.communityPortalNote), findsOneWidget, reason: 'said before it is opened');
    await tester.tap(find.byKey(const Key('communitySettings')));
    await tester.pumpAndSettle();
    expect(find.text(t.communityModeDefault), findsOneWidget);
    expect(find.text(t.communityNeedsOn), findsOneWidget);
    expect(find.text(t.communityCompaniesTicketHolders), findsOneWidget);
    expect(find.text(t.communityPortalNote), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(TextField), findsOneWidget, reason: 'the search box only');
    expect(api.calls.where((c) => c.startsWith('set') || c.startsWith('put')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('People pages on the cursor, one page at a time', (tester) async {
    final api = await open(tester);
    expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
    expect(find.byKey(const Key('communityRow-u2')), findsOneWidget);
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsNothing);
    expect(api.calls.where((c) => c.startsWith('people:')).single, startsWith('people:q=:cursor=:'));
    await tapKey(tester, 'communityLoadMore');
    expect(count(api, 'people:'), 2);
    expect(api.calls.last, startsWith('people:q=:cursor=o2:'));
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsOneWidget);
    expect(find.byKey(const Key('communityRow-u4')), findsOneWidget);
    expect(find.byKey(const Key('communityLoadMore')), findsNothing, reason: 'the cursor ended');
    expect(count(api, 'people:'), 2, reason: 'no load-all');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an empty page with a cursor keeps paging, a bounded number of times, then Load more', (tester) async {
    var api = await open(tester, setup: (a) => a.leadingEmptyPages = 2);
    expect(count(api, 'people:'), 3, reason: 'two empty pages were followed on their cursors');
    expect(api.calls.where((c) => c.startsWith('people:')).map((c) => c.split(':')[2]), ['cursor=', 'cursor=e1', 'cursor=e2']);
    expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    api = await open(tester, setup: (a) => a.leadingEmptyPages = 6);
    expect(count(api, 'people:'), 5, reason: 'five in a row, then it stops');
    final t = await strings('en');
    expect(find.byKey(const Key('communityLoadMore')), findsOneWidget);
    expect(find.text(t.communityNoPeople), findsNothing, reason: 'an empty page is not the end');
    expect(find.byKey(const Key('communityRow-u1')), findsNothing);
    await tapKey(tester, 'communityLoadMore');
    expect(count(api, 'people:'), 7);
    expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search goes to the server (350 ms after typing), nothing is filtered here', (tester) async {
    final api = await open(tester);
    await tester.enterText(find.byKey(const Key('communitySearch')), 'm');
    await tester.enterText(find.byKey(const Key('communitySearch')), 'my');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byKey(const Key('communitySearch')), 'mya');
    await tester.pump(const Duration(milliseconds: 349));
    expect(count(api, 'people:'), 1, reason: 'still waiting');
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pumpAndSettle();
    expect(count(api, 'people:'), 2);
    expect(api.calls.last, startsWith('people:q=mya:cursor=:'));
    expect(find.byKey(const Key('communityRow-u4')), findsOneWidget);
    expect(find.byKey(const Key('communityRow-u1')), findsNothing);
    await tester.enterText(find.byKey(const Key('communitySearch')), '');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.calls.last, startsWith('people:q=:cursor=:'));
    expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('communitySearch')), 'zzz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final t = await strings('en');
    expect(find.text(t.communityNoPeople), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rows: name, shown company and title, listed by default; no photos or contacts in the list', (tester) async {
    final api = await open(tester);
    expect(find.text('Aye Aye Khin'), findsOneWidget);
    expect(find.textContaining('Acme Labs'), findsOneWidget);
    expect(find.textContaining('CTO'), findsOneWidget);
    expect(find.byKey(const Key('communityDefault-u2')), findsOneWidget);
    expect(find.byKey(const Key('communityDefault-u1')), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('aye@acme.test'), findsNothing);
    expect(find.textContaining('09 987'), findsNothing);
    expect(api.calls.where((c) => c.startsWith('photo:') || c.startsWith('person:')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('one person call per open: list and scroll open none, contacts only in the sheet', (tester) async {
    final api = await open(tester);
    await tester.drag(find.byKey(const Key('communityList')), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('communityList')), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('person:') || c.startsWith('photo:')), isEmpty);
    expect(find.textContaining('aye@acme.test'), findsNothing);

    await openPerson(tester, 'u1');
    expect(api.calls.where((c) => c.startsWith('person:')), ['person:u1']);
    expect(api.calls.where((c) => c.startsWith('photo:')), ['photo:/v1/organizations/o1/events/e1/community/attendees/u1/photo?v=v1']);
    expect(find.byKey(const Key('personSheet')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('personSheet')), matching: find.textContaining('aye@acme.test')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('personSheet')), matching: find.textContaining('Work')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('personSheet')), matching: find.text('https://acme.test/aye')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('personSheet')), matching: find.text('Builds things')), findsOneWidget);
    expect(find.textContaining('09 987'), findsNothing, reason: 'the account phone is never shown');
    final photo = tester.widget<Image>(find.byKey(const Key('personPhoto')));
    expect(photo.image, isA<MemoryImage>(), reason: 'bytes in memory, no network image and no disk cache');

    // A rebuild of the list behind the sheet does not ask again
    await containerOf(tester).read(staffPeopleProvider(containerOf(tester).read(communityKeyProvider('e1'))!).notifier).refresh();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(count(api, 'person:'), 1);
    expect(count(api, 'photo:'), 1);

    await tapKey(tester, 'personClose');
    expect(find.byKey(const Key('personSheet')), findsNothing);
    expect(find.textContaining('aye@acme.test'), findsNothing, reason: 'contacts leave with the sheet');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a person that fails (500) is one call, no automatic retry; the retry is the organizer\'s own tap', (tester) async {
    final api = await open(tester, setup: (a) => a.personError = ApiException(500, 'Internal server error'));
    await openPerson(tester, 'u1');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(count(api, 'person:'), 1);
    expect(count(api, 'photo:'), 0);
    final t = await strings('en');
    expect(find.text(t.somethingWentWrong), findsOneWidget);
    expect(find.text('Internal server error'), findsNothing);
    api.personError = null;
    await tapKey(tester, 'personRetry');
    expect(count(api, 'person:'), 2);
    expect(find.textContaining('aye@acme.test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a photo that fails is asked for once; the page still shows', (tester) async {
    final api = await open(tester, setup: (a) => a.photoError = ApiException(500, 'down'));
    await openPerson(tester, 'u1');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(count(api, 'photo:'), 1);
    expect(count(api, 'person:'), 1);
    expect(find.byKey(const Key('personPhoto')), findsNothing);
    expect(find.textContaining('aye@acme.test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('remove asks first, then a bare row with Restore', (tester) async {
    final api = await open(tester);
    await openPerson(tester, 'u1');
    expect(find.byKey(const Key('personRestore')), findsNothing);
    await tapKey(tester, 'personRemove');
    expect(find.byKey(const Key('personRemoveConfirm')), findsOneWidget);
    final t = await strings('en');
    await tester.tap(find.text(t.cancel));
    await tester.pumpAndSettle();
    expect(count(api, 'remove:'), 0);
    expect(find.byKey(const Key('personSheet')), findsOneWidget);

    await tapKey(tester, 'personRemove');
    await tester.tap(find.byKey(const Key('personRemoveConfirm')));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('remove:')), ['remove:u1']);
    expect(find.byKey(const Key('personSheet')), findsNothing);
    expect(count(api, 'people:'), 1, reason: 'the pages stay as they are: nothing is fetched again after an action that worked');
    expect(find.byKey(const Key('communityRemovedRow-u1')), findsOneWidget);
    expect(find.byKey(const Key('communityRestore-u1')), findsOneWidget);
    expect(find.byKey(const Key('communityRow-u1')), findsNothing);
    expect(find.text('Acme Labs'), findsNothing, reason: 'a removed person is a bare row');
    expect(find.text('CTO'), findsNothing);
    expect(find.textContaining('aye@acme.test'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('remove: busy, no double submit, the sheet cannot be closed meanwhile', (tester) async {
    final gate = Completer<void>();
    final api = await open(tester, setup: (a) => a.staffActionGate = gate);
    await openPerson(tester, 'u1');
    await tapKey(tester, 'personRemove');
    await tester.tap(find.byKey(const Key('personRemoveConfirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('personBusy')), findsOneWidget);
    final btn = tester.widget<OutlinedButton>(find.byKey(const Key('personRemove')));
    expect(btn.onPressed, isNull);
    await tester.tap(find.byKey(const Key('personRemove')), warnIfMissed: false);
    await tester.pump();
    expect(find.byKey(const Key('personRemoveConfirm')), findsNothing, reason: 'no second confirmation');
    expect(tester.widget<IconButton>(find.byKey(const Key('personClose'))).onPressed, isNull);
    expect(count(api, 'remove:'), 1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(count(api, 'remove:'), 1);
    expect(find.byKey(const Key('personSheet')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('restore needs no confirmation; the row leaves; no double submit', (tester) async {
    final gate = Completer<void>();
    final api = await open(tester, setup: (a) => a.staffActionGate = gate);
    await tapKey(tester, 'communityLoadMore');
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsOneWidget);
    await tester.tap(find.byKey(const Key('communityRestore-u3')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('communityRestore-u3')), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(count(api, 'restore:'), 1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(count(api, 'restore:'), 1);
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsNothing);
    expect(count(api, 'people:'), 2, reason: 'the pages stay as they are: nothing is fetched again after an action that worked');
    expect(count(api, 'person:'), 0, reason: 'a bare row opens nothing');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a removed row opens nothing and shows nothing but the name', (tester) async {
    final api = await open(tester, setup: (a) {
      a.people[2] = {...a.people[2], 'company': 'Secret Ltd', 'jobTitle': 'Boss', 'headline': 'Hidden line', 'photoUrl': '/v1/organizations/o1/events/e1/community/attendees/u3/photo?v=1'};
    });
    await tapKey(tester, 'communityLoadMore');
    expect(find.text('Cherry'), findsOneWidget);
    expect(find.textContaining('Secret Ltd'), findsNothing);
    expect(find.textContaining('Boss'), findsNothing);
    expect(find.textContaining('Hidden line'), findsNothing);
    await tester.tap(find.text('Cherry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('personSheet')), findsNothing);
    expect(api.calls.where((c) => c.startsWith('person:') || c.startsWith('photo:')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  group('each refusal in plain words', () {
    Future<void> person(WidgetTester tester, String lang, Object error, String Function(L10n) expected, {bool retry = false, bool refreshes = false}) async {
      final t = await strings(lang);
      final api = await open(tester, lang: lang, setup: (a) => a.personError = error);
      final before = count(api, 'people:');
      await openPerson(tester, 'u1');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('personSheet')), matching: find.text(expected(t))), findsOneWidget, reason: '$lang $error');
      expect(find.textContaining('You can open up to'), findsNothing);
      expect(find.textContaining('Person not found'), findsNothing);
      expect(find.textContaining('Raw server text'), findsNothing);
      expect(find.byKey(const Key('personRetry')), retry ? findsOneWidget : findsNothing, reason: '$lang $error: Retry');
      expect(count(api, 'person:'), 1, reason: 'one call, never repeated by itself');
      expect(count(api, 'people:'), refreshes ? before + 1 : before, reason: '$lang $error: list refresh');
      await tester.pumpWidget(const SizedBox());
    }

    for (final lang in ['en', 'my']) {
      testWidgets('person: 404 says so and refreshes the list ($lang)', (tester) => person(tester, lang, ApiException(404, 'Person not found'), (t) => t.communityGone, refreshes: true));
      testWidgets('person: VIEW_LIMIT, no Retry ($lang)', (tester) => person(tester, lang, ApiException(429, "You can open up to 300 people's pages a day for this event", reasonCode: 'VIEW_LIMIT'), (t) => t.reasonViewLimit));
      testWidgets('person: a plain 429 ($lang)', (tester) => person(tester, lang, ApiException(429, 'ThrottlerException: Too Many Requests'), (t) => t.tooManyRequests, retry: true));
      testWidgets('person: community off ($lang)', (tester) => person(tester, lang, ApiException(409, 'Raw server text about the community', reasonCode: 'COMMUNITY_OFF'), (t) => t.reasonCommunityOff));
      testWidgets('person: community closed ($lang)', (tester) => person(tester, lang, ApiException(410, 'Raw server text about closing', reasonCode: 'COMMUNITY_CLOSED'), (t) => t.reasonCommunityClosed));
    }

    testWidgets('the view-limit sentence is the specified one', (tester) async {
      expect((await strings('en')).reasonViewLimit, 'You have opened a lot of profiles today. Try again tomorrow.');
      expect((await strings('my')).reasonViewLimit, isNot((await strings('en')).reasonViewLimit));
    });

    testWidgets('remove refused with 404: the neutral message, the list is fetched again, and the sheet closes (no active Remove on someone who is gone)', (tester) async {
      final api = await open(tester, setup: (a) => a.staffActionError = ApiException(404, 'Person not found'));
      final t = await strings('en');
      await openPerson(tester, 'u1');
      await tapKey(tester, 'personRemove');
      await tester.tap(find.byKey(const Key('personRemoveConfirm')));
      await tester.pumpAndSettle();
      expect(find.text(t.communityGone), findsOneWidget);
      expect(find.byKey(const Key('personSheet')), findsNothing);
      expect(find.byKey(const Key('personRemove')), findsNothing);
      expect(count(api, 'remove:'), 1);
      expect(count(api, 'people:'), 2, reason: 'a refusal: what is shown is fetched again');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('remove refused otherwise (429): the sheet stays with the words and an active Remove', (tester) async {
      final api = await open(tester, setup: (a) => a.staffActionError = ApiException(429, 'Too many requests'));
      final t = await strings('en');
      await openPerson(tester, 'u1');
      await tapKey(tester, 'personRemove');
      await tester.tap(find.byKey(const Key('personRemoveConfirm')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('personSheet')), matching: find.text(t.tooManyRequests)), findsOneWidget);
      expect(count(api, 'remove:'), 1);
      expect(count(api, 'people:'), 1, reason: 'nothing changed, nothing fetched');
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('personRemove'))).onPressed, isNotNull, reason: 'busy ended');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('restore refused: said in words, in Myanmar too', (tester) async {
      final t = await strings('my');
      final api = await open(tester, lang: 'my', setup: (a) => a.staffActionError = ApiException(429, 'Too many requests'));
      await tapKey(tester, 'communityLoadMore');
      await tester.tap(find.byKey(const Key('communityRestore-u3')));
      await tester.pumpAndSettle();
      expect(find.text(t.tooManyRequests), findsOneWidget);
      expect(find.text('Too many requests'), findsNothing);
      expect(count(api, 'restore:'), 1);
      expect(find.byKey(const Key('communityRemovedRow-u3')), findsOneWidget, reason: 'nothing changed');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the list failing says it in words with Retry', (tester) async {
      final t = await strings('en');
      final api = await open(tester, setup: (a) => a.peopleError = ApiException(429, 'Too many', reasonCode: null));
      expect(find.text(t.tooManyRequests), findsOneWidget);
      api.peopleError = null;
      await tester.tap(find.text(t.retry));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('Posts: kind, body, author, marks and report count; Remove only for live posts', (tester) async {
    final api = await open(tester);
    await toPosts(tester);
    final t = await strings('en');
    expect(count(api, 'posts:'), 1);
    expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
    expect(find.text('Looking for a sound engineer'), findsOneWidget);
    expect(find.text(t.communityPostNeed), findsWidgets);
    expect(textOf(tester, 'communityReports-p1').toLowerCase(), '2 reports');
    expect(find.text('a reason nobody should read'), findsNothing, reason: 'reasons are not read');
    expect(find.byKey(const Key('communityPostRemove-p1')), findsOneWidget);
    expect(find.byKey(const Key('communityPostRemoved-p2')), findsOneWidget);
    expect(find.byKey(const Key('communityPostRemove-p2')), findsNothing, reason: 'already removed');
    expect(find.byKey(const Key('communityReports-p2')), findsNothing);
    await tapKey(tester, 'communityPostsLoadMore');
    expect(count(api, 'posts:'), 2);
    await reveal(tester, 'communityPostByAuthor-p4');
    expect(find.byKey(const Key('communityPostByAuthor-p4')), findsOneWidget);
    expect(find.byKey(const Key('communityPostRemove-p4')), findsNothing, reason: 'the author deleted it');
    expect(find.byKey(const Key('communityPostRemove-p3')), findsOneWidget);
    expect(find.byKey(const Key('communityPostsLoadMore')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Posts: remove asks first; then the post shows as removed and the list is fetched again', (tester) async {
    final gate = Completer<void>();
    final api = await open(tester, setup: (a) => a.staffActionGate = gate);
    await toPosts(tester);
    await tapKey(tester, 'communityPostRemove-p1');
    expect(find.byKey(const Key('communityPostRemoveConfirm')), findsOneWidget);
    final t = await strings('en');
    await tester.tap(find.text(t.cancel));
    await tester.pumpAndSettle();
    expect(count(api, 'removePost:'), 0);

    await tapKey(tester, 'communityPostRemove-p1');
    await tester.tap(find.byKey(const Key('communityPostRemoveConfirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('communityPostBusy-p1')), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('communityPostRemove-p1'))).onPressed, isNull, reason: 'busy: no double submit');
    gate.complete();
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('removePost:')), ['removePost:p1']);
    expect(find.byKey(const Key('communityPostRemoved-p1')), findsOneWidget);
    expect(find.byKey(const Key('communityPostRemove-p1')), findsNothing);
    expect(count(api, 'posts:'), 1, reason: 'the pages stay as they are: nothing is fetched again after an action that worked');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Posts: an empty page with a cursor does not end the list', (tester) async {
    final api = await open(tester, setup: (a) => a.postsPageSize = 0);
    await toPosts(tester);
    expect(find.byKey(const Key('communityPostsLoadMore')), findsOneWidget);
    final t = await strings('en');
    expect(find.text(t.communityNoPosts), findsNothing);
    expect(count(api, 'posts:'), 5, reason: 'five in a row, then Load more');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the author opens the sheet only when listed', (tester) async {
    final api = await open(tester);
    await toPosts(tester);
    await tapKey(tester, 'communityPostsLoadMore');
    // Hidden author: the name and "Not listed", nothing else, and a tap opens nothing
    expect(find.text('Eh Eh'), findsOneWidget);
    expect(find.byKey(const Key('communityNotListed-p3')), findsOneWidget);
    expect(find.textContaining('Leak Ltd'), findsNothing);
    expect(find.textContaining('Spy'), findsNothing);
    await tester.tap(find.byKey(const Key('communityPostAuthor-p3')), warnIfMissed: false);
    await tester.pumpAndSettle();
    // Removed author
    await reveal(tester, 'communityAuthorRemoved-p4');
    expect(find.byKey(const Key('communityAuthorRemoved-p4')), findsOneWidget);
    await tester.tap(find.byKey(const Key('communityPostAuthor-p4')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('person:')), isEmpty);
    expect(find.byKey(const Key('personSheet')), findsNothing);
    // Listed author
    await tester.ensureVisible(find.byKey(const Key('communityPostAuthor-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('communityPostAuthor-p1')));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('person:')), ['person:u1']);
    expect(find.byKey(const Key('personSheet')), findsOneWidget);
    expect(find.textContaining('aye@acme.test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('notice opens Posts in its org', () {
    Future<FakeApi> inbox(WidgetTester tester, {String? link, void Function(FakeApi)? setup, String role = 'ORG_OWNER'}) async {
      final api = await pumpApp(tester, eventOpen: true, role: role, configure: (a) {
        a.reportNotice = true;
        a.communityOn = true;
        if (link != null) a.reportLink = link;
        setup?.call(a);
      });
      await tester.tap(find.byKey(const Key('inboxBell')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A post was reported'));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('a member of the notice organization: that organization is selected, the event opens on Posts', (tester) async {
      final api = await inbox(tester);
      expect(find.text('Inya Lake Live o2'), findsOneWidget, reason: 'o2 is the selected organization now');
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
      expect(containerOf(tester).read(currentOrgProvider)?.id, 'o2');
      expect((await SharedPreferences.getInstance()).getString('org_selected'), 'o2');
      expect(count(api, 'posts:'), 1);
      expect(count(api, 'people:'), 0, reason: 'only what is shown is fetched');
      final t = await strings('en');
      expect(find.text(t.communityUnavailable), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the notice organization is the one selected already', (tester) async {
      final api = await inbox(tester, link: '/event/e1?org=o1&tab=community&view=posts');
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
      expect(count(api, 'posts:'), 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no view in the link: People', (tester) async {
      final api = await inbox(tester, link: '/event/e1?org=o2&tab=community');
      expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
      expect(count(api, 'posts:'), 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('not a member of that organization: not available, nothing fetched, nothing selected', (tester) async {
      final api = await inbox(tester, link: '/event/e1?org=o9&tab=community&view=posts');
      final t = await strings('en');
      expect(find.text(t.notAvailable), findsOneWidget);
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
      expect(api.calls.where((c) => c.startsWith('posts:') || c.startsWith('people:')), isEmpty);
      expect((await SharedPreferences.getInstance()).getString('org_selected'), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('community switched off since: the event without the tab, and a short message', (tester) async {
      final api = await inbox(tester, setup: (a) => a.communityOn = false);
      final t = await strings('en');
      expect(find.text('Inya Lake Live o2'), findsOneWidget);
      expect(find.byKey(const Key('tabGuests')), findsOneWidget);
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
      expect(find.text(t.communityUnavailable), findsOneWidget);
      expect(api.calls.where((c) => c.startsWith('posts:') || c.startsWith('people:')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('finance in that organization: the event without the tab, and a short message', (tester) async {
      final api = await inbox(tester, setup: (a) => a.financeOrgs = {'o2'});
      final t = await strings('en');
      expect(find.byKey(const Key('tabGuests')), findsOneWidget);
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
      expect(find.text(t.communityUnavailable), findsOneWidget);
      expect(api.calls.where((c) => c.startsWith('posts:') || c.startsWith('people:') || c.startsWith('person:')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('a sheet or dialog belongs to the key it was opened under', () {
    Future<void> settle(WidgetTester t) async {
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
    }

    void nothingOfU1(WidgetTester t, String why) {
      expect(find.byKey(const Key('personSheet'), skipOffstage: false), findsNothing, reason: why);
      expect(find.textContaining('aye@acme.test', skipOffstage: false), findsNothing, reason: why);
      expect(find.byKey(const Key('personPhoto'), skipOffstage: false), findsNothing, reason: why);
      expect(find.byKey(const Key('personName'), skipOffstage: false), findsNothing, reason: why);
      expect(find.byKey(const Key('personRemove'), skipOffstage: false), findsNothing, reason: why);
    }

    testWidgets('sheet open, a notice of another organization is pushed and the owner goes back: nothing of the first person', (tester) async {
      final api = await open(tester);
      await openPerson(tester, 'u1');
      expect(find.textContaining('aye@acme.test'), findsOneWidget);
      final c = containerOf(tester);
      final before = api.calls.length;
      c.read(routerProvider).push('/event/e1?org=o2&tab=community&view=posts');
      await settle(tester);
      expect(c.read(currentOrgProvider)?.id, 'o2');
      nothingOfU1(tester, 'covered, o2 selected');
      c.read(routerProvider).pop();
      await settle(tester);
      expect(c.read(currentOrgProvider)?.id, 'o2');
      nothingOfU1(tester, 'back, o2 selected');
      expect(api.calls.skip(before).where((x) => x.startsWith('remove:') || x.startsWith('restore:') || x.startsWith('person:') || x.startsWith('photo:')), isEmpty, reason: 'no request from the stale sheet');
      expect(api.calls.skip(before).where((x) => x.endsWith(':org=o1')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the sheet is removed even while a Remove is in flight, and nothing is fetched or changed for the old organization afterwards', (tester) async {
      final gate = Completer<void>();
      final api = await open(tester, setup: (a) => a.staffActionGate = gate);
      await openPerson(tester, 'u1');
      await tapKey(tester, 'personRemove');
      await tester.tap(find.byKey(const Key('personRemoveConfirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('personBusy')), findsOneWidget);
      final c = containerOf(tester);
      await c.read(selectedOrgIdProvider.notifier).select('o2');
      await settle(tester);
      nothingOfU1(tester, 'org switched while busy');
      final before = api.calls.length;
      gate.complete();
      await settle(tester);
      nothingOfU1(tester, 'the answer came after');
      expect(api.calls.skip(before).where((x) => x.endsWith(':org=o1')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the Remove confirmation closes with the organization and sends nothing', (tester) async {
      final api = await open(tester);
      await openPerson(tester, 'u1');
      await tapKey(tester, 'personRemove');
      expect(find.byKey(const Key('personRemoveConfirm')), findsOneWidget);
      await containerOf(tester).read(selectedOrgIdProvider.notifier).select('o2');
      await settle(tester);
      expect(find.byKey(const Key('personRemoveConfirm'), skipOffstage: false), findsNothing);
      nothingOfU1(tester, 'confirm open, org switched');
      expect(count(api, 'remove:'), 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the post confirmation closes with the organization and sends nothing', (tester) async {
      final api = await open(tester);
      await toPosts(tester);
      await tapKey(tester, 'communityPostRemove-p1');
      expect(find.byKey(const Key('communityPostRemoveConfirm')), findsOneWidget);
      await containerOf(tester).read(selectedOrgIdProvider.notifier).select('o2');
      await settle(tester);
      expect(find.byKey(const Key('communityPostRemoveConfirm'), skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(count(api, 'removePost:'), 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sign-out while the sheet is covered: nothing of the person, also after the next sign-in', (tester) async {
      final api = await open(tester);
      await openPerson(tester, 'u1');
      final c = containerOf(tester);
      c.read(routerProvider).push('/notifications');
      await settle(tester);
      expect(find.byKey(const Key('personSheet'), skipOffstage: false), findsOneWidget, reason: 'covered, still the same session');
      await c.read(sessionProvider.notifier).signOut();
      await settle(tester);
      nothingOfU1(tester, 'signed out');
      await c.read(sessionProvider.notifier).signIn('owner@yl.test', 'secret-123');
      await settle(tester);
      nothingOfU1(tester, 'signed in again');
      expect(count(api, 'remove:'), 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('session expiry while the sheet is covered: nothing of the person, also after the next sign-in', (tester) async {
      final api = await open(tester);
      await openPerson(tester, 'u1');
      final c = containerOf(tester);
      c.read(routerProvider).push('/notifications');
      await settle(tester);
      await api.expireSession();
      await settle(tester);
      nothingOfU1(tester, 'expired');
      await c.read(sessionProvider.notifier).signIn('owner@yl.test', 'secret-123');
      await settle(tester);
      nothingOfU1(tester, 'signed in again');
      expect(count(api, 'remove:'), 0);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('a notice of another organization replaces the stack', () {
    Future<void> settle(WidgetTester t) async {
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
    }

    void nothingOfO1(WidgetTester t) {
      expect(find.text('Inya Lake Live o1', skipOffstage: false), findsNothing, reason: 'no screen of the first organization stays underneath');
    }

    testWidgets('a tapped push notice for another organization: nothing of the first organization stays under the event', (tester) async {
      final push = LinkPush();
      addTearDown(push.links.close);
      await pumpApp(tester, push: push, eventOpen: true, configure: (a) => a.communityOn = true);
      await tester.tap(find.text('Inya Lake Live o1'));
      await tester.pumpAndSettle();
      expect(find.text('Inya Lake Live o1'), findsOneWidget);
      push.links.add('/event/e1?org=o2&tab=community&view=posts');
      await settle(tester);
      final c = containerOf(tester);
      expect(c.read(currentOrgProvider)?.id, 'o2');
      expect(find.text('Inya Lake Live o2'), findsOneWidget);
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
      nothingOfO1(tester);
      expect(c.read(routerProvider).canPop(), isFalse, reason: 'the stack was replaced');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an inbox tap for another organization: nothing of the first organization stays under the event', (tester) async {
      await open(tester, setup: (a) {
        a.reportNotice = true;
        a.communityOn = true;
      });
      final c = containerOf(tester);
      c.read(routerProvider).push('/notifications');
      await tester.pumpAndSettle();
      await tester.tap(find.text('A post was reported'));
      await settle(tester);
      expect(c.read(currentOrgProvider)?.id, 'o2');
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
      nothingOfO1(tester);
      expect(c.read(routerProvider).canPop(), isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a notice of the selected organization is pushed: back returns to where the organizer was', (tester) async {
      final push = LinkPush();
      addTearDown(push.links.close);
      await pumpApp(tester, push: push, eventOpen: true, configure: (a) => a.communityOn = true);
      push.links.add('/event/e1?org=o1&tab=community&view=posts');
      await settle(tester);
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
      final c = containerOf(tester);
      expect(c.read(routerProvider).canPop(), isTrue);
      c.read(routerProvider).pop();
      await settle(tester);
      expect(find.text('Inya Lake Live o1'), findsOneWidget, reason: 'the events list');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an event screen left underneath is pinned to its organization: neutral state for the whole screen, a way back to the events', (tester) async {
      final api = await open(tester);
      final c = containerOf(tester);
      final t = await strings('en');
      expect(find.byKey(const Key('tabGuests')), findsOneWidget);
      c.read(routerProvider).push('/event/e1?org=o2&tab=community&view=posts'); // stays underneath, as an old push would leave it
      await settle(tester);
      expect(c.read(currentOrgProvider)?.id, 'o2');
      c.read(routerProvider).pop();
      await settle(tester);
      expect(find.text(t.notAvailable), findsOneWidget, reason: 'once, for the whole screen');
      expect(find.byKey(const Key('tabGuests')), findsNothing);
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
      expect(find.byType(TabBar), findsNothing);
      final before = api.calls.length;
      await tester.tap(find.byKey(const Key('eventBackToEvents')));
      await settle(tester);
      expect(find.text('Inya Lake Live o2'), findsOneWidget, reason: 'the events list of the selected organization');
      expect(find.text(t.notAvailable), findsNothing);
      expect(api.calls.skip(before).where((x) => x.startsWith('people:') || x.startsWith('posts:') || x.startsWith('person:')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('an action keeps the pages and the place the organizer reached', () {
    void order(FakeApi a, List<String> ids) {
      final by = {for (final r in a.people) r['userId'] as String: r};
      a.people
        ..clear()
        ..addAll([for (final i in ids) by[i]!]);
    }

    Future<FakeApi> threePages(WidgetTester tester, {void Function(FakeApi)? setup}) async {
      final api = await open(tester, setup: (a) {
        a.peoplePageSize = 1;
        a.postsPageSize = 1;
        setup?.call(a);
      });
      await tapKey(tester, 'communityLoadMore');
      await tapKey(tester, 'communityLoadMore');
      expect(count(api, 'people:'), 3);
      return api;
    }

    testWidgets('Remove on a row of page 3: three pages stay, the row is a removed row, no list request', (tester) async {
      final api = await threePages(tester, setup: (a) => order(a, ['u1', 'u2', 'u4', 'u3']));
      expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
      expect(find.byKey(const Key('communityRow-u4')), findsOneWidget);
      await openPerson(tester, 'u4');
      await tapKey(tester, 'personRemove');
      await tester.tap(find.byKey(const Key('personRemoveConfirm')));
      await tester.pumpAndSettle();
      expect(count(api, 'remove:'), 1);
      expect(count(api, 'people:'), 3, reason: 'no list request after an action that worked');
      expect(find.byKey(const Key('communityRow-u1')), findsOneWidget, reason: 'page 1 is still there');
      expect(find.byKey(const Key('communityRow-u2')), findsOneWidget);
      expect(find.byKey(const Key('communityRemovedRow-u4')), findsOneWidget);
      expect(find.byKey(const Key('communityLoadMore')), findsOneWidget, reason: 'the cursor is where it was');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Restore on a row of page 3: three pages stay, the row leaves, no list request', (tester) async {
      final api = await threePages(tester);
      expect(find.byKey(const Key('communityRemovedRow-u3')), findsOneWidget);
      await tester.tap(find.byKey(const Key('communityRestore-u3')));
      await tester.pumpAndSettle();
      expect(count(api, 'restore:'), 1);
      expect(count(api, 'people:'), 3);
      expect(find.byKey(const Key('communityRemovedRow-u3')), findsNothing);
      expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
      expect(find.byKey(const Key('communityRow-u2')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a 404 on Restore: the neutral message and the list is fetched again', (tester) async {
      final api = await threePages(tester, setup: (a) => a.staffActionError = ApiException(404, 'Person not found'));
      final t = await strings('en');
      await tester.tap(find.byKey(const Key('communityRestore-u3')));
      await tester.pumpAndSettle();
      expect(find.text(t.communityGone), findsOneWidget);
      expect(count(api, 'people:'), 4, reason: 'a refusal fetches the list again');
      expect(find.byKey(const Key('communityRow-u1')), findsOneWidget);
      expect(find.byKey(const Key('communityRow-u2')), findsNothing, reason: 'it is page 1 again');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Remove post on page 3: three pages stay, the post shows as removed, no list request', (tester) async {
      final api = await open(tester, setup: (a) => a.postsPageSize = 1);
      await toPosts(tester);
      await tapKey(tester, 'communityPostsLoadMore');
      await tapKey(tester, 'communityPostsLoadMore');
      expect(count(api, 'posts:'), 3);
      await tapKey(tester, 'communityPostRemove-p3');
      await tester.tap(find.byKey(const Key('communityPostRemoveConfirm')));
      await tester.pumpAndSettle();
      expect(count(api, 'removePost:'), 1);
      expect(count(api, 'posts:'), 3);
      expect(find.byKey(const Key('communityPostRemoved-p3')), findsOneWidget);
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a 404 on Remove post: the neutral message and the list is fetched again', (tester) async {
      final api = await open(tester, setup: (a) {
        a.postsPageSize = 1;
        a.staffActionError = ApiException(404, 'Post not found');
      });
      await toPosts(tester);
      await tapKey(tester, 'communityPostsLoadMore');
      expect(count(api, 'posts:'), 2);
      await tapKey(tester, 'communityPostRemove-p1');
      await tester.tap(find.byKey(const Key('communityPostRemoveConfirm')));
      await tester.pumpAndSettle();
      final t = await strings('en');
      expect(find.text(t.communityGone), findsOneWidget);
      expect(count(api, 'posts:'), 3);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a second tap on Remove while the confirmation is opening opens one confirmation', (tester) async {
      await open(tester);
      await openPerson(tester, 'u1');
      await tester.ensureVisible(find.byKey(const Key('personRemove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('personRemove')));
      await tester.tap(find.byKey(const Key('personRemove')), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('personRemoveConfirmText'), skipOffstage: false), findsOneWidget);
      final t = await strings('en');
      await tester.tap(find.text(t.cancel));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('personRemoveConfirmText'), skipOffstage: false), findsNothing, reason: 'there was only one');
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a page that arrives after an action keeps the action: a restored row does not come back', (tester) async {
    final api = await open(tester, setup: (a) {
      a.peoplePageSize = 1;
      final by = {for (final r in a.people) r['userId'] as String: r};
      a.people
        ..clear()
        ..addAll([for (final i in ['u3', 'u1', 'u2', 'u4']) by[i]!]);
    });
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsOneWidget);
    final gate = Completer<void>();
    api.peopleGate = gate;
    await tester.tap(find.byKey(const Key('communityLoadMore')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('communityRestore-u3')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsNothing, reason: 'restored: the row leaves at once');
    gate.complete();
    await tester.pumpAndSettle();
    // The fake pages by offset, so which neighbour arrives depends on the restore; what matters is that one was added.
    final added = find.byKey(const Key('communityRow-u1')).evaluate().length + find.byKey(const Key('communityRow-u2')).evaluate().length;
    expect(added, 1, reason: 'the page that was loading is added');
    expect(find.byKey(const Key('communityRemovedRow-u3')), findsNothing, reason: 'and does not bring the restored row back');
    await tester.pumpWidget(const SizedBox());
  });

  group('pulling down also refreshes the event settings', () {
    Future<void> pull(WidgetTester t) async {
      await t.fling(find.byKey(const Key('communityList')), const Offset(0, 400), 1000);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
    }

    testWidgets('community still on: the tab stays, the settings and the list are fetched once more', (tester) async {
      final api = await open(tester);
      final before = api.detailCalls;
      await pull(tester);
      expect(api.detailCalls, before + 1);
      expect(count(api, 'people:'), 2);
      expect(find.byKey(const Key('tabCommunity')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('community switched off in the portal: the tab leaves with a short message', (tester) async {
      final api = await open(tester);
      final t = await strings('en');
      api.communityOn = false;
      await pull(tester);
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
      expect(find.byKey(const Key('communityList')), findsNothing);
      expect(find.text(t.communityUnavailable), findsOneWidget);
      expect(find.byKey(const Key('tabGuests')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the person may not see it any more (the settings are refused): the tab leaves with a short message', (tester) async {
      final api = await open(tester);
      final t = await strings('en');
      api.detailError = ApiException(403, 'Forbidden');
      await pull(tester);
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
      expect(find.text(t.communityUnavailable), findsOneWidget);
      expect(find.byKey(const Key('tabGuests')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the settings fail for another reason (500): the tab stays', (tester) async {
      final api = await open(tester);
      api.detailError = ApiException(500, 'down');
      await pull(tester);
      expect(find.byKey(const Key('tabCommunity')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('community data is memory-only and dropped', () {
    testWidgets('prefs keys unchanged but org_selected; no name in any value', (tester) async {
      final api = await open(tester);
      final prefs = await SharedPreferences.getInstance();
      final keys = {...prefs.getKeys()};
      await openPerson(tester, 'u1');
      await tapKey(tester, 'personClose');
      await toPosts(tester);
      await tapKey(tester, 'communityPostsLoadMore');
      await tapKey(tester, 'communityViewPeople');
      await tester.enterText(find.byKey(const Key('communitySearch')), 'mya');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(count(api, 'person:'), 1);
      expect(prefs.getKeys(), keys);
      expect(keys.difference({'org_lang', 'org_selected'}), isEmpty);
      for (final k in prefs.getKeys()) {
        final v = '${prefs.get(k)}';
        expect(v.contains('Aye') || v.contains('Acme') || v.contains('aye@'), isFalse, reason: k);
      }
      await tester.pumpWidget(const SizedBox());
    });

    test('the community code never touches disk or a network image cache', () {
      for (final f in ['lib/app/community_providers.dart', 'lib/screens/event/community_tab.dart', 'lib/screens/event/person_sheet.dart']) {
        final src = File(f).readAsStringSync();
        for (final bad in ['SharedPreferences', 'prefsProvider', 'dart:io', 'File(', 'NetworkImage', 'CachedNetworkImage', 'Image.network', 'FileImage', 'path_provider', 'hive', 'sqflite']) {
          expect(src.contains(bad), isFalse, reason: '$f uses $bad');
        }
      }
    });

    testWidgets('sign-out: the old names never show, even when the next sign-in is held open or fails', (tester) async {
      final api = await open(tester);
      final c = containerOf(tester);
      final epoch = c.read(sessionEpochProvider);
      final k1 = c.read(communityKeyProvider('e1'))!;
      final stale = c.listen(staffPeopleProvider(k1), (_, __) {}); // something still holds the old provider
      expect(find.text('Aye Aye Khin'), findsOneWidget);
      await c.read(sessionProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(find.text('Aye Aye Khin'), findsNothing);
      expect(c.read(sessionEpochProvider), greaterThan(epoch));

      // sign in again, with the people request held open
      final gate = Completer<void>();
      api.peopleGate = gate;
      await c.read(sessionProvider.notifier).signIn('owner@yl.test', 'secret-123');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inya Lake Live o1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tabCommunity')));
      await tester.pump(const Duration(milliseconds: 200));
      final k2 = c.read(communityKeyProvider('e1'))!;
      expect(k2, isNot(k1));
      expect(find.text('Aye Aye Khin'), findsNothing, reason: 'held open: no earlier names');
      expect(ownedValue(stale.read(), k2), isNull, reason: 'the old provider\'s value belongs to nobody now');
      expect(ownedValue(c.read(staffPeopleProvider(k2)), k2), isNull);

      // and when the new fetch fails
      api.peopleError = ApiException(500, 'down');
      gate.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Aye Aye Khin'), findsNothing, reason: 'failed: no earlier names');
      expect(ownedValue(stale.read(), k2), isNull);
      expect(ownedValue(c.read(staffPeopleProvider(k2)), k2), isNull);
      stale.close();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('session expiry: gone, and the held old provider reads as nothing', (tester) async {
      final api = await open(tester);
      final c = containerOf(tester);
      final k1 = c.read(communityKeyProvider('e1'))!;
      final stale = c.listen(staffPeopleProvider(k1), (_, __) {});
      await openPerson(tester, 'u1');
      final person = c.listen(staffPersonProvider((k: k1, userId: 'u1')), (_, __) {});
      await tester.pumpAndSettle();
      expect(ownedValue(person.read(), k1), isNotNull);
      await api.expireSession();
      await tester.pumpAndSettle();
      expect(find.text('Aye Aye Khin'), findsNothing);
      expect(find.textContaining('aye@acme.test'), findsNothing);
      final k2 = (epoch: c.read(sessionEpochProvider), orgId: 'o1', eventId: 'e1');
      expect(ownedValue(stale.read(), k2), isNull);
      expect(ownedValue(person.read(), k2), isNull);
      expect(c.read(sessionEpochProvider), greaterThan(k1.epoch));
      stale.close();
      person.close();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('organization switch: nothing of the old organization, with the new fetch held open and failing; no fetch for the old one', (tester) async {
      final api = await open(tester);
      final c = containerOf(tester);
      final k1 = c.read(communityKeyProvider('e1'))!;
      final stale = c.listen(staffPeopleProvider(k1), (_, __) {});
      expect(find.text('Aye Aye Khin'), findsOneWidget);
      expect(ownedValue(stale.read(), k1), isNotNull);
      final before = api.calls.length;

      final gate = Completer<void>();
      api.peopleGate = gate;
      await c.read(selectedOrgIdProvider.notifier).select('o2');
      await tester.pump(const Duration(milliseconds: 200));
      final k2 = c.read(communityKeyProvider('e1'))!;
      expect(k2.orgId, 'o2');
      expect(find.text('Aye Aye Khin'), findsNothing, reason: 'new fetch held open: the old organization\'s people are not shown');
      expect(ownedValue(stale.read(), k2), isNull);
      expect(ownedValue(c.read(staffPeopleProvider(k2)), k2), isNull);
      api.peopleError = ApiException(500, 'down');
      gate.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Aye Aye Khin'), findsNothing, reason: 'new fetch failed: still nothing of the old organization');
      expect(ownedValue(stale.read(), k2), isNull);
      expect(ownedValue(c.read(staffPeopleProvider(k2)), k2), isNull);
      expect(api.calls.skip(before).where((x) => x.startsWith('people:') && x.endsWith(':org=o1')), isEmpty, reason: 'the old key is never fetched again');
      stale.close();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a value for one event is unreadable for another event of the same organization', (tester) async {
      await open(tester);
      final c = containerOf(tester);
      final k1 = c.read(communityKeyProvider('e1'))!;
      final loaded = c.read(staffPeopleProvider(k1));
      expect(ownedValue(loaded, k1), isNotNull);
      final other = (epoch: k1.epoch, orgId: k1.orgId, eventId: 'e2');
      expect(ownedValue(loaded, other), isNull);
      expect(ownedValue(loaded, (epoch: k1.epoch + 1, orgId: k1.orgId, eventId: 'e1')), isNull);
      expect(ownedValue(loaded, (epoch: k1.epoch, orgId: 'o2', eventId: 'e1')), isNull);
      expect(ownedValue(loaded, null), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
