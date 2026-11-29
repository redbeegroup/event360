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

import 'conference_guide_test.dart' show cTicket, confNow, conferenceJson;
import 'event_guide_test.dart' show GuideApi, Harness, at, base, goldButtons, pumpGuide, reveal, seedPrefs;

// ───── Fixtures ─────

Map<String, dynamic> card(String id, String title, {String kind = 'CARD', String icon = 'info', String? body, String? titleMy, String? bodyMy, List<Map<String, dynamic>> phones = const [], bool isPublic = false}) => {
      'id': id,
      'kind': kind,
      'icon': icon,
      'title': title,
      'titleMy': titleMy,
      'body': body,
      'bodyMy': bodyMy,
      'phones': phones,
      'isPublic': isPublic,
    };

Map<String, dynamic> phone(String label, String number, {String? labelMy}) => {'label': label, 'labelMy': labelMy, 'number': number};

final cEmergency = card('em', 'Medical help', kind: 'EMERGENCY', icon: 'emergency', body: 'Medical tent behind Hall A', phones: [phone('Medic', '+95911111111'), phone('Security', '+95 922 222 222')]);
final cTeam = card('team', 'Reach the team', kind: 'CONTACT', icon: 'team', body: 'Ask for Daw Hla', titleMy: 'အဖွဲ့ကို ဆက်သွယ်ရန်', phones: [phone('Desk', '+95933333333')]);
final cWifi = card('wifi', 'Wi-Fi', icon: 'wifi', body: 'Network CONF, code ZEBRA42', titleMy: 'ဝိုင်ဖိုင်');
final cArrive = card('arrive', 'Arrival', icon: 'arrival', body: 'Take exit 3 from the station', isPublic: true);

/// What the info endpoint gives a holder: every card.
final holderCards = [cEmergency, cTeam, cWifi, cArrive];

Map<String, dynamic> confWithCards({List<Map<String, dynamic>> publicCards = const [], bool on = true, Map<String, dynamic> extra = const {}}) =>
    {...conferenceJson(on: on), 'infoCards': publicCards, ...extra};

void Function(GuideApi) infoSetup({bool on = true, List<Map<String, dynamic>>? holder, List<Map<String, dynamic>>? tickets, Map<String, dynamic> extra = const {}}) => (a) {
      a.eventData['conf'] = confWithCards(publicCards: [cArrive], on: on, extra: extra);
      a.infoData['conf'] = holder ?? holderCards;
      a.tickets = tickets ?? [cTicket('tk-conf-1')];
    };

/// The prefs of a phone that saved the conference event earlier, with [cards] in the saved copy.
Map<String, Object> savedWithCards({List<Map<String, dynamic>>? cards, DateTime? savedAt, Map<String, dynamic>? event}) {
  final prefs = seedPrefs(tickets: [cTicket('tk-conf-1')], saved: {'conf': (event ?? confWithCards(publicCards: [cArrive]), const [], savedAt ?? base)});
  final key = '${EventCache.prefix}conf';
  final j = jsonDecode(prefs[key]! as String) as Map<String, dynamic>;
  j['infoCards'] = cards ?? holderCards;
  prefs[key] = jsonEncode(j);
  return prefs;
}

List<String> savedCardIds(Harness h) => h.container.read(eventCacheProvider).read('conf')!.infoCards.map((c) => c.id).toList();

