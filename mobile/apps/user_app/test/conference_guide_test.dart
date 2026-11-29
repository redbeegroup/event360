import 'dart:async';
import 'dart:convert';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user_app/app/providers.dart';
import 'package:user_app/screens/event_detail_screen.dart';
import 'package:user_app/screens/event_guide_screen.dart';
import 'package:user_app/screens/login_screen.dart';

import 'event_guide_test.dart' show GuideApi, Harness, at, base, eventJson, festivalJson, goldButtons, liveStream, pumpGuide, seedPrefs, ticketJson;

// ───── Fixtures: a two-day conference with two groups ─────

const _g1 = {'id': 'g1', 'name': 'Delegates', 'nameMy': 'ကိုယ်စားလှယ်များ', 'color': '#2E7D32'};
const _g2 = {'id': 'g2', 'name': 'Speakers', 'nameMy': null, 'color': '#1565C0'};

Map<String, dynamic> cSession(String id, String title, Duration from, Duration to, {String? kind, String? kindMy, String? location, List<String> groups = const [], List<String> performers = const [], Map<String, dynamic> extra = const {}}) => {
      'id': id,
      'title': title,
      'titleMy': null,
      'location': location,
      'startsAt': at(from),
      'endsAt': at(to),
      'kind': kind,
      'kindMy': kindMy,
      'groupIds': groups,
      'performerIds': performers,
      ...extra,
    };

/// Thu 10 Dec 14:30 Yangon is `base`. c1 everyone, c2 delegates (every field), c3 speakers, c4 everyone on Fri, c5 plain on Fri.
Map<String, dynamic> conferenceJson({bool on = true}) => eventJson('conf', starts: Duration.zero, length: const Duration(hours: 52), extra: {
      'conferenceGuide': on,
      'groups': [_g1, _g2],
      'dayNotes': [
        {'day': '2026-12-10', 'title': 'Welcome day', 'titleMy': null, 'body': 'Registration is in the lobby.', 'bodyMy': null},
        {'day': '2026-12-12', 'title': 'Closing day', 'titleMy': null, 'body': 'Checkout by noon.', 'bodyMy': null},
      ],
      'performers': [
        {'id': 'p1', 'name': 'Daw Mya', 'nameMy': null, 'role': 'Chair', 'roleMy': null, 'bio': 'Leads the programme.', 'bioMy': null, 'photoUrl': null},
        {'id': 'p2', 'name': 'U Kyaw', 'nameMy': null, 'role': 'Economist', 'roleMy': null, 'bio': null, 'bioMy': null, 'photoUrl': null},
      ],
      'sessions': [
        cSession('c1', 'Opening keynote', Duration.zero, const Duration(hours: 2), kind: 'Keynote', location: 'Hall A'),
        cSession('c2', 'Delegate workshop', const Duration(hours: 3), const Duration(hours: 5), kind: 'Workshop', kindMy: 'အလုပ်ရုံဆွေးနွေးပွဲ', location: 'Room 2', groups: ['g1'], performers: ['p1', 'p2'], extra: {
          'doorsAt': at(const Duration(hours: 2, minutes: 30)),
          'dressCode': 'Smart casual',
          'note': 'Bring your badge',
          'description': 'A hands-on session for delegates.',
        }),
        cSession('c3', 'Speaker briefing', const Duration(hours: 6), const Duration(hours: 7), kind: 'Briefing', location: 'Green room', groups: ['g2']),
        cSession('c4', 'Day two panel', const Duration(hours: 24), const Duration(hours: 26), kind: 'Panel', location: 'Hall A', performers: ['p1']),
        cSession('c5', 'Plain session', const Duration(hours: 30), const Duration(hours: 31)),
      ],
    });

Map<String, dynamic> cTicket(String id, {List<Map<String, dynamic>> groups = const []}) => ticketJson(id, 'conf', starts: Duration.zero, length: const Duration(hours: 52), extra: {'groups': groups});

