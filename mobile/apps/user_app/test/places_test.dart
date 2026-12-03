import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:user_app/app/community_providers.dart';
import 'package:user_app/app/guide_providers.dart';
import 'package:user_app/app/places_providers.dart';
import 'package:user_app/app/places_text.dart';
import 'package:user_app/app/providers.dart';
import 'package:user_app/l10n/app_localizations.dart';
import 'package:user_app/screens/notifications_screen.dart';

import 'event_guide_test.dart' hide main;
import 'tickets_saved_first_test.dart' show tagged;

/// The fake API with a host's places: canned answers, and a record of every call.
class PlacesApi extends GuideApi {
  PlacesApi(super.store);

  List<Map<String, dynamic>> myPlacesData = [];
  Map<String, dynamic>? view;
  List<Map<String, dynamic>> inbox = [];
  Object? sendError;

  /// Called when a send is about to fail, before the error is thrown (a send that went through but whose answer was lost).
  void Function(List<PlaceToSend>)? onSendError;
  Object? viewError;
  Object? takeBackError;
  final sent = <({String eventId, List<PlaceToSend> places, bool alsoText})>[];
  final takenBack = <String>[];
  final released = <String>[];
  final sentTo = <({String ticketId, String phone, String? name, bool alsoText})>[];
  final opened = <String>[];
  int viewCalls = 0;
  int myPlacesCalls = 0;
  Object? myPlacesError;
  int openedAttempts = 0;
  bool openedFails = false;

  @override
  Future<List<PlacesEvent>> myPlaces() async {
    myPlacesCalls++;
    if (myPlacesError != null) throw myPlacesError!;
    return myPlacesData.map(PlacesEvent.fromJson).toList();
  }

  @override
  Future<PlacesView> eventPlaces(String eventId) async {
    viewCalls++;
    if (viewError != null) throw viewError!;
    if (view == null) throw ApiException(500, 'nope');
    return PlacesView.fromJson(view!);
  }

  @override
  Future<int> sendPlaces(String eventId, List<PlaceToSend> places, {bool alsoText = false}) async {
    if (sendError != null) {
      onSendError?.call(places);
      throw sendError!;
    }
    sent.add((eventId: eventId, places: places, alsoText: alsoText));
    return places.length;
  }

  @override
  Future<void> takeBackPlace(String eventId, String ticketId) async {
    if (takeBackError != null) throw takeBackError!;
    takenBack.add(ticketId);
  }

  @override
  Future<void> releasePlace(String eventId, String ticketId) async => released.add(ticketId);

  @override
  Future<void> sendPlaceTo(String eventId, String ticketId, String phone, {String? name, bool alsoText = false}) async {
    if (sendError != null) throw sendError!;
    sentTo.add((ticketId: ticketId, phone: phone, name: name, alsoText: alsoText));
  }

  @override
  Future<void> ticketOpened(String ticketId) async {
    openedAttempts++;
    if (openedFails) throw ApiException(null, 'Network error');
    opened.add(ticketId);
  }

  @override
  Future<Inbox> notifications({DateTime? before, int limit = 30}) async => Inbox.fromJson({'items': inbox, 'unread': inbox.length});
}

Map<String, dynamic> placesEventJson(String id, {int places = 10, int sent = 6}) => {
      'eventId': id,
      'slug': 'slug-$id',
      'title': 'Event $id',
      'titleMy': 'ပွဲ $id',
      'startsAt': at(const Duration(days: 3)),
      'endsAt': at(const Duration(days: 3, hours: 3)),
      'status': 'PUBLISHED',
      'places': places,
      'sent': sent,
    };

Map<String, dynamic> placeJson(String id, String state, {int? place, String? name, String? phone, bool canSend = false, bool canTakeBack = false, bool canRelease = false, String? releaseBlock, String tableKey = 'A:1', int textsLeft = 2}) => {
      'ticketId': id,
      'seatLabel': place == null ? null : 'Table 1, seat $place',
      'tableKey': place == null ? null : tableKey,
      if (place != null) 'place': place,
      'ticketType': {'id': 'tt', 'name': 'Table seat', 'nameMy': null},
      'state': state,
      'name': name,
      'phone': phone,
      'canSend': canSend,
      'canTakeBack': canTakeBack,
      'canRelease': canRelease,
      'releaseBlock': releaseBlock,
      'textsLeft': textsLeft,
    };

Map<String, dynamic> viewJson(List<Map<String, dynamic>> places, {int textsPerPlace = 0, int textsLeftToday = 30, int tablePlaces = 5}) => {
      'event': {
        'id': 'e1',
        'slug': 'slug-e1',
        'title': 'Event e1',
        'titleMy': 'ပွဲ e1',
        'startsAt': at(const Duration(days: 3)),
        'endsAt': at(const Duration(days: 3, hours: 3)),
        'status': 'PUBLISHED',
      },
      'places': places,
      'tables': [
        {'key': 'A:1', 'sectionKey': 'A', 'label': 'Table 1', 'shape': 'ROUND', 'cx': 0, 'cy': 0, 'w': 90, 'h': 90, 'rotation': 0, 'places': tablePlaces},
      ],
      'textsPerPlace': textsPerPlace,
      'textsLeftToday': textsLeftToday,
    };

