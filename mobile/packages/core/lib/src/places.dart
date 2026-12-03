/// A host's view of the places of a table (or several seats) they hold: send, take back, send to someone else, give away.
library;

DateTime _dt(Object? v) => DateTime.parse(v as String);
String? _s(Object? v) => v is String ? v : null;
int _i(Object? v) => v is num ? v.toInt() : 0;
double _d(Object? v) => v is num ? v.toDouble() : 0;
bool _b(Object? v) => v == true;

/// Where a place stands. `NOT_SENT`, `SENT`, `OPENED` (the guest has seen it), `ARRIVED` (checked in at the door),
/// `GIVEN_AWAY` (the host gave it away fully).
enum PlaceState {
  notSent,
  sent,
  opened,
  arrived,
  givenAway;

  /// A state this app does not know is `sent`: the place is somewhere with a guest, and no action is offered by the server for it.
  static PlaceState fromApi(Object? v) => switch (v) {
        'NOT_SENT' => PlaceState.notSent,
        'SENT' => PlaceState.sent,
        'OPENED' => PlaceState.opened,
        'ARRIVED' => PlaceState.arrived,
        'GIVEN_AWAY' => PlaceState.givenAway,
        _ => PlaceState.sent,
      };
}

class PlaceItem {
  const PlaceItem({
    required this.ticketId,
    this.seatLabel,
    this.seatLabelMy,
    this.tableKey,
    this.place,
    required this.ticketTypeName,
    this.ticketTypeNameMy,
    required this.state,
    this.name,
    this.phone,
    this.canSend = false,
    this.canTakeBack = false,
    bool? canRename,
    this.takeBackBlock,
    this.canRelease = false,
    this.releaseBlock,
    this.textsLeft = 0,
    this.isComplimentary = false,
  }) : canRename = canRename ?? canTakeBack;

  final String ticketId;
  final String? seatLabel, seatLabelMy;

  /// `"<section>:<table>"` and the place number (1-based) when the seat is at a table of the map.
  final String? tableKey;
  final int? place;
  final String ticketTypeName;
  final String? ticketTypeNameMy;
  final PlaceState state;

  /// The name the host typed for the guest (never the guest's profile name) and the guest's masked number; null when not sent.
  final String? name, phone;
  final bool canSend, canTakeBack, canRelease;

  /// Whether the guest's name may be changed. Rename is allowed exactly when take-back is, unless the server says otherwise
  /// (after the organizer's cut-off take-back closes and rename stays): a missing key reads as [canTakeBack].
  final bool canRename;

  /// Why take-back is closed by the organizer's cut-off (`PLACE_CHANGES_CLOSED`), null when it is not or the event has no cut-off.
  final String? takeBackBlock;

  /// Why the place cannot be given away fully (a reason code such as `ALREADY_CHECKED_IN`), null when it can or does not apply.
  final String? releaseBlock;

  /// Texts the host may still ask Event 360 to send for this place.
  final int textsLeft;
  final bool isComplimentary;

  factory PlaceItem.fromJson(Map<String, dynamic> j) {
    final tt = j['ticketType'];
    return PlaceItem(
      ticketId: j['ticketId'] as String,
      seatLabel: _s(j['seatLabel']),
      seatLabelMy: _s(j['seatLabelMy']),
      tableKey: _s(j['tableKey']),
      place: j['place'] is num ? (j['place'] as num).toInt() : null,
      ticketTypeName: (tt is Map ? _s(tt['name']) : null) ?? _s(j['ticketTypeName']) ?? '',
      ticketTypeNameMy: (tt is Map ? _s(tt['nameMy']) : null) ?? _s(j['ticketTypeNameMy']),
      state: PlaceState.fromApi(j['state']),
      name: _s(j['name']),
      phone: _s(j['phone']),
      canSend: _b(j['canSend']),
      canTakeBack: _b(j['canTakeBack']),
      canRename: j['canRename'] is bool ? j['canRename'] as bool : null,
      takeBackBlock: _s(j['takeBackBlock']),
      canRelease: _b(j['canRelease']),
      releaseBlock: _s(j['releaseBlock']),
      textsLeft: _i(j['textsLeft']),
      isComplimentary: _b(j['isComplimentary']),
    );
  }
}

