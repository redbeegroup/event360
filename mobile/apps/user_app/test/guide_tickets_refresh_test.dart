import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user_app/screens/event_guide_screen.dart';

import 'conference_guide_test.dart' show cTicket, confNow, conferenceJson;
import 'event_guide_test.dart' show GuideApi, festivalJson, festivalNow, pumpGuide, reveal, ticketJson;

const _g1 = {'id': 'g1', 'name': 'Delegates', 'nameMy': null, 'color': '#2E7D32'};
const _g2 = {'id': 'g2', 'name': 'Speakers', 'nameMy': null, 'color': '#1565C0'};

void Function(GuideApi) _setup({List<Map<String, dynamic>> groups = const [_g1]}) => (a) {
      a.eventData['conf'] = conferenceJson();
      a.tickets = [cTicket('tk-conf-1', groups: groups)];
    };

Finder _in(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

Future<void> _pull(WidgetTester tester) async {
  await tester.fling(find.byKey(const Key('guideList')), const Offset(0, 400), 1000);
  await tester.pumpAndSettle();
}

Future<void> _top(WidgetTester tester) async {
  await tester.drag(find.byKey(const Key('guideList')), const Offset(0, 3000));
  await tester.pumpAndSettle();
}

void main() {
  group('the guide refreshes the ticket list too', () {
    testWidgets('pull to refresh: a group move reaches the labels and My programme, with no spinner or redirect in between', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: _setup(), route: '/event/conf/guide');
      expect(_in('guideTicketGroups-tk-conf-1', 'Delegates'), findsOneWidget);
      expect(_in('guideNext', 'Delegate workshop'), findsOneWidget);
      h.api.tickets = [cTicket('tk-conf-1', groups: [_g2])]; // the organizer moved her
      final gate = Completer<void>();
      h.api.ticketGate = gate;
      final calls = h.api.ticketCalls;
      await tester.fling(find.byKey(const Key('guideList')), const Offset(0, 400), 1000);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(h.api.ticketCalls, calls + 1);
      expect(find.byKey(const Key('guideList')), findsOneWidget, reason: 'the guide stays while the list reloads');
      expect(find.byKey(const Key('guideShowTicket')), findsOneWidget);
      expect(_in('guideTicketGroups-tk-conf-1', 'Delegates'), findsOneWidget, reason: 'the current list stays until the new one arrives');
      gate.complete();
      h.api.ticketGate = null;
      await tester.pumpAndSettle();
      await _top(tester);
      expect(_in('guideTicketGroups-tk-conf-1', 'Speakers'), findsOneWidget);
      expect(_in('guideTicketGroups-tk-conf-1', 'Delegates'), findsNothing);
      await reveal(tester, find.byKey(const Key('guideMyProgramme')));
      expect(_in('guideNext', 'Speaker briefing'), findsOneWidget);
      expect(_in('guideNext', 'Delegate workshop'), findsNothing);
      await h.finish();
    });

    testWidgets('the five-minute timer does the same', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: _setup(), route: '/event/conf/guide');
      h.api.tickets = [cTicket('tk-conf-1', groups: [_g2])];
      h.now = () => confNow.add(const Duration(minutes: 5));
      await tester.pump(guideRefreshInterval);
      await tester.pumpAndSettle();
      await _top(tester);
      expect(_in('guideTicketGroups-tk-conf-1', 'Speakers'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a failed reload keeps the list and the guide in place', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: _setup(), route: '/event/conf/guide');
      h.api.tickets = [cTicket('tk-conf-1', groups: [_g2])];
      h.api.ticketsError = ApiException(500, 'down');
      await _pull(tester);
      await _top(tester);
      expect(find.byKey(const Key('guideList')), findsOneWidget);
      expect(find.byKey(const Key('guideShowTicket')), findsOneWidget);
      expect(_in('guideTicketGroups-tk-conf-1', 'Delegates'), findsOneWidget);
      h.api.ticketsError = null;
      await _pull(tester);
      await _top(tester);
      expect(_in('guideTicketGroups-tk-conf-1', 'Speakers'), findsOneWidget, reason: 'and the next refresh recovers');
      await h.finish();
    });

    testWidgets('resume does not hammer the endpoint: a pull, then a quick resume, fetches the tickets once', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: _setup(), route: '/event/conf/guide');
      final calls = h.api.ticketCalls;
      await _pull(tester);
      expect(h.api.ticketCalls, calls + 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(h.api.ticketCalls, calls + 1, reason: 'under a minute since the last fetch');
      h.now = () => confNow.add(const Duration(minutes: 3));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(h.api.ticketCalls, calls + 2, reason: 'a long time away: the list is fetched again');
      await h.finish();
    });

    testWidgets('a switch-off event: the guide refresh still works, and the list is fetched too', (tester) async {
      final h = await pumpGuide(tester, now: festivalNow, setup: (a) {
        a.eventData['fest'] = festivalJson();
        a.tickets = [ticketJson('tk-fest', 'fest', starts: Duration.zero, length: const Duration(hours: 52))];
      }, route: '/event/fest/guide');
      final raw = h.api.rawCalls, tickets = h.api.ticketCalls;
      await _pull(tester);
      expect(h.api.rawCalls, raw + 1);
      expect(h.api.ticketCalls, tickets + 1);
      expect(find.byKey(const Key('guideTitle')), findsOneWidget);
      await h.finish();
    });

    testWidgets('offline, a refresh leaves the tickets alone', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: _setup(), route: '/event/conf/guide');
      h.api.offline = true;
      await _pull(tester);
      final calls = h.api.ticketCalls;
      await _pull(tester);
      expect(h.api.ticketCalls, calls, reason: 'the guide is on its saved copy: no ticket request');
      await h.finish();
    });
  });
}
