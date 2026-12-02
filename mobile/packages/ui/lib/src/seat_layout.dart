/// Seat map geometry: a Dart mirror of `expandSeats` in apps/api/src/modules/seating/layout.ts.
/// Keep both in step; the test fixture asserts they agree seat for seat.
library;

import 'dart:math' as math;
import 'dart:ui';

/// Layout units between seats and rows (same as the API).
const double kSeatSpacing = 24;

/// Drawn seat radius in layout units.
const double kSeatRadius = 9;

enum SeatAttr { restrictedView, wheelchair }

class MapSeat {
  const MapSeat({
    required this.index,
    required this.seatKey,
    required this.sectionKey,
    required this.rowLabel,
    required this.seatLabel,
    required this.label,
    required this.labelMy,
    required this.pos,
    required this.attrs,
    this.tableKey,
  });

  /// Position in expandSeats order, which is also the index into the API's `seatTypes` / `status` strings.
  final int index;
  final String seatKey;
  final String sectionKey;
  final String rowLabel;
  final String seatLabel;
  final String label;
  final String labelMy;
  final Offset pos;
  final Set<SeatAttr> attrs;

  /// `"<section>:<table>"` on a table place, null on a row seat.
  final String? tableKey;
  bool get isTablePlace => tableKey != null;

  String labelFor(String lang) => lang == 'my' ? labelMy : label;
}

class MapSection {
  const MapSection({
    required this.key,
    required this.name,
    this.nameMy,
    required this.standing,
    required this.x,
    required this.y,
    required this.rotation,
    required this.capacity,
    required this.width,
    required this.height,
    required this.bounds,
    this.tables = false,
  });

  final String key;
  final String name;
  final String? nameMy;
  final bool standing;
  final double x;
  final double y;

  /// Degrees. Only used by standing rectangles (seated sections are already rotated into the seat positions).
  final double rotation;
  final int? capacity;

  /// Standing rectangle size.
  final double width;
  final double height;

  /// Axis-aligned box around the whole section (seats inflated by the seat radius), in layout units.
  final Rect bounds;

  /// A TABLES section: its seats are table places; bounds cover them.
  final bool tables;

  String nameFor(String lang) => (lang == 'my' && nameMy != null && nameMy!.isNotEmpty) ? nameMy! : name;
}

enum TableShape { round, rect }

/// A table outline in layout coordinates (rotation includes the section's).
class MapTable {
  const MapTable({
    required this.key,
    required this.sectionKey,
    required this.label,
    required this.shape,
    required this.centre,
    required this.width,
    required this.height,
    required this.rotation,
    required this.places,
  });

  /// `"<section>:<label>"`.
  final String key;
  final String sectionKey;
  final String label;
  final TableShape shape;
  final Offset centre;
  final double width;
  final double height;

  /// Degrees.
  final double rotation;

  /// Seat indexes into [SeatLayout.seats], in place order (place 1 first).
  final List<int> places;

  /// Axis-aligned extremes of the outline (rect: its four rotated corners; round: the four points on the circle).
  List<Offset> corners() {
    if (shape == TableShape.round) {
      final r = width / 2;
      return [centre + Offset(r, 0), centre + Offset(-r, 0), centre + Offset(0, r), centre + Offset(0, -r)];
    }
    final hw = width / 2, hh = height / 2;
    return [for (final c in [Offset(-hw, -hh), Offset(hw, -hh), Offset(hw, hh), Offset(-hw, hh)]) centre + _rot(c.dx, c.dy, rotation)];
  }

  /// Whether [p] (layout units) is inside the outline.
  bool contains(Offset p) {
    final rad = -rotation * math.pi / 180;
    final d = p - centre;
    final lx = d.dx * math.cos(rad) - d.dy * math.sin(rad);
    final ly = d.dx * math.sin(rad) + d.dy * math.cos(rad);
    if (shape == TableShape.round) return math.sqrt(lx * lx + ly * ly) <= width / 2;
    return lx.abs() <= width / 2 && ly.abs() <= height / 2;
  }
}

/// Mirrors `TABLE_PLACE_GAP` in the API.
const double kTablePlaceGap = 14;

double _placeRadius(int places) => math.max(kSeatSpacing, places * kSeatSpacing / (2 * math.pi));

(double, double) _tableSize(TableShape shape, int places) {
  if (shape == TableShape.round) {
    final d = 2 * (_placeRadius(places) - kTablePlaceGap);
    return (d, d);
  }
  return ((places + 1) ~/ 2 * kSeatSpacing, kSeatSpacing);
}