/// A table's outline, in the same units as the seat map (see `TablePicture` in `event360_ui`).
class PlacesTable {
  const PlacesTable({required this.key, required this.sectionKey, required this.label, required this.shape, required this.cx, required this.cy, required this.w, required this.h, required this.rotation, required this.places});

  final String key, sectionKey, label;

  /// `ROUND` or `RECT`.
  final String shape;
  final double cx, cy, w, h, rotation;
  final int places;

  factory PlacesTable.fromJson(Map<String, dynamic> j) => PlacesTable(
        key: j['key'] as String,
        sectionKey: _s(j['sectionKey']) ?? '',
        label: _s(j['label']) ?? '',
        shape: _s(j['shape']) ?? 'ROUND',
        cx: _d(j['cx']),
        cy: _d(j['cy']),
        w: _d(j['w']),
        h: _d(j['h']),
        rotation: _d(j['rotation']),
        places: _i(j['places']),
      );
}

class PlacesView {
  const PlacesView({
    required this.eventId,
    required this.eventSlug,
    required this.eventTitle,
    this.eventTitleMy,
    required this.startsAt,
    required this.endsAt,
    required this.eventStatus,
    required this.places,
    required this.tables,
    required this.textsPerPlace,
    required this.textsLeftToday,
    this.changesCloseAt,
  });

  /// When the organizer's cut-off closes take-back and send-to-someone-else; null when the event has none.
  final DateTime? changesCloseAt;

  final String eventId, eventSlug, eventTitle;
  final String? eventTitleMy;
  final DateTime startsAt, endsAt;
  final String eventStatus;
  final List<PlaceItem> places;
  final List<PlacesTable> tables;

  /// Texts the admin allows per place (0: texting is off) and how many of today's the host has left.
  final int textsPerPlace, textsLeftToday;

  /// Places the host has sent (including opened, and arrived ones that had a guest); the host's own checked-in place, given-away places
  /// and places not sent count as not sent.
  int get sentCount => places.where((p) => p.state == PlaceState.sent || p.state == PlaceState.opened || (p.state == PlaceState.arrived && p.phone != null)).length;

  /// Places the host still holds or has sent (not given away).
  int get total => places.where((p) => p.state != PlaceState.givenAway).length;

  factory PlacesView.fromJson(Map<String, dynamic> j) {
    final e = j['event'] as Map<String, dynamic>;
    return PlacesView(
      eventId: e['id'] as String,
      eventSlug: _s(e['slug']) ?? '',
      eventTitle: e['title'] as String,
      eventTitleMy: _s(e['titleMy']),
      startsAt: _dt(e['startsAt']),
      endsAt: _dt(e['endsAt']),
      eventStatus: _s(e['status']) ?? '',
      places: [for (final p in (j['places'] as List? ?? const [])) PlaceItem.fromJson(p as Map<String, dynamic>)],
      tables: [for (final t in (j['tables'] as List? ?? const [])) PlacesTable.fromJson(t as Map<String, dynamic>)],
      textsPerPlace: _i(j['textsPerPlace']),
      textsLeftToday: _i(j['textsLeftToday']),
      changesCloseAt: j['changesCloseAt'] is String ? DateTime.tryParse(j['changesCloseAt'] as String) : null,
    );
  }
}

/// An event in the host's "my places" list.
class PlacesEvent {
  const PlacesEvent({required this.eventId, required this.slug, required this.title, this.titleMy, required this.startsAt, required this.endsAt, required this.status, this.coverImageUrl, required this.places, required this.sent});

  final String eventId, slug, title, status;
  final String? titleMy, coverImageUrl;
  final DateTime startsAt, endsAt;

  /// Places the host holds or has sent, and how many of them are sent.
  final int places, sent;

  factory PlacesEvent.fromJson(Map<String, dynamic> j) => PlacesEvent(
        eventId: j['eventId'] as String,
        slug: _s(j['slug']) ?? '',
        title: j['title'] as String,
        titleMy: _s(j['titleMy']),
        startsAt: _dt(j['startsAt']),
        endsAt: _dt(j['endsAt']),
        status: _s(j['status']) ?? '',
        coverImageUrl: _s(j['coverImageUrl']),
        places: _i(j['places']),
        sent: _i(j['sent']),
      );
}

/// One place to send: the ticket, the guest's phone number and the name the host types for them (optional).
typedef PlaceToSend = ({String ticketId, String phone, String? name});
