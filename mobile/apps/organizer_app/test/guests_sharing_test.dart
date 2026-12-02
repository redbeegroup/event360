import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:organizer_app/screens/event/guests_tab.dart';

import 'guests_tab_test.dart' hide main;
import 'seats_tab_test.dart' hide main;
import 'widget_test.dart' hide main;

/// The row of a hosted guest as the server will send it: `holder.phone` null and the masked number in `holder.maskedPhone`.
Map<String, dynamic> hostedNew(String id, {String? profile, String? typed, String masked = '0978•••567'}) => {
      ...hosted(id, profile: profile, typed: typed),
      'holder': {'displayName': profile, 'phone': null, 'maskedPhone': masked},
    };

Map<String, dynamic> hosted(String id, {String? profile, String? typed, String guestOf = 'Daw Mya', String phone = '0978•••567', String status = 'VALID'}) => {
      'id': id,
      'status': status,
      'createdAt': '2026-11-20T04:00:00.000Z',
      'isComplimentary': false,
      'guestName': null,
      'holder': {'displayName': profile, 'phone': phone},
      'shareName': typed,
      'guestOf': guestOf,
      'ticketType': {'name': 'Standing'},
    };

void addHosted(FakeApi a) => a.attendeesList.addAll([
      hosted('h1', profile: 'Ma Hla', typed: 'Ko Typed'),
      hosted('h2', typed: 'Ko Typed Only'),
      hosted('h3'),
    ]);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets('hosted guest row: name, Guest of line, and an ordinary row stays as it was', (tester) async {
    await openGuests(tester, setup: addHosted);
    Finder inRow(String id, String text) => find.descendant(of: find.byKey(Key('guestRow-$id')), matching: find.text(text));
    expect(inRow('h1', 'Ma Hla'), findsOneWidget, reason: 'profile name first');
    expect(inRow('h1', 'Ko Typed'), findsNothing);
    expect(inRow('h1', 'Guest of Daw Mya'), findsOneWidget);
    expect(inRow('h2', 'Ko Typed Only'), findsOneWidget, reason: 'else the typed name');
    expect(inRow('h2', 'Guest of Daw Mya'), findsOneWidget);
    expect(inRow('h3', '0978•••567'), findsOneWidget, reason: 'else the masked number, never a blank');
    expect(find.descendant(of: find.byKey(const Key('guestRow-a1')), matching: find.textContaining('Guest of')), findsNothing);
    expect(inRow('a1', 'Aung Min'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hosted guest sheet: masked number as text, no Call button; an ordinary guest keeps Call', (tester) async {
    await openGuests(tester, setup: addHosted);
    await openRow(tester, 'h2');
    expect(find.descendant(of: find.byType(AttendeeSheet), matching: find.text('Ko Typed Only')), findsOneWidget);
    expect(find.byKey(const Key('guestOf')), findsOneWidget);
    expect(find.descendant(of: find.byType(AttendeeSheet), matching: find.text('Guest of Daw Mya')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('guestPhone'))).data, '0978•••567');
    expect(find.byType(SelectableText), findsNothing, reason: 'a masked number is plain text: there is nothing to copy or call');
    expect(find.byKey(const Key('guestCall')), findsNothing);
    expect(find.byKey(const Key('guestCheckIn')), findsOneWidget, reason: 'the check-in action is unchanged');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await openRow(tester, 'a1');
    expect(find.byKey(const Key('guestCall')), findsOneWidget);
    expect(find.byKey(const Key('guestOf')), findsNothing);
    expect(find.text('09 912 345 67'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the new server shape (maskedPhone, phone null) reads the same: masked number as plain text, no Call', (tester) async {
    await openGuests(tester, setup: (a) => a.attendeesList.addAll([
          hostedNew('n1', typed: 'Ko New'),
          hostedNew('n2', masked: '0978***567'),
        ]));
    Finder inRow(String id, String text) => find.descendant(of: find.byKey(Key('guestRow-$id')), matching: find.text(text));
    expect(inRow('n2', '0978***567'), findsOneWidget, reason: 'the masked number stands in for a missing name');
    await openRow(tester, 'n1');
    expect(tester.widget<Text>(find.byKey(const Key('guestPhone'))).data, '0978•••567');
    expect(find.byType(SelectableText), findsNothing);
    expect(find.byKey(const Key('guestCall')), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await openRow(tester, 'n2');
    expect(tester.widget<Text>(find.byKey(const Key('guestPhone'))).data, '0978***567', reason: 'masked without a bullet is still masked');
    expect(find.byKey(const Key('guestCall')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search never matches the digits of a masked number in the new shape either', (tester) async {
    await openGuests(tester, setup: (a) => a.attendeesList.add(hostedNew('n1', typed: 'Ko New', masked: '0978***567')));
    await tester.enterText(find.byKey(const Key('guestSearch')), '567');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-n1')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search finds a hosted guest by the typed name, never by a masked number\'s digits', (tester) async {
    await openGuests(tester, setup: addHosted);
    await tester.enterText(find.byKey(const Key('guestSearch')), 'typed only');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-h2')), findsOneWidget);
    expect(find.byKey(const Key('guestRow-h1')), findsNothing);
    await tester.enterText(find.byKey(const Key('guestSearch')), '0978');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guestRow-h1')), findsNothing);
    expect(find.byKey(const Key('guestRow-h3')), findsNothing, reason: 'its shown name is the masked number: not searchable');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hosted rows in Myanmar', (tester) async {
    await openGuests(tester, setup: addHosted, lang: 'my');
    expect(find.descendant(of: find.byKey(const Key('guestRow-h1')), matching: find.text('Daw Mya ၏ ဧည့်သည်')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> openSeatGuestList(WidgetTester tester, {String lang = 'en'}) async {
    await openSeats(tester, lang: lang, setup: (a) {
      a.guestRows.add({...a.guestRows.first, 'id': 'g9', 'guestName': 'Ko Typed', 'phone': '0978•••567', 'hostName': 'Daw Khin', 'seatKey': 'A:1:5', 'seatLabel': 'Stalls · Row 1 · Seat 5'});
    });
    await openGuestTickets(tester);
  }

  testWidgets('seats tab guest list: typed name, Guest of, masked number as text; others unchanged', (tester) async {
    await openSeatGuestList(tester);
    Finder inRow(String id, Finder f) => find.descendant(of: find.byKey(Key('guestTicket-$id')), matching: f);
    expect(inRow('g9', find.text('Ko Typed')), findsOneWidget);
    expect(inRow('g9', find.text('Guest of Daw Khin')), findsOneWidget);
    expect(inRow('g9', find.textContaining('0978•••567')), findsOneWidget);
    expect(inRow('g1', find.textContaining('Guest of')), findsNothing);
    expect(inRow('g1', find.text('Daw Mya')), findsOneWidget);
    expect(find.byIcon(Icons.call_outlined), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final lang in ['en', 'my']) {
    testWidgets('large text: hosted row, sheet and guest list have no overflow at 390x844, scale 2.0, $lang', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('file:///') && l.contains('/lib/')).take(6).join(' / '));
      try {
        final api = await pumpApp(tester, lang: lang, size: const Size(390 * 3, 844 * 3), eventOpen: true);
        addHosted(api);
        api.attendeesList[api.attendeesList.indexWhere((a) => a['id'] == 'h2')]['shareName'] = 'Ko Typed With A Very Long Name Indeed Mr Aung Aung Kyaw Kyaw';
        await tester.tap(find.text('Inya Lake Live o1'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tabGuests')));
        await tester.pumpAndSettle();
        expect(errors, isEmpty, reason: 'list');
        await tester.enterText(find.byKey(const Key('guestSearch')), 'Ko Typed With');
        await tester.pumpAndSettle();
        await openRow(tester, 'h2');
        expect(find.byKey(const Key('guestOf')), findsOneWidget);
        expect(errors, isEmpty, reason: 'sheet');
        await tester.pumpWidget(const SizedBox());
      } finally {
        FlutterError.onError = previous;
      }
    });

    testWidgets('large text: the seats tab guest list with a hosted ticket has no overflow, scale 2.0, $lang', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('file:///') && l.contains('/lib/')).take(6).join(' / '));
      try {
        final api = await pumpApp(tester, lang: lang, size: const Size(390 * 3, 844 * 3), eventOpen: true);
        api.guestRows.add({...api.guestRows.first, 'id': 'g9', 'guestName': 'Ko Typed With A Very Long Name Indeed Mr Aung Aung', 'hostName': 'Daw Khin Myat Thu Zar Chi Win Oo', 'seatKey': 'A:1:5'});
        await tester.tap(find.text('Inya Lake Live o1'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('tabSeats')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tabSeats')));
        await tester.pumpAndSettle();
        await openGuestTickets(tester);
        expect(find.byKey(const Key('guestTicket-g9')), findsOneWidget);
        expect(errors, isEmpty);
        await tester.pumpWidget(const SizedBox());
      } finally {
        FlutterError.onError = previous;
      }
    });
  }
}
