/// Plain models for the Event 360 API (hand-written; see apps/api for the source of truth).
library;

DateTime _dt(Object? v) => DateTime.parse(v as String);
DateTime? _dtn(Object? v) => v == null ? null : DateTime.parse(v as String);

/// One table named on an order line: key `"<section>:<label>"`, its label ("Table 12") and its places.
typedef TableRef = ({String key, String label, String? labelMy, int places});

/// The table a ticket's place belongs to when the whole table was bought; [priceMmk] is the table's price
/// (null on a direct sale, which shows none).
typedef WholeTable = ({String key, String label, String? labelMy, int places, int? priceMmk});

TableRef tableRefFromJson(Map<String, dynamic> j) =>
    (key: j['key'] as String, label: j['label'] as String, labelMy: j['labelMy'] as String?, places: (j['places'] as num).toInt());

Map<String, dynamic> tableRefToJson(TableRef t) => {'key': t.key, 'label': t.label, 'labelMy': t.labelMy, 'places': t.places};

WholeTable _wholeTableFromJson(Object? v) {
  final j = v as Map<String, dynamic>;
  return (key: j['key'] as String, label: j['label'] as String, labelMy: j['labelMy'] as String?, places: (j['places'] as num).toInt(), priceMmk: (j['priceMmk'] as num?)?.toInt());
}

Map<String, dynamic>? _wholeTableToJson(WholeTable? t) =>
    t == null ? null : {'key': t.key, 'label': t.label, 'labelMy': t.labelMy, 'places': t.places, 'priceMmk': t.priceMmk};

/// `host: { name }` of a ticket a host sent; anything else (absent, null, mis-shaped) is no host.
String? _hostName(Object? v) => v is Map && v['name'] is String ? v['name'] as String : null;

/// Picks the Myanmar text when the UI is Myanmar and it exists, else English.
String pickLang(String lang, String? en, String? my) =>
    (lang == 'my' && my != null && my.isNotEmpty) ? my : (en ?? my ?? '');

class Category {
  Category({required this.id, required this.slug, required this.nameEn, this.nameMy, this.iconKey, this.children = const []});
  final String id;
  final String slug;
  final String nameEn;
  final String? nameMy;
  final String? iconKey;
  final List<Category> children;

  String name(String lang) => pickLang(lang, nameEn, nameMy);

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as String,
        slug: j['slug'] as String,
        nameEn: j['nameEn'] as String,
        nameMy: j['nameMy'] as String?,
        iconKey: j['iconKey'] as String?,
        children: ((j['children'] as List?) ?? const []).map((c) => Category.fromJson(c as Map<String, dynamic>)).toList(),
      );
}

class Venue {
  Venue({required this.name, this.nameMy, this.address, required this.city, this.mapUrl, this.directions, this.directionsMy, this.latitude, this.longitude});
  final String name;
  final String? nameMy;
  final String? address;
  final String city;
  final String? mapUrl;
  final String? directions;
  final String? directionsMy;
  final double? latitude;
  final double? longitude;

  /// Link that opens the venue in a maps app: the organizer's link, else coordinates, else a text search.
  Uri get mapsUri {
    if (mapUrl != null && mapUrl!.isNotEmpty) return Uri.parse(mapUrl!);
    if (latitude != null && longitude != null) {
      return Uri.parse('https://www.google.com/maps/search/?api=1&query=$latitude,$longitude');
    }
    return Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent([name, address, city].whereType<String>().join(', '))}');
  }

  factory Venue.fromJson(Map<String, dynamic> j) => Venue(
        name: j['name'] as String,
        nameMy: j['nameMy'] as String?,
        address: j['address'] as String?,
        city: j['city'] as String,
        mapUrl: j['mapUrl'] as String?,
        directions: j['directions'] as String?,
        directionsMy: j['directionsMy'] as String?,
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
      );
}

