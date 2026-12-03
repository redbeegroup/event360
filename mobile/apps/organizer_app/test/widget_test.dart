import 'dart:async';
import 'dart:convert' show base64Decode;
import 'dart:typed_data' show Uint8List;

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:organizer_app/app/providers.dart';
import 'package:organizer_app/app/push.dart';
import 'package:organizer_app/app/retry.dart';
import 'package:organizer_app/app/router.dart';
import 'package:organizer_app/main.dart';
import 'package:organizer_app/screens/event_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _future = '2099-01-15T10:30:00.000Z';

Map<String, dynamic> _att(String id, String status, String? name, String? phone, {String? seat, String? guest, bool comp = false, String type = 'Standing'}) => {
      'id': id,
      'status': status,
      'createdAt': '2026-11-20T04:00:00.000Z',
      'seatLabel': seat,
      'seatLabelMy': null,
      'isComplimentary': comp,
      'guestName': guest,
      'holder': name == null ? null : {'displayName': name, 'phone': phone},
      'ticketType': {'name': type},
    };

/// 3 rows x 6 seats at 24-unit spacing; small enough that the whole map is already tappable (zoom >= 1.6) on a phone.
Map<String, dynamic> seatLayoutJson() => {
      'width': 200,
      'height': 140,
      'sections': [
        {
          'key': 'A',
          'name': 'Stalls',
          'kind': 'SEATED',
          'x': 30,
          'y': 30,
          'rows': [
            for (final r in ['1', '2', '3'])
              {
                'label': r,
                'seats': [for (var n = 1; n <= 6; n++) {'n': n}],
              },
          ],
        },
      ],
    };

Map<String, dynamic> _seat(String key, String status, {String? type = 't1', String? label}) => {'seatKey': key, 'status': status, 'ticketTypeId': type, 'holdLabel': label};

Map<String, dynamic> _guest(String id, String name, String seat, {String status = 'VALID', bool checkedIn = false}) => {
      'id': id,
      'guestName': name,
      'phone': '09•••567',
      'seatKey': seat,
      'seatLabel': 'Stalls · Row ${seat.split(':')[1]} · Seat ${seat.split(':')[2]}',
      'status': status,
      'checkedIn': checkedIn,
      'label': 'VIP',
    };