/// 30 minutes in: the keynote is on, the delegate workshop is next.
final confNow = base.add(const Duration(minutes: 30));

void Function(GuideApi) confSetup({bool on = true, List<Map<String, dynamic>>? tickets}) => (a) {
      a.eventData['conf'] = conferenceJson(on: on);
      a.tickets = tickets ?? [cTicket('tk-conf-1', groups: [_g1])];
    };

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Finder _within(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

void main() {
  group('switch off', () {
    testWidgets('the round-1 festival guide keeps its now/next block and gains no new key', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: (a) {
        a.eventData['fest'] = festivalJson();
        a.tickets = [ticketJson('tk-fest', 'fest', starts: Duration.zero, length: const Duration(hours: 52))];
      }, route: '/event/fest/guide');
      expect(find.byKey(const Key('guideNowNext')), findsOneWidget);
      for (final k in ['guideMyProgramme', 'guideFullProgramme', 'guideSection-myProgramme']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
      expect(find.byKey(const Key('guideFullSchedule')), findsOneWidget);
      await h.finish();
    });

    testWidgets('an event with the guide explicitly off shows no group labels or programme link', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: confSetup(on: false, tickets: [cTicket('tk-conf-1')]), route: '/event/conf/guide');
      expect(find.byKey(const Key('guideNowNext')), findsOneWidget);
      expect(find.byKey(const Key('guideMyProgramme')), findsNothing);
      expect(find.byKey(const Key('guideTicketGroups-tk-conf-1')), findsNothing);
      await h.finish();
    });
  });

  group('group labels', () {
    testWidgets('on the ticket row, the guide ticket row and the ticket screen', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: confSetup(tickets: [cTicket('tk-conf-1', groups: [_g1, _g2]), cTicket('tk-conf-2')]));
      await h.go('/tickets');
      expect(_within('ticketGroups-tk-conf-1', 'Delegates'), findsOneWidget);
      expect(_within('ticketGroups-tk-conf-1', 'Speakers'), findsOneWidget);
      expect(find.byKey(const Key('ticketGroups-tk-conf-2')), findsNothing, reason: 'no groups, no row of labels');
      await h.go('/ticket/tk-conf-1');
      expect(_within('ticketScreenGroups', 'Delegates'), findsOneWidget);
      expect(_within('ticketScreenGroups', 'Speakers'), findsOneWidget);
      await h.go('/ticket/tk-conf-2');
      expect(find.byKey(const Key('ticketScreenGroups')), findsNothing);
      await h.finish();
    });

    testWidgets('in Myanmar the group name follows the language', (tester) async {
      final h = await pumpGuide(tester, lang: 'my', now: confNow, setup: confSetup(), route: '/tickets');
      expect(_within('ticketGroups-tk-conf-1', 'ကိုယ်စားလှယ်များ'), findsOneWidget);
      await h.finish();
    });
  });

  group('my programme in the guide', () {
    testWidgets('replaces now/next in place: now, next, the holder group sessions, the link', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: confSetup(), route: '/event/conf/guide');
      expect(find.byKey(const Key('guideNowNext')), findsNothing);
      expect(find.byKey(const Key('guideMyProgramme')), findsOneWidget);
      expect(_within('guideNow', 'Opening keynote'), findsOneWidget);
      expect(_within('guideNext', 'Delegate workshop'), findsOneWidget);
      expect(_within('guideNext', 'Speaker briefing'), findsNothing, reason: 'the speakers group is not this holder\'s');
      expect(_within('guideNext', 'Day two panel'), findsOneWidget);
      expect(find.text('My programme'), findsOneWidget);
      expect(find.byKey(const Key('guideFullProgramme')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a holder with no groups sees the everyone sessions and the link to the full programme', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: confSetup(tickets: [cTicket('tk-conf-1')]), route: '/event/conf/guide');
      expect(_within('guideNow', 'Opening keynote'), findsOneWidget);
      expect(_within('guideNext', 'Day two panel'), findsOneWidget);
      expect(_within('guideNext', 'Delegate workshop'), findsNothing);
      expect(_within('guideNext', 'Speaker briefing'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('guideFullProgramme')));
      await tester.tap(find.byKey(const Key('guideFullProgramme')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('programmeAll')), findsOneWidget);
      await h.finish();
    });

    testWidgets('two tickets union their groups, and a transfer away shrinks my programme', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: confSetup(tickets: [cTicket('tk-conf-1', groups: [_g1]), cTicket('tk-conf-2', groups: [_g2])]), route: '/event/conf/guide');
      expect(_within('guideNext', 'Delegate workshop'), findsOneWidget);
      expect(_within('guideNext', 'Speaker briefing'), findsOneWidget);
      final api = h.api;
      api.tickets = [cTicket('tk-conf-1', groups: [_g1])]; // the second ticket was transferred away
      await h.container.read(myTicketsProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(_within('guideNext', 'Delegate workshop'), findsOneWidget);
      expect(_within('guideNext', 'Speaker briefing'), findsNothing);
      await h.finish();
    });

    testWidgets('a session row opens its page', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: confSetup(), route: '/event/conf/guide');
      await tester.tap(_within('guideNext', 'Delegate workshop'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      await h.finish();
    });

    testWidgets('the session list never makes a second gold button', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: (a) {
        confSetup()(a);
        a.streamData['conf'] = liveStream('c1');
      }, route: '/event/conf/guide');
      expect(goldButtons(tester).length, 1, reason: 'Show ticket only');
      await h.finish();
    });
  });

  group('programme screen', () {
    Future<Harness> open(WidgetTester tester, {String lang = 'en', DateTime? now}) =>
        pumpGuide(tester, lang: lang, now: now ?? confNow, setup: confSetup(), route: '/event/conf/guide/programme');

    testWidgets('tabs are the session days and the note days; the day note is on top', (tester) async {
      final h = await open(tester);
      for (final d in ['2026-12-10', '2026-12-11', '2026-12-12']) {
        expect(find.byKey(Key('programmeDayTab-$d')), findsOneWidget, reason: d);
      }
      expect(find.byKey(const Key('programmeDayTab-2026-12-13')), findsNothing);
      expect(_within('programmeDayNote', 'Welcome day'), findsOneWidget);
      expect(_within('programmeDayNote', 'Registration is in the lobby.'), findsOneWidget);
      final noteTop = tester.getTopLeft(find.byKey(const Key('programmeDayNote'))).dy;
      final rowTop = tester.getTopLeft(find.byKey(const Key('programmeRow-c1'))).dy;
      expect(noteTop, lessThan(rowTop));
      await h.finish();
    });

    testWidgets('opens on my programme; all sessions adds the other groups', (tester) async {
      final h = await open(tester);
      expect(find.byKey(const Key('programmeRow-c1')), findsOneWidget);
      expect(find.byKey(const Key('programmeRow-c2')), findsOneWidget);
      expect(find.byKey(const Key('programmeRow-c3')), findsNothing);
      await tester.tap(find.byKey(const Key('programmeAll')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('programmeRow-c3')), findsOneWidget);
      await tester.tap(find.byKey(const Key('programmeMine')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('programmeRow-c3')), findsNothing);
      await h.finish();
    });

    testWidgets('all sessions has every session across the days; a note-only day says so', (tester) async {
      final h = await open(tester);
      await tester.tap(find.byKey(const Key('programmeAll')));
      await tester.pumpAndSettle();
      final seen = <String>{};
      for (final d in ['2026-12-10', '2026-12-11', '2026-12-12']) {
        await tester.tap(find.byKey(Key('programmeDayTab-$d')));
        await tester.pumpAndSettle();
        for (final id in ['c1', 'c2', 'c3', 'c4', 'c5']) {
          if (find.byKey(Key('programmeRow-$id')).evaluate().isNotEmpty) seen.add(id);
        }
        if (d == '2026-12-12') {
          expect(_within('programmeDayNote', 'Closing day'), findsOneWidget);
          expect(find.byKey(const Key('programmeEmpty')), findsOneWidget);
        }
      }
      expect(seen, {'c1', 'c2', 'c3', 'c4', 'c5'});
      await h.finish();
    });

    testWidgets('a row shows time, type, title, location and group labels', (tester) async {
      final h = await open(tester);
      expect(_within('programmeRow-c2', 'Workshop'), findsOneWidget);
      expect(_within('programmeRow-c2', 'Delegate workshop'), findsOneWidget);
      expect(_within('programmeRow-c2', 'Room 2'), findsOneWidget);
      expect(_within('programmeRow-c2', 'Delegates'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('programmeRow-c2')), matching: find.textContaining('5:30')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a row opens the session page', (tester) async {
      final h = await open(tester);
      await tester.tap(find.byKey(const Key('programmeRow-c2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      await h.finish();
    });

    testWidgets('has no gold button; a switch-off event is sent back to the guide', (tester) async {
      final h = await open(tester);
      expect(goldButtons(tester), isEmpty);
      await h.finish();
      final h2 = await pumpGuide(tester, now: confNow, setup: confSetup(on: false), route: '/event/conf/guide/programme');
      expect(find.byType(EventGuideScreen), findsOneWidget);
      await h2.finish();
    });

    testWidgets('signed out goes to sign in', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(), route: '/event/conf/guide/programme');
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byKey(const Key('programmeAll')), findsNothing);
      await h.finish();
    });
  });

  group('session page', () {
    Future<Harness> open(WidgetTester tester, String id, {String lang = 'en', DateTime? now, void Function(GuideApi)? more, bool signedIn = true, String prefix = '/event/conf/guide/session/'}) =>
        pumpGuide(tester, signedIn: signedIn, lang: lang, now: now ?? confNow, setup: (a) {
          confSetup()(a);
          more?.call(a);
        }, route: '$prefix$id');

    testWidgets('shows every field', (tester) async {
      final h = await open(tester, 'c2');
      expect(find.text('Workshop'), findsOneWidget);
      expect(find.text('Delegate workshop'), findsWidgets);
      expect(find.textContaining('5:30'), findsWidgets);
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('sessionDoors')), matching: find.textContaining('Doors 5:00')), findsOneWidget);
      expect(find.text('Room 2'), findsOneWidget);
      expect(_within('sessionGroups', 'Delegates'), findsOneWidget);
      expect(find.text('What to wear'), findsOneWidget);
      expect(_within('sessionDressCode', 'Smart casual'), findsOneWidget);
      expect(_within('sessionNote', 'Bring your badge'), findsOneWidget);
      expect(find.text('A hands-on session for delegates.'), findsOneWidget);
      expect(find.text('Speakers'), findsOneWidget);
      expect(_within('sessionSpeaker-p1', 'Daw Mya'), findsOneWidget);
      expect(_within('sessionSpeaker-p1', 'Chair'), findsOneWidget);
      expect(_within('sessionSpeaker-p2', 'U Kyaw'), findsOneWidget);
      await h.finish();
    });

    testWidgets('shows only what the session has', (tester) async {
      final h = await open(tester, 'c5');
      expect(find.text('Plain session'), findsWidgets);
      for (final k in ['sessionKind', 'sessionLocation', 'sessionDescription', 'sessionDoors', 'sessionGroups', 'sessionDressCode', 'sessionNote', 'sessionWatch', 'sessionSpeaker-p1']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
      expect(find.text('What to wear'), findsNothing);
      expect(find.text('Speakers'), findsNothing);
      await h.finish();
    });

    testWidgets('works from the saved copy with no network: the programme and the session, without Watch', (tester) async {
      final h = await pumpGuide(
        tester,
        now: confNow,
        prefs: seedPrefs(tickets: [cTicket('tk-conf-1', groups: [_g1])], saved: {'conf': (conferenceJson(), [], base)}),
        setup: (a) => a.offline = true,
        route: '/event/conf/guide/programme',
      );
      expect(find.byKey(const Key('programmeRow-c2')), findsOneWidget);
      expect(find.byKey(const Key('programmeRow-c3')), findsNothing);
      await tester.tap(find.byKey(const Key('programmeRow-c2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      expect(find.byKey(const Key('sessionWatch')), findsNothing);
      await h.finish();
    });

    testWidgets('a session that is gone says so', (tester) async {
      final h = await open(tester, 'nope');
      expect(find.text('This session is no longer on the programme.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a speaker opens the sheet with their sessions; a session there opens its page', (tester) async {
      final h = await open(tester, 'c2');
      await tester.tap(find.byKey(const Key('sessionSpeaker-p1')));
      await tester.pumpAndSettle();
      expect(find.text('Leads the programme.'), findsOneWidget);
      expect(find.byKey(const Key('performerSession-c2')), findsOneWidget);
      expect(find.byKey(const Key('performerSession-c4')), findsOneWidget);
      expect(find.byKey(const Key('performerSession-c1')), findsNothing);
      await tester.tap(find.byKey(const Key('performerSession-c4')));
      await tester.pumpAndSettle();
      expect(find.text('Day two panel'), findsWidgets);
      expect(find.byKey(const Key('performerSession-c4')), findsNothing, reason: 'the sheet closed');
      await h.finish();
    });

    testWidgets('Watch is the gold button, only while the session is live', (tester) async {
      final live = await open(tester, 'c2', now: base.add(const Duration(hours: 3, minutes: 30)), more: (a) => a.streamData['conf'] = liveStream('c2'));
      expect(find.byKey(const Key('sessionWatch')), findsOneWidget);
      expect(goldButtons(tester).length, 1);
      await live.finish();

      final notLive = await open(tester, 'c2', more: (a) => a.streamData['conf'] = liveStream('c2', live: false));
      expect(find.byKey(const Key('sessionWatch')), findsNothing);
      expect(goldButtons(tester), isEmpty);
      await notLive.finish();

      final other = await open(tester, 'c3', more: (a) => a.streamData['conf'] = liveStream('c2'));
      expect(find.byKey(const Key('sessionWatch')), findsNothing);
      await other.finish();
    });

    testWidgets('the public page needs no ticket and shows the session without anything personal', (tester) async {
      final h = await open(tester, 'c2', signedIn: false, prefix: '/event/conf/session/');
      expect(find.text('Delegate workshop'), findsWidgets);
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      expect(_within('sessionSpeaker-p1', 'Daw Mya'), findsOneWidget);
      expect(find.text('My programme'), findsNothing);
      await h.finish();
    });
  });

  group('public event page', () {
    testWidgets('session rows show the type and the speakers and open the public page', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(), route: '/event/conf');
      await _scrollTo(tester, find.byKey(const Key('scheduleRow-c2')));
      expect(_within('scheduleRow-c2', 'Workshop'), findsOneWidget);
      expect(_within('scheduleRow-c2', 'Daw Mya, U Kyaw'), findsOneWidget);
      await tester.tap(find.byKey(const Key('scheduleRow-c2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      await h.finish();
    });

    testWidgets('the lineup sheet lists the person\'s sessions', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(), route: '/event/conf');
      await _scrollTo(tester, find.text('Chair'));
      await tester.tap(find.text('Chair'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('performerSession-c2')), findsOneWidget);
      expect(find.byKey(const Key('performerSession-c4')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a switch-off event keeps its plain schedule rows', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(on: false), route: '/event/conf');
      expect(find.byKey(const Key('scheduleRow-c2')), findsNothing);
      await h.finish();
    });
  });

  group('access, refunded groups, today tab, public switch-off', () {
    final routes = ['/event/conf/guide/programme', '/event/conf/guide/session/c2'];
    Map<String, dynamic> refunded(String id, List<Map<String, dynamic>> groups) => ticketJson(id, 'conf', starts: Duration.zero, length: const Duration(hours: 52), status: 'REFUNDED', extra: {'groups': groups});

    for (final r in routes) {
      testWidgets('signed out at $r goes to sign in', (tester) async {
        final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(), route: r);
        expect(find.byType(LoginScreen), findsOneWidget);
        await h.finish();
      });

      testWidgets('no ticket at $r goes to the event page', (tester) async {
        final h = await pumpGuide(tester, now: confNow, setup: confSetup(tickets: []), route: r);
        expect(find.byType(EventDetailScreen), findsOneWidget);
        expect(find.byKey(const Key('programmeAll')), findsNothing);
        expect(find.byKey(const Key('sessionDoors')), findsNothing);
        await h.finish();
      });

      testWidgets('only a refunded ticket at $r goes to the event page', (tester) async {
        final h = await pumpGuide(tester, now: confNow, setup: confSetup(tickets: [refunded('tk-conf-r', [_g1])]), route: r);
        expect(find.byType(EventDetailScreen), findsOneWidget);
        expect(find.byKey(const Key('programmeAll')), findsNothing);
        expect(find.byKey(const Key('sessionDoors')), findsNothing);
        await h.finish();
      });

      testWidgets('with the early saved copy showing (session and tickets still loading) $r renders for the owner', (tester) async {
        final meGate = Completer<void>();
        final ticketGate = Completer<void>();
        final h = await pumpGuide(
          tester,
          now: confNow,
          settle: false,
          prefs: {
            MyTicketsNotifier.cacheKey: jsonEncode({'owner': 'u1', 'tickets': [MyTicket.fromApi(cTicket('tk-conf-1', groups: [_g1])).toJson()]}),
            SessionNotifier.userIdKey: 'u1',
          },
          setup: (a) {
            confSetup()(a);
            a.meGate = meGate;
            a.ticketGate = ticketGate;
          },
        );
        h.router.go(r);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(h.container.read(sessionProvider).isLoading, isTrue);
        expect(h.container.read(myTicketsProvider.notifier).updating, isTrue);
        expect(find.byType(EventDetailScreen), findsNothing);
        expect(find.byKey(Key(r.endsWith('programme') ? 'programmeAll' : 'sessionDoors')), findsOneWidget);
        meGate.complete();
        ticketGate.complete();
        await tester.pumpAndSettle();
        await h.finish();
      });
    }

    testWidgets('a refunded ticket\'s groups do not count: guide and programme', (tester) async {
      final setup = confSetup(tickets: [cTicket('tk-conf-1', groups: [_g1]), refunded('tk-conf-r', [_g2])]);
      final h = await pumpGuide(tester, now: confNow, setup: setup, route: '/event/conf/guide');
      expect(_within('guideNext', 'Delegate workshop'), findsOneWidget);
      expect(_within('guideNext', 'Speaker briefing'), findsNothing);
      await h.go('/event/conf/guide/programme');
      expect(find.byKey(const Key('programmeRow-c2')), findsOneWidget);
      expect(find.byKey(const Key('programmeRow-c3')), findsNothing);
      await h.finish();
    });

    Future<int> selectedDay(WidgetTester tester) async => DefaultTabController.of(tester.element(find.byKey(const Key('programmeDayTab-2026-12-10')))).index;

    testWidgets('opens on today\'s tab when it is a later programme day', (tester) async {
      final h = await pumpGuide(tester, now: base.add(const Duration(hours: 48)), setup: confSetup(), route: '/event/conf/guide/programme');
      expect(await selectedDay(tester), 2);
      await h.finish();
    });

    testWidgets('00:10 in Yangon on the 11th opens on the 11th (17:40 UTC on the 10th)', (tester) async {
      final h = await pumpGuide(tester, now: DateTime.utc(2026, 12, 10, 17, 40), setup: confSetup(), route: '/event/conf/guide/programme');
      expect(await selectedDay(tester), 1);
      await h.finish();
    });

    testWidgets('a day with no programme opens on the first day', (tester) async {
      final h = await pumpGuide(tester, now: base.subtract(const Duration(days: 5)), setup: (a) {
        confSetup()(a);
        a.tickets = [cTicket('tk-conf-1', groups: [_g1])];
      }, route: '/event/conf/guide/programme');
      expect(await selectedDay(tester), 0);
      await h.finish();
    });

    testWidgets('the public session page of a switch-off event goes to the event page; of a conference event it is titled by the event', (tester) async {
      final off = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(on: false), route: '/event/conf/session/c2');
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.byKey(const Key('sessionDoors')), findsNothing);
      await off.finish();
      final on = await pumpGuide(tester, signedIn: false, now: confNow, setup: confSetup(), route: '/event/conf/session/c2');
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Event conf')), findsOneWidget);
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Programme')), findsNothing);
      await on.finish();
    });
  });

  // ───── Large-text sweep: 390x844, text scale 2.0, EN and MY ─────

  Future<void> scrollThrough(WidgetTester tester) async {
    final count = find.byType(Scrollable).evaluate().length;
    for (var i = 0; i < count; i++) {
      if (i >= find.byType(Scrollable).evaluate().length) break;
      final f = find.byType(Scrollable).at(i);
      final horizontal = tester.state<ScrollableState>(f).axisDirection == AxisDirection.right;
      for (var k = 0; k < 8; k++) {
        await tester.drag(f, horizontal ? const Offset(-250, 0) : const Offset(0, -350), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  final sweep = <String, ({String route, bool signedIn, Future<void> Function(WidgetTester)? then})>{
    'my programme': (route: '/event/conf/guide', signedIn: true, then: null),
    'programme, my programme': (route: '/event/conf/guide/programme', signedIn: true, then: null),
    'programme, all sessions': (
      route: '/event/conf/guide/programme',
      signedIn: true,
      then: (t) async {
        await t.tap(find.byKey(const Key('programmeAll')));
        await t.pumpAndSettle();
      },
    ),
    'programme, a note day': (
      route: '/event/conf/guide/programme',
      signedIn: true,
      then: (t) async {
        await t.tap(find.byKey(const Key('programmeDayTab-2026-12-12')));
        await t.pumpAndSettle();
      },
    ),
    'session page': (route: '/event/conf/guide/session/c2', signedIn: true, then: null),
    'session page, public': (route: '/event/conf/session/c2', signedIn: false, then: null),
    'performer sheet': (
      route: '/event/conf/guide/session/c2',
      signedIn: true,
      then: (t) async {
        await _scrollTo(t, find.byKey(const Key('sessionSpeaker-p1')));
        await t.tap(find.byKey(const Key('sessionSpeaker-p1')));
        await t.pumpAndSettle();
      },
    ),
    'tickets with labels': (route: '/tickets', signedIn: true, then: null),
    'ticket screen with labels': (route: '/ticket/tk-conf-1', signedIn: true, then: null),
    'public event page': (route: '/event/conf', signedIn: false, then: null),
  };

  for (final lang in ['en', 'my']) {
    for (final entry in sweep.entries) {
      testWidgets('large text: conference ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = entry.value;
        final errors = <String>[];
        final h = await pumpGuide(tester, signedIn: c.signedIn, lang: lang, now: confNow, setup: (a) {
          confSetup(tickets: [cTicket('tk-conf-1', groups: [_g1, _g2])])(a);
        });
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        final previous = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('/lib/') || l.contains('package:user_app')).take(6).join(' / '));
        try {
          await h.go(c.route);
          await tester.pump(const Duration(milliseconds: 600));
          expect(errors, isEmpty, reason: 'opened');
          if (c.then != null) {
            await c.then!(tester);
            expect(errors, isEmpty, reason: 'after action');
          }
          await scrollThrough(tester);
          expect(errors, isEmpty, reason: 'scrolled');
        } finally {
          FlutterError.onError = previous;
        }
        await h.finish();
      });
    }
  }
}