class ScheduleItem {
  ScheduleItem({
    this.id,
    required this.title,
    this.titleMy,
    this.description,
    this.descriptionMy,
    this.location,
    required this.startsAt,
    required this.endsAt,
    this.kind,
    this.kindMy,
    this.dressCode,
    this.dressCodeMy,
    this.note,
    this.noteMy,
    this.doorsAt,
    this.groupIds = const [],
    this.performerIds = const [],
  });
  final String? id;
  final String title;
  final String? titleMy;
  final String? description;
  final String? descriptionMy;
  final String? location;
  final DateTime startsAt;
  final DateTime endsAt;

  /// Conference guide: the session's type label ("Workshop"), what to wear, a note, when doors open.
  final String? kind;
  final String? kindMy;
  final String? dressCode;
  final String? dressCodeMy;
  final String? note;
  final String? noteMy;
  final DateTime? doorsAt;

  /// Groups the session is for (empty = for everyone) and its speakers, by id.
  final List<String> groupIds;
  final List<String> performerIds;

  factory ScheduleItem.fromJson(Map<String, dynamic> j) => ScheduleItem(
        id: j['id'] as String?,
        title: j['title'] as String,
        titleMy: j['titleMy'] as String?,
        description: j['description'] as String?,
        descriptionMy: j['descriptionMy'] as String?,
        location: j['location'] as String?,
        startsAt: _dt(j['startsAt']),
        endsAt: _dt(j['endsAt']),
        kind: j['kind'] as String?,
        kindMy: j['kindMy'] as String?,
        dressCode: j['dressCode'] as String?,
        dressCodeMy: j['dressCodeMy'] as String?,
        note: j['note'] as String?,
        noteMy: j['noteMy'] as String?,
        doorsAt: _dtn(j['doorsAt']),
        groupIds: _strings(j['groupIds']),
        performerIds: _strings(j['performerIds']),
      );
}

List<String> _strings(Object? v) => ((v as List?) ?? const []).map((x) => x as String).toList();

/// A label for a set of attendees (a stream, a team). A group only decides what "My programme" shows; it never gates anything.
class EventGroup {
  const EventGroup({required this.id, required this.name, this.nameMy, this.color});
  final String id;
  final String name;
  final String? nameMy;
  final String? color;

  factory EventGroup.fromJson(Map<String, dynamic> j) =>
      EventGroup(id: j['id'] as String, name: j['name'] as String, nameMy: j['nameMy'] as String?, color: j['color'] as String?);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'nameMy': nameMy, 'color': color};
}

/// A company at an event (organizer content, not a person). Saved with the event for offline use.
class EventCompany {
  const EventCompany({
    required this.id,
    required this.name,
    this.nameMy,
    this.logoUrl,
    this.description,
    this.descriptionMy,
    this.website,
    this.label,
    this.labelMy,
    this.groupIds = const [],
  });
  final String id;
  final String name;
  final String? nameMy;
  final String? logoUrl;
  final String? description;
  final String? descriptionMy;
  final String? website;
  final String? label;
  final String? labelMy;
  final List<String> groupIds;

  factory EventCompany.fromJson(Map<String, dynamic> j) => EventCompany(
        id: j['id'] as String,
        name: j['name'] as String,
        nameMy: j['nameMy'] as String?,
        logoUrl: j['logoUrl'] as String?,
        description: j['description'] as String?,
        descriptionMy: j['descriptionMy'] as String?,
        website: j['website'] as String?,
        label: j['label'] as String?,
        labelMy: j['labelMy'] as String?,
        groupIds: ((j['groupIds'] as List?) ?? const []).whereType<String>().toList(),
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'nameMy': nameMy,
        'logoUrl': logoUrl,
        'description': description,
        'descriptionMy': descriptionMy,
        'website': website,
        'label': label,
        'labelMy': labelMy,
        'groupIds': groupIds,
      };
}

class InfoPhone {
  const InfoPhone({required this.label, this.labelMy, required this.number});
  final String label;
  final String? labelMy;
  final String number;

  factory InfoPhone.fromJson(Map<String, dynamic> j) =>
      InfoPhone(label: (j['label'] as String?) ?? '', labelMy: j['labelMy'] as String?, number: j['number'] as String);
  Map<String, dynamic> toJson() => {'label': label, 'labelMy': labelMy, 'number': number};
}

