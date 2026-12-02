import 'dart:convert';
import 'dart:io';

import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'legacy/seat_layout_v1.dart' as v1;

Map<String, dynamic> load(String name) => jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  final ballroom = load('ballroom.json');
  final expected = load('ballroom.expanded.json');
  final l = SeatLayout.fromJson(ballroom);

  test('ballroom parity with the API', () {
    final es = (expected['seats'] as List).cast<Map<String, dynamic>>();
    expect(l.seats.length, 145);
    expect(es.length, 145);
    for (var i = 0; i < es.length; i++) {
      final e = es[i];
      final s = l.seats[i];
      expect(s.index, i);
      expect(s.seatKey, e['seatKey']);
      expect(s.label, e['label'], reason: s.seatKey);
      expect(s.labelMy, e['labelMy'], reason: s.seatKey);
      expect(s.pos.dx, closeTo((e['x'] as num).toDouble(), 1e-9), reason: s.seatKey);
      expect(s.pos.dy, closeTo((e['y'] as num).toDouble(), 1e-9), reason: s.seatKey);
      expect(s.tableKey, e['tableKey']);
      expect(s.isTablePlace, e.containsKey('tableKey'));
      expect(s.attrs.contains(SeatAttr.wheelchair), (e['attrs'] as List).contains('WHEELCHAIR'), reason: s.seatKey);
    }
    final et = (expected['tables'] as List).cast<Map<String, dynamic>>();
    expect(l.tables.length, 14);
    for (var i = 0; i < et.length; i++) {
      final e = et[i];
      final t = l.tables[i];
      expect(t.key, e['key']);
      expect(t.sectionKey, e['sectionKey']);
      expect(t.label, e['label']);
      expect(t.shape, e['shape'] == 'ROUND' ? TableShape.round : TableShape.rect);
      expect(t.centre.dx, closeTo((e['cx'] as num).toDouble(), 1e-9), reason: t.key);
      expect(t.centre.dy, closeTo((e['cy'] as num).toDouble(), 1e-9), reason: t.key);
      expect(t.width, closeTo((e['w'] as num).toDouble(), 1e-9), reason: t.key);
      expect(t.height, closeTo((e['h'] as num).toDouble(), 1e-9), reason: t.key);
      expect(t.rotation, closeTo((e['rotation'] as num).toDouble(), 1e-9), reason: t.key);
      expect(t.places.length, e['places']);
      for (var n = 0; n < t.places.length; n++) {
        expect(l.seats[t.places[n]].seatKey, '${t.key}:${n + 1}');
      }
      expect(l.tableByKey(t.key), same(t));
    }
    expect(l.sectionByKey('T')!.tables, isTrue);
    expect(l.sectionByKey('S')!.tables, isFalse);
  });

  test("today's parser reads a map with tables", () {
    final old = v1.SeatLayout.fromJson(ballroom);
    expect(old.seats.length, 20);
    expect(old.sections.length, 4);
    for (var i = 0; i < 20; i++) {
      expect(old.seats[i].seatKey, l.seats[i].seatKey);
    }
    for (final s in old.seats) {
      expect(l.tableAt(s.pos), isNull, reason: s.seatKey);
    }
  });

  test('tableAt hits inside an outline and misses between tables', () {
    final t1 = l.tableByKey('T:1')!;
    expect(l.tableAt(t1.centre)?.key, 'T:1');
    expect(l.tableAt(t1.centre + const Offset(20, 0))?.key, 'T:1');
    expect(l.tableAt(t1.centre + const Offset(26, 0)), isNull);
    // Between tables 1 and 2 (centres 110 apart)
    expect(l.tableAt(t1.centre + const Offset(55, 0)), isNull);
    // A rotated rectangle: table A is 72 x 24, turned 15 degrees about its centre
    final a = l.tableByKey('V:A')!;
    expect(l.tableAt(a.centre)?.key, 'V:A');
    expect(l.tableAt(const Offset(5, 5)), isNull);
    // A corner of V:A (rotation 105): a point 1 unit inside and 1 unit outside along centre-to-corner
    final corner = a.corners()[2];
    final dir = (corner - a.centre) / (corner - a.centre).distance;
    expect(a.rotation, closeTo(105, 1e-9));
    expect(l.tableAt(corner - dir)?.key, 'V:A');
    expect(l.tableAt(corner + dir), isNull);
  });

  test('seatAt on a place returns the place, not the table', () {
    final t = l.tableByKey('T:12')!;
    final place = l.seats[t.places[2]];
    expect(place.seatKey, 'T:12:3');
    expect(l.seatAt(place.pos)?.seatKey, 'T:12:3');
    expect(l.tableAt(t.centre)?.key, 'T:12');
    expect(l.seatAt(t.centre), isNull);
  });

  testWidgets('zoomed in: a table tap calls onTableTap, a place tap calls onSeatTap', (tester) async {
    final ctl = SeatMapViewController();
    final seatTaps = <int>[];
    final tableTaps = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 390,
          height: 500,
          child: SeatMapView(
            layout: l,
            states: List.filled(l.seats.length, SeatState.available),
            colors: List.filled(l.seats.length, Colors.blue),
            controller: ctl,
            onSeatTap: seatTaps.add,
            onTableTap: (t) => tableTaps.add(t.key),
          ),
        ),
      ),
    ));
    final t = l.tableByKey('T:12')!;
    ctl.zoomTo(Rect.fromCenter(center: t.centre, width: 120, height: 120), focus: t.centre);
    await tester.pumpAndSettle();
    expect(ctl.scale, greaterThanOrEqualTo(kSeatTapScale));
    final box = tester.renderObject<RenderBox>(find.byKey(const Key('seatMap')));
    await tester.tapAt(box.localToGlobal(t.centre));
    expect(tableTaps, ['T:12']);
    expect(seatTaps, isEmpty);
    final place = l.seats[t.places[2]];
    await tester.tapAt(box.localToGlobal(place.pos));
    expect(seatTaps, [place.index]);
    expect(tableTaps, ['T:12']);
  });

  test('shouldRepaint is false for equal inputs and true when the layout changes', () {
    final states = List.filled(l.seats.length, SeatState.available);
    final colors = List<Color?>.filled(l.seats.length, Colors.blue);
    SeatMapPainter p(SeatLayout lay) => SeatMapPainter(layout: lay, states: states, colors: colors);
    expect(p(l).shouldRepaint(p(l)), isFalse);
    final moved = jsonDecode(jsonEncode(ballroom)) as Map<String, dynamic>;
    ((moved['sections'] as List).first as Map<String, dynamic>)['tables'][0]['x'] = 70;
    final other = SeatLayout.fromJson(moved);
    expect(other.tableByKey('T:1')!.centre, isNot(l.tableByKey('T:1')!.centre));
    expect(p(other).shouldRepaint(p(l)), isTrue);
  });

  test('a TABLES section covers whole outlines, so an outline corner hits the section', () {
    for (final t in l.tables) {
      for (final c in t.corners()) {
        expect(l.sectionByKey(t.sectionKey)!.bounds.inflate(0.001).contains(c), isTrue, reason: t.key);
      }
    }
    final a = l.tableByKey('V:A')!;
    final corner = a.corners()[2];
    expect(l.sectionAt(corner - (corner - a.centre) / 10)?.key, 'V');
  });
}
