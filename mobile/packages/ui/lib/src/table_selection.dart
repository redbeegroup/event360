/// The whole-table selection rule, pure: a Dart copy of `apps/web/app/lib/table-selection.ts`. Both run the cases in
/// `apps/api/src/modules/seating/__fixtures__/table-selection.cases.json`.
///
/// A place whose ticket type is priced per table acts on every place of its table; any other place acts alone.
/// A tap on a group adds all of it unless all of it is selected already, then removes all of it. Whether a place may be
/// selected at all (sold, held ...) is not part of the rule: each screen decides that and passes it in.
/// Everything here is by index into [SeatLayout.seats].
library;

import 'seat_layout.dart';

/// The places a tap on [index] acts on: its whole table when `soldWhole(index)` (the place's own type is priced per
/// table), else just [index]. Table places come in place order.
List<int> wholeTableGroup(SeatLayout l, int index, bool Function(int index) soldWhole) {
  final key = l.seats[index].tableKey;
  if (key != null && soldWhole(index)) {
    final table = l.tableByKey(key);
    if (table != null) return table.places;
  }
  return [index];
}

/// [selected] after a tap on [index]: the group is removed when all of it is selected, else the missing places are
/// appended. The order of what stays is kept.
List<int> toggleWholeTable(SeatLayout l, List<int> selected, int index, bool Function(int index) soldWhole) {
  final group = wholeTableGroup(l, index, soldWhole);
  final have = selected.toSet();
  if (group.every(have.contains)) {
    final drop = group.toSet();
    return [for (final i in selected) if (!drop.contains(i)) i];
  }
  return [...selected, for (final i in group) if (!have.contains(i)) i];
}

/// A selection after ticket types or availability changed: a place of a table now priced per table grows to its whole
/// table, and a whole table stays only while every place of it is [available] (else every selected place of it is
/// `lost`). Other places stay while available. `kept` has no repeats; `lost` holds only places that were in [selected].
({List<int> kept, List<int> lost}) tidyWholeTables(
  SeatLayout l,
  List<int> selected,
  bool Function(int index) soldWhole,
  bool Function(int index) available,
) {
  final kept = <int>{};
  final lost = <int>{};
  for (final i in selected) {
    final group = wholeTableGroup(l, i, soldWhole);
    if (group.every(available)) {
      kept.addAll(group);
    } else {
      lost.add(i);
    }
  }
  kept.removeAll(lost);
  return (kept: kept.toList(), lost: lost.toList());
}