/// An information card of the conference guide. [kind] is CARD, EMERGENCY or CONTACT; cards that are not [isPublic] only reach ticket holders.
class InfoCard {
  const InfoCard({
    required this.id,
    required this.kind,
    required this.icon,
    required this.title,
    this.titleMy,
    this.body,
    this.bodyMy,
    this.phones = const [],
    this.isPublic = false,
  });
  final String id;
  final String kind;
  final String icon;
  final String title;
  final String? titleMy;
  final String? body;
  final String? bodyMy;
  final List<InfoPhone> phones;
  final bool isPublic;

  factory InfoCard.fromJson(Map<String, dynamic> j) => InfoCard(
        id: j['id'] as String,
        kind: j['kind'] as String,
        icon: j['icon'] as String,
        title: j['title'] as String,
        titleMy: j['titleMy'] as String?,
        body: j['body'] as String?,
        bodyMy: j['bodyMy'] as String?,
        phones: ((j['phones'] as List?) ?? const []).map((p) => InfoPhone.fromJson(p as Map<String, dynamic>)).toList(),
        isPublic: j['isPublic'] as bool? ?? false,
      );
  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'icon': icon,
        'title': title,
        'titleMy': titleMy,
        'body': body,
        'bodyMy': bodyMy,
        'phones': phones.map((p) => p.toJson()).toList(),
        'isPublic': isPublic,
      };
}

/// The organizer's introduction to one day of the programme; [day] is YYYY-MM-DD in Yangon time.
class DayNote {
  const DayNote({required this.day, this.title, this.titleMy, required this.body, this.bodyMy});
  final String day;
  final String? title;
  final String? titleMy;
  final String body;
  final String? bodyMy;

  factory DayNote.fromJson(Map<String, dynamic> j) => DayNote(
        day: j['day'] as String,
        title: j['title'] as String?,
        titleMy: j['titleMy'] as String?,
        body: (j['body'] as String?) ?? '',
        bodyMy: j['bodyMy'] as String?,
      );
  Map<String, dynamic> toJson() => {'day': day, 'title': title, 'titleMy': titleMy, 'body': body, 'bodyMy': bodyMy};
}

class Performer {
  Performer({this.id, required this.name, this.nameMy, this.role, this.roleMy, this.bio, this.bioMy, this.photoUrl});
  final String? id;
  final String name;
  final String? nameMy;
  final String? role;
  final String? roleMy;
  final String? bio;
  final String? bioMy;
  final String? photoUrl;

  factory Performer.fromJson(Map<String, dynamic> j) => Performer(
        id: j['id'] as String?,
        name: j['name'] as String,
        nameMy: j['nameMy'] as String?,
        role: j['role'] as String?,
        roleMy: j['roleMy'] as String?,
        bio: j['bio'] as String?,
        bioMy: j['bioMy'] as String?,
        photoUrl: j['photoUrl'] as String?,
      );
}

class GalleryImage {
  GalleryImage({required this.url, this.caption, this.captionMy});
  final String url;
  final String? caption;
  final String? captionMy;
  factory GalleryImage.fromJson(Map<String, dynamic> j) =>
      GalleryImage(url: j['url'] as String, caption: j['caption'] as String?, captionMy: j['captionMy'] as String?);
}

class Faq {
  Faq({required this.question, this.questionMy, required this.answer, this.answerMy});
  final String question;
  final String? questionMy;
  final String answer;
  final String? answerMy;
  factory Faq.fromJson(Map<String, dynamic> j) =>
      Faq(question: j['question'] as String, questionMy: j['questionMy'] as String?, answer: j['answer'] as String, answerMy: j['answerMy'] as String?);
}

/// Bilingual practical-info text pair; empty strings count as missing.
class LocalizedText {
  const LocalizedText(this.en, this.my);
  final String? en;
  final String? my;
  bool get isEmpty => (en == null || en!.isEmpty) && (my == null || my!.isEmpty);
  String of(String lang) => pickLang(lang, (en?.isEmpty ?? true) ? null : en, (my?.isEmpty ?? true) ? null : my);
}

/// The next timed price of a ticket type, once its start has not passed yet.
class NextPrice {
  NextPrice({required this.priceMmk, required this.startsAt});
  final int priceMmk;
  final DateTime startsAt;
  factory NextPrice.fromJson(Map<String, dynamic> j) => NextPrice(priceMmk: (j['priceMmk'] as num).toInt(), startsAt: _dt(j['startsAt']));
}