/// Place offsets from the table centre, unrotated, in place order (mirror of `tablePlaceOffsets` in the API). Public so a
/// picture of one table (`TablePicture`) puts its places exactly where the map does.
List<Offset> tablePlaceOffsets(TableShape shape, int places) => _placeOffsets(shape, places);

List<Offset> _placeOffsets(TableShape shape, int n) {
  if (shape == TableShape.round) {
    final r = _placeRadius(n);
    return [
      for (var i = 0; i < n; i++) Offset(r * math.sin(2 * math.pi * i / n), -r * math.cos(2 * math.pi * i / n)),
    ];
  }
  final top = (n + 1) ~/ 2;
  final bottom = n - top;
  const edge = kSeatSpacing / 2 + kTablePlaceGap;
  return [
    for (var i = 0; i < top; i++) Offset((i - (top - 1) / 2) * kSeatSpacing, -edge),
    for (var i = 0; i < bottom; i++) Offset(((bottom - 1) / 2 - i) * kSeatSpacing, edge),
  ];
}

Offset _rot(double x, double y, double deg) {
  final r = deg * math.pi / 180;
  final c = math.cos(r);
  final s = math.sin(r);
  return Offset(x * c - y * s, x * s + y * c);
}

class MapStage {
  const MapStage({required this.rect, this.label});
  final Rect rect;
  final String? label;
}

class SeatLayout {
  SeatLayout._(this.width, this.height, this.stage, this.sections, this.seats, this.tables) {
    for (final s in seats) {
      _grid.putIfAbsent(_cell(s.pos), () => []).add(s.index);
    }
    for (final s in seats) {
      _byKey[s.seatKey] = s;
    }
    for (final t in tables) {
      _tableByKey[t.key] = t;
    }
  }

  final double width;
  final double height;
  final MapStage? stage;
  final List<MapSection> sections;

  /// Every seated row seat in layout order, then every table place (same order as the API's strings).
  final List<MapSeat> seats;

  /// Table outlines in layout order.
  final List<MapTable> tables;

  final Map<(int, int), List<int>> _grid = {};
  final Map<String, MapSeat> _byKey = {};
  final Map<String, MapTable> _tableByKey = {};

  static (int, int) _cell(Offset p) => ((p.dx / kSeatSpacing).floor(), (p.dy / kSeatSpacing).floor());

  MapSeat? seatByKey(String key) => _byKey[key];

  MapTable? tableByKey(String key) => _tableByKey[key];

  /// Table whose outline contains [p] (layout units), or null. Later tables win where two overlap.
  MapTable? tableAt(Offset p) {
    for (final t in tables.reversed) {
      if (t.contains(p)) return t;
    }
    return null;
  }

  /// Seat under [p] (layout units), or null. [slop] widens the target beyond the drawn radius for fingers.
  /// When two seats overlap the nearer one wins.
  MapSeat? seatAt(Offset p, {double slop = 3}) {
    final reach = kSeatRadius + slop;
    final (cx, cy) = _cell(p);
    MapSeat? best;
    var bestD = double.infinity;
    for (var gx = cx - 1; gx <= cx + 1; gx++) {
      for (var gy = cy - 1; gy <= cy + 1; gy++) {
        for (final i in _grid[(gx, gy)] ?? const <int>[]) {
          final d = (seats[i].pos - p).distance;
          if (d <= reach && d < bestD) {
            best = seats[i];
            bestD = d;
          }
        }
      }
    }
    return best;
  }

  /// Section under [p] (layout units), or null. Standing sections are hit inside their (rotated) rectangle,
  /// seated ones inside their padded bounds. Later sections win where two overlap.
  MapSection? sectionAt(Offset p) {
    for (final s in sections.reversed) {
      if (s.standing) {
        final rad = -s.rotation * math.pi / 180;
        final d = p - Offset(s.x, s.y);
        final lx = d.dx * math.cos(rad) - d.dy * math.sin(rad);
        final ly = d.dx * math.sin(rad) + d.dy * math.cos(rad);
        if (lx >= 0 && lx <= s.width && ly >= 0 && ly <= s.height) return s;
      } else if (s.bounds.inflate(kSeatSpacing / 2 - kSeatRadius).contains(p)) {
        return s;
      }
    }
    return null;
  }

  MapSection? sectionByKey(String key) {
    for (final s in sections) {
      if (s.key == key) return s;
    }
    return null;
  }

