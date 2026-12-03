import 'dart:convert';
import 'dart:io';

import 'package:event360_ui/event360_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> load(String name) => jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  final file = load('table-selection.cases.json');
  final base = SeatLayout.fromJson(load(file['layout'] as String));
  final cases = (file['cases'] as List).cast<Map<String, dynamic>>();

  test('the cases file is not empty', () => expect(cases.length, greaterThan(10)));

  for (final c in cases) {
    test('the shared cases: ${c['name']}', () {
      final l = c['layout'] is Map<String, dynamic> ? SeatLayout.fromJson(c['layout'] as Map<String, dynamic>) : base;
      final units = (c['units'] as Map).cast<String, String>();
      int idx(String k) => l.seatByKey(k)!.index;
      String key(int i) => l.seats[i].seatKey;
      bool whole(int i) {
        final s = l.seats[i];
        final u = units[s.seatKey] ?? (s.tableKey == null ? null : units[s.tableKey]);
        return u == 'TABLE';
      }

      // The helper works on indexes of the layout, so a key the layout does not have cannot be passed to it: such a place
      // is not on the map and an app never holds an index for it. Those keys are left out of input and expectation.
      bool known(String k) => l.seatByKey(k) != null;
      final selected = [for (final k in (c['selected'] as List).cast<String>().where(known)) idx(k)];
      Set<String> only(Object? list) => (list as List).cast<String>().where(known).toSet();
      Set<String> keys(Iterable<int> is_) => {for (final i in is_) key(i)};
      if (c['tidy'] == true) {
        final unavailable = (c['unavailable'] as List).cast<String>().toSet();
        final r = tidyWholeTables(l, selected, whole, (i) => !unavailable.contains(key(i)));
        expect(keys(r.kept), only(c['expectKept']));
        expect(keys(r.lost), only(c['expectLost']));
      } else {
        if (!known(c['tap'] as String)) {
          expect(only(c['selected']), selected.map(key).toSet());
          return;
        }
        final out = toggleWholeTable(l, selected, idx(c['tap'] as String), whole);
        expect(keys(out), only(c['expect']));
        expect(out.length, out.toSet().length, reason: 'no duplicates');
      }
    });
  }

  test('toggle keeps order and appends the new places', () {
    final l = base;
    final a = l.seatByKey('S:1:1')!.index, b = l.seatByKey('T:12:1')!.index;
    final out = toggleWholeTable(l, [a], b, (i) => l.seats[i].tableKey == 'T:12');
    expect(out.first, a);
    expect(out.length, 11);
    expect(wholeTableGroup(l, a, (_) => true), [a]);
  });
}