class FakeApi extends Event360Api {
  FakeApi(this.store) : super(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'http://fake'), store);
  final MemoryTokenStore store;

  /// The real apiProvider builds a new client when it is invalidated; riverpod tells dependents only of a changed value.
  /// A fake that is never equal to itself lets invalidating the override behave the same way.
  @override
  bool operator ==(Object other) => false;
  @override
  int get hashCode => identityHashCode(this);
  String role = 'ORG_OWNER';

  /// Organizations where the user is only a manager (the first one gets [role]).
  Set<String> managerOrgs = {};

  /// Organizations where the user is only finance (only o2 can be set this way).
  Set<String> financeOrgs = {};
  final calls = <String>[];
  final devices = <String>[];
  final codes = <Map<String, dynamic>>[];
  final promos = <Map<String, dynamic>>[];
  final sent = <Map<String, dynamic>>[];
  int unread = 2;

  /// When true the event is on now (inside the check-in window); otherwise it is in 2099.
  bool eventOpen = false;
  bool failCheckIn = false;
  bool crashCheckIn = false;

  /// While set, check-in requests wait for it (a slow connection).
  Completer<void>? checkInGate;

  /// The next hold / revoke fails with an unexpected (non-API) error.
  bool crashHold = false, crashRevoke = false, crashRelease = false;
  Object? releaseError;

  /// Thrown by the Door, Promos, Announce and undo calls (any object: an ApiException or an unexpected error).
  Object? actionError;
  String? refuseWith;
  /// Seat map: off for an event without one.
  bool hasMap = true;

  /// Waitlist counts; set `total` to 0 to hide the card. [failWaitlist] makes the request fail.
  Map<String, dynamic> waitlist = {
    'total': 14,
    'ticketTypes': [
      {'id': 't1', 'name': 'Standing', 'nameMy': 'ရပ်ကြည့်', 'waiting': 12, 'offered': 2},
      {'id': 't2', 'name': 'VIP deck', 'nameMy': null, 'waiting': 0, 'offered': 0},
    ],
  };
  bool failWaitlist = false;
  int offeredSeats = 2;
  int waitlistCalls = 0;
  int standingOffered = 0;

  @override
  Future<WaitlistCounts> waitlistCounts(String orgId, String eventId) async {
    waitlistCalls++;
    if (failWaitlist) throw ApiException(500, 'down');
    return WaitlistCounts.fromJson(waitlist);
  }

  /// The next hold / release / issue flips this seat to SOLD and fails with [SeatsChanged].
  String? nextSeatsChanged;

  /// While set, the seating request waits for it (the Seats tab then shows up late).
  Completer<void>? seatingGate;

  /// While set, hold requests wait for it (a slow connection).
  Completer<void>? actionGate;

  /// The seating request fails (no connection).
  bool failSeating = false;

  /// Requests fail with this error while it is set (dashboard, guests list, seating).
  /// How many dashboard calls fail with [dashboardError] (-1: all of them).
  int dashboardErrorTimes = -1;
  Object? dashboardError, attendeesError, seatingError, holdError;

  /// The server ended the session: the tokens are gone and the client tells the app, as the real client does after a 401 that the refresh could not fix.
  /// The next removeDevice finds the session already over (as the real client does: the hook, then a 401).
  bool sessionDead = false;
  int dashboardCalls = 0, attendeesCalls = 0;

  @override
  Future<void> removeDevice(String pushToken) async {
    if (sessionDead) {
      onSessionExpired?.call();
      throw ApiException(401, 'Unauthorized');
    }
    devices.removeWhere((d) => d.endsWith(':$pushToken'));
  }

  Future<void> expireSession() async {
    await store.clear();
    onSessionExpired?.call();
  }

  /// The server rejects the phone number of the next issue with 400.
  bool rejectPhone = false;
  final seatRows = <Map<String, dynamic>>[
    _seat('A:1:1', 'AVAILABLE'),
    _seat('A:1:2', 'AVAILABLE'),
    _seat('A:1:3', 'AVAILABLE'),
    _seat('A:1:4', 'SOLD'),
    _seat('A:1:5', 'GUEST_HOLD', label: 'Sponsor'),
    _seat('A:1:6', 'GUEST_HOLD', label: 'Sponsor'),
    _seat('A:2:1', 'AVAILABLE'),
    _seat('A:2:2', 'AVAILABLE'),
    _seat('A:2:3', 'UNSOLD', type: null),
    _seat('A:2:4', 'GUEST_HOLD', label: 'Press'),
    _seat('A:2:5', 'GUEST_HOLD', type: null, label: 'Sponsor'),
    _seat('A:2:6', 'SOLD'),
    for (var n = 1; n <= 5; n++) _seat('A:3:$n', 'AVAILABLE'),
    _seat('A:3:6', 'SOLD'),
  ];
  final guestRows = <Map<String, dynamic>>[
    _guest('g1', 'Daw Mya', 'A:1:4'),
    _guest('g2', 'U Hla', 'A:3:6', checkedIn: true),
  ];
  final attendeesList = <Map<String, dynamic>>[
    _att('a1', 'VALID', 'Aung Min', '09 912 345 67', seat: 'Balcony · Row C · Seat 12'),
    _att('a2', 'VALID', 'Zaw Win', '09771111222'),
    _att('a3', 'CHECKED_IN', 'Hnin Si', '09881112222'),
    _att('a4', 'CHECKED_IN', 'Bo Bo', '09882223333'),
    _att('a5', 'VOID', 'Cherry', '09773334444'),
    _att('a6', 'VALID', null, null, guest: 'Daw Khin', comp: true, type: 'VIP deck'),
  ];

  @override
  Future<void> passwordLogin(String email, String password) async {
    if (password != 'secret-123') throw ApiException(401, 'Wrong email or password');
    await store.save('a', 'r');
  }

  @override
  Future<List<OrgMembership>> myOrganizations() async => [
        OrgMembership.fromJson({'id': 'o1', 'name': 'Yangon Live', 'slug': 'yl', 'role': role, 'kycStatus': 'APPROVED'}),
        OrgMembership.fromJson({'id': 'o2', 'name': 'Mandalay Arts', 'slug': 'ma', 'role': financeOrgs.contains('o2') ? 'ORG_FINANCE' : managerOrgs.contains('o2') ? 'ORG_MANAGER' : 'ORG_OWNER', 'kycStatus': 'APPROVED'}),
      ];

  @override
  Future<List<OrgEvent>> orgEvents(String orgId) async => [
        OrgEvent.fromJson({
          'id': 'e1',
          'slug': 'inya',
          'title': 'Inya Lake Live $orgId',
          'titleMy': null,
          'status': eventStatus,
          'startsAt': eventOpen ? DateTime.now().toUtc().subtract(const Duration(hours: 1)).toIso8601String() : _future,
          'endsAt': eventOpen ? DateTime.now().toUtc().add(const Duration(hours: 3)).toIso8601String() : '2099-01-15T16:30:00.000Z',
          'venue': {'name': 'Inya Lawn'},
        }),
        OrgEvent.fromJson({'id': 'e0', 'slug': 'old', 'title': 'Last year', 'titleMy': null, 'status': 'COMPLETED', 'startsAt': '2020-01-15T10:30:00.000Z', 'endsAt': '2020-01-15T16:30:00.000Z'}),
      ];

  @override
  Future<EventDashboard> eventDashboard(String orgId, String eventId) async {
    dashboardCalls++;
    if (dashboardError != null && (dashboardErrorTimes < 0 || dashboardCalls <= dashboardErrorTimes)) throw dashboardError!;
    return _dashboard();
  }

  EventDashboard _dashboard() => EventDashboard.fromJson({
        'totals': {'views': 120, 'orders': 9, 'ticketsSold': 13, 'capacity': 300, 'revenueMmk': 138000, 'discountMmk': 57000, 'checkedIn': 9, 'conversion': 7.5},
        'ticketTypes': [
          {'name': 'Standing', 'sold': 4, 'quota': 200, 'priceMmk': 0, if (standingOffered > 0) 'seats': {'available': 0, 'held': 0, 'guest': 0, 'sold': 0, 'comp': 0, 'offered': standingOffered}},
          {'name': 'VIP deck', 'sold': 3, 'quota': 20, 'priceMmk': 35000, 'seats': {'available': 11, 'held': 2, 'guest': 3, 'sold': 3, 'comp': 1, 'offered': offeredSeats}},
        ],
        'checkinsByGate': [],
        'daily': [],
      });

  @override
  Future<CrewStats> eventAttendance(String orgId, String eventId) async => CrewStats.fromJson({
        'registered': 13,
        'checkedIn': 9,
        'byTicketType': [],
        'byGate': [
          {'gate': 'Gate A', 'checkedIn': 5},
          {'gate': null, 'checkedIn': 4},
        ],
        'recent': [],
      });

  @override
  Future<List<RecentOrder>> recentOrders(String orgId, String eventId) async => [
        RecentOrder.fromJson({'id': 'r1', 'status': 'PAID', 'createdAt': '2026-11-20T04:00:00.000Z', 'totalMmk': 30000, 'quantity': 2, 'buyer': '0979•••123'}),
      ];

  @override
  Future<List<CrewCode>> crewCodes(String orgId, String eventId) async => codes.map(CrewCode.fromJson).toList();

  @override
  Future<CrewCode> createCrewCode(String orgId, String eventId, String label, {String? gate}) async {
    if (actionError != null) throw actionError!;
    final c = {'id': 'c${codes.length}', 'label': label, 'gate': gate, 'expiresAt': _future, 'devices': 0, 'active': true};
    codes.add(c);
    return CrewCode.fromJson({...c, 'code': 'K7QM-4XRT', 'redeemUri': 'event360crew://redeem?code=K7QM-4XRT'});
  }

  @override
  Future<void> revokeCrewCode(String orgId, String eventId, String codeId) async {
    calls.add('revoke:$codeId');
    if (actionError != null) throw actionError!;
    final i = codes.indexWhere((c) => c['id'] == codeId);
    codes[i] = {...codes[i], 'active': false, 'revokedAt': '2026-11-20T04:00:00.000Z'};
  }

  @override
  Future<Announcements> announcements(String orgId, String eventId) async => Announcements.fromJson({
        'items': sent.map((s) => {...s, 'id': 'a${sent.indexOf(s)}', 'recipients': 13, 'createdAt': '2026-11-20T04:00:00.000Z'}).toList(),
        'ticketHolders': 13,
        'remainingToday': 3 - sent.length,
      });

  @override
  Future<void> sendAnnouncement(String orgId, String eventId, {required String title, required String body, String? titleMy, String? bodyMy}) async =>
      actionError != null ? throw actionError! : sent.add({'title': title, 'body': body, 'titleMy': titleMy, 'bodyMy': bodyMy});

  @override
  Future<List<PromoCodeInfo>> promoCodes(String orgId, String eventId) async => promos.map(PromoCodeInfo.fromJson).toList();

  @override
  Future<void> createPromoCode(String orgId, String eventId, {required String code, required String kind, required int value, int? maxUses}) async {
    if (actionError != null) throw actionError!;
    if (promos.any((p) => p['code'] == code.toUpperCase())) throw ApiException(409, 'This code already exists for the event', reasonCode: 'PROMO_CODE_EXISTS');
    promos.add({'id': 'p${promos.length}', 'code': code.toUpperCase(), 'kind': kind, 'value': value, 'maxUses': maxUses, 'used': 0, 'isActive': true, 'orders': 0, 'discountGivenMmk': 0});
  }

  @override
  Future<void> setPromoActive(String orgId, String eventId, String promoId, bool active) async {
    if (actionError != null) throw actionError!;
    final i = promos.indexWhere((p) => p['id'] == promoId);
    promos[i] = {...promos[i], 'isActive': active};
  }

  @override
  Future<List<Attendee>> attendees(String orgId, String eventId) async {
    attendeesCalls++;
    if (attendeesError != null) throw attendeesError!;
    return attendeesList.map((r) => Attendee.fromJson(_asServerRow(r))).toList();
  }

  // ───── Conference guide groups (the server sends them, and takes the group filter, only with the guide on) ─────

  /// The status of the event e1 (the organizer's own endpoint and the list say the same).
  String eventStatus = 'PUBLISHED';
  bool guide = false;
  int detailCalls = 0;

  /// The event's groups, as the organizer endpoint lists them.
  List<Map<String, dynamic>> eventGroups = [];

  /// The event detail request fails with this while it is set.
  Object? detailError;

  /// The filtered list request fails with this while it is set.
  Object? groupListError;

  /// Set / reset requests fail with this; they wait for [groupsGate] when it is set.
  Object? groupsError;
  Completer<void>? groupsGate;

  /// Switches the guide on with two groups and a few labelled tickets: a1 Speakers (from its ticket type), a2 Press (by hand;
  /// its type says Speakers), a4 both, the others none.
  void useGuide() {
    guide = true;
    eventGroups = [
      {'id': 'g1', 'name': 'Speakers', 'nameMy': 'ဟောပြောသူများ', 'color': '#c0392b'},
      {'id': 'g2', 'name': 'Press', 'nameMy': null, 'color': null},
    ];
    void put(String id, List<String> ids, {bool byHand = false, List<String> type = const []}) {
      final i = attendeesList.indexWhere((a) => a['id'] == id);
      attendeesList[i] = {...attendeesList[i], 'groups': [for (final g in ids) eventGroups.firstWhere((x) => x['id'] == g)], 'groupsOverridden': byHand, 'typeGroups': type};
    }

    put('a1', ['g1'], type: ['g1']);
    put('a2', ['g2'], byHand: true, type: ['g1']);
    put('a3', []);
    put('a4', ['g1', 'g2'], type: ['g1', 'g2']);
    put('a5', []);
    put('a6', []);
  }

  Map<String, dynamic> _asServerRow(Map<String, dynamic> r) =>
      {for (final e in r.entries) if (guide || (e.key != 'groups' && e.key != 'groupsOverridden')) e.key: e.value}..remove('typeGroups');

  @override
  Future<OrgEventDetail> orgEventDetail(String orgId, String eventId) async {
    detailCalls++;
    if (detailError != null) throw detailError!;
    return OrgEventDetail.fromJson({
      'conferenceGuide': guide,
      if (guide) 'groups': eventGroups,
      'community': communityOn,
      'attendeeListMode': listMode,
      'needsLeads': needsLeadsOn,
      'companiesPublic': companiesPublicOn,
    });
  }

  // ───── Community moderation (the organizer's staff routes) ─────

  /// The event's community settings, as the organizer endpoint tells them.
  bool communityOn = false, needsLeadsOn = false, companiesPublicOn = false;
  String listMode = 'OPT_IN';

  static const _photoPathU1 = '/v1/organizations/o1/events/e1/community/attendees/u1/photo?v=v1';

  /// The attendee view in server order. u3 is removed (bare). Hidden people are never in it. u1 has a photo and contacts.
  late final List<Map<String, dynamic>> people = [
    {'userId': 'u1', 'name': 'Aye Aye Khin', 'company': 'Acme Labs', 'jobTitle': 'CTO', 'headline': 'Builds things', 'photoUrl': _photoPathU1, 'listedByDefault': false, 'state': 'LISTED', 'source': 'JOINED', 'visible': true, 'removedAt': null},
    {'userId': 'u2', 'name': 'Bo Bo', 'company': null, 'jobTitle': null, 'headline': null, 'photoUrl': null, 'listedByDefault': true, 'state': 'LISTED', 'source': 'DEFAULT', 'visible': true, 'removedAt': null},
    {'userId': 'u3', 'name': 'Cherry', 'company': null, 'jobTitle': null, 'headline': null, 'photoUrl': null, 'listedByDefault': false, 'state': 'REMOVED', 'source': 'JOINED', 'visible': false, 'removedAt': '2026-12-01T04:00:00.000Z'},
    {'userId': 'u4', 'name': 'Daw Mya', 'company': 'Mya Trading', 'jobTitle': 'Owner', 'headline': null, 'photoUrl': null, 'listedByDefault': false, 'state': 'LISTED', 'source': 'JOINED', 'visible': true, 'removedAt': null},
  ];

  /// What the one-person call adds: the contacts the person shows (and an account phone the server never sends).
  final contactsOf = <String, List<Map<String, dynamic>>>{
    'u1': [
      {'kind': 'EMAIL', 'value': 'aye@acme.test', 'label': 'Work'},
      {'kind': 'LINK', 'value': 'https://acme.test/aye', 'label': null},
    ],
  };

  /// A page of the attendee view (and of the posts) holds this many; [leadingEmptyPages] come first, empty, each with a cursor.
  int peoplePageSize = 2, postsPageSize = 2, leadingEmptyPages = 0;

  /// The staff calls fail with these while they are set; the list and person calls wait for their gate.
  Object? peopleError, postsError, personError, photoError, staffActionError;
  Completer<void>? peopleGate, postsGate, personGate, photoGate, staffActionGate;

  /// The posts in server order (reported first): p1 reported twice, p2 removed, p3 by a hidden author, p4 deleted by its author.
  late final List<Map<String, dynamic>> staffPostRows = [
    _post('p1', 'NEED', 'Looking for a sound engineer', {'userId': 'u1', 'name': 'Aye Aye Khin', 'company': 'Acme Labs', 'state': 'LISTED'}, reports: 2),
    _post('p2', 'OFFER', 'Free parking for speakers', {'userId': 'u2', 'name': 'Bo Bo', 'state': 'LISTED'}, removedAt: '2026-12-01T05:00:00.000Z'),
    _post('p3', 'NEED', 'Anyone selling a ticket?', {'userId': 'u5', 'name': 'Eh Eh', 'company': 'Leak Ltd', 'jobTitle': 'Spy', 'state': 'HIDDEN'}),
    _post('p4', 'OFFER', 'A spare desk', {'userId': 'u3', 'name': 'Cherry', 'state': 'REMOVED'}, byAuthor: true),
  ];

  static Map<String, dynamic> _post(String id, String kind, String body, Map<String, dynamic> author, {int reports = 0, String? removedAt, bool byAuthor = false}) => {
        'id': id,
        'kind': kind,
        'body': body,
        'createdAt': '2026-12-01T04:00:00.000Z',
        'author': {'userId': 'x', 'name': '', 'company': null, 'jobTitle': null, 'headline': null, 'photoUrl': null, 'listedByDefault': false, ...author},
        'removedAt': removedAt,
        'deletedByAuthor': byAuthor,
        'reports': {'count': reports, 'reasons': [for (var i = 0; i < reports; i++) 'a reason nobody should read']},
      };

  /// A real 1x1 picture.
  static final photoBytes = Uint8List.fromList(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));

  Never _noRow() => throw ApiException(404, 'Person not found');

  @override
  Future<CommunityPage<StaffPerson>> staffPeople(String orgId, String eventId, {String? q, String? cursor}) async {
    calls.add('people:q=${q ?? ''}:cursor=${cursor ?? ''}:org=$orgId');
    await peopleGate?.future;
    if (peopleError != null) throw peopleError!;
    final needle = q?.toLowerCase();
    final all = [
      for (final r in people)
        if (needle == null || needle.isEmpty || '${r['name']}'.toLowerCase().contains(needle) || (r['state'] == 'LISTED' && '${r['company']}'.toLowerCase().contains(needle))) r,
    ];
    int empties = 0, from = 0;
    if (cursor != null && cursor.startsWith('e')) empties = int.parse(cursor.substring(1));
    if (cursor != null && cursor.startsWith('o')) {
      empties = leadingEmptyPages;
      from = int.parse(cursor.substring(1));
    }
    if (cursor == null && leadingEmptyPages > 0) return CommunityPage(items: const [], nextCursor: 'e1');
    if (cursor != null && cursor.startsWith('e') && empties < leadingEmptyPages) return CommunityPage(items: const [], nextCursor: 'e${empties + 1}');
    final page = all.skip(from).take(peoplePageSize).toList();
    return CommunityPage(items: page.map(StaffPerson.fromJson).toList(), nextCursor: from + peoplePageSize < all.length ? 'o${from + peoplePageSize}' : null);
  }

  @override
  Future<StaffPerson> staffPerson(String orgId, String eventId, String userId) async {
    calls.add('person:$userId');
    await personGate?.future;
    if (personError != null) throw personError!;
    final i = people.indexWhere((r) => r['userId'] == userId);
    if (i < 0) _noRow();
    final r = people[i];
    return StaffPerson.fromJson({...r, if (r['state'] == 'LISTED') 'contacts': contactsOf[userId] ?? const []});
  }

  @override
  Future<Uint8List> staffPhoto(String path) async {
    calls.add('photo:$path');
    await photoGate?.future;
    if (photoError != null) throw photoError!;
    return photoBytes;
  }

  @override
  Future<StaffListing> staffRemovePerson(String orgId, String eventId, String userId) async {
    calls.add('remove:$userId');
    await staffActionGate?.future;
    if (staffActionError != null) throw staffActionError!;
    final i = people.indexWhere((r) => r['userId'] == userId);
    if (i < 0) _noRow();
    people[i] = {'userId': userId, 'name': people[i]['name'], 'company': null, 'jobTitle': null, 'headline': null, 'photoUrl': null, 'listedByDefault': false, 'state': 'REMOVED', 'source': people[i]['source'], 'visible': false, 'removedAt': '2026-12-02T04:00:00.000Z'};
    return StaffListing(userId: userId, state: 'REMOVED', source: people[i]['source'] as String);
  }

  @override
  Future<StaffListing> staffRestorePerson(String orgId, String eventId, String userId) async {
    calls.add('restore:$userId');
    await staffActionGate?.future;
    if (staffActionError != null) throw staffActionError!;
    final i = people.indexWhere((r) => r['userId'] == userId && r['state'] == 'REMOVED');
    if (i < 0) _noRow();
    final source = people[i]['source'] as String;
    people.removeAt(i); // restored people are hidden, so they are not in the attendee view
    return StaffListing(userId: userId, state: 'HIDDEN', source: source);
  }

  @override
  Future<CommunityPage<StaffPost>> staffPosts(String orgId, String eventId, {String? cursor}) async {
    calls.add('posts:cursor=${cursor ?? ''}');
    await postsGate?.future;
    if (postsError != null) throw postsError!;
    final from = cursor == null ? 0 : int.parse(cursor.substring(1));
    final page = staffPostRows.skip(from).take(postsPageSize).toList();
    return CommunityPage(items: page.map(StaffPost.fromJson).toList(), nextCursor: from + postsPageSize < staffPostRows.length ? 'o${from + postsPageSize}' : null);
  }

  @override
  Future<StaffPost> staffRemovePost(String orgId, String eventId, String postId) async {
    calls.add('removePost:$postId');
    await staffActionGate?.future;
    if (staffActionError != null) throw staffActionError!;
    final i = staffPostRows.indexWhere((r) => r['id'] == postId);
    if (i < 0) throw ApiException(404, 'Post not found');
    staffPostRows[i] = {...staffPostRows[i], 'removedAt': '2026-12-02T04:00:00.000Z'};
    return StaffPost.fromJson(staffPostRows[i]);
  }

  /// Adds the inbox notice "a post was reported" of the organization o2 (its link opens the Community tab on Posts).
  bool reportNotice = false;
  String reportLink = '/event/e1?org=o2&tab=community&view=posts';

  @override
  Future<List<Attendee>> attendeesInGroup(String orgId, String eventId, String groupId) async {
    calls.add('group:$groupId');
    if (groupListError != null) throw groupListError!;
    if (!guide) throw ApiException(409, 'The conference guide is switched off for this event');
    if (!eventGroups.any((g) => g['id'] == groupId)) throw ApiException(400, 'Unknown group');
    return [
      for (final r in attendeesList)
        if ((r['groups'] as List? ?? const []).any((g) => (g as Map)['id'] == groupId)) Attendee.fromJson(_asServerRow(r)),
    ];
  }

  Future<TicketGroups> _writeGroups(String ticketId, List<String> ids, bool byHand) async {
    await groupsGate?.future;
    if (groupsError != null) throw groupsError!;
    final i = attendeesList.indexWhere((a) => a['id'] == ticketId);
    final groups = [for (final g in eventGroups) if (ids.contains(g['id'])) g];
    attendeesList[i] = {...attendeesList[i], 'groups': groups, 'groupsOverridden': byHand};
    return TicketGroups.fromJson({'ticketId': ticketId, 'groups': groups, 'groupsOverridden': byHand});
  }

  @override
  Future<TicketGroups> setTicketGroups(String orgId, String eventId, String ticketId, List<String> groupIds) {
    calls.add('setGroups:$ticketId:${groupIds.join(',')}');
    if (groupIds.any((id) => !eventGroups.any((g) => g['id'] == id))) return Future.error(ApiException(400, 'Unknown group'));
    return _writeGroups(ticketId, groupIds, true);
  }

  @override
  Future<TicketGroups> resetTicketGroups(String orgId, String eventId, String ticketId) {
    calls.add('resetGroups:$ticketId');
    final type = (attendeesList.firstWhere((a) => a['id'] == ticketId)['typeGroups'] as List? ?? const []).cast<String>();
    return _writeGroups(ticketId, type, false);
  }

  final checkedInAt = DateTime.utc(2026, 11, 22, 10, 15);

  CrewTicket _crewTicket(Map<String, dynamic> row, {bool checkedIn = false}) => CrewTicket.fromJson({
        'id': row['id'],
        'code': 'CODE-${row['id']}',
        'status': row['status'],
        'holderName': (row['holder'] as Map?)?['displayName'] ?? row['guestName'] ?? '',
        'ticketType': {'name': 'Standing'},
        if (checkedIn) 'checkedIn': {'at': checkedInAt.toIso8601String(), 'gate': 'Gate A', 'by': 'Crew'},
      });

  @override
  Future<ScanOutcome> crewManualCheckin(String eventId, String ticketId, {String? gate, String? deviceId}) async {
    calls.add('checkin:$ticketId:$gate');
    await checkInGate?.future;
    if (failCheckIn) throw ApiException(null, 'No connection');
    if (crashCheckIn) throw StateError('boom');
    if (refuseWith != null) return ScanOutcome(result: refuseWith!);
    final i = attendeesList.indexWhere((a) => a['id'] == ticketId);
    final row = attendeesList[i];
    switch (row['status']) {
      case 'VALID':
        attendeesList[i] = {...row, 'status': 'CHECKED_IN'};
        return ScanOutcome(result: 'ACCEPTED', ticket: _crewTicket(attendeesList[i], checkedIn: true));
      case 'CHECKED_IN':
        return ScanOutcome(result: 'ALREADY_CHECKED_IN', ticket: _crewTicket(row, checkedIn: true));
      default:
        return ScanOutcome(result: row['status'] as String, ticket: _crewTicket(row));
    }
  }

  @override
  Future<CrewTicket> crewUndo(String eventId, String ticketId) async {
    calls.add('undo:$ticketId');
    if (actionError != null) throw actionError!;
    final i = attendeesList.indexWhere((a) => a['id'] == ticketId);
    attendeesList[i] = {...attendeesList[i], 'status': 'VALID'};
    return _crewTicket(attendeesList[i]);
  }

  void _setSeat(String key, String status, {String? label}) {
    final i = seatRows.indexWhere((r) => r['seatKey'] == key);
    seatRows[i] = {...seatRows[i], 'status': status, 'holdLabel': label};
  }

  void _seatsConflict() {
    final key = nextSeatsChanged;
    if (key == null) return;
    nextSeatsChanged = null;
    _setSeat(key, 'SOLD');
    throw SeatsChanged('Some seats are no longer available', [key]);
  }

  @override
  Future<OrgSeating> orgSeating(String orgId, String eventId) async {
    await seatingGate?.future;
    if (seatingError != null) throw seatingError!;
    if (failSeating) throw ApiException(null, 'No connection');
    int n(bool Function(Map<String, dynamic>) f) => seatRows.where(f).length;
    final comp = guestRows.where((g) => g['status'] == 'VALID').length;
    return OrgSeating.fromJson({
      'layout': hasMap ? seatLayoutJson() : null,
      'seats': hasMap ? seatRows : [],
      'colors': {'t1': '#2f6fed'},
      'counts': {
        't1': {
          'available': n((r) => r['status'] == 'AVAILABLE'),
          'held': 0,
          'offered': 0,
          'guest': n((r) => r['status'] == 'GUEST_HOLD'),
          'sold': n((r) => r['status'] == 'SOLD') - comp,
          'comp': comp,
        },
      },
    });
  }

  @override
  Future<List<GuestTicket>> guestTickets(String orgId, String eventId) async => guestRows.map(GuestTicket.fromJson).toList();

  @override
  Future<int> holdSeats(String orgId, String eventId, List<String> seats, String label) async {
    calls.add('hold:${seats.join(',')}:$label');
    await actionGate?.future;
    if (crashHold) throw StateError('boom');
    if (holdError != null) throw holdError!;
    _seatsConflict();
    for (final s in seats) {
      _setSeat(s, 'GUEST_HOLD', label: label);
    }
    return seats.length;
  }

  @override
  Future<int> releaseSeats(String orgId, String eventId, List<String> seats) async {
    calls.add('release:${seats.join(',')}');
    await actionGate?.future;
    if (crashRelease) throw StateError('boom');
    if (releaseError != null) throw releaseError!;
    _seatsConflict();
    for (final s in seats) {
      _setSeat(s, 'AVAILABLE');
    }
    return seats.length;
  }

  @override
  Future<int> issueGuestTickets(String orgId, String eventId, List<String> seats, {required String guestName, required String phone, String? label}) async {
    calls.add('issue:${seats.join(',')}:$guestName:$phone:${label ?? ''}');
    _seatsConflict();
    if (rejectPhone) throw ApiException(400, 'Invalid phone number');
    for (final s in seats) {
      _setSeat(s, 'SOLD');
      guestRows.add({..._guest('g${guestRows.length + 1}', guestName, s), 'label': label});
    }
    return seats.length;
  }

  @override
  Future<void> revokeGuestTicket(String orgId, String eventId, String ticketId, {bool wholeTable = false}) async {
    calls.add('revokeGuest:$ticketId');
    if (crashRevoke) throw StateError('boom');
    final i = guestRows.indexWhere((g) => g['id'] == ticketId);
    if (guestRows[i]['checkedIn'] == true) throw ApiException(409, 'Already checked in');
    guestRows[i] = {...guestRows[i], 'status': 'VOID'};
    _setSeat(guestRows[i]['seatKey'] as String, 'GUEST_HOLD', label: 'Sponsor');
  }

  // ───── Sales tab ─────

  /// The `/sales` payload; set `ticketTypes` to free types only for an event with no paid tickets.
  Map<String, dynamic> sales = {
    'ticketTypes': [
      {'id': 't2', 'name': 'VIP deck', 'priceMmk': 35000, 'basePriceMmk': 30000, 'nextPrice': {'priceMmk': 40000, 'startsAt': '2026-12-01T05:00:00.000Z'}, 'quota': 20, 'sold': 3, 'revenueMmk': 100000},
      {'id': 't3', 'name': 'Standing', 'priceMmk': 15000, 'basePriceMmk': 15000, 'nextPrice': null, 'quota': 200, 'sold': 40, 'revenueMmk': 600000},
      {'id': 't1', 'name': 'Free pass', 'priceMmk': 0, 'basePriceMmk': 0, 'nextPrice': null, 'quota': 50, 'sold': 5, 'revenueMmk': 0},
    ],
    'paidOrders': 43,
    'grossMmk': 700000,
    'commissionMmk': 35000,
    'netMmk': 665000,
    'refundedOrders': 2,
    'refundedMmk': 50000,
  };
  int salesCalls = 0;

  /// 75 orders, newest first: o001 has neither name nor phone, o002 has only a phone, o003 is flagged for review,
  /// o005 waits for payment, o010 is "Abc Person", o011 "Abby Person".
  late final List<Map<String, dynamic>> ordersData = [
    for (var i = 1; i <= 75; i++)
      {
        'id': 'o${i.toString().padLeft(3, '0')}',
        'number': 'E360-${i.toString().padLeft(4, '0')}',
        'status': i % 5 == 0 ? 'PENDING_PAYMENT' : i % 5 == 4 ? (i % 10 == 4 ? 'REFUNDED' : 'EXPIRED') : 'PAID',
        'needsReview': i == 3,
        'createdAt': DateTime.utc(2026, 11, 22, 10).subtract(Duration(minutes: i * 7)).toIso8601String(),
        'paidAt': i % 5 == 0 ? null : DateTime.utc(2026, 11, 22, 10).subtract(Duration(minutes: i * 7 - 1)).toIso8601String(),
        // o015's hold is still running; the others ran out yesterday
        'holdExpiresAt': i == 15 ? DateTime.now().toUtc().add(const Duration(minutes: 1)).toIso8601String() : i % 5 == 0 ? DateTime.utc(2026, 11, 22, 11, 30).toIso8601String() : null,
        'totalMmk': 10000 * (i % 7 + 1),
        'discountMmk': 0,
        'quantity': i % 3 + 1,
        'buyer': {
          'name': i == 1 || i == 2 ? null : i == 10 ? 'Abc Person' : i == 11 ? 'Abby Person' : i == 3 ? 'Flagged Buyer' : 'Buyer ${i.toString().padLeft(3, '0')}',
          'phone': i == 1 ? null : '0979•••${(100 + i)}',
        },
      },
  ];

  /// Every `eventOrders` request, as sent.
  final orderCalls = <({String? status, String? q, String? cursor, int limit})>[];

  /// A request for this `q` waits for its completer (a slow answer).
  final ordersGates = <String, Completer<void>>{};

  /// A request for this status waits for its completer (a slow answer to an earlier filter).
  final statusGates = <String, Completer<void>>{};

  /// The next `/sales` request fails (no connection).
  bool failSalesOnce = false;

  /// The next orders request fails (no connection).
  bool failOrdersOnce = false;

  /// Refund state shown in the order sheet.
  String refundStatus = 'PENDING';

  /// Payout summary per organization (null: the default). [failPayoutsOnce] makes the next request fail.
  Map<String, dynamic>? payoutData;
  bool failPayoutsOnce = false;
  final payoutCalls = <String>[];

  Map<String, dynamic> payoutsFor(String orgId) =>
      payoutData ??
      {
        'earnedMmk': orgId == 'o2' ? 777000 : 1500000,
        'paidOutMmk': orgId == 'o2' ? 0 : 900000,
        'owedMmk': orgId == 'o2' ? 777000 : 600000,
        'reconciled': true,
        'events': [
          {'eventId': 'pe1', 'title': orgId == 'o2' ? 'Mandalay Night Market' : 'Inya Lake Live', 'grossMmk': 1600000, 'discountMmk': 100000, 'commissionMmk': 80000, 'refundsMmk': 20000, 'netMmk': 1500000},
          {'eventId': 'pe2', 'title': 'Thingyan Gala', 'grossMmk': 50000, 'discountMmk': 0, 'commissionMmk': 2500, 'refundsMmk': 0, 'netMmk': 47500},
        ],
        'payouts': orgId == 'o2'
            ? []
            : [
                {'id': 'pp1', 'method': 'BANK', 'amountMmk': 500000, 'paidAt': '2026-11-10T04:00:00.000Z', 'reference': 'TRX-1001', 'note': 'First instalment', 'voidedAt': null, 'voidReason': null},
                {'id': 'pp2', 'method': 'KBZPAY', 'amountMmk': 400000, 'paidAt': '2026-11-15T04:00:00.000Z', 'reference': null, 'note': null, 'voidedAt': null, 'voidReason': null},
                {'id': 'pp3', 'method': 'CASH', 'amountMmk': 250000, 'paidAt': '2026-11-18T04:00:00.000Z', 'reference': null, 'note': null, 'voidedAt': '2026-11-19T04:00:00.000Z', 'voidReason': 'Paid twice by mistake'},
              ],
      };

  @override
  Future<PayoutSummary> payoutSummary(String orgId) async {
    payoutCalls.add(orgId);
    if (failPayoutsOnce) {
      failPayoutsOnce = false;
      throw ApiException(null, 'No connection');
    }
    return PayoutSummary.fromJson(payoutsFor(orgId));
  }

  @override
  Future<EventSales> eventSales(String orgId, String eventId) async {
    salesCalls++;
    if (failSalesOnce) {
      failSalesOnce = false;
      throw ApiException(null, 'No connection');
    }
    return EventSales.fromJson(sales);
  }

  @override
  Future<OrgOrderPage> eventOrders(String orgId, String eventId, {String? status, String? q, String? cursor, int limit = 30}) async {
    orderCalls.add((status: status, q: q, cursor: cursor, limit: limit));
    final gate = q == null ? null : ordersGates[q];
    if (gate != null) await gate.future;
    final statusGate = status == null ? null : statusGates[status];
    if (statusGate != null) await statusGate.future;
    if (failOrdersOnce) {
      failOrdersOnce = false;
      throw ApiException(null, 'No connection');
    }
    const groups = {
      'paid': ['PAID', 'CONFIRMED'],
      'refunded': ['REFUNDED'],
      'pending': ['PENDING_PAYMENT'],
      'incomplete': ['FAILED', 'EXPIRED', 'CANCELLED'],
    };
    final needle = q?.toLowerCase();
    final all = [
      for (final o in ordersData)
        if ((status == null || groups[status]!.contains(o['status'])) &&
            (needle == null || '${(o['buyer'] as Map)['name']} ${o['number']}'.toLowerCase().contains(needle)))
          o,
    ];
    final from = cursor == null ? 0 : int.parse(cursor);
    final page = all.skip(from).take(limit).toList();
    final next = from + limit < all.length ? '${from + limit}' : null;
    return OrgOrderPage.fromJson({'orders': page, 'nextCursor': next});
  }

  @override
  Future<OrgOrderDetail> eventOrder(String orgId, String eventId, String orderId) async {
    final row = ordersData.firstWhere((o) => o['id'] == orderId);
    return OrgOrderDetail.fromJson({
      ...row,
      'discountMmk': 5000,
      'subtotalMmk': (row['totalMmk'] as int) + 5000,
      'commissionMmk': 1500,
      'promoCode': 'EARLY20',
      'groupDiscountBp': null,
      'items': [
        {
          'name': 'VIP deck',
          'nameMy': null,
          'quantity': 2,
          'unitPriceMmk': 35000,
          'seats': [
            {'label': 'Stalls · Row 1 · Seat 4', 'labelMy': null},
            {'label': 'Stalls · Row 1 · Seat 5', 'labelMy': null},
          ],
        },
      ],
      'payments': [
        {'provider': 'KBZPAY', 'status': 'FAILED', 'createdAt': '2026-11-22T09:00:00.000Z'},
        {'provider': 'WAVEPAY', 'status': 'SUCCEEDED', 'createdAt': '2026-11-22T09:05:00.000Z'},
        {'provider': 'MOCK', 'status': 'INITIATED', 'createdAt': '2026-11-22T09:06:00.000Z'},
      ],
      'refunds': [
        {'status': refundStatus, 'amountMmk': row['totalMmk'], 'createdAt': '2026-11-22T12:00:00.000Z', 'completedAt': null},
      ],
      'tickets': {'total': 2, 'valid': 1, 'checkedIn': 1, 'void': 0},
    });
  }

  @override
  Future<Inbox> organizerNotifications() async => Inbox.fromJson({
        'items': [
          if (reportNotice)
            {'id': 'n3', 'kind': 'org_post_reported', 'title': 'A post was reported', 'titleMy': null, 'body': 'Someone reported a post in your event.', 'bodyMy': null, 'link': reportLink, 'eventId': 'e1', 'readAt': null, 'createdAt': '2026-11-20T05:00:00.000Z'},
          {'id': 'n1', 'kind': 'org_sold_out', 'title': 'Sold out 🎉', 'titleMy': null, 'body': 'All 20 VIP tickets are gone.', 'bodyMy': null, 'link': '/event/e1', 'eventId': 'e1', 'readAt': unread > 0 ? null : '2026-11-20T04:00:00.000Z', 'createdAt': '2026-11-20T04:00:00.000Z'},
          {'id': 'n2', 'kind': 'org_daily', 'title': 'Today’s sales', 'titleMy': null, 'body': '9 orders · 13 tickets', 'bodyMy': null, 'link': '/', 'eventId': null, 'readAt': unread > 1 ? null : '2026-11-20T04:00:00.000Z', 'createdAt': '2026-11-20T03:00:00.000Z'},
        ],
        'unread': unread,
      });

  @override
  Future<void> markOrganizerNotificationsRead([List<String> ids = const []]) async => unread = ids.isEmpty ? 0 : unread - ids.length;

  @override
  Future<void> registerDevice(String pushToken, String platform, {String appId = 'user_app'}) async => devices.add('$appId:$pushToken');

}

