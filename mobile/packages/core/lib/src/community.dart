/// Event community: the signed-in buyer's profile, the attendee list and needs-and-leads posts, plus the pure helpers
/// behind them. Other people's details and posts are shown from memory only; nothing here is ever written to disk.
library;

import 'models.dart';

DateTime _dt(Object? v) => DateTime.parse(v as String);

/// How a person can be reached outside the app. [kind] is EMAIL, PHONE or LINK; [show] is the person's own choice.
class ProfileContact {
  const ProfileContact({required this.kind, required this.value, this.label, this.show = true});
  final String kind;
  final String value;
  final String? label;
  final bool show;

  /// Contacts of another person arrive without `show` (only shown ones are sent), so a missing flag means shown.
  factory ProfileContact.fromJson(Map<String, dynamic> j) =>
      ProfileContact(kind: j['kind'] as String, value: j['value'] as String, label: j['label'] as String?, show: j['show'] as bool? ?? true);
  Map<String, dynamic> toJson() => {'kind': kind, 'value': value, 'label': label, 'show': show};
}

List<ProfileContact> _contacts(Object? v) =>
    ((v as List?) ?? const []).map((c) => ProfileContact.fromJson(c as Map<String, dynamic>)).toList();

/// The signed-in user's own profile. [displayName] is the account's one name.
class MyProfile {
  const MyProfile({
    this.displayName,
    this.company,
    this.jobTitle,
    this.headline,
    this.photoUrl,
    this.contacts = const [],
    this.showCompany = false,
    this.showJobTitle = false,
    this.showHeadline = false,
    this.showPhoto = false,
    this.exists = false,
  });
  final String? displayName;
  final String? company;
  final String? jobTitle;
  final String? headline;

  /// An API path; fetch with `Event360Api.privatePhoto`, never as a public image.
  final String? photoUrl;
  final List<ProfileContact> contacts;
  final bool showCompany;
  final bool showJobTitle;
  final bool showHeadline;
  final bool showPhoto;
  final bool exists;

  factory MyProfile.fromJson(Map<String, dynamic> j) => MyProfile(
        displayName: j['displayName'] as String?,
        company: j['company'] as String?,
        jobTitle: j['jobTitle'] as String?,
        headline: j['headline'] as String?,
        photoUrl: j['photoUrl'] as String?,
        contacts: _contacts(j['contacts']),
        showCompany: j['showCompany'] as bool? ?? false,
        showJobTitle: j['showJobTitle'] as bool? ?? false,
        showHeadline: j['showHeadline'] as bool? ?? false,
        showPhoto: j['showPhoto'] as bool? ?? false,
        exists: j['exists'] as bool? ?? false,
      );
  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'company': company,
        'jobTitle': jobTitle,
        'headline': headline,
        'photoUrl': photoUrl,
        'contacts': contacts.map((c) => c.toJson()).toList(),
        'showCompany': showCompany,
        'showJobTitle': showJobTitle,
        'showHeadline': showHeadline,
        'showPhoto': showPhoto,
        'exists': exists,
      };
}

/// Another attendee, with only what they chose to show. [contacts] come from the person route only (empty in lists).
class CommunityPerson {
  const CommunityPerson({
    required this.userId,
    required this.name,
    this.company,
    this.jobTitle,
    this.headline,
    this.photoUrl,
    this.listedByDefault = false,
    this.contacts = const [],
  });
  final String userId;
  final String name;
  final String? company;
  final String? jobTitle;
  final String? headline;
  final String? photoUrl;

  /// Listed by the event's default rather than by their own choice (the app offers "Hide me" on their own row).
  final bool listedByDefault;
  final List<ProfileContact> contacts;

