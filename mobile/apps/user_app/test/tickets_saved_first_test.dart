import 'dart:async';
import 'dart:convert';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:user_app/app/guide_providers.dart';
import 'package:user_app/app/providers.dart';
import 'package:user_app/screens/event_guide_screen.dart';

import 'event_guide_test.dart' hide main;

/// The ticket cache as this build writes it.
String tagged(String owner, List<Map<String, dynamic>> tickets) =>
    jsonEncode({'owner': owner, 'tickets': tickets.map((j) => MyTicket.fromApi(j).toJson()).toList()});

/// A header.payload.signature token whose `sub` is [userId].
String jwtFor(String userId) => 'e30.${base64Url.encode(utf8.encode(jsonEncode({'sub': userId}))).replaceAll('=', '')}.sig';

final concertTicket = ticketJson('tk-concert-1', 'concert');
final jazzTicket = ticketJson('tk-jazz-1', 'jazz', starts: const Duration(days: 5));

const updatingKey = Key('ticketsUpdating');
const concertGroup = Key('ticketGroup-concert');

String? ticketCache(Harness h) => h.prefs.getString(MyTicketsNotifier.cacheKey);

/// Lets frames through without waiting for held requests (spinners never settle).
Future<void> frames(WidgetTester tester, [int n = 5]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Opens the concert ticket from the Tickets tab and checks its QR code.
Future<void> expectQrOpens(Harness h) async {
  await h.tester.tap(find.byKey(const Key('ticketHeader-concert')));
  await h.tester.pumpAndSettle();
  expect(find.text('Show this QR code at the entrance'), findsOneWidget);
}

/// A session check that fails with something no catch expects (it waits for [gate] first).
class _FailingSession extends SessionNotifier {
  _FailingSession(this.gate);
  final Completer<void> gate;
  @override
  Future<Me?> build() async {
    await gate.future;
    throw StateError('session check failed');
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  /// u1's phone: the tagged copy and the remembered id, a token the app cannot read (so the stored id says who this is), and both
  /// `/auth/me` and the ticket list held until the test lets them through.
  Future<(Harness, Completer<void>, Completer<void>)> slowStart(
    WidgetTester tester, {
    Map<String, Object>? prefs,
    String? token,
    void Function(GuideApi)? setup,
  }) async {
    final meGate = Completer<void>();
    final ticketGate = Completer<void>();
    final h = await pumpGuide(
      tester,
      now: base,
      settle: false,
      prefs: prefs ??
          {
            MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket]),
            SessionNotifier.userIdKey: 'u1',
            ...seedPrefs(saved: {'concert': (eventJson('concert', starts: const Duration(days: 3)), const [], base)}),
          },
      setup: (a) {
        setUpConcert(a);
        a.tickets = [concertTicket, jazzTicket];
        a.meGate = meGate;
        a.ticketGate = ticketGate;
        setup?.call(a);
      },
    );
    if (token != null) await h.api.tokensStore.save(token, 'r');
    h.router.go('/tickets');
    await frames(tester);
    return (h, meGate, ticketGate);
  }

  group('saved tickets first', () {
    testWidgets('the saved copy shows before /auth/me and the ticket list answer; the fresh list replaces it and is cached', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      final seeded = ticketCache(h);
      expect(h.container.read(sessionProvider).isLoading, isTrue);
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.byKey(updatingKey), findsOneWidget);
      expect(find.text('Updating…'), findsOneWidget);
      expect(find.text('Available offline'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      meGate.complete();
      await frames(tester);
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.byKey(updatingKey), findsOneWidget, reason: 'the ticket list has not answered yet');
      expect(ticketCache(h), seeded, reason: 'the cache is never written from the saved copy');

      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ticketGroup-jazz')), findsOneWidget);
      expect(find.byKey(updatingKey), findsNothing);
      expect(find.text('Available offline'), findsNothing);
      final written = jsonDecode(ticketCache(h)!) as Map<String, dynamic>;
      expect(written['owner'], 'u1');
      expect(written['tickets'], hasLength(2));
      await h.finish();
    });

    testWidgets('the token\'s sub alone (no stored id) is enough to show the saved copy at once', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester, prefs: {MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket])}, token: jwtFor('u1'));
      h.container.invalidate(myTicketsProvider); // the token was saved after the first build
      await frames(tester);
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.byKey(updatingKey), findsOneWidget);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(updatingKey), findsNothing);
      await h.finish();
    });

    for (final (name, error) in [
      ('a 5xx', ApiException(503, 'HTTP 503') as Object),
      ('a timeout', ApiException(null, 'Network error')),
      ('a 500 with a body', ApiException(500, 'Internal server error')),
      ('an unreadable answer', const FormatException('bad body')),
    ]) {
      testWidgets('$name keeps the saved copy, labelled, and the Updating line goes', (tester) async {
        final (h, meGate, ticketGate) = await slowStart(tester, setup: (a) => a.ticketsError = error);
        final seeded = ticketCache(h);
        expect(find.byKey(concertGroup), findsOneWidget);
        meGate.complete();
        ticketGate.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(concertGroup), findsOneWidget);
        expect(find.text('Available offline'), findsOneWidget);
        expect(find.byKey(updatingKey), findsNothing);
        expect(find.text('Retry'), findsNothing);
        expect(ticketCache(h), seeded);
        await h.finish();
      });
    }

    testWidgets('a 5xx with no early display (unreadable token, no stored id) also falls back to the saved copy', (tester) async {
      // The id is only learned from /auth/me, so nothing shows before it answers; the slower fallback still applies.
      final (h, meGate, ticketGate) = await slowStart(tester, prefs: {MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket])}, setup: (a) {
        a.ticketsError = ApiException(502, 'HTTP 502');
      });
      expect(find.byKey(concertGroup), findsNothing);
      expect(h.container.read(myTicketsProvider.notifier).updating, isFalse);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.text('Available offline'), findsOneWidget);
      expect(find.byKey(updatingKey), findsNothing);
      await h.finish();
    });

    testWidgets('a 5xx after the session is already loaded (a refresh, no early display) falls back to the saved copy', (tester) async {
      final h = await pumpGuide(tester, now: base, setup: (a) => a.tickets = [concertTicket]);
      h.router.go('/tickets');
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsOneWidget);
      h.api.ticketsError = ApiException(502, 'HTTP 502');
      await h.container.read(myTicketsProvider.notifier).refresh();
      await tester.pump();
      expect(h.container.read(myTicketsProvider.notifier).updating, isFalse, reason: 'a list for this user is already showing');
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.text('Available offline'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a 5xx with nothing saved is an error with a retry, not an empty list', (tester) async {
      final h = await pumpGuide(tester, now: base, setup: (a) => a.ticketsError = ApiException(503, 'HTTP 503'));
      h.router.go('/tickets');
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Available offline'), findsNothing);
      await h.finish();
    });

    testWidgets('a 401 from the ticket list drops the saved copy', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester, setup: (a) => a.ticketsError = ApiException(401, 'Unauthorized'));
      expect(find.byKey(concertGroup), findsOneWidget);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsNothing);
      expect(find.byKey(updatingKey), findsNothing);
      expect(find.text('Available offline'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      // Nor does the QR open from what was on screen.
      h.router.push('/ticket/tk-concert-1');
      await tester.pumpAndSettle();
      expect(find.text('Show this QR code at the entrance'), findsNothing);
      await h.finish();
    });

    testWidgets('a 401 from /auth/me (signed out) drops the saved copy', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester, setup: (a) => a.meError = ApiException(401, 'Unauthorized'));
      final seeded = ticketCache(h);
      expect(find.byKey(concertGroup), findsOneWidget);
      meGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsNothing);
      expect(ticketCache(h), seeded, reason: 'a session that merely ended keeps the copy on disk, hidden');
      expect(h.prefs.getString(SessionNotifier.userIdKey), 'u1');
      expect(find.byKey(updatingKey), findsNothing);
      expect(h.container.read(sessionProvider).value, isNull);
      expect(find.text('Sign in'), findsWidgets);
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsNothing);
      await h.finish();
    });

    testWidgets('the session resolving to a different user drops the early list before anything else is shown', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester, setup: (a) {
        a.meId = 'u2';
        a.tickets = [];
      });
      expect(find.byKey(concertGroup), findsOneWidget);
      meGate.complete();
      await frames(tester, 2); // u2's ticket list is still held: nothing but the drop can have happened
      expect(find.byKey(concertGroup), findsNothing);
      expect(find.byKey(updatingKey), findsNothing);
      expect(h.container.read(myTicketsProvider.notifier).owner, isNull);
      // The guide and the QR do not open from it either.
      expect(
        guideAccessOf(
          session: h.container.read(sessionProvider),
          tickets: h.container.read(myTicketsProvider),
          idOrSlug: 'concert',
          ticketsOwner: h.container.read(myTicketsProvider.notifier).owner,
          ticketsEarly: h.container.read(myTicketsProvider.notifier).updating,
        ).access,
        isNot(GuideAccess.allowed),
      );
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsNothing);
      expect(ticketCache(h), isNot(contains('tk-concert-1')));
      await h.finish();
    });

    testWidgets('sign-out while the saved copy is showing drops it and the Updating line', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      expect(find.byKey(updatingKey), findsOneWidget);
      meGate.complete();
      await frames(tester);
      await h.container.read(sessionProvider.notifier).signOut();
      await frames(tester);
      expect(find.byKey(concertGroup), findsNothing);
      expect(find.byKey(updatingKey), findsNothing);
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(concertGroup), findsNothing);
      expect(ticketCache(h), isNull);
      await h.finish();
    });

    for (final (name, error) in [('a FormatException', const FormatException('<html>') as Object), ('a TypeError', TypeError())]) {
      testWidgets('/auth/me failing with $name (a captive portal) after the early copy: the copy stays, labelled, still signed in', (tester) async {
        final (h, meGate, ticketGate) = await slowStart(tester, setup: (a) {
          a.meErrorAny = error;
          a.ticketsError = error;
        });
        expect(find.byKey(updatingKey), findsOneWidget);
        meGate.complete();
        ticketGate.complete();
        await tester.pumpAndSettle();
        expect(h.container.read(sessionProvider).value?.id, 'u1');
        expect(find.byKey(concertGroup), findsOneWidget);
        expect(find.text('Available offline'), findsOneWidget);
        expect(find.byKey(updatingKey), findsNothing);
        expect(find.text('Sign in'), findsNothing);
        await expectQrOpens(h);
        await h.finish();
      });
    }

    testWidgets('/auth/me failing with a non-API error and no early copy: the existing fallback path', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester, prefs: {...seedPrefs(tickets: [concertTicket]), SessionNotifier.userIdKey: 'u1'}, setup: (a) {
        a.meErrorAny = const FormatException('<html>');
        a.ticketsError = const FormatException('<html>');
      });
      expect(find.byKey(concertGroup), findsNothing, reason: 'an untagged copy is not shown early');
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(h.container.read(sessionProvider).value?.id, 'u1');
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.text('Available offline'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a session check that errors anyway: the proven early copy stays, labelled; without one the list is an error', (tester) async {
      for (final early in [true, false]) {
        final gate = Completer<void>();
        final h = await pumpGuide(
          tester,
          now: base,
          settle: false,
          prefs: {MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket]), if (early) SessionNotifier.userIdKey: 'u1'},
          setup: (a) => a.tickets = [concertTicket],
          extraOverrides: (_, _) => [sessionProvider.overrideWith(() => _FailingSession(gate))],
        );
        h.router.go('/tickets');
        await frames(tester);
        final notifier = h.container.read(myTicketsProvider.notifier);
        expect(notifier.updating, early);
        gate.complete();
        await frames(tester);
        final tickets = h.container.read(myTicketsProvider);
        expect(notifier.updating, isFalse);
        expect(h.api.ticketCalls, 0);
        if (early) {
          expect(tickets.hasError, isFalse);
          expect(tickets.value!.single.id, 'tk-concert-1');
          expect(notifier.fromCache, isTrue);
          expect(notifier.owner, 'u1');
        } else {
          expect(tickets.hasError, isTrue);
          expect(notifier.owner, isNull);
        }
        await h.finish();
      }
    });

    testWidgets('the Happening today card shows from the early copy while the session check is pending', (tester) async {
      final todayTicket = ticketJson('tk-today-1', 'today', starts: const Duration(hours: 1));
      final (h, meGate, ticketGate) = await slowStart(tester, prefs: {MyTicketsNotifier.cacheKey: tagged('u1', [todayTicket]), SessionNotifier.userIdKey: 'u1'}, setup: (a) {
        a.tickets = [todayTicket];
      });
      expect(h.container.read(sessionProvider).isLoading, isTrue);
      expect(find.byKey(const Key('todayCard-today')), findsOneWidget);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('todayCard-today')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a build replaced while the early copy reads the token (pull-to-refresh) writes nothing stale; Updating clears', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      final seeded = ticketCache(h);
      expect(find.byKey(updatingKey), findsOneWidget);
      // A refresh while the session check is pending: the new build drops the list and waits on the token.
      final tokenGate = h.api.tokenGate = Completer<void>();
      await h.container.read(myTicketsProvider.notifier).refresh();
      h.container.read(myTicketsProvider);
      await frames(tester);
      // ...and another one replaces it before the token answers.
      h.container.invalidate(myTicketsProvider);
      h.container.read(myTicketsProvider);
      await frames(tester);
      expect(find.byKey(updatingKey), findsNothing);
      expect(h.container.read(myTicketsProvider.notifier).owner, isNull);
      h.api.tokenGate = null;
      tokenGate.complete();
      await frames(tester);
      expect(find.byKey(concertGroup), findsOneWidget);
      expect(find.byKey(updatingKey), findsOneWidget);
      expect(ticketCache(h), seeded);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(h.api.ticketCalls, 1, reason: 'the replaced builds never fetch');
      expect(find.byKey(updatingKey), findsNothing);
      expect(find.byKey(const Key('ticketGroup-jazz')), findsOneWidget);
      expect((jsonDecode(ticketCache(h)!) as Map)['tickets'], hasLength(2));
      await h.finish();
    });

    group('no early display', () {
      for (final (name, prefs, token) in [
        ('a copy tagged for another user', {MyTicketsNotifier.cacheKey: tagged('u9', [concertTicket]), SessionNotifier.userIdKey: 'u1'}, null),
        ('an untagged (older build) copy', {...seedPrefs(tickets: [concertTicket]), SessionNotifier.userIdKey: 'u1'}, null),
        ('a copy whose owner was not known', {MyTicketsNotifier.cacheKey: tagged('', [concertTicket]), SessionNotifier.userIdKey: 'u1'}, null),
        ('an unknown user id (unreadable token, no stored id)', {MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket])}, null),
        ('a token of someone else', {MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket]), SessionNotifier.userIdKey: 'u1'}, jwtFor('u9')),
      ]) {
        testWidgets(name, (tester) async {
          final (h, meGate, ticketGate) = await slowStart(tester, prefs: prefs, token: token);
          if (token != null) {
            h.container.invalidate(myTicketsProvider);
            await frames(tester);
          }
          expect(find.byKey(concertGroup), findsNothing);
          expect(find.byKey(updatingKey), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          h.router.go('/event/concert/guide');
          await frames(tester);
          expect(find.byKey(const Key('guideList')), findsNothing);
          meGate.complete();
          ticketGate.complete();
          await tester.pumpAndSettle();
          await h.finish();
        });
      }

      testWidgets('no token: nothing shows', (tester) async {
        final meGate = Completer<void>();
        final h = await pumpGuide(tester, signedIn: false, settle: false, prefs: {MyTicketsNotifier.cacheKey: tagged('u1', [concertTicket]), SessionNotifier.userIdKey: 'u1'}, setup: (a) {
          a.meGate = meGate;
          a.ticketGate = Completer<void>();
        });
        h.router.go('/tickets');
        await frames(tester);
        expect(find.byKey(concertGroup), findsNothing);
        expect(find.byKey(updatingKey), findsNothing);
        meGate.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(concertGroup), findsNothing);
        await h.finish();
      });
    });

    testWidgets('the ticket screen opens from the early list with its QR, no spinner', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      await tester.tap(find.byKey(const Key('ticketHeader-concert')));
      await frames(tester, 10);
      expect(find.text('Show this QR code at the entrance'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Show this QR code at the entrance'), findsOneWidget);
      await h.finish();
    });

    testWidgets('the guide opens from the early list while the session is still loading', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      expect(h.container.read(sessionProvider).isLoading, isTrue);
      h.router.go('/event/concert/guide');
      await frames(tester, 10);
      expect(find.byType(EventGuideScreen), findsOneWidget);
      expect(find.byKey(const Key('guideList')), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('guideList')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a ticket missing from the early list waits for the live list (guide and QR), then opens from it', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      h.api.eventData['jazz'] = eventJson('jazz', starts: const Duration(days: 5));
      h.router.go('/event/jazz/guide');
      await frames(tester, 10);
      expect(find.byType(EventGuideScreen), findsOneWidget, reason: 'not sent away: the saved copy may predate the ticket');
      expect(find.byKey(const Key('guideList')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      h.router.go('/ticket/tk-jazz-1');
      await frames(tester, 10);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Show this QR code at the entrance'), findsOneWidget);
      h.router.go('/event/jazz/guide');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('guideList')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a guide link for an event neither list holds a ticket for goes to the event page once the live list answers', (tester) async {
      final (h, meGate, ticketGate) = await slowStart(tester);
      h.router.go('/event/other/guide');
      await frames(tester, 10);
      meGate.complete();
      ticketGate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(EventGuideScreen), findsNothing);
      await h.finish();
    });
  });

  group('guideAccessOf and the early list', () {
    final list = [MyTicket.fromApi(concertTicket)];
    const loading = AsyncLoading<Me?>();

    test('while the session loads, only an early list with a known owner opens the guide', () {
      GuideAccess access({required bool early, String? owner, AsyncValue<List<MyTicket>>? tickets}) => guideAccessOf(
            session: loading,
            tickets: tickets ?? AsyncData(list),
            idOrSlug: 'concert',
            ticketsOwner: owner,
            ticketsEarly: early,
          ).access;
      expect(access(early: true, owner: 'u1'), GuideAccess.allowed);
      expect(access(early: false, owner: 'u1'), GuideAccess.loading);
      expect(access(early: true, owner: null), GuideAccess.loading);
      expect(access(early: true, owner: ''), GuideAccess.loading);
      expect(access(early: true, owner: 'u1', tickets: const AsyncLoading()), GuideAccess.loading);
    });

    test('once the session is known the owner must match it, early or not', () {
      expect(
        guideAccessOf(session: AsyncData(Me(id: 'u2', phone: null)), tickets: AsyncData(list), idOrSlug: 'concert', ticketsOwner: 'u1', ticketsEarly: true).access,
        GuideAccess.loading,
      );
    });
  });
}
