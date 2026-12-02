import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:event360_ui/event360_ui.dart';
import 'package:event360_ui/src/table_picture.dart' show tablePictureScale;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> load(String name) => jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

Future<ByteData> render(WidgetTester tester, Widget w) async {
  final key = GlobalKey();
  await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Center(child: RepaintBoundary(key: key, child: w))));
  late ByteData data;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage();
    data = (await img.toByteData())!;
  });
  return data;
}

Color pixel(ByteData d, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return Color.fromARGB(d.getUint8(i + 3), d.getUint8(i), d.getUint8(i + 1), d.getUint8(i + 2));
}

void main() {
  final expected = load('ballroom.expanded.json');
  final seats = (expected['seats'] as List).cast<Map<String, dynamic>>();
  final tables = {for (final t in (expected['tables'] as List).cast<Map<String, dynamic>>()) t['key'] as String: t};

  test('table picture places match the map', () {
    for (final key in ['T:12', 'T:11']) {
      final t = tables[key]!;
      final shape = t['shape'] == 'ROUND' ? TableShape.round : TableShape.rect;
      final n = t['places'] as int;
      final offsets = tablePlaceOffsets(shape, n);
      expect(offsets.length, n);
      for (var i = 0; i < n; i++) {
        final s = seats.firstWhere((x) => x['seatKey'] == '$key:${i + 1}');
        expect(offsets[i].dx, closeTo((s['x'] as num) - (t['cx'] as num), 1e-9), reason: '$key place ${i + 1}');
        expect(offsets[i].dy, closeTo((s['y'] as num) - (t['cy'] as num), 1e-9), reason: '$key place ${i + 1}');
      }
    }
  });

  testWidgets('table picture colours each place', (tester) async {
    const size = 240.0;
    final colors = [for (var i = 0; i < 10; i++) Color.fromARGB(255, 20 * i, 255 - 20 * i, 90)];
    final data = await render(tester, TablePicture(shape: TableShape.round, places: 10, placeColors: colors, size: size));
    final scale = tablePictureScale(TableShape.round, 10, size);
    final offsets = tablePlaceOffsets(TableShape.round, 10);
    for (var i = 0; i < 10; i++) {
      final p = const Offset(size / 2, size / 2) + offsets[i] * scale;
      expect(pixel(data, size.toInt(), p.dx.round(), p.dy.round()), colors[i], reason: 'place ${i + 1}');
    }
  });

  testWidgets('table picture rings the highlighted place', (tester) async {
    const size = 240.0;
    final colors = List.filled(10, const Color(0xFF00AA00));
    final plain = await render(tester, TablePicture(shape: TableShape.round, places: 10, placeColors: colors, size: size));
    final ringed = await render(tester, TablePicture(shape: TableShape.round, places: 10, placeColors: colors, highlight: 3, size: size));
    final scale = tablePictureScale(TableShape.round, 10, size);
    final c = const Offset(size / 2, size / 2) + tablePlaceOffsets(TableShape.round, 10)[2] * scale;
    // a point on the ring, on the side away from the table centre
    final dir = (c - const Offset(size / 2, size / 2));
    final out = c + dir / dir.distance * ((kSeatRadius + 2.5) * scale);
    final a = pixel(plain, size.toInt(), out.dx.round(), out.dy.round());
    final b = pixel(ringed, size.toInt(), out.dx.round(), out.dy.round());
    expect(b, isNot(a));
    // another place is unchanged
    final c1 = const Offset(size / 2, size / 2) + tablePlaceOffsets(TableShape.round, 10)[0] * scale;
    final d1 = c1 - const Offset(size / 2, size / 2);
    final o1 = c1 + d1 / d1.distance * ((kSeatRadius + 2.5) * scale);
    expect(pixel(ringed, size.toInt(), o1.dx.round(), o1.dy.round()), pixel(plain, size.toInt(), o1.dx.round(), o1.dy.round()));
  });

  testWidgets('table picture draws a rect table and a short colour list', (tester) async {
    await tester.pumpWidget(const Directionality(textDirection: TextDirection.ltr, child: Center(child: TablePicture(shape: TableShape.rect, places: 4, placeColors: [Colors.red], label: '11'))));
    expect(tester.takeException(), isNull);
  });

  testWidgets('table picture label at 2x text stays inside the table and does not overflow', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: const Scaffold(body: Center(child: TablePicture(shape: TableShape.rect, places: 4, placeColors: [Colors.red], label: 'Table 11', size: 160, semanticsLabel: 'Table 11, 4 places'))),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(TablePicture)), const Size(160, 160));
    expect(find.bySemanticsLabel('Table 11, 4 places'), findsOneWidget);
  });

  testWidgets('table picture repaints when a colour changes inside the same list', (tester) async {
    const size = 120.0;
    final colors = [const Color(0xFFCC0000), const Color(0xFFCC0000), const Color(0xFFCC0000), const Color(0xFFCC0000)];
    Future<Color> at(int i) async {
      final d = await render(tester, TablePicture(shape: TableShape.rect, places: 4, placeColors: colors, size: size));
      final p = const Offset(size / 2, size / 2) + tablePlaceOffsets(TableShape.rect, 4)[i] * tablePictureScale(TableShape.rect, 4, size);
      return pixel(d, size.toInt(), p.dx.round(), p.dy.round());
    }

    expect(await at(1), const Color(0xFFCC0000));
    colors[1] = const Color(0xFF0000CC);
    expect(await at(1), const Color(0xFF0000CC));
  });
}