/// One group discount tier: buy [minQuantity] or more paid tickets in an order, take [percentBp] (basis points, 1000 = 10%) off.
class GroupTier {
  const GroupTier({required this.minQuantity, required this.percentBp});
  final int minQuantity;
  final int percentBp;
  factory GroupTier.fromJson(Map<String, dynamic> j) => GroupTier(minQuantity: (j['minQuantity'] as num).toInt(), percentBp: (j['percentBp'] as num).toInt());
}

class TicketType {
  TicketType({
    required this.id,
    required this.name,
    this.nameMy,
    required this.priceMmk,
    required this.quota,
    required this.remaining,
    required this.maxPerOrder,
    this.seated = false,
    this.color,
    int? basePriceMmk,
    this.nextPrice,
    this.unit = 'SEAT',
  }) : basePriceMmk = basePriceMmk ?? priceMmk;
  final String id;
  final String name;
  final String? nameMy;

  /// The price right now (after any timed step that has started).
  final int priceMmk;

  /// The price before any timed step.
  final int basePriceMmk;

  /// The next timed price, if one is scheduled.
  final NextPrice? nextPrice;
  final int quota;
  final int remaining;
  final int maxPerOrder;

  /// Bought by choosing seats on the map (never by quantity).
  final bool seated;

  /// `#rrggbb` the organizer picked, if any.
  final String? color;

  /// SEAT (default) or TABLE: a TABLE type is priced per table and sold whole; its quota and remaining count tables.
  final String unit;
  bool get isTable => unit == 'TABLE';

  bool get isFree => priceMmk == 0;
  bool get soldOut => remaining <= 0;

  factory TicketType.fromJson(Map<String, dynamic> j) => TicketType(
        id: j['id'] as String,
        name: j['name'] as String,
        nameMy: j['nameMy'] as String?,
        priceMmk: (j['priceMmk'] as num).toInt(),
        quota: (j['quota'] as num).toInt(),
        remaining: (j['remaining'] as num).toInt(),
        maxPerOrder: (j['maxPerOrder'] as num).toInt(),
        seated: j['seated'] as bool? ?? false,
        color: j['color'] as String?,
        basePriceMmk: (j['basePriceMmk'] as num?)?.toInt(),
        nextPrice: j['nextPrice'] == null ? null : NextPrice.fromJson(j['nextPrice'] as Map<String, dynamic>),
        unit: j['unit'] as String? ?? 'SEAT',
      );
}

/// An event with a seat map. Events without one have no [EventSeating].
class EventSeating {
  EventSeating({required this.seatMapVersionId, this.venueName});
  final String seatMapVersionId;
  final String? venueName;
  factory EventSeating.fromJson(Map<String, dynamic> j) => EventSeating(seatMapVersionId: j['seatMapVersionId'] as String, venueName: j['venueName'] as String?);
}

/// One seated ticket type on the map (ordered by price; its index is the character in [SeatMapData.seatTypes]).
class SeatTypeInfo {
  SeatTypeInfo({required this.id, required this.name, this.nameMy, required this.priceMmk, required this.color, this.nextPrice, this.unit = 'SEAT', this.places});
  final String id;
  final String name;
  final String? nameMy;
  final int priceMmk;
  final NextPrice? nextPrice;
  final String color;

  /// SEAT (default) or TABLE: the price of a TABLE type is per table and the table is sold whole.
  final String unit;

  /// Places at one table of a TABLE type (the largest, when tables differ); null for a SEAT type.
  final int? places;
  bool get isTable => unit == 'TABLE';
  String label(String lang) => pickLang(lang, name, nameMy);
  factory SeatTypeInfo.fromJson(Map<String, dynamic> j) => SeatTypeInfo(
        id: j['id'] as String,
        name: j['name'] as String,
        nameMy: j['nameMy'] as String?,
        priceMmk: (j['priceMmk'] as num).toInt(),
        color: j['color'] as String,
        nextPrice: j['nextPrice'] == null ? null : NextPrice.fromJson(j['nextPrice'] as Map<String, dynamic>),
        unit: j['unit'] as String? ?? 'SEAT',
        places: (j['places'] as num?)?.toInt(),
      );
}

