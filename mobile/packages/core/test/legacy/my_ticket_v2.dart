/// Test-only copy of `MyTicket.fromApi` and `MyTicket.fromJson` as installed apps shipped them before table sharing: they
/// read exactly these keys and nothing else (so not `host`). Kept to prove that a ticket body or a saved copy written
/// with the new key still parses there, and that a saved copy written before it still loads in the current model.
/// Do not change it.
library;

DateTime _dt(Object? v) => DateTime.parse(v as String);
DateTime? _dtn(Object? v) => v == null ? null : DateTime.parse(v as String);

class LegacyTicketV2 {
  LegacyTicketV2({
    required this.id,
    required this.status,
    required this.ticketTypeName,
    this.ticketTypeNameMy,
    required this.eventId,
    required this.eventTitle,
    this.eventTitleMy,
    required this.startsAt,
    required this.endsAt,
    this.venueName,
    this.venueCity,
    this.coverImageUrl,
    required this.organizer,
    this.qr,
    this.canTransfer = false,
    this.seatKey,
    this.seatLabel,
    this.seatLabelMy,
    this.isComplimentary = false,
    this.compLabel,
    this.canCancel = false,
    this.checkedInAt,
    this.eventStatus,
    this.eventSlug,
    this.groups = const [],
    this.wholeTable,
    this.directSale = false,
  });

  final String id, status, ticketTypeName, eventId, eventTitle, organizer;
  final String? ticketTypeNameMy, eventTitleMy, venueName, venueCity, coverImageUrl, qr, seatKey, seatLabel, seatLabelMy, compLabel, eventStatus, eventSlug;
  final DateTime startsAt, endsAt;
  final DateTime? checkedInAt;
  final bool canTransfer, isComplimentary, canCancel, directSale;
  final List<Object?> groups;
  final Map<String, dynamic>? wholeTable;

  factory LegacyTicketV2.fromApi(Map<String, dynamic> j) {
    final tt = j['ticketType'] as Map<String, dynamic>;
    final e = j['event'] as Map<String, dynamic>;
    final venue = e['venue'] as Map<String, dynamic>?;
    return LegacyTicketV2(
      id: j['id'] as String,
      status: j['status'] as String,
      ticketTypeName: tt['name'] as String,
      ticketTypeNameMy: tt['nameMy'] as String?,
      eventId: e['id'] as String,
      eventTitle: e['title'] as String,
      eventTitleMy: e['titleMy'] as String?,
      startsAt: _dt(e['startsAt']),
      endsAt: _dt(e['endsAt']),
      venueName: venue?['name'] as String?,
      venueCity: venue?['city'] as String?,
      coverImageUrl: e['coverImageUrl'] as String?,
      organizer: e['organization'] as String,
      qr: j['qr'] as String?,
      canTransfer: j['canTransfer'] as bool? ?? false,
      seatKey: j['seatKey'] as String?,
      seatLabel: j['seatLabel'] as String?,
      seatLabelMy: j['seatLabelMy'] as String?,
      isComplimentary: j['isComplimentary'] as bool? ?? false,
      compLabel: j['compLabel'] as String?,
      canCancel: j['canCancel'] as bool? ?? false,
      checkedInAt: _dtn(j['checkedInAt']),
      eventStatus: e['status'] as String?,
      eventSlug: e['slug'] as String?,
      groups: ((j['groups'] as List?) ?? const []).cast<Object?>(),
      wholeTable: j['wholeTable'] as Map<String, dynamic>?,
      directSale: j['directSale'] as bool? ?? false,
    );
  }

  factory LegacyTicketV2.fromJson(Map<String, dynamic> j) => LegacyTicketV2(
        id: j['id'] as String,
        status: j['status'] as String,
        ticketTypeName: j['ticketTypeName'] as String,
        ticketTypeNameMy: j['ticketTypeNameMy'] as String?,
        eventId: j['eventId'] as String,
        eventTitle: j['eventTitle'] as String,
        eventTitleMy: j['eventTitleMy'] as String?,
        startsAt: _dt(j['startsAt']),
        endsAt: _dt(j['endsAt']),
        venueName: j['venueName'] as String?,
        venueCity: j['venueCity'] as String?,
        coverImageUrl: j['coverImageUrl'] as String?,
        organizer: j['organizer'] as String,
        qr: j['qr'] as String?,
        canTransfer: j['canTransfer'] as bool? ?? false,
        seatKey: j['seatKey'] as String?,
        seatLabel: j['seatLabel'] as String?,
        seatLabelMy: j['seatLabelMy'] as String?,
        isComplimentary: j['isComplimentary'] as bool? ?? false,
        compLabel: j['compLabel'] as String?,
        canCancel: j['canCancel'] as bool? ?? false,
        checkedInAt: _dtn(j['checkedInAt']),
        eventStatus: j['eventStatus'] as String?,
        eventSlug: j['eventSlug'] as String?,
        groups: ((j['groups'] as List?) ?? const []).cast<Object?>(),
        wholeTable: j['wholeTable'] as Map<String, dynamic>?,
        directSale: j['directSale'] as bool? ?? false,
      );
}