/// Taps a seat of the fixture map where it is drawn. When the map is zoomed out (large text leaves it little
/// room) the first tap zooms into the section, as for a user, and the seat is tapped again.
Future<void> tapSeat(WidgetTester t, String key) async {
  final seat = SeatLayout.fromJson(seatLayoutJson()).seatByKey(key)!;
  final map = find.byKey(const Key('seatMap'));
  for (var attempt = 0; attempt < 2; attempt++) {
    final tl = t.getTopLeft(map);
    final scale = (t.getBottomRight(map).dx - tl.dx) / 200;
    await t.tapAt(tl + seat.pos * scale);
    await t.pumpAndSettle();
    if (scale >= kSeatTapScale) return;
  }
}

Future<void> tapSeats(WidgetTester t, List<String> keys) async {
  for (final k in keys) {
    await tapSeat(t, k);
  }
}

/// Switches the Seats tab to its guest ticket list.
Future<void> openGuestTickets(WidgetTester t) async {
  await t.tap(find.byKey(const Key('seatsViewGuests')));
  await t.pumpAndSettle();
}

class FakePush implements PushClient {
  @override
  bool get supported => true;
  @override
  Future<String?> token() async => 'fcm-org-1';
  @override
  Stream<String> get onTokenRefresh => const Stream.empty();
  @override
  Stream<void> get onForeground => const Stream.empty();
  @override
  Stream<String> get onOpenLink => const Stream.empty();
  @override
  Future<String?> initialLink() async => null;
  @override
  Future<void> deleteToken() async {}
}