/// GET /events/:id/seats: the layout (immutable per version) plus per-seat type and availability strings, one
/// character per seat in layout order. Decode [layout] with `SeatLayout.fromJson` (event360_ui).
class SeatMapData {
  SeatMapData({required this.versionId, required this.layout, required this.types, required this.seatTypes, required this.status});
  final String versionId;
  final Map<String, dynamic> layout;
  /// The API's `types` followed by its `tableTypes`.
  final List<SeatTypeInfo> types;

  /// 0-9a-zA-Z = index into [types], '-' = no type.
  final String seatTypes;

  /// A available, T taken, G held for guests, U unavailable.
  final String status;

  factory SeatMapData.fromJson(Map<String, dynamic> j) => SeatMapData(
        versionId: j['versionId'] as String,
        layout: j['layout'] as Map<String, dynamic>,
        // Table-only types come in `tableTypes`, after `types`; a character of `seatTypes` indexes the two together
        types: [...(j['types'] as List), ...((j['tableTypes'] as List?) ?? const [])].map((t) => SeatTypeInfo.fromJson(t as Map<String, dynamic>)).toList(),
        seatTypes: j['seatTypes'] as String,
        status: j['status'] as String,
      );
}

class EventSummary {
  EventSummary({
    required this.id,
    required this.slug,
    required this.status,
    required this.title,
    this.titleMy,
    this.summary,
    this.summaryMy,
    this.description,
    this.descriptionMy,
    this.coverImageUrl,
    required this.format,
    required this.isFree,
    this.minPriceMmk,
    required this.startsAt,
    required this.endsAt,
    required this.categoryName,
    this.categoryNameMy,
    this.venue,
    required this.organizerName,
    required this.organizerVerified,
    this.organizerSlug,
    this.organizerLogoUrl,
    required this.ticketTypes,
    required this.soldOut,
    this.seating,
    this.ageMin,
    this.dressCode = const LocalizedText(null, null),
    this.languages = const LocalizedText(null, null),
    this.parking = const LocalizedText(null, null),
    this.accessibility = const LocalizedText(null, null),
    this.whatToBring = const LocalizedText(null, null),
    this.terms = const LocalizedText(null, null),
    this.refundPolicy = const LocalizedText(null, null),
    this.schedule = const [],
    this.performers = const [],
    this.gallery = const [],
    this.faqs = const [],
    this.groupDiscounts = const [],
    this.conferenceGuide = false,
    this.groups = const [],
    this.dayNotes = const [],
    this.infoCards = const [],
    this.community = false,
    this.attendeeListMode = 'OPT_IN',
    this.needsLeads = false,
    this.companiesPublic = false,
    this.companies = const [],
  });

  final String id;
  final String slug;
  final String status;
  final String title;
  final String? titleMy;
  final String? summary;
  final String? summaryMy;
  final String? description;
  final String? descriptionMy;
  final String? coverImageUrl;
  final String format;
  final bool isFree;
  final int? minPriceMmk;
  final DateTime startsAt;
  final DateTime endsAt;
  final String categoryName;
  final String? categoryNameMy;
  final Venue? venue;
  final String organizerName;
  final bool organizerVerified;
  final String? organizerSlug;
  final String? organizerLogoUrl;
  final List<TicketType> ticketTypes;
  final bool soldOut;

  /// Set for reserved-seating events.
  final EventSeating? seating;
  final int? ageMin;
  final LocalizedText dressCode;
  final LocalizedText languages;
  final LocalizedText parking;
  final LocalizedText accessibility;
  final LocalizedText whatToBring;
  final LocalizedText terms;
  final LocalizedText refundPolicy;
  final List<ScheduleItem> schedule;
  final List<Performer> performers;
  final List<GalleryImage> gallery;
  final List<Faq> faqs;

  /// Group discount tiers (empty when the organizer set none).
  final List<GroupTier> groupDiscounts;