  factory CommunityPerson.fromJson(Map<String, dynamic> j) => CommunityPerson(
        userId: j['userId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        company: j['company'] as String?,
        jobTitle: j['jobTitle'] as String?,
        headline: j['headline'] as String?,
        photoUrl: j['photoUrl'] as String?,
        listedByDefault: j['listedByDefault'] as bool? ?? false,
        contacts: _contacts(j['contacts']),
      );
}

/// The signed-in holder's view of an event's community. [listingState] is NONE, LISTED, HIDDEN or REMOVED;
/// [listingSource] is JOINED or DEFAULT (null when NONE). [canJoin] does not check the name: joining without one
/// answers 400 `NAME_REQUIRED`, which the app turns into "set your name in My profile".
class CommunityState {
  const CommunityState({
    this.listingState = 'NONE',
    this.listingSource,
    this.canJoin = false,
    this.attendeeListMode = 'OPT_IN',
    this.needsLeads = false,
    this.companiesPublic = false,
    this.readable = false,
    this.postingOpen = false,
    this.people = 0,
    this.needs = 0,
    this.offers = 0,
    this.myOpenPosts = 0,
    this.companies = const [],
  });
  final String listingState;
  final String? listingSource;
  final bool canJoin;
  final String attendeeListMode;
  final bool needsLeads;
  final bool companiesPublic;
  final bool readable;
  final bool postingOpen;
  final int people;
  final int needs;
  final int offers;
  final int myOpenPosts;
  final List<EventCompany> companies;

  factory CommunityState.fromJson(Map<String, dynamic> j) {
    final listing = (j['listing'] as Map<String, dynamic>?) ?? const {};
    final counts = (j['counts'] as Map<String, dynamic>?) ?? const {};
    return CommunityState(
      listingState: listing['state'] as String? ?? 'NONE',
      listingSource: listing['source'] as String?,
      canJoin: j['canJoin'] as bool? ?? false,
      attendeeListMode: j['attendeeListMode'] as String? ?? 'OPT_IN',
      needsLeads: j['needsLeads'] as bool? ?? false,
      companiesPublic: j['companiesPublic'] as bool? ?? false,
      readable: j['readable'] as bool? ?? false,
      postingOpen: j['postingOpen'] as bool? ?? false,
      people: (counts['people'] as num?)?.toInt() ?? 0,
      needs: (counts['needs'] as num?)?.toInt() ?? 0,
      offers: (counts['offers'] as num?)?.toInt() ?? 0,
      myOpenPosts: (j['myOpenPosts'] as num?)?.toInt() ?? 0,
      companies: _lenientCompanies(j['companies']),
    );
  }
}

/// Companies of the community state; one malformed entry is skipped rather than failing the whole state (as the event parser does).
List<EventCompany> _lenientCompanies(Object? v) {
  final out = <EventCompany>[];
  for (final x in (v is List ? v : const [])) {
    try {
      out.add(EventCompany.fromJson(x as Map<String, dynamic>));
    } catch (_) {}
  }
  return out;
}

/// A needs-and-leads post; [kind] is NEED or OFFER.
class CommunityPost {
  const CommunityPost({
    required this.id,
    required this.kind,
    required this.body,
    required this.createdAt,
    required this.author,
    this.mine = false,
    this.reportedByMe = false,
  });
  final String id;
  final String kind;
  final String body;
  final DateTime createdAt;
  final CommunityPerson author;
  final bool mine;
  final bool reportedByMe;

  factory CommunityPost.fromJson(Map<String, dynamic> j) => CommunityPost(
        id: j['id'] as String,
        kind: j['kind'] as String,
        body: j['body'] as String,
        createdAt: _dt(j['createdAt']),
        author: CommunityPerson.fromJson((j['author'] as Map<String, dynamic>?) ?? const {}),
        mine: j['mine'] as bool? ?? false,
        reportedByMe: j['reportedByMe'] as bool? ?? false,
      );
}

/// One page of a cursor-paged list; pass [nextCursor] back unchanged for the next page (null: no more).
class CommunityPage<T> {
  const CommunityPage({required this.items, this.nextCursor});
  final List<T> items;
  final String? nextCursor;