Future<FakeApi> pumpApp(WidgetTester tester, {bool signedIn = true, String role = 'ORG_OWNER', PushClient? push, String lang = 'en', Size size = const Size(1236, 2745), double dpr = 3, bool eventOpen = false, void Function(FakeApi)? configure}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'org_lang': lang});
  final sp = await SharedPreferences.getInstance();
  final store = MemoryTokenStore();
  if (signedIn) await store.save('a', 'r');
  final api = FakeApi(store)
    ..role = role
    ..eventOpen = eventOpen;
  configure?.call(api);
  await tester.pumpWidget(ProviderScope(retry: appRetry, overrides: [
    prefsProvider.overrideWithValue(sp),
    apiProvider.overrideWithValue(api),
    pushProvider.overrideWithValue(push ?? const NoPush()),
  ], child: const OrganizerApp()));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  testWidgets('sign in with the portal account; wrong password explained', (tester) async {
    await pumpApp(tester, signedIn: false);
    expect(find.text('Sign in with your organizer account'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('email')), 'owner@yl.test');
    await tester.enterText(find.byKey(const Key('password')), 'nope');
    await tester.tap(find.byKey(const Key('signIn')));
    await tester.pumpAndSettle();
    expect(find.text('Wrong email or password'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('password')), 'secret-123');
    await tester.tap(find.byKey(const Key('signIn')));
    await tester.pumpAndSettle();
    expect(find.text('Inya Lake Live o1'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Past'), findsOneWidget);
  });

  testWidgets('switch organization; event overview shows sales, check-ins and recent orders', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('orgPicker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mandalay Arts').last);
    await tester.pumpAndSettle();
    expect(find.text('Inya Lake Live o2'), findsOneWidget);
    await tester.tap(find.text('Inya Lake Live o2'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('sold'))).data, '13 / 300');
    expect(tester.widget<Text>(find.byKey(const Key('revenue'))).data, '138,000 MMK');
    expect(tester.widget<Text>(find.byKey(const Key('checkedIn'))).data, '9 / 13');
    expect(find.text('VIP deck'), findsOneWidget);
    expect(find.text('Gate A'), findsOneWidget);
    expect(find.text('No gate'), findsOneWidget);
    // Seat counts are tiles: label on top, the number below
    for (final (label, n) in [('Available', '11'), ('Held for guests', '3'), ('Guest tickets', '1')]) {
      final tile = find.ancestor(of: find.text(label), matching: find.byType(StatTile));
      expect(tile, findsOneWidget, reason: label);
      expect(find.descendant(of: tile, matching: find.text(n)), findsOneWidget, reason: label);
    }
    final offered = find.ancestor(of: find.text('Waitlist offers'), matching: find.byType(StatTile));
    expect(find.descendant(of: offered, matching: find.text('2')), findsOneWidget);
    // Waitlist card: only types with someone waiting or holding an offer
    final card = find.byKey(const Key('waitlistCard'), skipOffstage: false);
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('12 waiting · 2 with an offer', skipOffstage: false), skipOffstage: false), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Standing', skipOffstage: false), skipOffstage: false), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('VIP deck', skipOffstage: false), skipOffstage: false), findsNothing);
    await tester.drag(find.byKey(const Key('sold')), const Offset(0, -2000)); // scrollUntilVisible cannot find a row that is built but off screen
    await tester.pumpAndSettle();
    expect(find.text('2 tickets · 30,000 MMK'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // stop the refresh timer
  });

  group('waitlist card', () {
    Future<FakeApi> openOverview(WidgetTester tester, void Function(FakeApi) setup, {String lang = 'en'}) async {
      late FakeApi api;
      await pumpApp(tester, lang: lang, configure: (a) {
        api = a;
        setup(a);
      });
      await tester.tap(find.byKey(const Key('event-e1')));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('hidden when nobody is waiting, and no offered tile at zero', (tester) async {
      await openOverview(tester, (a) {
        a.waitlist = {'total': 0, 'ticketTypes': []};
        a.offeredSeats = 0;
      });
      expect(find.byKey(const Key('sold')), findsOneWidget);
      expect(find.byKey(const Key('waitlistCard')), findsNothing);
      expect(find.text('Waitlist offers'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a failing waitlist request hides the card, Overview still works', (tester) async {
      await openOverview(tester, (a) => a.failWaitlist = true);
      expect(find.byKey(const Key('sold')), findsOneWidget);
      expect(find.byKey(const Key('waitlistCard')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('offered seats are summed over ticket types', (tester) async {
      await openOverview(tester, (a) {
        a.offeredSeats = 2;
        a.standingOffered = 3;
      });
      final tile = find.ancestor(of: find.text('Waitlist offers'), matching: find.byType(StatTile));
      expect(find.descendant(of: tile, matching: find.text('5')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('pull to refresh fetches the waitlist again', (tester) async {
      final api = await openOverview(tester, (_) {});
      final before = api.waitlistCalls;
      expect(before, greaterThan(0));
      await tester.drag(find.byKey(const Key('sold')), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(api.waitlistCalls, greaterThan(before));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('card stays hidden when no type has anyone waiting or offered', (tester) async {
      await openOverview(tester, (a) => a.waitlist = {
            'total': 3,
            'ticketTypes': [
              {'id': 't1', 'name': 'Standing', 'waiting': 0, 'offered': 0},
            ],
          });
      expect(find.byKey(const Key('waitlistCard'), skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('type name follows the app language', (tester) async {
      await openOverview(tester, (_) {}, lang: 'my');
      expect(find.descendant(of: find.byKey(const Key('waitlistCard'), skipOffstage: false), matching: find.text('ရပ်ကြည့်', skipOffstage: false), skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('door: create a crew code (QR shown once) and revoke it', (tester) async {
    final api = await pumpApp(tester);
    await tester.tap(find.text('Inya Lake Live o1'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('tabDoor')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabDoor')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('codeLabel')), 'Volunteers');
    await tester.enterText(find.byKey(const Key('codeGate')), 'Gate A');
    await tester.tap(find.byKey(const Key('createCode')));
    await tester.pumpAndSettle();
    expect(find.text('Show this to your volunteers'), findsOneWidget);
    expect(find.text('K7QM-4XRT'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Volunteers · Gate A'), findsOneWidget);
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
    await tester.pumpAndSettle();
    expect(api.calls, ['revoke:c0']);
    expect(find.text('Revoked'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('announce to ticket holders after confirming', (tester) async {
    final api = await pumpApp(tester);
    await tester.tap(find.text('Inya Lake Live o1'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('tabAnnounce')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabAnnounce')));
    await tester.pumpAndSettle();
    expect(find.text('13 ticket holders · 3 left today'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('annTitle')), 'Gates open at 4');
    await tester.enterText(find.byKey(const Key('annBody')), 'Bring your QR code.');
    await tester.tap(find.byKey(const Key('sendAnnouncement')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmSend')));
    await tester.pumpAndSettle();
    expect(api.sent.single['title'], 'Gates open at 4');
    expect(find.text('13 ticket holders · 2 left today'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('promo codes: create, duplicate error, switch off', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Inya Lake Live o1'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('tabPromos')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabPromos')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('promoCode')), 'early20');
    await tester.enterText(find.byKey(const Key('promoValue')), '20');
    await tester.tap(find.byKey(const Key('createPromo')));
    await tester.pumpAndSettle();
    expect(find.text('EARLY20 · 20%'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('promoCode')), 'EARLY20');
    await tester.enterText(find.byKey(const Key('promoValue')), '10');
    await tester.tap(find.byKey(const Key('createPromo')));
    await tester.pumpAndSettle();
    expect(find.text('This code already exists for the event'), findsOneWidget);
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    expect(find.text('EARLY20 · 20% · Off'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('finance role: view only', (tester) async {
    await pumpApp(tester, role: 'ORG_FINANCE');
    await tester.tap(find.text('Inya Lake Live o1'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('tabDoor')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tabDoor')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('createCode')), findsNothing);
    expect(find.text("View only: your role can't change this."), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('recent order badge shows a localized status, never the raw API value', (tester) async {
    for (final (lang, label) in [('en', 'Paid'), ('my', 'ငွေပေးချေပြီး')]) {
      await pumpApp(tester, lang: lang);
      await tester.tap(find.byKey(const Key('orgPicker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mandalay Arts').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inya Lake Live o2'));
      await tester.pumpAndSettle();
      final badge = find.byWidgetPredicate((w) => w is E360Badge && w.label == label, skipOffstage: false);
      await tester.drag(find.byKey(const Key('sold')), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(badge, findsOneWidget, reason: lang);
      expect(find.byWidgetPredicate((w) => w is E360Badge && w.label == 'PAID', skipOffstage: false), findsNothing, reason: lang);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('inbox: unread badge, open the linked event, push registered as organizer app', (tester) async {
    final api = await pumpApp(tester, push: FakePush());
    expect(api.devices, ['organizer_app:fcm-org-1']);
    expect(find.descendant(of: find.byKey(const Key('inboxBell')), matching: find.text('2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('inboxBell')));
    await tester.pumpAndSettle();
    expect(find.text('Sold out 🎉'), findsOneWidget);
    await tester.tap(find.text('Sold out 🎉'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tabOverview')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('event list and overview have no overflow at 360 dp in EN and MY (tiles, seat counts, long amounts)', (tester) async {
    for (final lang in ['en', 'my']) {
      await pumpApp(tester, lang: lang, size: const Size(360, 780), dpr: 1);
      expect(find.byKey(const Key('event-e1')), findsOneWidget, reason: '$lang list');
      expect(tester.takeException(), isNull, reason: '$lang list');
      await tester.tap(find.byKey(const Key('event-e1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sold')), findsOneWidget, reason: '$lang overview');
      expect(find.byType(StatTile), findsNWidgets(10), reason: '$lang tiles: 4 totals + 5 seat counts + offered');
      expect(tester.takeException(), isNull, reason: '$lang overview');
      await tester.drag(find.byKey(const Key('sold')), const Offset(0, -3000)); // Scrollable.last is the horizontal tab bar, not the page
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('waitlistCard')), findsOneWidget, reason: '$lang waitlist card reached');
      expect(find.byType(E360Badge), findsWidgets, reason: '$lang recent order reached');
      expect(tester.takeException(), isNull, reason: '$lang overview scrolled');
      // Every other tab too
      for (final k in ['tabGuests', 'tabSeats', 'tabSales', 'tabDoor', 'tabAnnounce', 'tabPromos']) {
        await tester.ensureVisible(find.byKey(Key(k)));
        await tester.tap(find.byKey(Key(k)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$lang $k');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  // ───── Large-text sweep: every screen at 390x844, text scale 2.0, EN and MY ─────

  Future<void> scrollThrough(WidgetTester tester) async {
    final count = find.byType(Scrollable).evaluate().length;
    for (var i = 0; i < count; i++) {
      if (i >= find.byType(Scrollable).evaluate().length) break; // fields come and go while scrolling
      final f = find.byType(Scrollable).at(i);
      final horizontal = tester.state<ScrollableState>(f).axisDirection == AxisDirection.right;
      for (var k = 0; k < 10; k++) {
        await tester.drag(f, horizontal ? const Offset(-250, 0) : const Offset(0, -350), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// The vertical scrollable of the open tab (not the tab pager, not a text field's own).
  Finder pageScroll() => find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;

  Future<void> openEvent(WidgetTester t) async {
    await t.tap(find.byKey(const Key('event-e1')));
    await t.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester t, String key) async {
    await openEvent(t);
    await t.ensureVisible(find.byKey(Key(key)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  /// The Guests tab of an event with the conference guide on and two groups.
  Future<void> openGuestsWithGuide(WidgetTester t, [void Function(FakeApi)? setup]) async {
    final api = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi..useGuide();
    setup?.call(api);
    await openTab(t, 'tabGuests');
  }

  /// The Community tab of an event with the community on (listed by default, needs and leads on).
  Future<void> openCommunity(WidgetTester t, [void Function(FakeApi)? setup]) async {
    final api = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi
      ..communityOn = true
      ..needsLeadsOn = true
      ..listMode = 'DEFAULT_LISTED';
    setup?.call(api);
    await openTab(t, 'tabCommunity');
  }

  /// Scrolls the Community list to [key] and taps it.
  Future<void> tapCommunity(WidgetTester t, String key) async {
    await t.scrollUntilVisible(find.byKey(Key(key)), 150, scrollable: find.descendant(of: find.byKey(const Key('communityList')), matching: find.byType(Scrollable)).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  Future<void> openPersonSheet(WidgetTester t, [void Function(FakeApi)? setup]) async {
    await openCommunity(t, setup);
    await tapCommunity(t, 'communityRow-u1');
    expect(find.byKey(const Key('personSheet')), findsOneWidget);
  }

  Future<void> openOrders(WidgetTester t) async {
    await openTab(t, 'tabSales');
    await t.tap(find.byKey(const Key('salesViewOrders')));
    await t.pumpAndSettle();
  }

  Future<void> openPayouts(WidgetTester t, {bool expand = false}) async {
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('menuPayouts')));
    await t.pumpAndSettle();
    if (expand && find.byKey(const Key('payoutEvent-pe1')).evaluate().isNotEmpty) {
      await t.tap(find.byKey(const Key('payoutEvent-pe1')));
      await t.pumpAndSettle();
    }
  }

  Future<void> createCode(WidgetTester t) async {
    await openTab(t, 'tabDoor');
    await t.enterText(find.byKey(const Key('codeLabel')), 'Volunteers for the north side entrance');
    await t.enterText(find.byKey(const Key('codeGate')), 'Gate A');
    await t.scrollUntilVisible(find.byKey(const Key('createCode')), 200, scrollable: pageScroll());
    await t.tap(find.byKey(const Key('createCode')));
    await t.pumpAndSettle();
  }

  final sweepScreens = <String, ({bool signedIn, String role, Future<void> Function(WidgetTester)? then})>{
    'login': (signedIn: false, role: 'ORG_OWNER', then: null),
    'login, wrong password': (signedIn: false, role: 'ORG_OWNER', then: (t) async {
      await t.enterText(find.byKey(const Key('email')), 'owner@yl.test');
      await t.enterText(find.byKey(const Key('password')), 'nope');
      await t.tap(find.byKey(const Key('signIn')));
      await t.pumpAndSettle();
    }),
    'event list': (signedIn: true, role: 'ORG_OWNER', then: null),
    'organization picker': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await t.tap(find.byKey(const Key('orgPicker')));
      await t.pumpAndSettle();
    }),
    'event overview': (signedIn: true, role: 'ORG_OWNER', then: openEvent),
    'event overview, connection error with Retry': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      (ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi).dashboardError = ApiException(null, 'x');
      await openEvent(t);
    }),
    'event overview, no access (no Retry)': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      (ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi).dashboardError = ApiException(403, 'x');
      await openEvent(t);
    }),
    'event overview, gone (no Retry)': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      (ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi).dashboardError = ApiException(404, 'x');
      await openEvent(t);
    }),
    'login, session ended': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await (ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi).expireSession();
      await t.pumpAndSettle();
    }),
    'guests tab, earlier data after a failed refresh': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabGuests');
      final c = ProviderScope.containerOf(t.element(find.byType(OrganizerApp)));
      (c.read(apiProvider) as FakeApi).attendeesError = ApiException(null, 'x');
      c.invalidate(attendeesProvider((orgId: 'o1', eventId: 'e1')));
      await t.pumpAndSettle();
    }),
    'door tab': (signedIn: true, role: 'ORG_OWNER', then: (t) => openTab(t, 'tabDoor')),
    'door tab, view only': (signedIn: true, role: 'ORG_FINANCE', then: (t) => openTab(t, 'tabDoor')),
    'door tab, new code dialog': (signedIn: true, role: 'ORG_OWNER', then: createCode),
    'door tab, code list and revoke dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await createCode(t);
      await t.tap(find.byType(FilledButton).last); // Done
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byType(OutlinedButton).last, 200, scrollable: pageScroll());
      await t.tap(find.byType(OutlinedButton).last, warnIfMissed: false);
      await t.pumpAndSettle();
    }),
    'guests tab, list': (signedIn: true, role: 'ORG_OWNER', then: (t) => openTab(t, 'tabGuests')),
    'guests tab, sheet with Check in': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabGuests');
      await t.tap(find.byKey(const Key('guestRow-a1')));
      await t.pumpAndSettle();
    }),
    'guests tab, sheet with Undo': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabGuests');
      await t.enterText(find.byKey(const Key('guestSearch')), 'hnin');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('guestRow-a3')));
      await t.pumpAndSettle();
    }),
    'guests tab, search with no match': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabGuests');
      await t.enterText(find.byKey(const Key('guestSearch')), 'zzzz');
      await t.pumpAndSettle();
    }),
    'guests tab, groups on rows and the filter': (signedIn: true, role: 'ORG_OWNER', then: (t) => openGuestsWithGuide(t)),
    'guests tab, filtered to a group': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openGuestsWithGuide(t);
      await t.ensureVisible(find.byKey(const Key('groupFilter-g1'))); // the row of chips scrolls sideways
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('groupFilter-g1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('guestRow-a2')), findsNothing);
    }),
    'guests tab, sheet with groups, Change groups and Reset': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openGuestsWithGuide(t);
      await t.dragUntilVisible(find.byKey(const Key('guestRow-a2')), find.byType(ListView).first, const Offset(0, -100));
      await t.ensureVisible(find.byKey(const Key('guestRow-a2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('guestRow-a2')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('sheetGroups')), findsOneWidget);
    }),
    'guests tab, sheet with groups, view only': (signedIn: true, role: 'ORG_FINANCE', then: (t) async {
      await openGuestsWithGuide(t);
      await t.dragUntilVisible(find.byKey(const Key('guestRow-a2')), find.byType(ListView).first, const Offset(0, -100));
      await t.ensureVisible(find.byKey(const Key('guestRow-a2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('guestRow-a2')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('sheetGroups')), findsOneWidget);
    }),
    'guests tab, group picker': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openGuestsWithGuide(t);
      await t.tap(find.byKey(const Key('guestRow-a1')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('groupsChange'))); // at twice the text size the sheet scrolls
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('groupsChange')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('groupsSave')), findsOneWidget);
    }),
    'guests tab, group picker, refused': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openGuestsWithGuide(t, (a) => a.groupsError = ApiException(409, 'Cannot edit an event that is COMPLETED'));
      await t.tap(find.byKey(const Key('guestRow-a1')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('groupsChange'))); // at twice the text size the sheet scrolls
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('groupsChange')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('groupsSave')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('groupsSave'))); // at twice the text size the sheet scrolls
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('groupsSave')));
      await t.pumpAndSettle();
    }),
    'community tab, people': (signedIn: true, role: 'ORG_OWNER', then: (t) => openCommunity(t)),
    'community tab, people, removed row with Restore': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openCommunity(t);
      await tapCommunity(t, 'communityLoadMore');
      expect(find.byKey(const Key('communityRestore-u3')), findsOneWidget);
    }),
    'community tab, people, search with no match': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openCommunity(t);
      await t.enterText(find.byKey(const Key('communitySearch')), 'zzzz');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
    }),
    'community tab, people, load failed': (signedIn: true, role: 'ORG_OWNER', then: (t) => openCommunity(t, (a) => a.peopleError = ApiException(429, 'x'))),
    'community tab, posts': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openCommunity(t);
      await tapCommunity(t, 'communityViewPosts');
      expect(find.byKey(const Key('communityPost-p1')), findsOneWidget);
    }),
    'community tab, posts, removed and not listed': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openCommunity(t);
      await tapCommunity(t, 'communityViewPosts');
      await tapCommunity(t, 'communityPostsLoadMore');
      expect(find.byKey(const Key('communityPost-p3')), findsOneWidget);
    }),
    'community tab, post remove confirm dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openCommunity(t);
      await tapCommunity(t, 'communityViewPosts');
      await tapCommunity(t, 'communityPostRemove-p1');
      expect(find.byKey(const Key('communityPostRemoveConfirm')), findsOneWidget);
    }),
    'community tab, person sheet with contacts and Remove': (signedIn: true, role: 'ORG_OWNER', then: (t) => openPersonSheet(t)),
    'community tab, person sheet, remove confirm dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openPersonSheet(t);
      await t.ensureVisible(find.byKey(const Key('personRemove'))); // at twice the text size the sheet scrolls
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('personRemove')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('personRemoveConfirm')), findsOneWidget);
    }),
    'community tab, person sheet, daily limit (no Retry)': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openPersonSheet(t, (a) => a.personError = ApiException(429, 'x', reasonCode: 'VIEW_LIMIT'));
      expect(find.byKey(const Key('personError')), findsOneWidget);
    }),
    'community tab, person sheet, remove refused': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openPersonSheet(t, (a) => a.staffActionError = ApiException(429, 'x'));
      await t.ensureVisible(find.byKey(const Key('personRemove')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('personRemove')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('personRemoveConfirm')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('personActionError')), findsOneWidget);
    }),
    'event with a link to Community that is switched off': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      final c = ProviderScope.containerOf(t.element(find.byType(OrganizerApp)));
      unawaited(c.read(routerProvider).push('/event/e1?org=o1&tab=community&view=posts'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('tabCommunity')), findsNothing);
    }),
    'seats tab, map': (signedIn: true, role: 'ORG_OWNER', then: (t) => openTab(t, 'tabSeats')),
    'seats tab, view only': (signedIn: true, role: 'ORG_FINANCE', then: (t) => openTab(t, 'tabSeats')),
    'seats tab, guest list': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await openGuestTickets(t);
    }),
    'seats tab, free seats selected': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:3:1', 'A:3:2']);
    }),
    'seats tab, held seats selected with Issue and Release': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:2:4', 'A:1:5']);
    }),
    'seats tab, held seat without ticket type': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:2:5', 'A:1:5']);
    }),
    'seats tab, mixed selection': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:3:1', 'A:1:5']);
    }),
    'seats tab, hold sheet': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:3:1', 'A:3:2']);
      await t.tap(find.byKey(const Key('seatsHold')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('holdSubmit'))); // label missing
      await t.pumpAndSettle();
    }),
    'seats tab, issue sheet with errors': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:2:4', 'A:1:5']);
      await t.tap(find.byKey(const Key('seatsIssue')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('guestPhone')), '123');
      await t.tap(find.byKey(const Key('issueSubmit')));
      await t.pumpAndSettle();
    }),
    'seats tab, issue confirm dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:2:4', 'A:1:5']);
      await t.tap(find.byKey(const Key('seatsIssue')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('guestName')), 'Daw Aye Aye Khin');
      await t.enterText(find.byKey(const Key('guestPhone')), '09 123 456 789');
      await t.tap(find.byKey(const Key('issueSubmit')));
      await t.pumpAndSettle();
    }),
    'seats tab, release confirm dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await tapSeats(t, ['A:2:4', 'A:1:5']);
      await t.tap(find.byKey(const Key('seatsRelease')));
      await t.pumpAndSettle();
    }),
    'seats tab, revoke confirm dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabSeats');
      await openGuestTickets(t);
      await t.tap(find.byKey(const Key('guestRevoke-g1')));
      await t.pumpAndSettle();
    }),
    'sales tab, summary': (signedIn: true, role: 'ORG_OWNER', then: (t) => openTab(t, 'tabSales')),
    'sales tab, summary, view only (finance)': (signedIn: true, role: 'ORG_FINANCE', then: (t) => openTab(t, 'tabSales')),
    'sales tab, orders with a flagged order': (signedIn: true, role: 'ORG_OWNER', then: openOrders),
    'sales tab, orders, filter and search': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openOrders(t);
      await t.ensureVisible(find.byKey(const Key('orderFilter-pending')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('orderFilter-pending')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('orderSearch')), 'zzzz');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
    }),
    'sales tab, order sheet': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openOrders(t);
      await t.scrollUntilVisible(find.byKey(const Key('orderRow-o003')), 200, scrollable: find.descendant(of: find.byKey(const Key('orderList')), matching: find.byType(Scrollable)).first);
      await t.ensureVisible(find.byKey(const Key('orderRow-o003')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('orderRow-o003')));
      await t.pumpAndSettle();
    }),
    'sales tab, no paid tickets (summary)': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      final app = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi;
      app.sales = {...app.sales, 'ticketTypes': [], 'paidOrders': 0};
      await openTab(t, 'tabSales');
    }),
    'sales tab, no paid tickets (orders)': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      final app = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi;
      app.sales = {...app.sales, 'ticketTypes': [], 'paidOrders': 0};
      await openOrders(t);
    }),
    'payouts, full summary': (signedIn: true, role: 'ORG_OWNER', then: (t) => openPayouts(t, expand: true)),
    'payouts, empty': (signedIn: true, role: 'ORG_FINANCE', then: (t) async {
      final app = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi;
      app.payoutData = {'earnedMmk': 0, 'paidOutMmk': 0, 'owedMmk': 0, 'reconciled': true, 'events': [], 'payouts': []};
      await openPayouts(t);
    }),
    'payouts, negative owed and reconcile note': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      final app = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi;
      app.payoutData = {...app.payoutsFor('o1'), 'owedMmk': -120000, 'reconciled': false};
      await openPayouts(t, expand: true);
    }),
    'payouts, history with payments to Event 360': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      final app = ProviderScope.containerOf(t.element(find.byType(OrganizerApp))).read(apiProvider) as FakeApi;
      app.payoutData = {
        ...app.payoutsFor('o1'),
        'receivedMmk': 200000,
        'received': [
          {'id': 'rc2', 'receivedAt': '2026-11-20T04:00:00.000Z', 'amountMmk': 120000, 'reference': 'TRX-2002'},
          {'id': 'rc1', 'receivedAt': '2026-11-12T04:00:00.000Z', 'amountMmk': 80000, 'reference': 'TRX-2001'},
        ],
      };
      await openPayouts(t, expand: true);
    }),
    'announce tab': (signedIn: true, role: 'ORG_OWNER', then: (t) => openTab(t, 'tabAnnounce')),
    'announce tab, confirm dialog': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabAnnounce');
      await t.enterText(find.byKey(const Key('annTitle')), 'Gates open at 4');
      await t.enterText(find.byKey(const Key('annBody')), 'Bring your QR code.');
      await t.scrollUntilVisible(find.byKey(const Key('sendAnnouncement')), 200, scrollable: pageScroll());
      await t.tap(find.byKey(const Key('sendAnnouncement')));
      await t.pumpAndSettle();
    }),
    'announce tab, after sending': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabAnnounce');
      await t.enterText(find.byKey(const Key('annTitle')), 'Gates open at 4');
      await t.enterText(find.byKey(const Key('annBody')), 'Bring your QR code.');
      await t.scrollUntilVisible(find.byKey(const Key('sendAnnouncement')), 200, scrollable: pageScroll());
      await t.tap(find.byKey(const Key('sendAnnouncement')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('confirmSend')));
      await t.pumpAndSettle();
    }),
    'promos tab with a code and a duplicate error': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await openTab(t, 'tabPromos');
      for (var n = 0; n < 2; n++) {
        await t.enterText(find.byKey(const Key('promoCode')), 'EARLY20');
        await t.enterText(find.byKey(const Key('promoValue')), '20');
        await t.scrollUntilVisible(find.byKey(const Key('createPromo')), 200, scrollable: pageScroll());
        await t.tap(find.byKey(const Key('createPromo')));
        await t.pumpAndSettle();
      }
    }),
    'inbox': (signedIn: true, role: 'ORG_OWNER', then: (t) async {
      await t.tap(find.byKey(const Key('inboxBell')));
      await t.pumpAndSettle();
    }),
  };

  for (final lang in ['en', 'my']) {
    for (final entry in sweepScreens.entries) {
      testWidgets('large text: ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        void noErrors(String when) => expect(errors, isEmpty, reason: when);
        await pumpApp(tester, signedIn: entry.value.signedIn, role: entry.value.role, lang: lang, size: const Size(390 * 3, 844 * 3), eventOpen: true);
        final previous = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('file:///') && l.contains('/lib/')).take(6).join(' / '));
        try {
          await tester.pumpAndSettle();
          noErrors('opened');
          await entry.value.then?.call(tester);
          noErrors('after action');
          await scrollThrough(tester);
          noErrors('scrolled');
        } finally {
          FlutterError.onError = previous;
        }
        await tester.pumpWidget(const SizedBox()); // stop the refresh timer
      });
    }
  }
}
