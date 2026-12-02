import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:user_app/app/places_providers.dart';
import 'package:user_app/app/places_text.dart';
import 'package:user_app/app/providers.dart';
import 'package:user_app/l10n/app_localizations.dart';

import 'event_guide_test.dart' hide main;
import 'places_test.dart' hide main;
import 'tickets_saved_first_test.dart' show tagged;

String phoneText(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(k(key))).controller!.text;

Future<void> tapSend(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(k('sendConfirm')));
  await tester.tap(find.byKey(k('sendConfirm')));
  await tester.pumpAndSettle();
}

Future<void> tick(WidgetTester tester, String id) async {
  await tester.ensureVisible(find.byKey(k('pick-$id')));
  await tester.tap(find.byKey(k('pick-$id')));
  await tester.pumpAndSettle();
}

/// A table of ten places with the host holding [mine] of them, plus the places sent.
List<Map<String, dynamic>> fourPlaces() => [
      placeJson('s1', 'NOT_SENT', place: 1, canSend: true),
      placeJson('s2', 'NOT_SENT', place: 2, canSend: true),
      placeJson('s3', 'NOT_SENT', place: 3, canSend: true),
      placeJson('s4', 'NOT_SENT', place: 4, canSend: true),
    ];

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  group('names that look like phone numbers (1)', () {
    testWidgets('a name with a phone number is refused on its row, before anything is sent', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1,s2');
      final api = h.api as PlacesApi;
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tester.enterText(find.byKey(k('sendName-s1')), 'Ko Aung 09 7812 3456');
      await tester.enterText(find.byKey(k('sendPhone-s2')), '09722222222');
      await tester.enterText(find.byKey(k('sendName-s2')), 'Daw Mya');
      await tapSend(tester);
      expect(api.sent, isEmpty);
      expect(find.text("A name can't contain a phone number"), findsOneWidget);
      // under the NAME field of that row, not the phone field
      final nameField = tester.widget<TextField>(find.byKey(k('sendName-s1')));
      expect(nameField.decoration!.errorText, "A name can't contain a phone number");
      expect(tester.widget<TextField>(find.byKey(k('sendPhone-s1'))).decoration!.errorText, isNull);
      expect(tester.widget<TextField>(find.byKey(k('sendName-s2'))).decoration!.errorText, isNull);
      await h.finish();
    });

    testWidgets('Myanmar digits and dashes count as well, short runs of digits do not', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1,s2,s3');
      final api = h.api as PlacesApi;
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tester.enterText(find.byKey(k('sendName-s1')), '၀၉-၇၈၁၂-၃၄၅၆');
      await tester.enterText(find.byKey(k('sendPhone-s2')), '09722222222');
      await tester.enterText(find.byKey(k('sendName-s2')), 'Table 12 seat 3'); // 3 digits in all
      await tester.enterText(find.byKey(k('sendPhone-s3')), '09733333333');
      await tester.enterText(find.byKey(k('sendName-s3')), 'Room 123456'); // 6 digits
      await tapSend(tester);
      expect(api.sent, isEmpty, reason: 'the first row is refused');
      expect(tester.widget<TextField>(find.byKey(k('sendName-s1'))).decoration!.errorText, isNotNull);
      expect(tester.widget<TextField>(find.byKey(k('sendName-s2'))).decoration!.errorText, isNull);
      expect(tester.widget<TextField>(find.byKey(k('sendName-s3'))).decoration!.errorText, isNull);
      await h.finish();
    });

    testWidgets('name fields hold 60 characters at most', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1');
      expect(tester.widget<TextField>(find.byKey(k('sendName-s1'))).maxLength, 60);
      await h.finish();
      final h2 = await open(tester);
      await tester.tap(find.byKey(k('placeSendElse-p3')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(k('sendElseName'))).maxLength, 60);
      await h2.finish();
    });

    testWidgets('the send-to-someone-else dialog checks the name too', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeSendElse-p3')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09733333333');
      await tester.enterText(find.byKey(k('sendElseName')), 'Call 09 7812 3456');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(api.sentTo, isEmpty);
      expect(tester.widget<TextField>(find.byKey(k('sendElseName'))).decoration!.errorText, "A name can't contain a phone number");
      expect(tester.widget<TextField>(find.byKey(k('sendElsePhone'))).decoration!.errorText, isNull);
      await h.finish();
    });

    testWidgets('a 400 with no code reads "Check the details and try again"', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', more: (a) => a.sendError = ApiException(400, 'Bad Request'));
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(find.text('Check the details and try again'), findsOneWidget);
      expect(find.text('That didn\'t work. Try again.'), findsNothing);
      await h.finish();
    });

    testWidgets('the server refusing a name says so in its own words', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', more: (a) => a.sendError = ApiException(400, 'x', reasonCode: 'NAME_LOOKS_LIKE_PHONE'));
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(find.text("A name can't contain a phone number"), findsOneWidget);
      await h.finish();
    });
  });

  group("protect the host's own place (2)", () {
    testWidgets('the screen opens with nothing ticked, from My places too', (tester) async {
      final h = await open(tester, places: fourPlaces());
      await tester.tap(find.byKey(k('sendPlaces')));
      await tester.pumpAndSettle();
      for (final id in ['s1', 's2', 's3', 's4']) {
        expect(tester.widget<CheckboxListTile>(find.byKey(k('pick-$id'))).value, isFalse, reason: id);
      }
      expect(find.byKey(k('sendRow-s1')), findsNothing);
      expect(find.text('Keep a place for yourself — leave it unticked'), findsOneWidget);
      await h.finish();
    });

    testWidgets('no hint when the host already used a place of their own', (tester) async {
      final mine = placeJson('own', 'ARRIVED', place: 5); // no phone: the host's own, checked in
      final h = await open(tester, places: [...fourPlaces(), mine], route: '/event/e1/places/send');
      expect(find.text('Keep a place for yourself — leave it unticked'), findsNothing);
      // so sending the others is not "all your places"
      for (final id in ['s1', 's2', 's3', 's4']) {
        await tick(tester, id);
        await tester.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
      }
      await tapSend(tester);
      expect(find.byKey(k('sendAnyway')), findsNothing);
      expect((h.api as PlacesApi).sent.single.places.length, 4);
      await h.finish();
    });

    testWidgets('sending every place asks first; Cancel sends nothing, Send anyway sends', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send');
      final api = h.api as PlacesApi;
      for (final id in ['s1', 's2', 's3']) {
        await tick(tester, id);
        await tester.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
      }
      await tapSend(tester);
      expect(find.text("You're sending all your places. You won't have a ticket for yourself."), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.sent, isEmpty);
      expect(find.byKey(k('sendRow-s1')), findsOneWidget, reason: 'the form stays as it was');
      await tapSend(tester);
      await tester.tap(find.byKey(k('sendAnyway')));
      await tester.pumpAndSettle();
      expect(api.sent.single.places.length, 3);
      await h.finish();
    });

    testWidgets('sending some of them does not ask', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send');
      final api = h.api as PlacesApi;
      for (final id in ['s1', 's2']) {
        await tick(tester, id);
        await tester.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
      }
      await tapSend(tester);
      expect(find.byKey(k('sendAnyway')), findsNothing);
      expect(api.sent.single.places.length, 2);
      await h.finish();
    });

    testWidgets('the confirm is in Myanmar too', (tester) async {
      final h = await open(tester, lang: 'my', places: [placeJson('s1', 'NOT_SENT', place: 1, canSend: true)], route: '/event/e1/places/send');
      await tick(tester, 's1');
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(find.byKey(k('sendAnyway')), findsOneWidget);
      expect(find.text("You're sending all your places. You won't have a ticket for yourself."), findsNothing, reason: 'not the English words');
      expect(find.text('Send anyway'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      await h.finish();
    });
  });

  group('the table picture (3)', () {
    Future<List<Color>> colorsOf(WidgetTester tester) async => tester.widget<TablePicture>(find.byType(TablePicture)).placeColors;

    testWidgets('places that are not the host\'s are neutral, not "given away"', (tester) async {
      // a table of 5 sold by the seat: the host holds places 1 (sent) and 2 (not sent); 3 to 5 belong to others
      final h = await open(tester, places: [
        placeJson('a1', 'SENT', place: 1, name: 'Aye', phone: '•••• 1111', canTakeBack: true),
        placeJson('a2', 'NOT_SENT', place: 2, canSend: true),
      ]);
      final colors = await colorsOf(tester);
      final scheme = Theme.of(tester.element(find.byType(TablePicture))).colorScheme;
      expect(colors.length, 5);
      expect(colors[0], placeStateColor(PlaceState.sent, scheme));
      expect(colors[1], placeStateColor(PlaceState.notSent, scheme));
      for (final i in [2, 3, 4]) {
        expect(colors[i], colors[2]);
        for (final s in PlaceState.values) {
          expect(colors[i], isNot(placeStateColor(s, scheme)), reason: 'not the colour of $s');
        }
      }
      // not in the legend
      expect(find.descendant(of: find.byKey(k('placesLegend')), matching: find.byType(Row)).evaluate().length, PlaceState.values.length);
      // the picture says how many are yours
      final label = tester.widget<Semantics>(find.byKey(k('tablePicture-A:1'))).properties.label!;
      expect(label, 'Table Table 1, 5 places, 2 yours');
      await h.finish();
    });

    testWidgets('a place given away still shows as given away', (tester) async {
      final h = await open(tester, places: [
        placeJson('a1', 'GIVEN_AWAY', place: 1, phone: '•••• 1111'),
        placeJson('a2', 'NOT_SENT', place: 2, canSend: true),
      ]);
      final colors = await colorsOf(tester);
      final scheme = Theme.of(tester.element(find.byType(TablePicture))).colorScheme;
      expect(colors[0], placeStateColor(PlaceState.givenAway, scheme));
      await h.finish();
    });

    testWidgets('a whole table keeps the plain label', (tester) async {
      final h = await open(tester, places: [for (var n = 1; n <= 5; n++) placeJson('w$n', 'NOT_SENT', place: n, canSend: true)]);
      final label = tester.widget<Semantics>(find.byKey(k('tablePicture-A:1'))).properties.label!;
      expect(label, 'Table Table 1, 5 places');
      await h.finish();
    });
  });

  group('rename (4)', () {
    testWidgets('Change name is offered on sent and opened places, with the name filled in', (tester) async {
      final h = await open(tester);
      expect(find.byKey(k('placeRename-p2')), findsOneWidget);
      expect(find.byKey(k('placeRename-p3')), findsOneWidget);
      expect(find.byKey(k('placeRename-p1')), findsNothing, reason: 'not sent');
      expect(find.byKey(k('placeRename-p4')), findsNothing, reason: 'arrived');
      await tester.tap(find.byKey(k('placeRename-p2')));
      await tester.pumpAndSettle();
      expect(phoneText(tester, 'sendElseName'), 'Aye Aye');
      expect(find.byKey(k('sendElseText')), findsNothing, reason: 'no text is sent for a rename');
      await h.finish();
    });

    testWidgets('it sends the same number with the new name and says "Name changed"', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeRename-p2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09 711 111 111');
      await tester.enterText(find.byKey(k('sendElseName')), 'Aye Aye Mon');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(api.sentTo.single, (ticketId: 'p2', phone: '09711111111', name: 'Aye Aye Mon', alsoText: false));
      expect(find.text('Name changed'), findsOneWidget);
      expect(find.text('Place sent'), findsNothing);
      await h.finish();
    });

    testWidgets('a number that is not the one the place went to is refused here (it would move the place)', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeRename-p2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09711112222');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(api.sentTo, isEmpty);
      expect(find.text("That isn't the number this place was sent to"), findsOneWidget);
      await h.finish();
    });

    testWidgets('an emptied name is sent as empty, so the server clears it', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      await tester.tap(find.byKey(k('placeRename-p2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09711111111');
      await tester.enterText(find.byKey(k('sendElseName')), '');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(api.sentTo.single.name, '');
      await h.finish();
    });

    testWidgets('sending to someone else no longer says "Place sent" for a rename, and still does for a send', (tester) async {
      final h = await open(tester);
      await tester.tap(find.byKey(k('placeSendElse-p3')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09733333333');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(find.text('Place sent'), findsOneWidget);
      await h.finish();
    });

    testWidgets('SAME_GUEST is explained under the phone field', (tester) async {
      final h = await open(tester, more: (a) => a.sendError = ApiException(409, 'x', reasonCode: 'SAME_GUEST'));
      await tester.tap(find.byKey(k('placeSendElse-p3')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(k('sendElsePhone')), '09733333333');
      await tester.tap(find.byKey(k('sendElseConfirm')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(k('sendElsePhone'))).decoration!.errorText, 'This place is already with that number');
      await h.finish();
    });
  });

  group('places that cannot be loaded offline (5)', () {
    final cached = {MyTicketsNotifier.cacheKey: tagged('u1', [ticketJson('tk1', 'e1', starts: const Duration(days: 3))]), SessionNotifier.userIdKey: 'u1'};

    testWidgets('with nothing loaded yet: a quiet line, not the card silently missing', (tester) async {
      final h = await open(tester, route: '/tickets', prefs: cached, more: (a) {
        a.ticketsError = ApiException(null, 'Network error');
        a.myPlacesError = ApiException(null, 'Network error');
      });
      expect(find.text('Available offline'), findsOneWidget, reason: 'the saved copy is on screen');
      expect(find.byKey(k('placesNeedConnection')), findsOneWidget);
      expect(find.text('Your places need a connection'), findsOneWidget);
      expect(find.byKey(k('placesLoadFailed')), findsNothing, reason: 'no retry row while offline');
      await h.finish();
    });

    testWidgets('after a good load, the last list stays in memory and the card stays', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))];
        a.myPlacesData = [placesEventJson('e1')];
      });
      expect(find.byKey(k('placesCard-e1')), findsOneWidget);
      final api = h.api as PlacesApi;
      api.ticketsError = ApiException(null, 'Network error');
      api.myPlacesError = ApiException(null, 'Network error');
      h.container.invalidate(myPlacesProvider);
      await h.container.read(myTicketsProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(find.text('Available offline'), findsOneWidget);
      expect(find.byKey(k('placesCard-e1')), findsOneWidget, reason: 'the last list for the same person');
      expect(find.byKey(k('placesNeedConnection')), findsNothing);
      await h.finish();
    });

    testWidgets('places-only groups stay too, and nothing is written to disk', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [];
        a.myPlacesData = [placesEventJson('e1', places: 4, sent: 4)];
      });
      expect(find.byKey(k('ticketGroup-e1')), findsOneWidget);
      final keysBefore = h.prefs.getKeys().toSet();
      final api = h.api as PlacesApi;
      api.ticketsError = ApiException(null, 'Network error');
      api.myPlacesError = ApiException(null, 'Network error');
      h.container.invalidate(myPlacesProvider);
      await h.container.read(myTicketsProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(find.byKey(k('ticketGroup-e1')), findsOneWidget);
      expect(h.prefs.getKeys().toSet(), keysBefore);
      for (final key in h.prefs.getKeys()) {
        final v = h.prefs.get(key);
        expect(v is String && v.contains('slug-e1'), isFalse, reason: 'places are never saved ($key)');
      }
      await h.finish();
    });

    testWidgets('another person never sees the last list', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [ticketJson('tk1', 'e1', starts: const Duration(days: 3))];
        a.myPlacesData = [placesEventJson('e1')];
      });
      final list = await h.container.read(myPlacesProvider.future);
      expect(lastGoodPlaces(h.container.read(lastPlacesProvider), 'u1'), isNotNull);
      expect(lastGoodPlaces(h.container.read(lastPlacesProvider), 'u2'), isNull);
      expect(list, isNotEmpty);
      await h.finish();
    });
  });

  group('the ready-made message and failed actions (6)', () {
    testWidgets('one message, true for every guest, no count', (tester) async {
      final shared = <String>[];
      final h = await open(tester, places: fourPlaces(), shared: shared, route: '/event/e1/places/send');
      for (final id in ['s1', 's2']) {
        await tick(tester, id);
        await tester.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
      }
      await tapSend(tester);
      final two = tester.widget<SelectableText>(find.byKey(k('shareMessage'))).data!;
      expect(two, startsWith("I've sent you a place for Event e1 on Event 360. Get the app and sign in with THIS phone number to see your ticket: "));
      expect(two, endsWith('/#/tickets'));
      await h.finish();
      // one place gives the very same words
      final h2 = await open(tester, places: fourPlaces(), route: '/event/e1/places/send');
      await tick(tester, 's1');
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(tester.widget<SelectableText>(find.byKey(k('shareMessage'))).data!, two);
      await h2.finish();
    });

    testWidgets('in Myanmar it has the event and the link', (tester) async {
      final h = await open(tester, lang: 'my', places: fourPlaces(), route: '/event/e1/places/send');
      await tick(tester, 's1');
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      final text = tester.widget<SelectableText>(find.byKey(k('shareMessage'))).data!;
      expect(text, contains('ပွဲ e1'));
      expect(text, contains('/#/tickets'));
      expect(text, isNot(contains("I've sent")));
      await h.finish();
    });

    testWidgets('a guest ticket from a host known only by a masked number says "your host"', (tester) async {
      final masked = ticketJson('tk-guest-2', 'e1', starts: const Duration(days: 3), extra: {'host': {'name': '•••• 1234'}});
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [masked]);
      await h.go('/ticket/tk-guest-2');
      expect(find.text("From your host's places"), findsOneWidget);
      expect(find.textContaining('1234'), findsNothing);
      await h.finish();
    });

    testWidgets('a named host is still named', (tester) async {
      final named = ticketJson('tk-guest-3', 'e1', starts: const Duration(days: 3), extra: {'host': {'name': 'Daw Mya'}});
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [named]);
      await h.go('/ticket/tk-guest-3');
      expect(find.text("From Daw Mya's places"), findsOneWidget);
      await h.finish();
    });

    testWidgets('a send with no connection says "Couldn\'t send", not "Couldn\'t load"', (tester) async {
      final h = await open(tester, places: threeToSend, route: '/event/e1/places/send?t=s1', more: (a) => a.sendError = ApiException(null, 'Network error'));
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(find.text("Couldn't send — try again"), findsOneWidget);
      expect(find.textContaining("Couldn't load"), findsNothing);
      await h.finish();
    });

    testWidgets('take back with no connection says what failed, not "Couldn\'t load"', (tester) async {
      final h = await open(tester);
      final api = h.api as PlacesApi;
      api.takeBackError = ApiException(null, 'Network error');
      await tester.tap(find.byKey(k('placeTakeBack-p2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(k('takeBackConfirm')));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't do that — try again"), findsOneWidget);
      expect(find.textContaining("Couldn't load"), findsNothing);
      await h.finish();
    });
  });

  group('an unclear send result (7)', () {
    testWidgets('a timeout, then the places show as sent: it counts as sent', (tester) async {
      final h = await open(tester, places: fourPlaces(), route: '/event/e1/places/send', more: (a) {
        a.sendError = ApiException(null, 'Network error');
        a.onSendError = (places) {
          // the send had gone through: the next read shows the places as sent
          final ids = places.map((p) => p.ticketId).toSet();
          a.view = viewJson([
            for (final p in fourPlaces())
              ids.contains(p['ticketId']) ? placeJson(p['ticketId'] as String, 'SENT', place: p['place'] as int, name: 'x', phone: '•••• 1111', canTakeBack: true) : p,
          ]);
        };
      });
      for (final id in ['s1', 's2']) {
        await tick(tester, id);
        await tester.enterText(find.byKey(k('sendPhone-$id')), '0971111111${id.substring(1)}');
      }
      await tapSend(tester);
      expect(find.byKey(k('shareMessage')), findsOneWidget, reason: 'the ready-made message is offered');
      expect(find.byKey(k('sendError')), findsNothing);
      await h.finish();
    });

    testWidgets('a timeout, and the places are still not sent: the error stays and the form is kept', (tester) async {
      final h = await open(tester, places: fourPlaces(), route: '/event/e1/places/send', more: (a) => a.sendError = ApiException(null, 'Network error'));
      await tick(tester, 's1');
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(find.byKey(k('shareMessage')), findsNothing);
      expect(find.text("Couldn't send — try again"), findsOneWidget);
      expect(phoneText(tester, 'sendPhone-s1'), '09711111111');
      expect((h.api as PlacesApi).viewCalls, greaterThan(1), reason: 'the places were asked for again');
      await h.finish();
    });

    testWidgets('a refusal from the server is not re-checked as a success', (tester) async {
      final h = await open(tester, places: fourPlaces(), route: '/event/e1/places/send', more: (a) => a.sendError = ApiException(409, 'x', reasonCode: 'PLACE_CHANGED'));
      await tick(tester, 's1');
      await tester.enterText(find.byKey(k('sendPhone-s1')), '09711111111');
      await tapSend(tester);
      expect(find.byKey(k('shareMessage')), findsNothing);
      expect(find.byKey(k('sendError')), findsOneWidget);
      await h.finish();
    });
  });

  group('the "also text" tick (8)', () {
    Future<Harness> sendScreen(WidgetTester tester, List<Map<String, dynamic>> places, {int today = 30}) =>
        open(tester, places: places, textsPerPlace: 2, route: '/event/e1/places/send', more: (a) => a.view = viewJson(places, textsPerPlace: 2, textsLeftToday: today));

    bool enabled(WidgetTester tester) => tester.widget<CheckboxListTile>(find.byKey(k('alsoText'))).onChanged != null;

    testWidgets('off while no place is selected, on when a selected place can still get a text', (tester) async {
      final places = [
        placeJson('s1', 'NOT_SENT', place: 1, canSend: true, textsLeft: 0),
        placeJson('s2', 'NOT_SENT', place: 2, canSend: true, textsLeft: 2),
        placeJson('s3', 'NOT_SENT', place: 3, canSend: true, textsLeft: 1),
      ];
      final h = await sendScreen(tester, places);
      expect(enabled(tester), isFalse, reason: 'nothing selected');
      await tick(tester, 's1');
      expect(enabled(tester), isFalse, reason: 'its texts are used up');
      expect(find.text('No texts left for the selected places'), findsOneWidget);
      await tick(tester, 's2');
      expect(enabled(tester), isTrue);
      expect(find.text("Also text guests who don't have the app (1 of the selected places can still get a text)"), findsOneWidget);
      await tick(tester, 's3');
      expect(find.text("Also text guests who don't have the app (2 of the selected places can still get a text)"), findsOneWidget);
      await h.finish();
    });

    testWidgets('never more than the texts left today', (tester) async {
      final places = [for (var n = 1; n <= 3; n++) placeJson('s$n', 'NOT_SENT', place: n, canSend: true)];
      final h = await sendScreen(tester, places, today: 2);
      for (final id in ['s1', 's2', 's3']) {
        await tick(tester, id);
      }
      expect(find.text("Also text guests who don't have the app (2 of the selected places can still get a text)"), findsOneWidget);
      await h.finish();
    });

    testWidgets('a ticked box that no longer applies is not sent', (tester) async {
      final places = [
        placeJson('s1', 'NOT_SENT', place: 1, canSend: true, textsLeft: 2),
        placeJson('s2', 'NOT_SENT', place: 2, canSend: true, textsLeft: 0),
        placeJson('s3', 'NOT_SENT', place: 3, canSend: true, textsLeft: 0),
      ];
      final h = await sendScreen(tester, places);
      final api = h.api as PlacesApi;
      await tick(tester, 's1');
      await tester.tap(find.byKey(k('alsoText')));
      await tester.pump();
      await tick(tester, 's1'); // untick: nothing selected can get a text
      await tick(tester, 's2');
      await tester.enterText(find.byKey(k('sendPhone-s2')), '09722222222');
      await tapSend(tester);
      expect(api.sent.single.alsoText, isFalse);
      await h.finish();
    });

    testWidgets('the dialog tick needs texts left for that place', (tester) async {
      final places = [placeJson('p2', 'SENT', place: 2, name: 'Aye', phone: '•••• 1111', canTakeBack: true, textsLeft: 0)];
      final h = await open(tester, places: places, textsPerPlace: 2);
      await tester.tap(find.byKey(k('placeSendElse-p2')));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(find.byKey(k('sendElseText'))).onChanged, isNull);
      await h.finish();
    });
  });

  group('small things (9)', () {
    testWidgets('tables and places are in natural order: 2 before 10', (tester) async {
      final places = [
        placeJson('t10', 'NOT_SENT', place: 1, canSend: true, tableKey: 'A:10'),
        placeJson('t2b', 'NOT_SENT', place: 10, canSend: true, tableKey: 'A:2'),
        placeJson('t2a', 'NOT_SENT', place: 2, canSend: true, tableKey: 'A:2'),
      ];
      final h = await open(tester, places: places);
      double y(String id) => tester.getTopLeft(find.byKey(k('place-$id'))).dy;
      expect(y('t2a'), lessThan(y('t2b')), reason: 'place 2 before place 10');
      expect(y('t2b'), lessThan(y('t10')), reason: 'table 2 before table 10');
      await tester.tap(find.byKey(k('sendPlaces')));
      await tester.pumpAndSettle();
      double py(String id) => tester.getTopLeft(find.byKey(k('pick-$id'))).dy;
      expect(py('t2a'), lessThan(py('t2b')));
      expect(py('t2b'), lessThan(py('t10')));
      await h.finish();
    });

    testWidgets('table pictures are in natural order too', (tester) async {
      Map<String, dynamic> table(String key, String label) => {'key': key, 'sectionKey': 'A', 'label': label, 'shape': 'ROUND', 'cx': 0, 'cy': 0, 'w': 90, 'h': 90, 'rotation': 0, 'places': 2};
      final places = [
        placeJson('a', 'NOT_SENT', place: 1, canSend: true, tableKey: 'A:10'),
        placeJson('b', 'NOT_SENT', place: 1, canSend: true, tableKey: 'A:2'),
      ];
      final h = await open(tester, places: places, more: (a) => a.view = {...viewJson(places), 'tables': [table('A:10', 'Table 10'), table('A:2', 'Table 2')]});
      expect(tester.getTopLeft(find.byKey(k('tablePicture-A:2'))).dy, lessThan(tester.getTopLeft(find.byKey(k('tablePicture-A:10'))).dy));
      await h.finish();
    });

    testWidgets('no Give away button on a place whose guest has arrived', (tester) async {
      final h = await open(tester, places: [placeJson('g', 'ARRIVED', place: 1, name: 'Guest', phone: '•••• 1', releaseBlock: 'ALREADY_CHECKED_IN')]);
      expect(find.byKey(k('place-g')), findsOneWidget);
      expect(find.byKey(k('placeGiveAway-g')), findsNothing);
      expect(find.text('Give away fully'), findsNothing);
      await h.finish();
    });

    testWidgets('a 404 on My places reads "You have no places for this event", with no retry', (tester) async {
      final h = await open(tester, more: (a) => a.viewError = ApiException(404, 'Not found'));
      expect(find.text('You have no places for this event'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(find.textContaining("Couldn't load"), findsNothing);
      await h.finish();
    });

    testWidgets('a 404 on the send screen reads the same', (tester) async {
      final h = await open(tester, route: '/event/e1/places/send', more: (a) => a.viewError = ApiException(404, 'Not found'));
      expect(find.text('You have no places for this event'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a server error still offers a retry', (tester) async {
      final h = await open(tester, more: (a) => a.viewError = ApiException(500, 'down'));
      expect(find.text("Couldn't load. Check your connection."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await h.finish();
    });
  });
  group('last small fixes (10)', () {
    test('D2: a number first and a name after it fills both', () {
      expect(parsePastedGuests('09790001302, Ma Hla').single, (phone: '09790001302', name: 'Ma Hla'));
      expect(parsePastedGuests('09790001302 Ma Hla').single, (phone: '09790001302', name: 'Ma Hla'));
      expect(parsePastedGuests('Ma Hla 09790001302').single, (phone: '09790001302', name: 'Ma Hla'));
      expect(parsePastedGuests('09790001302,Ma Hla;09790001303, Ko Aung\n09790001304').map((g) => (g.phone, g.name)).toList(),
          [('09790001302', 'Ma Hla'), ('09790001303', 'Ko Aung'), ('09790001304', null)]);
      expect(parsePastedGuests('09790001302, 09790001303').map((g) => g.name), [null, null], reason: 'numbers only stay nameless');
    });

    testWidgets('D3: places that cannot be checked never say "no tickets"', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [];
        a.myPlacesError = ApiException(500, 'down');
      });
      expect(find.byKey(k('placesLoadFailed')), findsOneWidget);
      expect(find.text('No tickets yet. Find an event to join!'), findsNothing);
      await h.finish();
    });

    testWidgets('D3: someone with no tickets and no places still sees the empty state', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = []);
      expect(find.text('No tickets yet. Find an event to join!'), findsOneWidget);
      await h.finish();
    });

    Map<String, dynamic> guestTicket(String id, {Map<String, dynamic>? host, int? price, bool direct = false, int table = 12}) => ticketJson(id, 'e1', extra: {
          'seatKey': 'T:$table:3',
          'seatLabel': 'Ballroom · Table $table · Seat 3',
          'wholeTable': {'key': 'T:$table', 'label': 'Ballroom · Table 12', 'labelMy': null, 'places': 10, 'priceMmk': price},
          if (host != null) 'host': host,
          if (direct) 'directSale': true,
        });

    testWidgets('D5: a place held from a host shows the place and the host, not the whole table', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [guestTicket('tk-guest-a', host: {'name': 'Daw Mya'})]);
      expect(find.textContaining('Whole table'), findsNothing);
      expect(find.text('Ballroom · Table 12 · Seat 3'), findsOneWidget);
      expect(find.text("From Daw Mya's places"), findsOneWidget);
      await h.go('/ticket/tk-guest-a');
      expect(find.byKey(k('ticketWholeTable')), findsNothing);
      expect(find.text('Ballroom · Table 12 · Seat 3', skipOffstage: false), findsWidgets);
      expect(find.text("From Daw Mya's places"), findsOneWidget);
      await h.finish();
    });

    testWidgets('D5: no price and not a direct sale (not the buyer) shows just the place; the buyer keeps the header', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) => a.tickets = [guestTicket('tk-noprice'), guestTicket('tk-buyer-1', price: 500000, table: 13)]);
      expect(find.byKey(k('wholeTable-tk-noprice')), findsNothing);
      expect(find.byKey(k('wholeTable-tk-buyer-1')), findsOneWidget);
      await h.go('/ticket/tk-noprice');
      expect(find.byKey(k('ticketWholeTable')), findsNothing);
      await h.finish();
    });

    test('D9: the Myanmar give-away warning says the place cannot be sent to someone else', () {
      final my = lookupL10n(const Locale('my'));
      expect(my.shGiveAwayBody, contains('အခြားသူထံ'));
      expect(my.shGiveAwayBody, contains('ပြန်မယူနိုင်'));
    });

    test('D10: the five state colours and the "not yours" colour are all different, and show on the page', () {
      for (final dark in [false, true]) {
        final scheme = dark ? const ColorScheme.dark() : const ColorScheme.light();
        final colours = [for (final s in PlaceState.values) placeStateColor(s, scheme), placeNotYoursColor(scheme)];
        expect(colours.toSet().length, colours.length, reason: 'dark=$dark');
        final bg = scheme.surface;
        for (final s in PlaceState.values) {
          final c = placeStateColor(s, scheme);
          final hi = c.computeLuminance() > bg.computeLuminance() ? c : bg, lo = hi == c ? bg : c;
          expect((hi.computeLuminance() + 0.05) / (lo.computeLuminance() + 0.05), greaterThanOrEqualTo(3), reason: '$s on the page, dark=$dark');
        }
      }
    });

    testWidgets('D11: the places card is at the top of the event group, above the tickets', (tester) async {
      final h = await open(tester, route: '/tickets', more: (a) {
        a.tickets = [for (var n = 1; n <= 10; n++) ticketJson('t$n', 'e1')];
        a.myPlacesData = [placesEventJson('e1')];
      });
      final card = tester.getTopLeft(find.byKey(k('placesCard-e1'))).dy;
      expect(card, lessThan(tester.getTopLeft(find.byKey(k('ticketRow-t1'))).dy));
      await h.finish();
    });

    test('D12: the daily text count says today', () {
      expect(lookupL10n(const Locale('en')).shAlsoText('30'), contains('30 left today'));
      expect(lookupL10n(const Locale('my')).shAlsoText('30'), contains('ယနေ့'));
    });
  });
}