  /// Conference guide switch and its content (empty unless the organizer turned it on). [infoCards] here are the public ones only.
  final bool conferenceGuide;
  final List<EventGroup> groups;
  final List<DayNote> dayNotes;
  final List<InfoCard> infoCards;

  /// Event community switch and its event-level settings (all false / 'OPT_IN' / empty when off). [companies] are present
  /// here only when the organizer made them public; holders get them from the community state. Never people or posts.
  final bool community;
  final String attendeeListMode;
  final bool needsLeads;
  final bool companiesPublic;
  final List<EventCompany> companies;

  bool get hasPracticalInfo =>
      ageMin != null || !dressCode.isEmpty || !languages.isEmpty || !parking.isEmpty || !accessibility.isEmpty || !whatToBring.isEmpty;

  factory EventSummary.fromJson(Map<String, dynamic> j) {
    final cat = j['category'] as Map<String, dynamic>;
    final org = j['organization'] as Map<String, dynamic>;
    return EventSummary(
      id: j['id'] as String,
      slug: j['slug'] as String,
      status: j['status'] as String,
      title: j['title'] as String,
      titleMy: j['titleMy'] as String?,
      summary: j['summary'] as String?,
      summaryMy: j['summaryMy'] as String?,
      description: j['description'] as String?,
      descriptionMy: j['descriptionMy'] as String?,
      coverImageUrl: j['coverImageUrl'] as String?,
      format: j['format'] as String,
      isFree: j['isFree'] as bool,
      minPriceMmk: (j['minPriceMmk'] as num?)?.toInt(),
      startsAt: _dt(j['startsAt']),
      endsAt: _dt(j['endsAt']),
      categoryName: cat['nameEn'] as String,
      categoryNameMy: cat['nameMy'] as String?,
      venue: j['venue'] == null ? null : Venue.fromJson(j['venue'] as Map<String, dynamic>),
      organizerName: org['name'] as String,
      organizerVerified: org['kycStatus'] == 'APPROVED',
      organizerSlug: org['slug'] as String?,
      organizerLogoUrl: org['logoUrl'] as String?,
      ageMin: (j['ageMin'] as num?)?.toInt(),
      dressCode: LocalizedText(j['dressCode'] as String?, j['dressCodeMy'] as String?),
      languages: LocalizedText(j['languages'] as String?, j['languagesMy'] as String?),
      parking: LocalizedText(j['parking'] as String?, j['parkingMy'] as String?),
      accessibility: LocalizedText(j['accessibility'] as String?, j['accessibilityMy'] as String?),
      whatToBring: LocalizedText(j['whatToBring'] as String?, j['whatToBringMy'] as String?),
      terms: LocalizedText(j['terms'] as String?, j['termsMy'] as String?),
      refundPolicy: LocalizedText(j['refundPolicy'] as String?, j['refundPolicyMy'] as String?),
      schedule: ((j['sessions'] as List?) ?? const []).map((x) => ScheduleItem.fromJson(x as Map<String, dynamic>)).toList(),
      performers: ((j['performers'] as List?) ?? const []).map((x) => Performer.fromJson(x as Map<String, dynamic>)).toList(),
      gallery: ((j['media'] as List?) ?? const []).map((x) => GalleryImage.fromJson(x as Map<String, dynamic>)).toList(),
      faqs: ((j['faqs'] as List?) ?? const []).map((x) => Faq.fromJson(x as Map<String, dynamic>)).toList(),
      ticketTypes: ((j['ticketTypes'] as List?) ?? const []).map((t) => TicketType.fromJson(t as Map<String, dynamic>)).toList(),
      soldOut: (j['soldOut'] as bool?) ?? false,
      groupDiscounts: ((j['groupDiscounts'] as List?) ?? const []).map((g) => GroupTier.fromJson(g as Map<String, dynamic>)).toList(),
      seating: j['seating'] == null ? null : EventSeating.fromJson(j['seating'] as Map<String, dynamic>),
      conferenceGuide: j['conferenceGuide'] as bool? ?? false,
      groups: ((j['groups'] as List?) ?? const []).map((x) => EventGroup.fromJson(x as Map<String, dynamic>)).toList(),
      dayNotes: ((j['dayNotes'] as List?) ?? const []).map((x) => DayNote.fromJson(x as Map<String, dynamic>)).toList(),
      infoCards: ((j['infoCards'] as List?) ?? const []).map((x) => InfoCard.fromJson(x as Map<String, dynamic>)).toList(),
      community: j['community'] as bool? ?? false,
      attendeeListMode: j['attendeeListMode'] as String? ?? 'OPT_IN',
      needsLeads: j['needsLeads'] as bool? ?? false,
      companiesPublic: j['companiesPublic'] as bool? ?? false,
      companies: _companies(j['companies']),
    );
  }
}