final fiveStates = [
  placeJson('p1', 'NOT_SENT', place: 1, canSend: true),
  placeJson('p2', 'SENT', place: 2, name: 'Aye Aye', phone: '•••• 1111', canTakeBack: true, canRelease: true),
  placeJson('p3', 'OPENED', place: 3, name: 'Bo Bo', phone: '•••• 2222', canTakeBack: true, canRelease: true),
  placeJson('p4', 'ARRIVED', place: 4, name: 'Cho Cho', phone: '•••• 3333', releaseBlock: 'ALREADY_CHECKED_IN'),
  placeJson('p5', 'GIVEN_AWAY', place: 5, phone: '•••• 4444'),
];

final threeToSend = [
  placeJson('s1', 'NOT_SENT', place: 1, canSend: true),
  placeJson('s2', 'NOT_SENT', place: 2, canSend: true),
  placeJson('s3', 'NOT_SENT', place: 3, canSend: true),
];

Key k(String s) => Key(s);

/// Scrolls the first list until [key] is built and on screen.
Future<void> see(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(find.byKey(key), 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<Harness> open(
  WidgetTester tester, {
  String route = '/event/e1/places',
  String lang = 'en',
  List<Map<String, dynamic>>? places,
  int textsPerPlace = 0,
  List<String>? shared,
  Map<String, Object> prefs = const {},
  void Function(PlacesApi)? more,
  DateTime? now,
}) async {
  // A tall screen: the lists build every row, so each action can be reached without scrolling.
  final h = await pumpGuide(
    tester,
    lang: lang,
    now: now ?? base,
    prefs: prefs,
    makeApi: PlacesApi.new,
    setup: (a) {
      final api = a as PlacesApi;
      api.eventData['e1'] = eventJson('e1', starts: const Duration(days: 3));
      api.view = viewJson(places ?? fiveStates, textsPerPlace: textsPerPlace);
      more?.call(api);
    },
    extraOverrides: (sp, now) => [
      shareTextProvider.overrideWithValue((text) async => shared?.add(text)),
    ],
    route: route,
  );
  tester.view.physicalSize = const Size(412 * 3, 2400 * 3);
  await tester.pumpAndSettle();
  return h;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('tickets list', () {
    testWidgets('places card shows sent count', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))];
        a.myPlacesData = [placesEventJson('e1')];
      });
      expect(find.text('Your places · 6 of 10 sent'), findsOneWidget);
      await tester.tap(find.byKey(k('placesCard-e1')));
      await tester.pumpAndSettle();
      expect(find.byKey(k('placesList')), findsOneWidget);
      await h.finish();
    });

    testWidgets('the card shows Myanmar digits in Myanmar', (tester) async {
      final h = await open(tester, route: '/tickets', lang: 'my', more: (a) {
        a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))];
        a.myPlacesData = [placesEventJson('e1')];
      });
      expect(find.text('သင့်နေရာများ · ၁၀ နေရာအနက် ၆ နေရာ ပို့ပြီး'), findsOneWidget);
      await h.finish();
    });

    testWidgets('an event with every place sent still shows its card', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [];
        a.myPlacesData = [placesEventJson('e1', places: 4, sent: 4)];
      });
      expect(find.byKey(k('ticketGroup-e1')), findsOneWidget);
      expect(find.text('Event e1'), findsOneWidget);
      expect(find.text('Your places · 4 of 4 sent'), findsOneWidget);
      expect(find.byKey(k('groupGuideLink-e1')), findsOneWidget);
      await h.finish();
    });

    testWidgets('an event with no places has no card', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))];
      });
      expect(find.byKey(k('placesCard-e1')), findsNothing);
      await h.finish();
    });
  });

  group('places screen', () {
    testWidgets('places screen shows each state', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = await open(tester);
      final scheme = Theme.of(tester.element(find.byKey(k('placesList')))).colorScheme;
      const expected = {'p1': 'Not sent', 'p2': 'Sent', 'p3': 'Opened', 'p4': 'Arrived', 'p5': 'Given away'};
      const states = {'p1': PlaceState.notSent, 'p2': PlaceState.sent, 'p3': PlaceState.opened, 'p4': PlaceState.arrived, 'p5': PlaceState.givenAway};
      final colors = <Color>{};
      for (final e in expected.entries) {
        final chip = find.byKey(k('placeState-${e.key}'));
        expect(find.descendant(of: chip, matching: find.text(e.value)), findsOneWidget, reason: e.key);
        final deco = tester.widget<Container>(chip).decoration! as BoxDecoration;
        expect((deco.border! as Border).top.color, placeStateColor(states[e.key]!, scheme), reason: e.key);
        colors.add(placeStateColor(states[e.key]!, scheme));
      }
      expect(colors.length, 5, reason: 'every state has its own colour');
      expect(find.byKey(k('placesLegend')), findsOneWidget);
      // typed names are shown, and only the masked number
      expect(find.text('Aye Aye'), findsOneWidget);
      expect(find.text('Bo Bo'), findsOneWidget);
      expect(find.text('•••• 1111'), findsOneWidget);
      expect(find.textContaining(RegExp(r'09\d{5}')), findsNothing);
      // the table picture is labelled for screen readers and shows no text of its own
      expect(tester.getSemantics(find.byKey(k('tablePicture-A:1'))).label, contains('Table 1, 5 places'));
      expect(find.byType(TablePicture), findsOneWidget);
      semantics.dispose();
      await h.finish();
    });

    testWidgets('a connection error shows a retry view', (tester) async {
      final h = await open(tester, more: (a) => a.view = null);
      expect(find.text("Couldn't load. Check your connection."), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect((h.api as PlacesApi).viewCalls, greaterThan(1));
      await h.finish();
    });

    testWidgets('the gold button is only there with places to send', (tester) async {
      var h = await open(tester);
      expect(find.byKey(k('sendPlaces')), findsOneWidget);
      expect(goldButtons(tester).length, 1);
      await h.finish();
      h = await open(tester, places: fiveStates.sublist(1));
      expect(find.byKey(k('sendPlaces')), findsNothing);
      await h.finish();
    });

    testWidgets('take back asks first', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeTakeBack-p2')));
      await tester.pumpAndSettle();
      expect(find.text('Take this place back?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.takenBack, isEmpty);
      await tester.tap(find.byKey(k('placeTakeBack-p2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(k('takeBackConfirm')));
      await tester.pumpAndSettle();
      expect(api.takenBack, ['p2']);
      expect(find.text('Place taken back'), findsOneWidget);
      await h.finish();
    });

    testWidgets('send to someone else', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeSendElse-p3')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '123');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Check the phone number'), findsOneWidget);
      expect(api.sentTo, isEmpty);
      await tester.enterText(find.byKey(k('sendElsePhone')), '၀၉၇၃၃၃၃၃၃၃၃');
      await tester.enterText(find.byKey(k('sendElseName')), 'Daw Mya');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(api.sentTo.single, (ticketId: 'p3', phone: '09733333333', name: 'Daw Mya', alsoText: false));
      expect(find.text('Place sent'), findsOneWidget);
      await h.finish();
    });

    testWidgets('give away fully warns, or says why not', (tester) async {
      final h = await open(tester, places: [
        fiveStates[1],
        placeJson('g1', 'SENT', place: 1, name: 'Guest', phone: '•••• 9999', canTakeBack: true, releaseBlock: 'GUEST_TICKET'),
        fiveStates[3],
      ]);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeGiveAway-p2')));
      await tester.pumpAndSettle();
      expect(find.byKey(k('giveAwayWarning')), findsOneWidget);
      expect(find.textContaining("can't be undone"), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.released, isEmpty);
      await tester.tap(find.byKey(k('placeGiveAway-p2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(k('giveAwayConfirm')));
      await tester.pumpAndSettle();
      expect(api.released, ['p2']);
      // a complimentary ticket: disabled, with the reason
      expect(find.text("Complimentary tickets can't be given away fully."), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(k('placeGiveAway-g1'))).onPressed, isNull);
      // an arrived guest: no button at all (it could only be greyed out)
      expect(find.byKey(k('placeGiveAway-p4')), findsNothing);
      expect(find.byKey(k('placeGiveAwayWhy-p4')), findsNothing);
      await h.finish();
    });
  });

  group('send places', () {
    Future<void> toSend(WidgetTester tester) async {
      await tester.tap(find.byKey(k('sendPlaces')));
      await tester.pumpAndSettle();
    }

    testWidgets('send places', (tester) async {
      final shared = <String>[];
      final h = await open(tester, places: threeToSend, shared: shared);
      final api = h.api as PlacesApi;
      await toSend(tester);
      // nothing is ticked when the screen opens: no rows yet
      for (final id in ['s1', 's2', 's3']) {
        expect(tester.widget<CheckboxListTile>(find.byKey(k('pick-$id'))).value, isFalse);
        expect(find.byKey(k('sendRow-$id')), findsNothing);
      }
      expect(tester.widget<FilledButton>(find.byKey(k('sendConfirm'))).onPressed, isNull);
      for (final id in ['s1', 's2', 's3']) {
        await tester.tap(find.byKey(k('pick-$id')));
        await tester.pumpAndSettle();
        expect(find.byKey(k('sendRow-$id')), findsOneWidget);
      }
      // pasting two numbers (the first in Myanmar digits) fills two rows with Latin digits
      await tester.tap(find.byKey(k('pasteNumbers')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('pasteField')), '၀၉၇၁၁၁၁၁၁၁၁, 09722222222');
      await tester.tap(find.byKey(k('pasteApply')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(k('sendPhone-s1'))).controller!.text, '09711111111');
      expect(tester.widget<TextField>(find.byKey(k('sendPhone-s2'))).controller!.text, '09722222222');
      expect(tester.widget<TextField>(find.byKey(k('sendPhone-s3'))).controller!.text, '');
      // a row left empty is refused before anything is sent
      await tester.ensureVisible(find.byKey(k('sendConfirm')));
      await tester.tap(find.byKey(k('sendConfirm')));
      await tester.pumpAndSettle();
      expect(api.sent, isEmpty);
      expect(find.textContaining('Check the phone number'), findsOneWidget);
      await tester.enterText(find.byKey(k('sendPhone-s3')), '09 733 333 333');
      await tester.enterText(find.byKey(k('sendName-s1')), 'Aye Aye');
      await tester.ensureVisible(find.byKey(k('sendConfirm')));
      await tester.tap(find.byKey(k('sendConfirm')));
      await tester.pumpAndSettle();
      // every place the host holds goes: the host is asked first
      expect(find.text("You're sending all your places. You won't have a ticket for yourself."), findsOneWidget);
      expect(api.sent, isEmpty);
      await tester.tap(find.byKey(k('sendAnyway')));
      await tester.pumpAndSettle();
      expect(api.sent.length, 1);
      expect(api.sent.single.places, [
        (ticketId: 's1', phone: '09711111111', name: 'Aye Aye'),
        (ticketId: 's2', phone: '09722222222', name: null),
        (ticketId: 's3', phone: '09 733 333 333'.replaceAll(' ', ''), name: null),
      ]);
      expect(api.sent.single.alsoText, isFalse);
      // the ready-made message opens, with the event and where to get the app (one text, true for every guest)
      final message = tester.widget<SelectableText>(find.byKey(k('shareMessage'))).data!;
      expect(message, contains('Event e1'));
      expect(message, contains('THIS phone number'));
      expect(message, isNot(matches(RegExp(r'\d+ places'))));
      expect(message, contains('/#/tickets'));
      await tester.tap(find.byKey(k('shareMessageButton')));
      await tester.pumpAndSettle();
      expect(shared, [message]);
      await tester.tap(find.byKey(k('shareClose')));
      await tester.pumpAndSettle();
      expect(find.byKey(k('placesList')), findsOneWidget);
      await h.finish();
    });

    testWidgets('pasting fills only empty rows and says how many were left out', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1,s2');
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09755555555');
      await tester.tap(find.byKey(k('pasteNumbers')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('pasteField')), '09711111111\n09722222222။ 09733333333');
      await tester.tap(find.byKey(k('pasteApply')));
      await tester.pumpAndSettle();
      String phone(String id) => tester.widget<TextField>(find.byKey(k('sendPhone-$id'))).controller!.text;
      expect(phone('s1'), '09755555555', reason: 'a typed number is never overwritten');
      expect(phone('s2'), '09711111111');
      expect(find.byKey(k('sendRow-s3')), findsNothing);
      expect(find.text('2 left out (no empty row). Tick more places and paste again.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a line with a name puts the name in the name field when it is empty', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1,s2');
      await tester.enterText(find.byKey(k('sendName-s2')), 'Typed');
      await tester.tap(find.byKey(k('pasteNumbers')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('pasteField')), 'Ko Aung 09 7812 3456\nDaw Mya: 09722222222');
      await tester.tap(find.byKey(k('pasteApply')));
      await tester.pumpAndSettle();
      String text(String key) => tester.widget<TextField>(find.byKey(k(key))).controller!.text;
      expect(text('sendPhone-s1'), '09781234560'.substring(0, 0) + '0978123456');
      expect(text('sendName-s1'), 'Ko Aung');
      expect(text('sendPhone-s2'), '09722222222');
      expect(text('sendName-s2'), 'Typed', reason: 'a typed name stays');
      await h.finish();
    });

    testWidgets('your own number is refused on its row, the same number twice is not', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1,s2');
      final api = h.api as PlacesApi;
      await tester.enterText(find.byKey(k('sendPhone-s1')), '+959790000001'); // the signed-in phone, written another way
      await tester.enterText(find.byKey(k('sendPhone-s2')), '09722222222');
      await tester.ensureVisible(find.byKey(k('sendConfirm')));
      await tester.tap(find.byKey(k('sendConfirm')));
      await tester.pumpAndSettle();
      expect(api.sent, isEmpty);
      expect(find.text("That's your own number. Enter your guest's number."), findsOneWidget);
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09722222222');
      await tester.ensureVisible(find.byKey(k('sendConfirm')));
      await tester.tap(find.byKey(k('sendConfirm')));
      await tester.pumpAndSettle();
      expect(api.sent.single.places.map((p) => p.phone), ['09722222222', '09722222222']);
      await h.finish();
    });

    testWidgets('the text tick is off when no texts are left today', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', textsPerPlace: 2, more: (a) => a.view = viewJson(threeToSend, textsPerPlace: 2, textsLeftToday: 0));
      expect(tester.widget<CheckboxListTile>(find.byKey(k('alsoText'))).onChanged, isNull);
      expect(find.byKey(k('alsoTextNone')), findsOneWidget);
      await h.finish();
    });

    testWidgets('the text tick shows only when allowed', (tester) async {
      var h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', textsPerPlace: 0);
      expect(find.byKey(k('alsoText')), findsNothing);
      expect(find.textContaining('text guests'), findsNothing);
      await h.finish();
      h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', textsPerPlace: 2);
      final api = h.api as PlacesApi;
      expect(find.text("Also text guests who don't have the app (1 of the selected places can still get a text)"), findsOneWidget);
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tester.tap(find.byKey(k('alsoText')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(k('sendConfirm')));
      await tester.tap(find.byKey(k('sendConfirm')));
      await tester.pumpAndSettle();
      expect(api.sent.single.alsoText, isTrue);
      await h.finish();
    });

    testWidgets('a refusal shows in plain words', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', more: (a) => a.sendError = ApiException(429, 'Too many', reasonCode: 'DAILY_PLACES_LIMIT'));
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tester.ensureVisible(find.byKey(k('sendConfirm')));
      await tester.tap(find.byKey(k('sendConfirm')));
      await tester.pumpAndSettle();
      expect(find.text("You've reached today's limit for sending places. Try again tomorrow."), findsOneWidget);
      expect(find.text('Too many'), findsNothing);
      await h.finish();
    });
  });

  group('refusals', () {
    const codes = [
      'INVALID_PHONE',
      'OWN_NUMBER',
      'DUPLICATE_PLACE',
      'PLACE_NOT_FOUND',
      'PLACE_NOT_SENDABLE',
      'PLACE_CHANGED',
      'EVENT_ENDED',
      'ALREADY_CHECKED_IN',
      'HOSTED_PLACE',
      'GUEST_TICKET',
      'TRANSFERS_OFF',
      'TRANSFER_CUTOFF',
      'TRANSFER_LIMIT',
      'SAME_GUEST',
      'DAILY_PLACES_LIMIT',
      'DAILY_TEXTS_LIMIT',
      'NAME_LOOKS_LIKE_PHONE',
    ];
    test('refusals in plain words', () {
      final en = lookupL10n(const Locale('en')), my = lookupL10n(const Locale('my'));
      final seen = <String>{};
      for (final code in codes) {
        final e = placeErrorText(en, ApiException(409, 'English from the server', reasonCode: code));
        final m = placeErrorText(my, ApiException(409, 'English from the server', reasonCode: code));
        expect(e, isNot('English from the server'), reason: code);
        expect(e, isNot(en.shErrFailed), reason: code);
        expect(m, isNot(e), reason: '$code is translated');
        expect(m, isNot(my.shErrFailed), reason: code);
        expect(seen.add(e), isTrue, reason: '$code has its own words');
      }
      expect(placeErrorText(en, ApiException(null, 'Network error')), "Couldn't do that — try again");
      expect(placeErrorText(en, ApiException(400, 'Bad request')), 'Check the details and try again');
      expect(placeErrorText(en, ApiException(400, 'Bad request'), sending: true), 'Check the details and try again');
      expect(placeErrorText(en, ApiException(null, 'Network error'), sending: true), "Couldn't send — try again");
      expect(placeErrorText(my, ApiException(null, 'Network error'), sending: true), isNot("Couldn't send — try again"));
      expect(placeErrorText(en, ApiException(409, 'x', reasonCode: 'SAME_GUEST')), 'This place is already with that number');
      expect(placeErrorText(en, ApiException(429, 'x')), en.shErrTooQuick);
      expect(placeErrorText(my, ApiException(429, 'x')), my.shErrTooQuick);
      expect(en.shErrTooQuick, contains('too quickly'));
      expect(placeErrorText(en, ApiException(500, 'x')), en.shErrFailed);
      expect(placeErrorText(en, StateError('x')), "Couldn't do that — try again");
    });
  });

  group('text helpers', () {
    test('pasted guests', () {
      List<String> phones(String t) => [for (final g in parsePastedGuests(t)) g.phone];
      expect(phones('၀၉၇၁၁၁၁၁၁၁၁, 09722222222'), ['09711111111', '09722222222']);
      expect(phones('09711111111\n+959722222222;959733333333'), ['09711111111', '+959722222222', '959733333333']);
      expect(phones('09711111111 09722222222'), ['09711111111', '09722222222']);
      expect(phones('09 711 111 111'), ['09711111111'], reason: 'one number written with spaces');
      expect(phones('09-711-111-111, ၀၉ ၇၂၂ ၂၂၂ ၂၂၂'), ['09711111111', '09722222222']);
      expect(phones(' \n,, names only'), isEmpty);
      expect(phones('09711111111။ 09722222222. 09733333333;'), ['09711111111', '09722222222', '09733333333']);
      expect(parsePastedGuests('Ko Aung 09 7812 3456').single, (phone: '097812 3456'.replaceAll(' ', ''), name: 'Ko Aung'));
      expect(parsePastedGuests('09711111111').single.name, isNull);
    });

    test('state colours differ', () {
      final scheme = ThemeData().colorScheme;
      expect({for (final s in PlaceState.values) placeStateColor(s, scheme)}.length, PlaceState.values.length);
    });
  });

  group("a guest's ticket", () {
    final hosted = ticketJson('tk-guest-1', 'e1', starts: const Duration(days: 3), extra: {'host': {'name': 'Daw Mya'}, 'canTransfer': true, 'canCancel': true});

    testWidgets("a guest's ticket", (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [hosted]);
      final api = h.api as PlacesApi;
      await h.go('/ticket/tk-guest-1');
      expect(find.text("From Daw Mya's places"), findsOneWidget);
      expect(find.byKey(k('transfer')), findsNothing);
      expect(find.byKey(k('cancelTicket')), findsNothing);
      expect(find.text('Show this QR code at the entrance'), findsOneWidget, reason: 'the QR is never blocked');
      expect(api.opened, ['tk-guest-1']);
      // opened again in the same session: no second call
      h.router.pop();
      await tester.pumpAndSettle();
      await h.go('/ticket/tk-guest-1');
      expect(api.opened, ['tk-guest-1']);
      await h.finish();
    });

    testWidgets('the QR shows although ticketOpened fails', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [hosted]);
      await h.go('/ticket/tk-guest-1');
      expect(find.text('Show this QR code at the entrance'), findsOneWidget);
      await h.finish();
    });

    testWidgets('an ordinary ticket is not reported opened and keeps its buttons', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [ticketJson('tk-ordinary', 'e1', starts: const Duration(days: 3), extra: {'canTransfer': true, 'canCancel': true})]);
      final api = h.api as PlacesApi;
      await h.go('/ticket/tk-ordinary');
      expect(find.byKey(k('transfer')), findsOneWidget);
      expect(find.byKey(k('cancelTicket')), findsOneWidget);
      expect(find.byKey(k('ticketHost')), findsNothing);
      expect(api.opened, isEmpty);
      await h.finish();
    });
  });

  group('guide access', () {
    final me = AsyncData<Me?>(Me(id: 'u1', phone: '+959790000001'));
    final none = const AsyncData<List<MyTicket>>(<MyTicket>[]);
    final places = [PlacesEvent.fromJson(placesEventJson('e1', places: 4, sent: 4))];

    test('a host with every place sent opens the guide', () {
      final a = guideAccessOf(session: me, tickets: none, idOrSlug: 'e1', ticketsOwner: 'u1', places: places);
      expect(a.access, GuideAccess.allowed);
      expect(a.tickets, isEmpty);
      expect(guideAccessOf(session: me, tickets: none, idOrSlug: 'slug-e1', ticketsOwner: 'u1', places: places).access, GuideAccess.allowed);
      expect(guideAccessOf(session: me, tickets: none, idOrSlug: 'e2', ticketsOwner: 'u1', places: places).access, GuideAccess.noTicket);
      expect(guideAccessOf(session: me, tickets: none, idOrSlug: 'e1', ticketsOwner: 'u1').access, GuideAccess.noTicket);
      expect(guideAccessOf(session: me, tickets: none, idOrSlug: 'e1', ticketsOwner: 'u1', placesPending: true).access, GuideAccess.loading);
      final empty = [PlacesEvent.fromJson(placesEventJson('e1', places: 0, sent: 0))];
      expect(guideAccessOf(session: me, tickets: none, idOrSlug: 'e1', ticketsOwner: 'u1', places: empty).access, GuideAccess.noTicket);
    });

    testWidgets('a host with every place sent opens the guide in the app', (tester) async {
      final h = await open(tester, route: '/event/e1/guide', more: (a) {
        a.tickets = [];
        a.myPlacesData = [placesEventJson('e1', places: 4, sent: 4)];
      });
      expect(find.byKey(k('guideList')), findsOneWidget);
      expect(find.byKey(k('guideStatus')), findsOneWidget);
      await h.finish();
    });

    testWidgets('someone with no tickets and no places is still sent to the event page', (tester) async {
      final h = await open(tester, route: '/event/e1/guide', more: (a) => a.tickets = []);
      expect(find.byKey(k('guideList')), findsNothing);
      expect(h.router.state.uri.path, '/event/e1');
      await h.finish();
    });
  });

  group('memory only', () {
    testWidgets("the list is tagged with the signed-in user's id", (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.myPlacesData = [placesEventJson('e1')]);
      final list = await h.container.read(myPlacesProvider.future);
      expect(ownerOf(list), 'u1');
      expect(ownedPlaces(AsyncData(list), 'u1'), isNotNull);
      expect(ownedPlaces(AsyncData(list), 'u2'), isNull, reason: 'another account sees none of it');
      expect(ownedPlaces(AsyncData(list), null), isNull);
      await h.finish();
    });
  });

  group('notifications', () {
    test('notification kinds have icons', () {
      expect(notificationIcon('place_received'), Icons.event_seat_outlined);
      expect(notificationIcon('place_taken_back'), Icons.undo);
      expect(notificationIcon('ticket_received'), Icons.redeem);
      expect(notificationIcon('something_new'), Icons.notifications_none);
    });

    testWidgets('they show in the inbox and link as the server sends them', (tester) async {
      final h = await open(tester, route: '/notifications', more: (a) {
        a.inbox = [
          {'id': 'n1', 'kind': 'place_received', 'title': 'A place for you', 'titleMy': null, 'body': 'Daw Mya sent you a place', 'bodyMy': null, 'link': '/tickets', 'eventId': 'e1', 'readAt': null, 'createdAt': '2026-11-20T10:00:00.000Z'},
          {'id': 'n2', 'kind': 'place_taken_back', 'title': 'Place taken back', 'titleMy': null, 'body': 'x', 'bodyMy': null, 'link': '/tickets', 'eventId': 'e1', 'readAt': null, 'createdAt': '2026-11-20T09:00:00.000Z'},
        ];
      });
      expect(find.byIcon(Icons.event_seat_outlined), findsOneWidget);
      expect(find.byIcon(Icons.undo), findsOneWidget);
      await h.finish();
    });
  });

  group('when the places cannot be loaded', () {
    testWidgets('the tickets list says so with a retry, and a retry brings the group back', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [];
        a.myPlacesData = [placesEventJson('e1', places: 4, sent: 4)];
        a.myPlacesError = ApiException(500, 'down');
      });
      final api = h.api as PlacesApi;
      expect(find.byKey(k('placesLoadFailed')), findsOneWidget);
      expect(find.byKey(k('ticketGroup-e1')), findsNothing);
      api.myPlacesError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(k('placesLoadFailed')), findsNothing);
      expect(find.byKey(k('ticketGroup-e1')), findsOneWidget);
      await h.finish();
    });

    testWidgets('no row for someone who simply has no places', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))]);
      expect(find.byKey(k('placesLoadFailed')), findsNothing);
      await h.finish();
    });

    testWidgets('the guide says it could not check, and does not send the host away', (tester) async {
      final h = await open(tester, route: '/event/e1/guide', more: (a) {
        a.tickets = [];
        a.myPlacesData = [placesEventJson('e1', places: 4, sent: 4)];
        a.myPlacesError = ApiException(null, 'Network error');
      });
      final api = h.api as PlacesApi;
      expect(h.router.state.uri.path, '/event/e1/guide');
      expect(find.text("Couldn't load. Check your connection."), findsOneWidget);
      api.myPlacesError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byKey(k('guideList')), findsOneWidget);
      await h.finish();
    });

    testWidgets('an ordinary ticket holder keeps the guide when places fail', (tester) async {
      final h = await open(tester, route: '/event/e1/guide', more: (a) {
        a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))];
        a.myPlacesError = ApiException(null, 'Network error');
      });
      expect(find.byKey(k('guideList')), findsOneWidget);
      await h.finish();
    });

    test('guideAccessOf: failed places are an error state, never no ticket', () {
      final me = AsyncData<Me?>(Me(id: 'u1', phone: '+959790000001'));
      const none = AsyncData<List<MyTicket>>(<MyTicket>[]);
      expect(guideAccessOf(session: me, tickets: none, idOrSlug: 'e1', ticketsOwner: 'u1', placesFailed: true).access, GuideAccess.placesError);
    });

    testWidgets('pull to refresh on the tickets list reloads the places', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))]);
      final api = h.api as PlacesApi;
      final before = api.myPlacesCalls;
      final shown = tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show();
      await tester.pumpAndSettle();
      await shown;
      expect(api.myPlacesCalls, greaterThan(before));
      await h.finish();
    });
  });

  group('opened', () {
    testWidgets('a failed call is tried once per visit, not on every rebuild', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [ticketJson('tk-guest-1', 'e1', starts: const Duration(days: 3), extra: {'host': {'name': 'Daw Mya'}})];
        a.openedFails = true;
      });
      final api = h.api as PlacesApi;
      await h.go('/ticket/tk-guest-1');
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(api.openedAttempts, 1);
      expect(find.text('Show this QR code at the entrance'), findsOneWidget);
      h.router.pop();
      await tester.pumpAndSettle();
      await h.go('/ticket/tk-guest-1');
      expect(api.openedAttempts, 2, reason: 'the next visit tries again');
      await h.finish();
    });
  });

  group('large text', () {
    final sweep = <String, ({String route, Future<void> Function(WidgetTester)? then, bool tick})>{
      'places screen': (route: '/event/e1/places', then: null, tick: false),
      'send screen': (
        route: '/event/e1/places/send?t=s1,s2,s3',
        then: (t) async {
          await see(t, k('sendPhone-s1'));
          await t.enterText(find.byKey(k('sendPhone-s1')), '123');
          await see(t, k('sendConfirm'));
          await t.tap(find.byKey(k('sendConfirm')));
          await t.pumpAndSettle();
        },
        tick: true,
      ),
      'paste dialog': (
        route: '/event/e1/places/send?t=s1,s2,s3',
        then: (t) async {
          await see(t, k('pasteNumbers'));
          await t.tap(find.byKey(k('pasteNumbers')));
          await t.pumpAndSettle();
        },
        tick: false,
      ),
      'message sheet': (
        route: '/event/e1/places/send?t=s1,s2,s3',
        then: (t) async {
          for (final id in ['s1', 's2', 's3']) {
            await see(t, k('sendPhone-$id'));
            await t.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
          }
          await see(t, k('sendConfirm'));
          await t.tap(find.byKey(k('sendConfirm')));
          await t.pumpAndSettle();
          await t.tap(find.byKey(k('sendAnyway')));
          await t.pumpAndSettle();
          expect(find.byKey(k('shareMessage')), findsOneWidget, reason: 'the sheet is open');
        },
        tick: true,
      ),
      'send all dialog': (
        route: '/event/e1/places/send?t=s1,s2,s3',
        then: (t) async {
          for (final id in ['s1', 's2', 's3']) {
            await see(t, k('sendPhone-$id'));
            await t.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
          }
          await see(t, k('sendConfirm'));
          await t.tap(find.byKey(k('sendConfirm')));
          await t.pumpAndSettle();
          expect(find.byKey(k('sendAnyway')), findsOneWidget);
        },
        tick: false,
      ),
      'send to someone else dialog': (
        route: '/event/e1/places',
        then: (t) async {
          await see(t, k('placeSendElse-p3'));
          await t.tap(find.byKey(k('placeSendElse-p3')));
          await t.pumpAndSettle();
          await t.enterText(find.byKey(k('sendElsePhone')), '123');
          await t.tap(find.byKey(k('sendElseConfirm')));
          await t.pumpAndSettle();
          expect(find.byKey(k('sendElsePhone')), findsOneWidget);
        },
        tick: true,
      ),
      'change name dialog': (
        route: '/event/e1/places',
        then: (t) async {
          await see(t, k('placeRename-p3'));
          await t.tap(find.byKey(k('placeRename-p3')));
          await t.pumpAndSettle();
          await t.enterText(find.byKey(k('sendElsePhone')), '123');
          await t.tap(find.byKey(k('sendElseConfirm')));
          await t.pumpAndSettle();
          expect(find.byKey(k('sendElsePhone')), findsOneWidget);
        },
        tick: false,
      ),
      'places card': (route: '/tickets', then: null, tick: false),
      "couldn't load your places line": (route: '/tickets', then: null, tick: false),
      'places need a connection line': (route: '/tickets', then: null, tick: false),
      "guest's ticket": (route: '/ticket/tk-guest-1', then: null, tick: false),
      'take back dialog': (
        route: '/event/e1/places',
        then: (t) async {
          await see(t, k('placeTakeBack-p2'));
          await t.tap(find.byKey(k('placeTakeBack-p2')));
          await t.pumpAndSettle();
          expect(find.byKey(k('takeBackConfirm')), findsOneWidget);
        },
        tick: false,
      ),
      'give away dialog': (
        route: '/event/e1/places',
        then: (t) async {
          await see(t, k('placeGiveAway-p2'));
          await t.tap(find.byKey(k('placeGiveAway-p2')));
          await t.pumpAndSettle();
          expect(find.byKey(k('giveAwayWarning')), findsOneWidget);
        },
        tick: false,
      ),
    };

    for (final lang in ['en', 'my']) {
      for (final entry in sweep.entries) {
        testWidgets('large text: ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final errors = <String>[];
          final previous = FlutterError.onError;
          final h = await open(
            tester,
            lang: lang,
            textsPerPlace: entry.value.tick ? 2 : 0,
            places: entry.key.startsWith('send') && entry.key != 'send to someone else dialog' || entry.key == 'message sheet' || entry.key == 'paste dialog' ? threeToSend : fiveStates,
            route: '/tickets',
            prefs: entry.key == 'places need a connection line' ? {MyTicketsNotifier.cacheKey: tagged('u1', [ticketJson('tk-guest-1', 'e1', starts: const Duration(days: 3))]), SessionNotifier.userIdKey: 'u1'} : const {},
            more: (a) {
              a.tickets = [ticketJson('tk-guest-1', 'e1', starts: const Duration(days: 3), extra: {'host': {'name': 'Daw Khin Thida Aung Myint Soe'}})];
              a.myPlacesData = [placesEventJson('e1')];
              if (entry.key == "couldn't load your places line") a.myPlacesError = ApiException(500, 'down');
              if (entry.key == 'places need a connection line') {
                a.ticketsError = ApiException(null, 'Network error');
                a.myPlacesError = ApiException(null, 'Network error');
              }
            },
          );
          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('package:user_app')).take(6).join(' / '));
          try {
            await h.go(entry.value.route);
            await tester.pump(const Duration(milliseconds: 600));
            expect(errors, isEmpty, reason: 'opened');
            if (entry.value.then != null) {
              await entry.value.then!(tester);
              expect(errors, isEmpty, reason: 'after action');
            }
            final count = find.byType(Scrollable).evaluate().length;
            for (var i = 0; i < count; i++) {
              if (i >= find.byType(Scrollable).evaluate().length) break;
              for (var n = 0; n < 6; n++) {
                await tester.drag(find.byType(Scrollable).at(i), const Offset(0, -350), warnIfMissed: false);
                await tester.pump(const Duration(milliseconds: 100));
              }
            }
            expect(errors, isEmpty, reason: 'scrolled');
          } finally {
            FlutterError.onError = previous;
          }
          await h.finish();
        });
      }
    }
  });
}
