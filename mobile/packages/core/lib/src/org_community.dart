/// The organizer's view of an event's community: the attendee list as staff see it (owners and managers only), one person's page,
/// and the posts with their report counts. Nothing here reads more than the staff routes send, and a person who is removed (or an
/// author who is not listed) keeps only a name, so nothing about them can be shown by mistake.
library;

import 'community.dart' show ProfileContact;

DateTime? _when(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;

String? _text(Object? v) => v is String && v.isNotEmpty ? v : null;

List<ProfileContact> _contactList(Object? v) =>
    v is List ? [for (final c in v) if (c is Map<String, dynamic>) ProfileContact.fromJson(c)] : const [];

/// A person in the organizer's attendee view. [state] is `LISTED` or `REMOVED`; [source] is `JOINED` or `DEFAULT`.
/// Only a listed person has company, job title, headline and photo; a removed one has a name (possibly empty), the state, the source
/// and when they were removed, whatever else a server might send. [contacts] come from the one-person call only.
class StaffPerson {
  const StaffPerson({
    required this.userId,
    required this.name,
    this.company,
    this.jobTitle,
    this.headline,
    this.photoUrl,
    this.listedByDefault = false,
    this.state = 'LISTED',
    this.source = 'JOINED',
    this.visible = true,
    this.removedAt,
    this.contacts = const [],
  });
  final String userId;
  final String name;
  final String? company;
  final String? jobTitle;
  final String? headline;

  /// An API path (`/v1/organizations/<org>/events/<event>/community/attendees/<user>/photo?v=`) for `Event360Api.staffPhoto`.
  final String? photoUrl;
  final bool listedByDefault;
  final String state;
  final String source;
  final bool visible;
  final DateTime? removedAt;
  final List<ProfileContact> contacts;

  bool get removed => state != 'LISTED';

  factory StaffPerson.fromJson(Map<String, dynamic> j) {
    final listed = j['state'] == 'LISTED';
    return StaffPerson(
      userId: j['userId'] as String? ?? '',
      name: j['name'] as String? ?? '',
      company: listed ? _text(j['company']) : null,
      jobTitle: listed ? _text(j['jobTitle']) : null,
      headline: listed ? _text(j['headline']) : null,
      photoUrl: listed ? _text(j['photoUrl']) : null,
      listedByDefault: j['listedByDefault'] == true,
      state: listed ? 'LISTED' : 'REMOVED',
      source: j['source'] == 'DEFAULT' ? 'DEFAULT' : 'JOINED',
      visible: listed && j['visible'] != false,
      removedAt: _when(j['removedAt']),
      contacts: listed ? _contactList(j['contacts']) : const [],
    );
  }
}

/// What the remove and restore calls answer with.
class StaffListing {
  const StaffListing({required this.userId, required this.state, required this.source});
  final String userId;
  final String state;
  final String source;
  factory StaffListing.fromJson(Map<String, dynamic> j) =>
      StaffListing(userId: j['userId'] as String? ?? '', state: j['state'] as String? ?? '', source: j['source'] as String? ?? '');
}

/// Who wrote a post. [state] is `LISTED`, `HIDDEN`, `REMOVED` or `NONE`; only a listed author has more than a name.
class StaffPostAuthor {
  const StaffPostAuthor({required this.userId, required this.name, this.company, this.jobTitle, this.headline, this.photoUrl, this.listedByDefault = false, required this.state});
  final String userId;
  final String name;
  final String? company;
  final String? jobTitle;
  final String? headline;
  final String? photoUrl;
  final bool listedByDefault;
  final String state;

  /// The author's page can be opened (a listed person with a name); anyone else cannot, so no request is made for them.
  bool get canOpen => state == 'LISTED' && name.isNotEmpty;

  factory StaffPostAuthor.fromJson(Map<String, dynamic> j) {
    final listed = j['state'] == 'LISTED';
    return StaffPostAuthor(
      userId: j['userId'] as String? ?? '',
      name: j['name'] as String? ?? '',
      company: listed ? _text(j['company']) : null,
      jobTitle: listed ? _text(j['jobTitle']) : null,
      headline: listed ? _text(j['headline']) : null,
      photoUrl: listed ? _text(j['photoUrl']) : null,
      listedByDefault: j['listedByDefault'] == true,
      state: j['state'] as String? ?? 'NONE',
    );
  }
}

/// A post as the organizer sees it, removed and author-deleted ones too. The reasons people gave for their reports are not read.
class StaffPost {
  const StaffPost({
    required this.id,
    required this.kind,
    required this.body,
    required this.createdAt,
    required this.author,
    this.removedAt,
    this.deletedByAuthor = false,
    this.reportCount = 0,
  });
  final String id;

  /// `NEED` or `OFFER`.
  final String kind;
  final String body;
  final DateTime createdAt;
  final StaffPostAuthor author;
  final DateTime? removedAt;
  final bool deletedByAuthor;
  final int reportCount;

  /// Neither removed nor deleted by its author: the only posts that can be removed.
  bool get isLive => removedAt == null && !deletedByAuthor;

  factory StaffPost.fromJson(Map<String, dynamic> j) => StaffPost(
        id: j['id'] as String,
        kind: j['kind'] as String? ?? 'NEED',
        body: j['body'] as String? ?? '',
        createdAt: DateTime.parse(j['createdAt'] as String).toUtc(),
        author: StaffPostAuthor.fromJson((j['author'] as Map<String, dynamic>?) ?? const {}),
        removedAt: _when(j['removedAt']),
        deletedByAuthor: j['deletedByAuthor'] == true,
        reportCount: ((j['reports'] as Map<String, dynamic>?)?['count'] as num?)?.toInt() ?? 0,
      );
}
