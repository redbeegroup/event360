import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> place(String id, {bool canTakeBack = true, Map<String, dynamic> extra = const {}}) => {
      'ticketId': id,
      'seatLabel': 'Ballroom · Table 12 · Seat 1',
      'ticketType': {'name': 'Gold table'},
      'state': 'SENT',
      'canSend': true,
      'canTakeBack': canTakeBack,
      ...extra,
    };

Map<String, dynamic> view(List<Map<String, dynamic>> places, {Map<String, dynamic> extra = const {}}) => {
      'event': {'id': 'e1', 'slug': 'gala', 'title': 'Gala', 'status': 'PUBLISHED', 'startsAt': '2027-01-15T10:30:00.000Z', 'endsAt': '2027-01-15T15:30:00.000Z'},
      'places': places,
      'tables': <Map<String, dynamic>>[],
      'textsPerPlace': 1,
      'textsLeftToday': 5,
      ...extra,
    };

Map<String, dynamic> summary({Map<String, dynamic> extra = const {}}) => {
      'earnedMmk': 100,
      'paidOutMmk': 40,
      'owedMmk': 60,
      'reconciled': true,
      'events': <Map<String, dynamic>>[],
      'payouts': <Map<String, dynamic>>[],
      ...extra,
    };

void main() {
  test('a places view without a cut-off reads as before', () {
    final v = PlacesView.fromJson(view([place('a'), place('b', canTakeBack: false)]));
    expect(v.changesCloseAt, isNull);
    expect(v.places[0].canRename, isTrue);
    expect(v.places[1].canRename, isFalse);
    expect(v.places.every((p) => p.takeBackBlock == null), isTrue);
  });

  test('a places view with a cut-off', () {
    final v = PlacesView.fromJson(view(
      [place('a', canTakeBack: false, extra: {'canRename': true, 'takeBackBlock': 'PLACE_CHANGES_CLOSED'})],
      extra: {'changesCloseAt': '2027-01-15T04:30:00.000Z'},
    ));
    expect(v.changesCloseAt, DateTime.utc(2027, 1, 15, 4, 30));
    expect(v.places.single.canTakeBack, isFalse);
    expect(v.places.single.canRename, isTrue);
    expect(v.places.single.takeBackBlock, 'PLACE_CHANGES_CLOSED');
  });

  test('payment lines', () {
    final s = PayoutSummary.fromJson(summary(extra: {
      'received': [
        {'id': 'r2', 'receivedAt': '2027-02-02T00:00:00.000Z', 'amountMmk': 30000, 'reference': 'KBZ-2'},
        {'id': 'r1', 'receivedAt': '2027-01-01T00:00:00.000Z', 'amountMmk': 10000, 'reference': 'KBZ-1'},
      ],
    }));
    expect(s.hasReceivedLines, isTrue);
    expect(s.received.map((r) => r.id), ['r2', 'r1']);
    expect(s.received.first.amountMmk, 30000);
    expect(s.received.first.reference, 'KBZ-2');
    expect(s.received.first.receivedAt, DateTime.utc(2027, 2, 2));
    final old = PayoutSummary.fromJson(summary());
    expect(old.received, isEmpty);
    expect(old.hasReceivedLines, isFalse);
  });

  test('a payment line with missing parts still reads', () {
    final r = ReceivedPayment.fromJson({'id': 'r', 'receivedAt': '2027-01-01T00:00:00.000Z'});
    expect(r.amountMmk, 0);
    expect(r.reference, '');
  });
}
