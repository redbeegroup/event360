/// Test-only copy of `MyTicket.fromApi` as installed apps shipped it before tables: it reads exactly these keys
/// and nothing else. Kept to prove that a ticket body with the new keys (`wholeTable`, `directSale`) still parses
/// there. Do not change it.
library;

DateTime _dt(Object? v) => DateTime.parse(v as String);
DateTime? _dtn(Object? v) => v == null ? null : DateTime.parse(v as String);

class LegacyTicketV1 {
  LegacyTicketV1(this.id, this.status, this.ticketTypeName, this.eventId, this.startsAt, this.endsAt, this.organizer, this.seatLabel, this.isComplimentary, this.canCancel, this.checkedInAt, this.groups);
  final String id;
  final String status;
  final String ticketTypeName;
  final String eventId;
  final DateTime startsAt;
  final DateTime endsAt;
  final String organizer;
  final String? seatLabel;
  final bool isComplimentary;
  final bool canCancel;
  final DateTime? checkedInAt;
  final List<Object?> groups;

  factory LegacyTicketV1.fromApi(Map<String, dynamic> j) {
    final tt = j['ticketType'] as Map<String, dynamic>;
    final e = j['event'] as Map<String, dynamic>;
    return LegacyTicketV1(
      j['id'] as String,
      j['status'] as String,
      tt['name'] as String,
      e['id'] as String,
      _dt(e['startsAt']),
      _dt(e['endsAt']),
      e['organization'] as String,
      j['seatLabel'] as String?,
      j['isComplimentary'] as bool? ?? false,
      j['canCancel'] as bool? ?? false,
      _dtn(j['checkedInAt']),
      ((j['groups'] as List?) ?? const []).cast<Object?>(),
    );
  }
}