/// Companies of an event; one malformed entry is skipped rather than failing the whole event.
List<EventCompany> _companies(Object? v) {
  final out = <EventCompany>[];
  for (final x in (v is List ? v : const [])) {
    try {
      out.add(EventCompany.fromJson(x as Map<String, dynamic>));
    } catch (_) {}
  }
  return out;
}

class EventPage {
  EventPage({required this.items, required this.page, required this.total, required this.limit});
  final List<EventSummary> items;
  final int page;
  final int total;
  final int limit;
  bool get hasMore => page * limit < total;

  factory EventPage.fromJson(Map<String, dynamic> j) => EventPage(
        items: (j['items'] as List).map((e) => EventSummary.fromJson(e as Map<String, dynamic>)).toList(),
        page: (j['page'] as num).toInt(),
        total: (j['total'] as num).toInt(),
        limit: (j['limit'] as num).toInt(),
      );
}

/// A ticket the signed-in user holds. Stored as JSON for offline use, so keep [toJson] in sync.
class MyTicket {
  MyTicket({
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
    this.hostName,
  });

  final String id;
  final String status;
  final String ticketTypeName;
  final String? ticketTypeNameMy;
  final String eventId;
  final String eventTitle;
  final String? eventTitleMy;
  final DateTime startsAt;
  final DateTime endsAt;
  final String? venueName;
  final String? venueCity;
  final String? coverImageUrl;
  final String organizer;
  final String? qr;

  /// The holder may send this ticket to someone else (organizer allows it, not used, not too close to the start).
  final bool canTransfer;

  /// Reserved seat ("Balcony · Row C · Seat 12"), null for unseated tickets.
  final String? seatKey;
  final String? seatLabel;
  final String? seatLabelMy;

  /// Guest ticket from the organizer: can't be transferred or cancelled by the holder.
  final bool isComplimentary;
  final String? compLabel;

  /// The holder may give this free ticket back (free, own, valid, before the event starts).
  final bool canCancel;

  /// When the ticket was scanned at the door, if it was.
  final DateTime? checkedInAt;

  /// The event's lifecycle status (PUBLISHED, CANCELLED, ...) and slug, when the server sent them.
  final String? eventStatus;
  final String? eventSlug;

  /// Conference guide groups this ticket belongs to (empty when the guide is off or the ticket has none).
  final List<EventGroup> groups;

  /// Set when this place belongs to a whole table that was bought as one: the table and its price.
  final WholeTable? wholeTable;

  /// Recorded by the organizer as a direct sale: no price is shown for it.
  final bool directSale;

  /// Set when a host sent this place to the holder (the host's name, or their masked number): the holder cannot pass it on or give it back.
  final String? hostName;
  bool get isHosted => hostName != null;

  bool get isCheckedIn => status == 'CHECKED_IN';

  String? seatText(String lang) => pickLang(lang, seatLabel, seatLabelMy).isEmpty ? null : pickLang(lang, seatLabel, seatLabelMy);

  bool get isUpcoming => endsAt.isAfter(DateTime.now());