  factory SeatLayout.fromJson(Map<String, dynamic> j) {
    double n(Object? v, [double d = 0]) => v is num ? v.toDouble() : d;
    final seats = <MapSeat>[];
    final sections = <MapSection>[];
    final tableSlots = <int, Map<String, dynamic>>{}; // section index -> TABLES section, built after the row seats
    for (final raw in (j['sections'] as List? ?? const [])) {
      final sec = raw as Map<String, dynamic>;
      if (sec['kind'] == 'TABLES') {
        tableSlots[sections.length] = sec;
        sections.add(MapSection(key: sec['key'] as String, name: sec['name'] as String, nameMy: sec['nameMy'] as String?, standing: false, x: n(sec['x']), y: n(sec['y']), rotation: n(sec['rotation']), capacity: null, width: 0, height: 0, bounds: Rect.zero, tables: true));
        continue;
      }
      final key = sec['key'] as String;
      final name = sec['name'] as String;
      final standing = sec['kind'] == 'STANDING';
      final sx = n(sec['x']);
      final sy = n(sec['y']);
      final rotation = n(sec['rotation']);
      if (standing) {
        final w = n(sec['w'], 200);
        final h = n(sec['h'], 100);
        final rad = rotation * math.pi / 180;
        final corners = [
          for (final c in [Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)])
            Offset(sx + c.dx * math.cos(rad) - c.dy * math.sin(rad), sy + c.dx * math.sin(rad) + c.dy * math.cos(rad)),
        ];
        sections.add(MapSection(
          key: key,
          name: name,
          nameMy: sec['nameMy'] as String?,
          standing: true,
          x: sx,
          y: sy,
          rotation: rotation,
          capacity: (sec['capacity'] as num?)?.toInt(),
          width: w,
          height: h,
          bounds: _boundsOf(corners),
        ));
        continue;
      }
      final first = seats.length;
      final rad = rotation * math.pi / 180;
      final cosR = math.cos(rad);
      final sinR = math.sin(rad);
      final curve = n(sec['curve']);
      final rows = (sec['rows'] as List? ?? const []);
      for (var ri = 0; ri < rows.length; ri++) {
        final row = rows[ri] as Map<String, dynamic>;
        final rowLabel = row['label'] as String;
        final rs = (row['seats'] as List).cast<Map<String, dynamic>>();
        var col = 0.0;
        final xs = <double>[];
        for (var i = 0; i < rs.length; i++) {
          final gap = n(rs[i]['gapBefore']);
          col += i == 0 ? gap : 1 + gap;
          xs.add(col * kSeatSpacing);
        }
        final minX = xs.reduce(math.min);
        final maxX = xs.reduce(math.max);
        final centre = (minX + maxX) / 2;
        var half = (maxX - minX) / 2;
        if (half == 0) half = 1; // TS: `|| 1`
        for (var i = 0; i < rs.length; i++) {
          final s = rs[i];
          final lx = xs[i] + n(s['dx']);
          final t = (xs[i] - centre) / half;
          final ly = ri * kSeatSpacing + curve * half * t * t + n(s['dy']);
          final seatLabel = (s['label'] as String?) ?? '${(s['n'] as num).toString().replaceAll(RegExp(r'\.0$'), '')}';
          final rawMy = sec['nameMy'] as String?;
          final nameMy = rawMy?.isNotEmpty == true ? rawMy! : name;
          seats.add(MapSeat(
            index: seats.length,
            seatKey: '$key:$rowLabel:$seatLabel',
            sectionKey: key,
            rowLabel: rowLabel,
            seatLabel: seatLabel,
            label: '$name · Row $rowLabel · Seat $seatLabel',
            labelMy: '$nameMy · အတန်း $rowLabel · ခုံ $seatLabel',
            pos: Offset(sx + lx * cosR - ly * sinR, sy + lx * sinR + ly * cosR),
            attrs: {
              for (final a in (s['attrs'] as List? ?? const []))
                if (a == 'RESTRICTED_VIEW') SeatAttr.restrictedView else if (a == 'WHEELCHAIR') SeatAttr.wheelchair,
            },
          ));
        }
      }
      sections.add(MapSection(
        key: key,
        name: name,
        nameMy: sec['nameMy'] as String?,
        standing: false,
        x: sx,
        y: sy,
        rotation: rotation,
        capacity: null,
        width: 0,
        height: 0,
        bounds: seats.length > first ? _boundsOf([for (final s in seats.skip(first)) s.pos]).inflate(kSeatRadius) : Rect.fromLTWH(sx, sy, 0, 0),
      ));
    }
    final tables = <MapTable>[];
    for (final e in tableSlots.entries) {
      final sec = e.value;
      final key = sec['key'] as String;
      final name = sec['name'] as String;
      final rawMy = sec['nameMy'] as String?;
      final nameMy = rawMy?.isNotEmpty == true ? rawMy! : name;
      final sx = n(sec['x']);
      final sy = n(sec['y']);
      final secRot = n(sec['rotation']);
      final first = seats.length;
      final outline = <Offset>[];
      for (final t in (sec['tables'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final label = t['label'] as String;
        final shape = t['shape'] == 'ROUND' ? TableShape.round : TableShape.rect;
        final count = (t['places'] as num).toInt();
        final tx = n(t['x']);
        final ty = n(t['y']);
        final tRot = n(t['rotation']);
        final tableKey = '$key:$label';
        final (w, h) = _tableSize(shape, count);
        final c = _rot(tx, ty, secRot);
        final attrs = {
          for (final a in (t['attrs'] as List? ?? const []))
            if (a == 'RESTRICTED_VIEW') SeatAttr.restrictedView else if (a == 'WHEELCHAIR') SeatAttr.wheelchair,
        };
        final places = <int>[];
        final offsets = _placeOffsets(shape, count);
        for (var i = 0; i < offsets.length; i++) {
          final local = _rot(offsets[i].dx, offsets[i].dy, tRot);
          final p = _rot(tx + local.dx, ty + local.dy, secRot);
          final num = '${i + 1}';
          places.add(seats.length);
          seats.add(MapSeat(
            index: seats.length,
            seatKey: '$tableKey:$num',
            sectionKey: key,
            rowLabel: label,
            seatLabel: num,
            label: '$name · Table $label · Seat $num',
            labelMy: '$nameMy · စားပွဲ $label · ခုံ $num',
            pos: Offset(sx + p.dx, sy + p.dy),
            attrs: attrs,
            tableKey: tableKey,
          ));
        }
        final table = MapTable(key: tableKey, sectionKey: key, label: label, shape: shape, centre: Offset(sx + c.dx, sy + c.dy), width: w, height: h, rotation: tRot + secRot, places: places);
        tables.add(table);
        outline.addAll(table.corners());
      }
      final old = sections[e.key];
      sections[e.key] = MapSection(
        key: old.key,
        name: old.name,
        nameMy: old.nameMy,
        standing: false,
        x: old.x,
        y: old.y,
        rotation: old.rotation,
        capacity: null,
        width: 0,
        height: 0,
        bounds: seats.length > first ? _boundsOf([for (final s in seats.skip(first)) s.pos]).inflate(kSeatRadius).expandToInclude(_boundsOf(outline)) : Rect.fromLTWH(sx, sy, 0, 0),
        tables: true,
      );
    }
    final st = j['stage'] as Map<String, dynamic>?;
    return SeatLayout._(
      n(j['width'], 1),
      n(j['height'], 1),
      st == null ? null : MapStage(rect: Rect.fromLTWH(n(st['x']), n(st['y']), n(st['w']), n(st['h'])), label: st['label'] as String?),
      sections,
      seats,
      tables,
    );
  }

  static Rect _boundsOf(List<Offset> pts) {
    var l = pts.first.dx, r = l, t = pts.first.dy, b = t;
    for (final p in pts) {
      l = math.min(l, p.dx);
      r = math.max(r, p.dx);
      t = math.min(t, p.dy);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(l, t, r, b);
  }
}

/// What the API's availability letter means.
enum SeatState {
  available,

  /// Sold or in someone's checkout (API 'T').
  taken,

  /// Held for guests (API 'G').
  held,

  /// No ticket type assigned (API 'U').
  unavailable;

  static SeatState fromChar(String c) => switch (c) {
        'A' => available,
        'T' => taken,
        'G' => held,
        _ => unavailable,
      };
}

const _typeChars = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

/// Index into the API's ticket type list for a `seatTypes` character, or null for '-' (no type).
int? seatTypeIndex(String c) {
  final i = _typeChars.indexOf(c);
  return i < 0 ? null : i;
}

/// Parses `#rrggbb` (as the API sends ticket type colours); null when it is not a colour.
Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex.trim());
  return m == null ? null : Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}