/// Lets the saver's pass run.
Future<void> saverDone(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder _in(String key, Finder f) => find.descendant(of: find.byKey(Key(key)), matching: f);

Future<void> openSearch(WidgetTester tester, String q) async {
  await tester.tap(find.byKey(const Key('eventSearchAction')).first);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('eventSearchField')), q);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('the section list', () {
    test('conferenceInfo sits right after venue with the switch on; with it off the list is the same object', () {
      final on = EventSummary.fromJson(confWithCards());
      final ids = guideSectionsFor(on).map((s) => s.id).toList();
      expect(ids.indexOf('conferenceInfo'), ids.indexOf('venue') + 1);
      final off = EventSummary.fromJson(confWithCards(on: false));
      expect(identical(guideSectionsFor(off), guideSections), isTrue);
      expect(guideSectionsFor(off).map((s) => s.id), isNot(contains('conferenceInfo')));
    });
  });

  group('the guide', () {
    testWidgets('shows every card: emergency and team on top, the rest as a grid', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await reveal(tester, find.byKey(const Key('guideConferenceInfo')));
      expect(_in('guideConferenceInfo', find.text('Info')), findsOneWidget);
      expect(find.byKey(const Key('infoEmergency')), findsOneWidget);
      expect(find.byKey(const Key('infoContact')), findsOneWidget);
      expect(_in('infoEmergency', find.text('Emergency')), findsOneWidget);
      expect(_in('infoContact', find.text('Event team')), findsOneWidget);
      expect(find.byKey(const Key('infoCard-wifi')), findsOneWidget);
      expect(find.byKey(const Key('infoCard-arrive')), findsOneWidget);
      expect(find.byKey(const Key('infoCard-em')), findsNothing, reason: 'the emergency card is the button');
      expect(find.byKey(const Key('infoCard-team')), findsNothing);
      // The buttons come first, then the grid, in two columns.
      final emergencyTop = tester.getTopLeft(find.byKey(const Key('infoEmergency'))).dy;
      final wifi = tester.getTopLeft(find.byKey(const Key('infoCard-wifi')));
      final arrive = tester.getTopLeft(find.byKey(const Key('infoCard-arrive')));
      expect(emergencyTop, lessThan(wifi.dy));
      expect(wifi.dy, arrive.dy, reason: 'two columns');
      expect(arrive.dx, greaterThan(wifi.dx));
      final venue = tester.getTopLeft(find.byKey(const Key('guideVenue'))).dy;
      expect(venue, lessThan(emergencyTop), reason: 'after the venue');
      expect(find.byKey(const Key('eventInfoCards')), findsNothing, reason: 'that key is the public page');
      await h.finish();
    });

    testWidgets('adds no gold button: the buttons are outlined', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      expect(goldButtons(tester), hasLength(1), reason: 'Show ticket only');
      await reveal(tester, find.byKey(const Key('guideConferenceInfo')));
      expect(tester.widget(find.byKey(const Key('infoEmergency'))), isA<OutlinedButton>());
      expect(tester.widget(find.byKey(const Key('infoContact'))), isA<OutlinedButton>());
      await h.finish();
    });

    testWidgets('a card opens its sheet; Myanmar shows Myanmar text with the English fallback', (tester) async {
      final h = await pumpGuide(tester, lang: 'my', now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await reveal(tester, find.byKey(const Key('infoCard-wifi')));
      expect(_in('infoCard-wifi', find.text('ဝိုင်ဖိုင်')), findsOneWidget);
      await tester.tap(find.byKey(const Key('infoCard-wifi')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('infoCardSheet')), findsOneWidget);
      expect(_in('infoCardSheet', find.text('ဝိုင်ဖိုင်')), findsOneWidget);
      expect(_in('infoCardSheet', find.text('Network CONF, code ZEBRA42')), findsOneWidget, reason: 'no Myanmar body: the English one');
      await h.finish();
    });

    testWidgets('emergency opens its card; a phone tap opens a tel: link', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await reveal(tester, find.byKey(const Key('infoEmergency')));
      await tester.tap(find.byKey(const Key('infoEmergency')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('infoCardSheet')), findsOneWidget);
      expect(_in('infoCardSheet', find.text('Medical help')), findsOneWidget);
      expect(_in('infoCardSheet', find.text('Medical tent behind Hall A')), findsOneWidget);
      expect(_in('infoCardSheet', find.text('Medic')), findsOneWidget);
      await tester.tap(find.byKey(const Key('infoPhone-em-0')));
      await tester.pumpAndSettle();
      expect(h.opened.map((u) => u.toString()), ['tel:+95911111111']);
      await tester.tap(find.byKey(const Key('infoPhone-em-1')));
      await tester.pumpAndSettle();
      expect(h.opened.last.toString(), 'tel:+95922222222', reason: 'spaces never reach the dialer');
      expect(_in('infoCardSheet', find.byType(FilledButton)), findsNothing, reason: 'the sheet adds no gold button');
      await h.finish();
    });

    testWidgets('the event team opens its card', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await reveal(tester, find.byKey(const Key('infoContact')));
      await tester.tap(find.byKey(const Key('infoContact')));
      await tester.pumpAndSettle();
      expect(_in('infoCardSheet', find.text('Reach the team')), findsOneWidget);
      await tester.tap(find.byKey(const Key('infoPhone-team-0')));
      await tester.pumpAndSettle();
      expect(h.opened.single.toString(), 'tel:+95933333333');
      await h.finish();
    });

    testWidgets('a card with no body or phones still opens', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(holder: [card('bare', 'Lost and found')]), route: '/event/conf/guide');
      await reveal(tester, find.byKey(const Key('infoCard-bare')));
      await tester.tap(find.byKey(const Key('infoCard-bare')));
      await tester.pumpAndSettle();
      expect(_in('infoCardSheet', find.text('Lost and found')), findsOneWidget);
      await h.finish();
    });

    testWidgets('no cards at all: no section', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(holder: const []), route: '/event/conf/guide');
      // The public card still shows: the holder list is empty but the event carries it.
      await reveal(tester, find.byKey(const Key('guideConferenceInfo')));
      expect(find.byKey(const Key('infoCard-arrive')), findsOneWidget);
      await h.finish();
      final none = await pumpGuide(tester, now: confNow, setup: (a) {
        a.eventData['conf'] = confWithCards();
        a.tickets = [cTicket('tk-conf-1')];
      }, route: '/event/conf/guide');
      expect(find.byKey(const Key('guideConferenceInfo')), findsNothing);
      await none.finish();
    });

    testWidgets('works from the early ticket list, like the rest of the guide', (tester) async {
      final h = await pumpGuide(
        tester,
        now: confNow,
        settle: false,
        prefs: {
          MyTicketsNotifier.cacheKey: jsonEncode({'owner': 'u1', 'tickets': [MyTicket.fromApi(cTicket('tk-conf-1')).toJson()]}),
          SessionNotifier.userIdKey: 'u1',
        },
        setup: (a) {
          infoSetup()(a);
          a.meGate = Completer<void>();
          a.ticketGate = Completer<void>();
        },
      );
      h.router.go('/event/conf/guide');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(h.container.read(sessionProvider).isLoading, isTrue);
      expect(h.container.read(myTicketsProvider.notifier).updating, isTrue);
      await reveal(tester, find.byKey(const Key('guideConferenceInfo')));
      expect(find.byKey(const Key('infoCard-wifi')), findsOneWidget);
      h.api.meGate!.complete();
      h.api.ticketGate!.complete();
      await tester.pumpAndSettle();
      await h.finish();
    });
  });

  group('the public event page', () {
    testWidgets('shows the public cards only', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: infoSetup(), route: '/event/conf');
      await tester.scrollUntilVisible(find.byKey(const Key('eventInfoCards')), 300, scrollable: find.byType(Scrollable).first);
      expect(_in('eventInfoCards', find.text('Info')), findsOneWidget);
      expect(find.byKey(const Key('infoCard-arrive')), findsOneWidget);
      expect(find.byKey(const Key('infoCard-wifi')), findsNothing);
      expect(find.byKey(const Key('infoEmergency')), findsNothing);
      expect(find.byKey(const Key('infoContact')), findsNothing);
      expect(h.api.infoCalls, 0, reason: 'signed out: never asked');
      await tester.tap(find.byKey(const Key('infoCard-arrive')));
      await tester.pumpAndSettle();
      expect(_in('infoCardSheet', find.text('Take exit 3 from the station')), findsOneWidget);
      await h.finish();
    });

    testWidgets('no public cards: no section; switch off: no section even with cards present', (tester) async {
      final none = await pumpGuide(tester, signedIn: false, now: confNow, setup: (a) {
        a.eventData['conf'] = confWithCards();
      }, route: '/event/conf');
      expect(find.byKey(const Key('eventInfoCards')), findsNothing);
      await none.finish();
      final off = await pumpGuide(tester, signedIn: false, now: confNow, setup: infoSetup(on: false), route: '/event/conf');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('eventInfoCards')), findsNothing);
      await off.finish();
    });

    testWidgets('with a holder-only card both saved and returned by the info endpoint, the public page and its search show the public card only', (tester) async {
      final h = await pumpGuide(tester, now: confNow, prefs: savedWithCards(), setup: infoSetup(), route: '/event/conf');
      await saverDone(tester);
      expect(savedCardIds(h), contains('wifi'), reason: 'the holder card really is on the phone');
      await tester.scrollUntilVisible(find.byKey(const Key('eventInfoCards')), 300, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const Key('infoCard-arrive')), findsOneWidget);
      expect(find.text('Arrival'), findsOneWidget);
      for (final gone in ['Wi-Fi', 'ZEBRA42', 'Medical help', 'Reach the team', '95911111111']) {
        expect(find.textContaining(gone), findsNothing, reason: gone);
      }
      expect(find.byKey(const Key('infoCard-wifi')), findsNothing);
      expect(find.byKey(const Key('infoEmergency')), findsNothing);
      expect(find.byKey(const Key('infoContact')), findsNothing);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 4000));
      await tester.pumpAndSettle();
      await openSearch(tester, 'ZEBRA42');
      expect(find.byKey(const Key('eventSearchNoResults')), findsOneWidget);
      for (final q in ['Wi-Fi', '95911111111', 'Medical tent', 'Daw Hla']) {
        await tester.enterText(find.byKey(const Key('eventSearchField')), q);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('eventSearchNoResults')), findsOneWidget, reason: q);
      }
      await tester.enterText(find.byKey(const Key('eventSearchField')), 'exit 3');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('searchHit-card-0')), findsOneWidget, reason: 'the public card is found, and it is the only card');
      expect(find.byKey(const Key('searchHit-card-1')), findsNothing);
      await h.finish();
    });
  });

  group('saved with the event', () {
    testWidgets('opening the guide saves the holder cards with the event', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
      await h.finish();
    });

    testWidgets('offline, the guide shows the cards from the saved copy', (tester) async {
      final h = await pumpGuide(tester, now: confNow, prefs: savedWithCards(), setup: (a) {
        infoSetup()(a);
        a.offline = true;
      }, route: '/event/conf/guide');
      expect(find.byKey(const Key('guideSavedCopy')), findsOneWidget);
      await reveal(tester, find.byKey(const Key('infoCard-wifi')));
      expect(find.byKey(const Key('infoEmergency')), findsOneWidget);
      await tester.tap(find.byKey(const Key('infoEmergency')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('infoPhone-em-0')), findsOneWidget);
      await h.finish();
    });

    testWidgets('sign-out removes the saved cards from the phone', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      expect(savedCardIds(h), isNotEmpty);
      await h.container.read(sessionProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(h.prefs.getKeys().where((k) => k.startsWith(EventCache.prefix)), isEmpty);
      expect(h.prefs.getKeys().map((k) => h.prefs.get(k).toString()).where((v) => v.contains('ZEBRA42')), isEmpty);
      await h.finish();
    });

    testWidgets('refund then refresh drops holder cards from the saved copy (the event stays saved)', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      expect(savedCardIds(h), contains('wifi'));
      h.api.infoError = 403;
      await tester.pump(guideRefreshInterval);
      await tester.pumpAndSettle();
      expect(h.container.read(eventCacheProvider).read('conf'), isNotNull, reason: 'the event is still saved');
      expect(savedCardIds(h), isEmpty);
      expect(h.prefs.getKeys().map((k) => h.prefs.get(k).toString()).where((v) => v.contains('ZEBRA42')), isEmpty);
      await reveal(tester, find.byKey(const Key('infoCard-arrive')));
      expect(find.byKey(const Key('infoCard-wifi')), findsNothing, reason: 'no holder cards shown either');
      await h.finish();
    });

    testWidgets('a 404 from the info endpoint drops the saved holder cards too', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      h.api.infoError = 404;
      await tester.pump(guideRefreshInterval);
      await tester.pumpAndSettle();
      expect(savedCardIds(h), isEmpty);
      await h.finish();
    });

    for (final which in ['info', 'announcements']) {
      testWidgets('a 401 from the $which request keeps the saved cards and announcements on disk and writes nothing', (tester) async {
        final h = await pumpGuide(tester, now: confNow, setup: (a) {
          infoSetup()(a);
          a.announcementData['conf'] = [
            {'id': 'a1', 'title': 'Gates at 4', 'titleMy': null, 'body': 'Come early', 'bodyMy': null, 'createdAt': at(const Duration(minutes: -5))},
          ];
        }, route: '/event/conf/guide');
        expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
        expect(h.container.read(eventCacheProvider).read('conf')!.announcements, hasLength(1));
        final before = h.prefs.getString('${EventCache.prefix}conf');
        if (which == 'info') {
          h.api.infoError = 401;
        } else {
          h.api.announcementsError = 401;
        }
        h.api.eventData['conf'] = confWithCards(publicCards: [cArrive], extra: {'title': 'Event conf renamed'});
        h.now = () => base.add(const Duration(minutes: 5));
        await tester.pump(guideRefreshInterval);
        await tester.pumpAndSettle();
        expect(h.prefs.getString('${EventCache.prefix}conf'), before, reason: 'the saved entry is untouched');
        expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
        expect(h.container.read(eventCacheProvider).read('conf')!.announcements, hasLength(1));
        await h.finish();
      });
    }

    testWidgets('a fetch for account A that finishes after B signed in writes nothing', (tester) async {
      final gate = Completer<void>();
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/tickets');
      expect(h.container.read(sessionProvider).value?.id, 'u1');
      h.api.eventGate = gate;
      final sub = h.container.listen(guideProvider('conf'), (_, __) {});
      await tester.pump(const Duration(milliseconds: 50));
      await h.container.read(sessionProvider.notifier).signOut();
      await tester.pumpAndSettle();
      h.api
        ..tickets = [] // B has no ticket for this event
        ..meId = 'u2';
      await h.api.tokensStore.save('b', 'r');
      await h.container.read(sessionProvider.notifier).signedIn();
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(h.prefs.getKeys().where((k) => k.startsWith(EventCache.prefix)), isEmpty);
      expect(h.prefs.getKeys().map((k) => h.prefs.get(k).toString()).where((v) => v.contains('ZEBRA42')), isEmpty);
      sub.close();
      await h.finish();
    });

    testWidgets('a refresh where only the info request fails for lack of network keeps the saved cards', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      h.api.infoNetworkError = true;
      h.now = () => base.add(const Duration(minutes: 5));
      await tester.pump(guideRefreshInterval);
      await tester.pumpAndSettle();
      expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
      expect(find.byKey(const Key('guideSavedCopy')), findsOneWidget, reason: 'treated as for announcements: the labelled saved copy');
      await reveal(tester, find.byKey(const Key('infoCard-wifi')));
      await h.finish();
    });

    testWidgets('a server error from the info endpoint keeps the saved cards, shows them, and saves the fresh event with them', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      h.api.infoError = 500;
      h.api.eventData['conf'] = confWithCards(publicCards: [cArrive], extra: {'title': 'Event conf renamed'});
      h.now = () => base.add(const Duration(minutes: 5));
      await tester.pump(guideRefreshInterval);
      await tester.pumpAndSettle();
      expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
      expect(h.container.read(eventCacheProvider).read('conf')!.event['title'], 'Event conf renamed', reason: 'the event itself was refreshed');
      await reveal(tester, find.byKey(const Key('infoCard-wifi')));
      await h.finish();
    });

    testWidgets('the first ever save with the info request failing for network has no cards to keep', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: (a) {
        infoSetup()(a);
        a.infoNetworkError = true;
      }, route: '/event/conf/guide');
      expect(find.byKey(const Key('guideTitle')), findsOneWidget);
      await saverDone(tester);
      expect(savedCardIds(h), isEmpty, reason: 'nothing to keep, and nothing invented');
      await h.finish();
    });
  });

  group('the saver', () {
    Future<Harness> run(WidgetTester tester, {Map<String, Object> prefs = const {}, void Function(GuideApi)? more}) async {
      final h = await pumpGuide(tester, now: base.add(const Duration(days: 1)), prefs: prefs, setup: (a) {
        a.eventData['conf'] = confWithCards(publicCards: [cArrive]);
        a.infoData['conf'] = holderCards;
        a.tickets = [cTicket('tk-conf-1')];
        more?.call(a);
      });
      await saverDone(tester);
      return h;
    }

    testWidgets('saves the holder cards with the event', (tester) async {
      final h = await run(tester);
      expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
      await h.finish();
    });

    testWidgets('refunded (403): the event is saved without holder cards', (tester) async {
      final h = await run(tester, more: (a) => a.infoError = 403);
      expect(h.container.read(eventCacheProvider).read('conf'), isNotNull);
      expect(savedCardIds(h), isEmpty);
      await h.finish();
    });

    for (final c in [(name: 'no network', network: true, status: null), (name: 'a server error', network: false, status: 500)]) {
      testWidgets('an older copy keeps its cards when the info request fails with ${c.name}', (tester) async {
        final h = await run(tester, prefs: savedWithCards(savedAt: base.subtract(const Duration(days: 1))), more: (a) {
          a.infoNetworkError = c.network;
          a.infoError = c.status;
        });
        expect(h.api.infoCalls, greaterThan(0));
        expect(h.container.read(eventCacheProvider).read('conf')!.savedAt, isNot(base.subtract(const Duration(days: 1))), reason: 'the event was refreshed');
        expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
        await h.finish();
      });
    }

    testWidgets('an older copy keeps its cards and is not rewritten on a 401', (tester) async {
      final old = base.subtract(const Duration(days: 1));
      final h = await run(tester, prefs: savedWithCards(savedAt: old), more: (a) => a.infoError = 401);
      expect(h.api.infoCalls, greaterThan(0));
      expect(savedCardIds(h), ['em', 'team', 'wifi', 'arrive']);
      expect(h.container.read(eventCacheProvider).read('conf')!.savedAt, old);
      await h.finish();
    });

    testWidgets('an older copy loses its cards on a 403', (tester) async {
      final h = await run(tester, prefs: savedWithCards(savedAt: base.subtract(const Duration(days: 1))), more: (a) => a.infoError = 403);
      expect(savedCardIds(h), isEmpty);
      await h.finish();
    });
  });

  group('switch off', () {
    testWidgets('the guide and the saver never call the info endpoint', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(on: false), route: '/event/conf/guide');
      await saverDone(tester);
      await tester.pump(guideRefreshInterval);
      await tester.pumpAndSettle();
      expect(h.api.rawCalls, greaterThan(0));
      expect(h.api.infoCalls, 0);
      expect(find.byKey(const Key('guideConferenceInfo')), findsNothing);
      expect(find.byKey(const Key('guideNowNext')), findsOneWidget);
      expect(savedCardIds(h), isEmpty);
      await h.finish();
    });
  });

  group('search', () {
    testWidgets('finds a holder-only card in the guide and opens its sheet', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await openSearch(tester, 'zebra42');
      expect(find.byKey(const Key('searchGroup-card')), findsOneWidget);
      expect(find.text('Info'), findsWidgets);
      await tester.tap(find.byKey(const Key('searchHit-card-2')));
      await tester.pumpAndSettle();
      expect(_in('infoCardSheet', find.text('Network CONF, code ZEBRA42')), findsOneWidget);
      await h.finish();
    });

    testWidgets('finds a staff phone number in the guide and opens that card', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await openSearch(tester, '95933333333');
      await tester.tap(find.byKey(const Key('searchHit-card-1')));
      await tester.pumpAndSettle();
      expect(_in('infoCardSheet', find.text('Reach the team')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a stale saved copy of an event whose guide was switched off does not search its old cards', (tester) async {
      final h = await pumpGuide(tester, now: confNow, prefs: savedWithCards(event: confWithCards(on: false, publicCards: [cArrive])), setup: (a) {
        infoSetup(on: false)(a);
        a.offline = true;
      }, route: '/event/conf/guide');
      expect(find.byKey(const Key('guideSavedCopy')), findsOneWidget);
      await openSearch(tester, 'zebra42');
      expect(find.byKey(const Key('eventSearchNoResults')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('eventSearchField')), 'exit 3');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('searchGroup-card')), findsNothing);
      await h.finish();
    });

    testWidgets('not on the public page', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: infoSetup(), route: '/event/conf');
      await openSearch(tester, 'zebra42');
      expect(find.byKey(const Key('eventSearchNoResults')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a day introduction hit opens the day note, also when the body is empty', (tester) async {
      final notes = [
        {'day': '2026-12-10', 'title': 'Welcome day', 'titleMy': null, 'body': 'Registration is in the lobby.', 'bodyMy': null},
        {'day': '2026-12-12', 'title': 'Closing day', 'titleMy': null, 'body': '', 'bodyMy': null},
      ];
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(extra: {'dayNotes': notes}), route: '/event/conf/guide');
      await openSearch(tester, 'closing');
      expect(find.byKey(const Key('searchGroup-dayNote')), findsOneWidget);
      expect(find.text('Day introductions'), findsOneWidget);
      await tester.tap(find.byKey(const Key('searchHit-dayNote-1')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_in('searchDayNoteSheet', find.text('Closing day')), findsOneWidget);
      await h.finish();
      final h2 = await pumpGuide(tester, now: confNow, setup: infoSetup(extra: {'dayNotes': notes}), route: '/event/conf/guide');
      await openSearch(tester, 'lobby');
      await tester.tap(find.byKey(const Key('searchHit-dayNote-0')));
      await tester.pumpAndSettle();
      expect(_in('searchDayNoteSheet', find.text('Registration is in the lobby.')), findsOneWidget);
      await h2.finish();
    });

    testWidgets('a note whose title and body are both empty is neither found nor a crash', (tester) async {
      final notes = [
        {'day': '2026-12-12', 'title': null, 'titleMy': null, 'body': '', 'bodyMy': null},
      ];
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(extra: {'dayNotes': notes}), route: '/event/conf/guide');
      await openSearch(tester, 'closing');
      expect(find.byKey(const Key('searchGroup-dayNote')), findsNothing);
      await openSearch0(tester, '2026-12-12');
      expect(tester.takeException(), isNull);
      await h.finish();
    });

    testWidgets('in Myanmar the excerpt of a day introduction and of a card follows the app language', (tester) async {
      final notes = [
        {'day': '2026-12-12', 'title': 'Closing', 'titleMy': 'ပိတ်ပွဲနေ့', 'body': 'Join the closing gala in the main hall', 'bodyMy': 'ညစာစားပွဲသို့ လာရောက်ပါ'},
      ];
      final wifi = card('wifi', 'Wi-Fi', titleMy: 'ဝိုင်ဖိုင်', body: 'Network CONF, code ZEBRA42', bodyMy: 'ကွန်ရက် CONF၊ ကုဒ် ZEBRA42x');
      final h = await pumpGuide(tester, lang: 'my', now: confNow, setup: infoSetup(extra: {'dayNotes': notes}, holder: [wifi]), route: '/event/conf/guide');
      await openSearch(tester, 'gala');
      final hit = find.byKey(const Key('searchHit-dayNote-0'));
      expect(_in('searchHit-dayNote-0', find.text('ပိတ်ပွဲနေ့')), findsOneWidget);
      expect(_in('searchHit-dayNote-0', find.text('ညစာစားပွဲသို့ လာရောက်ပါ')), findsOneWidget);
      expect(find.descendant(of: hit, matching: find.textContaining('closing gala')), findsNothing, reason: 'no English excerpt under a Myanmar title');
      await tester.enterText(find.byKey(const Key('eventSearchField')), 'code zebra42');
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('searchHit-card-0')), matching: find.textContaining('ကွန်ရက်')), findsOneWidget);
      await h.finish();
    });

    testWidgets('a group hit opens the group with its sessions', (tester) async {
      final h = await pumpGuide(tester, now: confNow, setup: infoSetup(), route: '/event/conf/guide');
      await openSearch(tester, 'delegates');
      expect(find.byKey(const Key('searchGroup-group')), findsOneWidget);
      await tester.tap(find.byKey(const Key('searchHit-group-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('searchGroupSheet')), findsOneWidget);
      expect(_in('searchGroupSheet', find.text('Delegates')), findsWidgets);
      expect(_in('searchGroupSheet', find.text('Delegate workshop')), findsOneWidget);
      await tester.tap(find.byKey(const Key('searchGroupSession-c2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sessionDoors')), findsOneWidget);
      expect(h.router.routerDelegate.currentConfiguration.last.matchedLocation, '/event/conf/guide/session/c2');
      await h.finish();
    });

    testWidgets('a line-up hit opens the performer sheet with the sessions, in the guide and on the public page', (tester) async {
      for (final guide in [true, false]) {
        final h = await pumpGuide(tester, signedIn: guide, now: confNow, setup: infoSetup(), route: guide ? '/event/conf/guide' : '/event/conf');
        await openSearch(tester, 'Economist');
        await tester.tap(find.byKey(const Key('searchHit-lineup-1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('performerSession-c2')), findsOneWidget, reason: guide ? 'guide' : 'public');
        await tester.tap(find.byKey(const Key('performerSession-c2')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sessionDoors')), findsOneWidget, reason: 'opens the session page');
        expect(h.router.routerDelegate.currentConfiguration.last.matchedLocation, guide ? '/event/conf/guide/session/c2' : '/event/conf/session/c2');
        await h.finish();
      }
    });

    testWidgets('a switch-off event keeps the plain performer sheet', (tester) async {
      final h = await pumpGuide(tester, signedIn: false, now: confNow, setup: infoSetup(on: false, extra: {
        'performers': [
          {'id': 'p9', 'name': 'Daw Mya', 'nameMy': null, 'role': 'Chair', 'roleMy': null, 'bio': 'Leads', 'bioMy': null, 'photoUrl': null},
        ],
      }), route: '/event/conf');
      await openSearch(tester, 'Chair');
      await tester.tap(find.byKey(const Key('searchHit-lineup-0')));
      await tester.pumpAndSettle();
      expect(find.text('Leads'), findsOneWidget);
      expect(find.byKey(const Key('performerSession-c2')), findsNothing);
      await h.finish();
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
    'guide info grid': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) => reveal(t, find.byKey(const Key('guideConferenceInfo'))),
    ),
    'emergency sheet': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) async {
        await reveal(t, find.byKey(const Key('infoEmergency')));
        await t.tap(find.byKey(const Key('infoEmergency')));
        await t.pumpAndSettle();
      },
    ),
    'card sheet': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) async {
        await reveal(t, find.byKey(const Key('infoCard-wifi')));
        await t.tap(find.byKey(const Key('infoCard-wifi')));
        await t.pumpAndSettle();
      },
    ),
    'public info grid': (
      route: '/event/conf',
      signedIn: false,
      then: (t) => t.scrollUntilVisible(find.byKey(const Key('eventInfoCards')), 300, scrollable: find.byType(Scrollable).first),
    ),
    'search with card hits': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) => openSearch(t, 'e'),
    ),
    'search, a card hit opened': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) async {
        await openSearch(t, 'zebra42');
        await t.tap(find.byKey(const Key('searchHit-card-2')));
        await t.pumpAndSettle();
      },
    ),
    'search, a group hit opened': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) async {
        await openSearch(t, 'delegates');
        await t.tap(find.byKey(const Key('searchHit-group-0')));
        await t.pumpAndSettle();
      },
    ),
    'search, a day note opened': (
      route: '/event/conf/guide',
      signedIn: true,
      then: (t) async {
        await openSearch(t, 'lobby');
        await t.tap(find.byKey(const Key('searchHit-dayNote-0')));
        await t.pumpAndSettle();
      },
    ),
  };

  for (final lang in ['en', 'my']) {
    for (final entry in sweep.entries) {
      testWidgets('large text: info ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = entry.value;
        final errors = <String>[];
        final long = card('long', 'A card with a rather long title that wraps', icon: 'hotel', body: 'Ten words of body text that keep going and going so the sheet scrolls. ' * 6, phones: [phone('Front desk of the hotel, open all night', '+95 9 7900 00001'), phone('Concierge', '+95 9 7900 00002')]);
        final h = await pumpGuide(tester, signedIn: c.signedIn, lang: lang, now: confNow, setup: (a) {
          infoSetup(holder: [...holderCards, long])(a);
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

Future<void> openSearch0(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const Key('eventSearchField')), q);
  await tester.pumpAndSettle();
}