  factory MyTicket.fromApi(Map<String, dynamic> j) {
    final tt = j['ticketType'] as Map<String, dynamic>;
    final e = j['event'] as Map<String, dynamic>;
    final venue = e['venue'] as Map<String, dynamic>?;
    return MyTicket(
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
      groups: ((j['groups'] as List?) ?? const []).map((x) => EventGroup.fromJson(x as Map<String, dynamic>)).toList(),
      wholeTable: j['wholeTable'] == null ? null : _wholeTableFromJson(j['wholeTable']),
      directSale: j['directSale'] as bool? ?? false,
      hostName: _hostName(j['host']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'status': status,
        'ticketTypeName': ticketTypeName,
        'ticketTypeNameMy': ticketTypeNameMy,
        'eventId': eventId,
        'eventTitle': eventTitle,
        'eventTitleMy': eventTitleMy,
        'startsAt': startsAt.toIso8601String(),
        'endsAt': endsAt.toIso8601String(),
        'venueName': venueName,
        'venueCity': venueCity,
        'coverImageUrl': coverImageUrl,
        'organizer': organizer,
        'qr': qr,
        'canTransfer': canTransfer,
        'seatKey': seatKey,
        'seatLabel': seatLabel,
        'seatLabelMy': seatLabelMy,
        'isComplimentary': isComplimentary,
        'compLabel': compLabel,
        'canCancel': canCancel,
        'checkedInAt': checkedInAt?.toIso8601String(),
        'eventStatus': eventStatus,
        'eventSlug': eventSlug,
        'groups': groups.map((g) => g.toJson()).toList(),
        'wholeTable': _wholeTableToJson(wholeTable),
        'directSale': directSale,
        'host': hostName == null ? null : {'name': hostName},
      };

  factory MyTicket.fromJson(Map<String, dynamic> j) => MyTicket(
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
        groups: ((j['groups'] as List?) ?? const []).map((x) => EventGroup.fromJson(x as Map<String, dynamic>)).toList(),
        wholeTable: j['wholeTable'] == null ? null : _wholeTableFromJson(j['wholeTable']),
        directSale: j['directSale'] as bool? ?? false,
        hostName: _hostName(j['host']),
      );
}

class EventAnnouncement {
  EventAnnouncement({required this.id, required this.title, this.titleMy, required this.body, this.bodyMy, required this.createdAt});
  final String id;
  final String title;
  final String? titleMy;
  final String body;
  final String? bodyMy;
  final DateTime createdAt;

  factory EventAnnouncement.fromJson(Map<String, dynamic> j) => EventAnnouncement(
        id: j['id'] as String,
        title: j['title'] as String,
        titleMy: j['titleMy'] as String?,
        body: j['body'] as String,
        bodyMy: j['bodyMy'] as String?,
        createdAt: _dt(j['createdAt']),
      );

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'titleMy': titleMy, 'body': body, 'bodyMy': bodyMy, 'createdAt': createdAt.toIso8601String()};
}

class Me {
  Me({required this.id, this.displayName, this.phone});
  final String id;
  final String? displayName;
  final String? phone;

  factory Me.fromJson(Map<String, dynamic> j) => Me(id: j['id'] as String, displayName: j['displayName'] as String?, phone: j['phone'] as String?);
}

/// Unused but kept for symmetry with the API's nullable dates.
DateTime? parseNullableDate(Object? v) => _dtn(v);

/// Public organizer page.
class OrganizerProfile {
  OrganizerProfile({
    required this.name,
    required this.slug,
    this.description,
    this.descriptionMy,
    this.logoUrl,
    this.website,
    this.facebookUrl,
    this.contactEmail,
    this.contactPhone,
    required this.verified,
    required this.events,
  });
  final String name;
  final String slug;
  final String? description;
  final String? descriptionMy;
  final String? logoUrl;
  final String? website;
  final String? facebookUrl;
  final String? contactEmail;
  final String? contactPhone;
  final bool verified;
  final List<EventSummary> events;

  factory OrganizerProfile.fromJson(Map<String, dynamic> j) => OrganizerProfile(
        name: j['name'] as String,
        slug: j['slug'] as String,
        description: j['description'] as String?,
        descriptionMy: j['descriptionMy'] as String?,
        logoUrl: j['logoUrl'] as String?,
        website: j['website'] as String?,
        facebookUrl: j['facebookUrl'] as String?,
        contactEmail: j['contactEmail'] as String?,
        contactPhone: j['contactPhone'] as String?,
        verified: j['verified'] as bool,
        events: (j['events'] as List).map((e) => EventSummary.fromJson(e as Map<String, dynamic>)).toList(),
      );
}