  factory CommunityPage.fromJson(Map<String, dynamic> j, T Function(Map<String, dynamic>) parse) => CommunityPage(
        items: ((j['items'] as List?) ?? const []).map((x) => parse(x as Map<String, dynamic>)).toList(),
        nextCursor: j['nextCursor'] as String?,
      );
}

// Same rule as the API (`apps/api/src/modules/community/names.ts`): a name that is only a phone number is refused there.
final _invisible = RegExp(r'[\p{Cf}\p{Cc}\p{M}\p{P}\p{Z}\p{S}]', unicode: true);
final _digitRun = RegExp(r'[\p{Nd}ဝ]+', unicode: true);
final _anyDigit = RegExp(r'\p{Nd}', unicode: true);
final _allDigits = RegExp(r'^\p{Nd}+$', unicode: true);

/// True when [s] is nothing but a phone number: after dropping spaces, punctuation, symbols and invisible or combining
/// characters, 6 or more digits (Latin, Myanmar or full-width) and nothing else. A Myanmar letter wa inside digits counts as a zero.
bool isPhoneLike(String s) {
  final folded = s.runes.map((r) => r >= 0xFF10 && r <= 0xFF19 ? r - 0xFF10 + 0x30 : r); // NFKC for full-width digits
  var t = String.fromCharCodes(folded).replaceAll(_invisible, '');
  t = t.replaceAllMapped(_digitRun, (m) {
    final run = m[0]!;
    return _anyDigit.hasMatch(run) ? run.replaceAll('ဝ', '၀') : run;
  });
  return t.runes.length >= 6 && _allDigits.hasMatch(t);
}

/// [s] with Myanmar digits (၀–၉) replaced by Latin ones; everything else unchanged.
String latinDigits(String s) => String.fromCharCodes(s.runes.map((r) => r >= 0x1040 && r <= 0x1049 ? r - 0x1040 + 0x30 : r));

final _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final _phoneChars = RegExp(r'^[0-9\s+()-]+$');

/// The link that opens a contact: `mailto:`, `tel:` or `http(s)`; null for anything else (never `javascript:`, several
/// recipients, credentials in a link, or text with whitespace).
Uri? contactUri(ProfileContact c) {
  var v = c.value.trim();
  if (v.isEmpty) return null;
  switch (c.kind) {
    case 'EMAIL':
      if (!_emailShape.hasMatch(v) || v.contains(RegExp(r'[,;%?&<>]'))) return null;
      return Uri(scheme: 'mailto', path: v);
    case 'PHONE':
      v = latinDigits(v);
      if (!_phoneChars.hasMatch(v)) return null;
      final n = v.replaceAll(RegExp(r'[\s()-]'), '');
      return RegExp(r'^\+?[0-9]+$').hasMatch(n) ? Uri(scheme: 'tel', path: n) : null;
    case 'LINK':
      if (v.length > 200 || v.contains(RegExp(r'\s'))) return null;
      final u = Uri.tryParse(v);
      if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
      return u;
    default:
      return null;
  }
}

/// The distinct company labels in the app language, in the order first seen (for the filter chips).
List<String> companyLabels(List<EventCompany> companies, String lang) {
  final seen = <String>{};
  for (final c in companies) {
    final l = pickLang(lang, (c.label?.isEmpty ?? true) ? null : c.label, (c.labelMy?.isEmpty ?? true) ? null : c.labelMy);
    if (l.isNotEmpty) seen.add(l);
  }
  return seen.toList();
}

/// One of the signed-in person's own events with the community on, and where they stand on its attendee list
/// ([state] LISTED, HIDDEN or REMOVED; [source] JOINED or DEFAULT).
class EventListing {
  const EventListing({
    required this.eventId,
    required this.title,
    this.titleMy,
    required this.startsAt,
    required this.endsAt,
    required this.state,
    this.source,
  });
  final String eventId;
  final String title;
  final String? titleMy;
  final DateTime startsAt;
  final DateTime endsAt;
  final String state;
  final String? source;

  factory EventListing.fromJson(Map<String, dynamic> j) => EventListing(
        eventId: j['eventId'] as String,
        title: j['title'] as String? ?? '',
        titleMy: j['titleMy'] as String?,
        startsAt: _dt(j['startsAt']),
        endsAt: _dt(j['endsAt']),
        state: j['state'] as String? ?? 'NONE',
        source: j['source'] as String?,
      );
}
