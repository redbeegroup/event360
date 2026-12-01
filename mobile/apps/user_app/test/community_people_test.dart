import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:user_app/app/community_providers.dart';
import 'package:user_app/app/providers.dart';
import 'package:user_app/main.dart';
import 'package:user_app/screens/checkout_screen.dart';
import 'package:user_app/screens/event_guide_screen.dart';
import 'package:user_app/screens/my_profile_screen.dart';

import 'conference_guide_test.dart' show conferenceJson, cTicket;
import 'event_guide_test.dart' show GuideApi, Harness, base, eventJson, goldButtons, pumpGuide, reveal, seedPrefs, ticketJson;
import 'widget_test.dart' show FakeApi, openedUrls, phoneScreen;

// ───── Fixtures ─────

/// A 1x1 PNG (the "private photo").
final pngBytes = Uint8List.fromList(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));

Map<String, dynamic> person(String id, String name, {String? company, String? jobTitle, String? headline, String? photoUrl, List<Map<String, dynamic>>? contacts, bool byDefault = false}) => {
      'userId': id,
      'name': name,
      'company': company,
      'jobTitle': jobTitle,
      'headline': headline,
      'photoUrl': photoUrl,
      'listedByDefault': byDefault,
      'contacts': ?contacts,
    };

Map<String, dynamic> contact(String kind, String value, {String? label}) => {'kind': kind, 'value': value, 'label': label};

Map<String, dynamic> communityEvent(String id, {bool on = true, String mode = 'OPT_IN', Map<String, dynamic> extra = const {}}) => eventJson(id, starts: const Duration(days: 3), extra: {
      'community': on,
      if (on) ...{'attendeeListMode': mode, 'needsLeads': false, 'companiesPublic': false},
      ...extra,
    });

final aye = person('u-aye', 'Aye Chan', company: 'Lotus Tech', jobTitle: 'Engineer', headline: 'Building maps', photoUrl: '/v1/me/events/c1/attendees/u-aye/photo?v=1');
final bo = person('u-bo', 'Bo Bo');
final cho = person('u-cho', 'Cho Cho', company: 'Mandalay Foods', jobTitle: 'Buyer');

/// The fake API: the guide's [GuideApi] plus the community endpoints, with the calls counted.
class CommunityApi extends GuideApi {
  CommunityApi(super.tokensStore);

  String listing = 'NONE';
  String? source;
  String mode = 'OPT_IN';
  bool readable = true;
  List<Map<String, dynamic>> people = [aye, bo, cho];
  final persons = <String, Map<String, dynamic>>{};
  Map<String, dynamic> profile = {'displayName': 'Me Me', 'showCompany': false, 'showJobTitle': false, 'showHeadline': false, 'showPhoto': false, 'contacts': <Map<String, dynamic>>[], 'exists': true};
  List<Map<String, dynamic>> companies = [];
  int pageSize = 50;

  bool communityNetwork = false;
  int? communityStatus;
  bool peopleNetwork = false;
  int? personStatus;
  ApiException? listError;
  ApiException? saveError;
  ApiException? uploadError;

  int communityCalls = 0, peopleCalls = 0, personCalls = 0, photoCalls = 0, deletes = 0;
  final listed = <bool>[];
  final saved = <Map<String, dynamic>>[];
  final queries = <String?>[];
  final photoPaths = <String>[];
  final uploads = <String>[];

  Map<String, dynamic> stateJson() => {
        'listing': {'state': listing, 'source': listing == 'NONE' ? null : source},
        'canJoin': readable && listing != 'LISTED' && listing != 'REMOVED',
        'attendeeListMode': mode,
        'needsLeads': false,
        'companiesPublic': false,
        'readable': readable,
        'postingOpen': readable,
        'counts': {'people': people.length, 'needs': 0, 'offers': 0},
        'myOpenPosts': 0,
        'companies': companies,
      };

  ApiException get _off => ApiException(null, 'Network error');

  @override
  Future<CommunityState> community(String eventId) async {
    communityCalls++;
    if (offline || communityNetwork) throw _off;
    if (communityStatus != null) throw ApiException(communityStatus, 'refused');
    return CommunityState.fromJson(stateJson());
  }

  @override
  Future<CommunityState> setListed(String eventId, bool listedNow) async {
    listed.add(listedNow);
    if (listError != null) throw listError!;
    if (listedNow) {
      if (((profile['displayName'] as String?) ?? '').trim().isEmpty) throw ApiException(400, 'Add your name in My profile first', reasonCode: 'NAME_REQUIRED');
      if (listing == 'REMOVED') throw ApiException(403, 'removed', reasonCode: 'LISTING_REMOVED');
      listing = 'LISTED';
      source = 'JOINED';
    } else if (listing == 'LISTED') {
      listing = 'HIDDEN';
    }
    return CommunityState.fromJson(stateJson());
  }

  @override
  Future<CommunityPage<CommunityPerson>> communityPeople(String eventId, {String? q, String? cursor}) async {
    peopleCalls++;
    queries.add(q);
    if (offline || peopleNetwork) throw _off;
    final query = (q ?? '').toLowerCase();
    final all = [
      for (final p in people)
        if (query.isEmpty || (p['name'] as String).toLowerCase().contains(query) || ((p['company'] as String?) ?? '').toLowerCase().contains(query)) p,
    ];
    final start = cursor == null ? 0 : int.parse(cursor);
    final end = start + pageSize;
    return CommunityPage(items: all.skip(start).take(pageSize).map(CommunityPerson.fromJson).toList(), nextCursor: end < all.length ? '$end' : null);
  }

  @override
  Future<CommunityPerson> communityPerson(String eventId, String userId) async {
    personCalls++;
    if (offline) throw _off;
    if (personStatus != null) throw ApiException(personStatus, 'nope');
    final p = persons[userId] ?? people.where((x) => x['userId'] == userId).firstOrNull;
    if (p == null) throw ApiException(404, 'Not found');
    return CommunityPerson.fromJson(p);
  }

  @override
  Future<Uint8List> privatePhoto(String path) async {
    photoCalls++;
    photoPaths.add(path);
    return pngBytes;
  }

  @override
  Future<MyProfile> myProfile() async => MyProfile.fromJson(profile);

  @override
  Future<MyProfile> saveProfile(Map<String, dynamic> fields) async {
    saved.add(fields);
    if (saveError != null) throw saveError!;
    profile = {...profile, ...fields, 'exists': true};
    return MyProfile.fromJson(profile);
  }

  @override
  Future<void> deleteProfile() async {
    deletes++;
    profile = {'displayName': profile['displayName'], 'contacts': <Map<String, dynamic>>[], 'exists': false};
    listing = 'NONE';
  }

  @override
  Future<MyProfile> uploadProfilePhoto(List<int> bytes, String filename) async {
    uploads.add(filename);
    if (uploadError != null) throw uploadError!;
    profile = {...profile, 'photoUrl': '/v1/me/profile/photo?v=2'};
    return MyProfile.fromJson(profile);
  }

  @override
  Future<MyProfile> deleteProfilePhoto() async {
    profile = {...profile, 'photoUrl': null, 'showPhoto': false};
    return MyProfile.fromJson(profile);
  }
}

/// A guide-ready community event 'c1' with a usable ticket, signed in.
void Function(CommunityApi) communitySetup({String mode = 'OPT_IN', bool on = true, void Function(CommunityApi)? more}) => (a) {
      a.mode = mode;
      a.eventData['c1'] = communityEvent('c1', on: on, mode: mode);
      a.tickets = [ticketJson('tk-c1', 'c1')];
      more?.call(a);
    };

Future<(Harness, CommunityApi)> pumpCommunity(
  WidgetTester tester, {
  String lang = 'en',
  void Function(CommunityApi)? setup,
  String? route,
  Map<String, Object> prefs = const {},
  bool signedIn = true,
  Future<PickedPhoto?> Function()? picker,
}) async {
  late CommunityApi api;
  final h = await pumpGuide(
    tester,
    lang: lang,
    signedIn: signedIn,
    prefs: prefs,
    route: route,
    makeApi: (store) => api = CommunityApi(store),
    setup: (a) => setup?.call(a as CommunityApi),
    extraOverrides: picker == null ? null : (sp, now) => [profilePhotoPickerProvider.overrideWithValue(picker)],
  );
  return (h, api);
}

Finder key(String k) => find.byKey(Key(k));

String? textOf(WidgetTester tester, String k) => tester.widget<Text>(key(k)).data;

/// Scrolls the first scrollable until [f] is fully on screen.
Future<void> see(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

/// Types into a field and lets the debounce pass.
Future<void> typeSearch(WidgetTester tester, String q) async {
  await tester.enterText(key('attendeesSearch'), q);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

// ───── Notice tests run on the event page, which has its own fake ─────

/// The event page's fake: events 'e1' (free), 'e2' (paid) and 'seated' carry the community fields, and every order records whether
/// the notice was said to be shown.
class NoticeApi extends FakeApi {
  NoticeApi(super.store, {this.extra = const {}});
  final Map<String, dynamic> extra;
  final flags = <bool>[];

  @override
  Future<EventSummary> event(String idOrSlug) async {
    final j = idOrSlug == 'seated' ? FakeApi.seatedEventJson() : FakeApi.eventJson(idOrSlug, free: idOrSlug != 'e2');
    return EventSummary.fromJson({...j, ...extra});
  }

  @override
  Future<Order> createOrder(String eventId, Map<String, int> quantities,
      {required String idempotencyKey, String channel = 'APP', String? promoCode, List<String> seats = const [], String? waitlistEntryId, bool listNoticeShown = false}) {
    flags.add(listNoticeShown);
    return super.createOrder(eventId, quantities, idempotencyKey: idempotencyKey, channel: channel, promoCode: promoCode, seats: seats, waitlistEntryId: waitlistEntryId, listNoticeShown: listNoticeShown);
  }
}

const listedExtra = {'community': true, 'attendeeListMode': 'DEFAULT_LISTED', 'needsLeads': false, 'companiesPublic': false};
const optInExtra = {'community': true, 'attendeeListMode': 'OPT_IN', 'needsLeads': false, 'companiesPublic': false};
const offExtra = {'community': false};
const noticeText = 'This event lists attendees by name to other attendees. You can hide yourself at any time.';

Future<NoticeApi> pumpNotice(WidgetTester tester, Map<String, dynamic> extra, {String lang = 'en', bool signedIn = true, String route = '/event/e1'}) async {
  phoneScreen(tester);
  SharedPreferences.setMockInitialValues({'lang': lang});
  final sp = await SharedPreferences.getInstance();
  final store = MemoryTokenStore();
  if (signedIn) await store.save('a', 'r');
  final api = NoticeApi(store, extra: extra);
  api.methods = [PaymentMethod(code: 'MOCK', label: 'Mock pay (test)')];
  openedUrls.clear();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(sp),
      apiProvider.overrideWithValue(api),
      openPaymentUrlProvider.overrideWithValue((url) async => openedUrls.add(url)),
    ],
    child: const UserApp(),
  ));
  await tester.pumpAndSettle();
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(route);
  await tester.pumpAndSettle();
  return api;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  // ───── Switch off ─────

  group('switch off', () {
    testWidgets('a round-1 guide has no community key and asks nothing', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(on: false), route: '/event/c1/guide');
      expect(key('guideCommunity'), findsNothing);
      expect(key('guideSection-community'), findsNothing);
      expect(api.communityCalls, 0);
      expect(api.peopleCalls, 0);
      await h.finish();
    });

    testWidgets('a round-2 conference guide has no community key and asks nothing', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: (a) {
        a.eventData['conf'] = conferenceJson();
        a.tickets = [cTicket('tk-conf-1')];
      }, route: '/event/conf/guide');
      expect(key('guideSection-community'), findsNothing);
      expect(api.communityCalls, 0);
      await h.finish();
    });

    test('the section list is the same object with community off, and the block follows venue or Info', () {
      final off = EventSummary.fromJson(communityEvent('x', on: false));
      expect(identical(guideSectionsFor(off), guideSections), isTrue);
      final on = EventSummary.fromJson(communityEvent('x'));
      final ids = guideSectionsFor(on).map((s) => s.id).toList();
      expect(ids.indexOf('community'), ids.indexOf('venue') + 1);
      expect(ids, isNot(contains('conferenceInfo')));
      final conf = EventSummary.fromJson({...conferenceJson(), 'community': true, 'attendeeListMode': 'OPT_IN'});
      final cids = guideSectionsFor(conf).map((s) => s.id).toList();
      expect(cids.indexOf('conferenceInfo'), cids.indexOf('venue') + 1);
      expect(cids.indexOf('community'), cids.indexOf('conferenceInfo') + 1);
      expect(cids, contains('myProgramme'));
      final confOff = EventSummary.fromJson(conferenceJson());
      expect(guideSectionsFor(confOff).map((s) => s.id), isNot(contains('community')));
    });

    testWidgets('the attendee page of an event with community off goes back to the guide', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(on: false), route: '/event/c1/guide/attendees');
      expect(key('attendeesList'), findsNothing);
      expect(key('guideTickets'), findsOneWidget, reason: 'back on the guide');
      expect(api.peopleCalls, 0);
      expect(api.communityCalls, 0);
      await h.finish();
    });

    testWidgets('the event page, register sheet and checkout show no notice and send nothing', (tester) async {
      final api = await pumpNotice(tester, offExtra);
      expect(key('listedNotice'), findsNothing);
      await tester.tap(find.byKey(const Key('getTickets')).first);
      await tester.pumpAndSettle();
      expect(key('listedNotice'), findsNothing);
      await tester.tap(key('sheetSubmit'));
      await tester.pumpAndSettle();
      expect(api.flags, [false]);
      expect(key('listedNotice'), findsNothing);
    });
  });

  // ───── The Community block in the guide ─────

  group('the guide block', () {
    testWidgets('an opt-in event offers Join the list with the count, and no gold button', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide');
      await reveal(tester, key('guideCommunity'));
      expect(find.descendant(of: key('guideCommunity'), matching: find.text('Community')), findsOneWidget);
      expect(key('communityJoin'), findsOneWidget);
      expect(find.descendant(of: key('communityAttendeesEntry'), matching: find.text("Who's attending (3)")), findsOneWidget);
      expect(key('communityHide'), findsNothing);
      expect(goldButtons(tester), hasLength(1), reason: 'Show ticket only');
      expect(api.communityCalls, greaterThan(0));
      await h.finish();
    });

    testWidgets('the block sits after the venue and the entry opens the list', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide');
      await reveal(tester, key('communityAttendeesEntry'));
      expect(tester.getTopLeft(key('guideCommunity')).dy, greaterThan(tester.getTopLeft(key('guideVenue')).dy));
      await tester.tap(key('communityAttendeesEntry'));
      await tester.pumpAndSettle();
      expect(key('attendeesList'), findsOneWidget);
      expect(find.text('Aye Chan'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a listed-by-default event says "listed by name" with Hide me, and hiding is one tap', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(mode: 'DEFAULT_LISTED', more: (a) {
        a.listing = 'LISTED';
        a.source = 'DEFAULT';
      }), route: '/event/c1/guide');
      await reveal(tester, key('communityHide'));
      expect(textOf(tester, 'communityListedLine'), 'You are listed by name');
      await tester.tap(key('communityHide'));
      await tester.pumpAndSettle();
      expect(api.listed, [false]);
      expect(key('communityJoin'), findsOneWidget, reason: 'hidden: the invitation to join again');
      expect(key('communityHide'), findsNothing);
      await h.finish();
    });

    testWidgets('an opt-in person who joined sees "You are listed" and can hide', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.listing = 'LISTED';
        a.source = 'JOINED';
      }), route: '/event/c1/guide');
      await reveal(tester, key('communityHide'));
      expect(textOf(tester, 'communityListedLine'), 'You are listed');
      await tester.tap(key('communityHide'));
      await tester.pumpAndSettle();
      expect(api.listed, [false]);
      await h.finish();
    });

    testWidgets('a person the organizer removed sees a note and no join', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.listing = 'REMOVED'), route: '/event/c1/guide');
      await reveal(tester, key('guideCommunity'));
      expect(key('communityRemoved'), findsOneWidget);
      expect(key('communityJoin'), findsNothing);
      await tester.tap(key('communityAttendeesEntry'));
      await tester.pumpAndSettle();
      expect(key('communityJoin'), findsNothing, reason: 'nor on the list page');
      expect(key('communityRemoved'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a failed hide says so and keeps the state', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.listing = 'LISTED';
        a.source = 'JOINED';
        a.listError = ApiException(null, 'Network error');
      }), route: '/event/c1/guide');
      await reveal(tester, key('communityHide'));
      await tester.tap(key('communityHide'));
      await tester.pumpAndSettle();
      expect(key('communityError'), findsOneWidget);
      expect(key('communityHide'), findsOneWidget);
      expect(api.listed, [false]);
      await h.finish();
    });

    testWidgets('offline the block says "Connect to see this" and the lists are not asked for', (tester) async {
      final saved = communityEvent('c1');
      final (h, api) = await pumpCommunity(
        tester,
        prefs: seedPrefs(tickets: [ticketJson('tk-c1', 'c1')], saved: {'c1': (saved, const [], base)}),
        setup: (a) {
          a.offline = true;
          a.tickets = [ticketJson('tk-c1', 'c1')];
        },
        route: '/event/c1/guide',
      );
      await reveal(tester, key('guideCommunity'));
      expect(find.descendant(of: key('guideCommunity'), matching: find.text('Connect to see this')), findsOneWidget);
      expect(key('communityJoin'), findsNothing);
      expect(api.peopleCalls, 0);
      await h.finish();
    });

    testWidgets('refused (the ticket no longer counts for community) leaves the block out', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.communityStatus = 403), route: '/event/c1/guide');
      expect(key('guideSection-community'), findsNothing);
      await h.finish();
    });

    testWidgets('the background save keeps the companies and never the people', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.companies = [
          {'id': 'co1', 'name': 'Lotus Tech', 'nameMy': null, 'logoUrl': null, 'description': null, 'descriptionMy': null, 'website': null, 'label': 'Sponsor', 'labelMy': null, 'groupIds': <String>[]},
        ];
      }));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final saved = h.container.read(eventCacheProvider).read('c1');
      expect(saved, isNotNull, reason: 'the saver ran');
      expect(saved!.companies.map((c) => c.name), ['Lotus Tech']);
      final raw = h.prefs.getString('${EventCache.prefix}c1')!;
      expect(raw, isNot(contains('Aye Chan')));
      expect(raw, isNot(contains('listing')));
      expect(api.peopleCalls, 0);
      await h.finish();
    });

    testWidgets('the community state is never saved and companies are', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.companies = [
          {'id': 'co1', 'name': 'Lotus Tech', 'nameMy': null, 'logoUrl': null, 'description': null, 'descriptionMy': null, 'website': null, 'label': 'Sponsor', 'labelMy': null, 'groupIds': <String>[]},
        ];
      }), route: '/event/c1/guide');
      final raw = h.prefs.getString('${EventCache.prefix}c1');
      expect(raw, isNotNull);
      final j = jsonDecode(raw!) as Map<String, dynamic>;
      expect(j.keys.toSet(), {'savedAt', 'event', 'announcements', 'infoCards', 'companies'});
      expect((j['companies'] as List).single['name'], 'Lotus Tech');
      expect(raw, isNot(contains('listing')));
      expect(raw, isNot(contains('canJoin')));
      expect(raw, isNot(contains('Aye Chan')));
      await h.finish();
    });
  });

  // ───── Join sheet ─────

  group('the join sheet', () {
    Future<(Harness, CommunityApi)> open(WidgetTester tester, {void Function(CommunityApi)? more, String mode = 'OPT_IN', String lang = 'en'}) async {
      final r = await pumpCommunity(tester, lang: lang, setup: communitySetup(mode: mode, more: more), route: '/event/c1/guide');
      await reveal(tester, key('communityJoin'));
      await tester.tap(key('communityJoin'));
      await tester.pumpAndSettle();
      return r;
    }

    testWidgets('shows only the name by default and joins with one gold button', (tester) async {
      final (h, api) = await open(tester);
      expect(key('joinSheet'), findsOneWidget);
      expect(textOf(tester, 'joinShowsName'), 'Me Me');
      expect(key('joinShowsCompany'), findsNothing);
      expect(key('joinNameOnly'), findsOneWidget);
      final inSheet = goldButtons(tester).where((e) => find.ancestor(of: find.byWidget(e.widget), matching: key('joinSheet')).evaluate().isNotEmpty);
      expect(inSheet, hasLength(1));
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(api.listed, [true]);
      expect(key('joinSheet'), findsNothing);
      expect(key('communityHide'), findsOneWidget);
      expect(textOf(tester, 'communityListedLine'), 'You are listed');
      await h.finish();
    });

    testWidgets('shows exactly what the person ticked: shown details, not the hidden ones', (tester) async {
      final (h, _) = await open(tester, more: (a) {
        a.profile = {
          ...a.profile,
          'company': 'Lotus Tech',
          'showCompany': true,
          'jobTitle': 'Engineer',
          'showJobTitle': false,
          'headline': 'Building maps',
          'showHeadline': true,
          'contacts': [
            {'kind': 'EMAIL', 'value': 'me@example.com', 'label': null, 'show': true},
            {'kind': 'PHONE', 'value': '+95 9 111', 'label': 'Desk', 'show': false},
          ],
        };
      });
      expect(textOf(tester, 'joinShowsCompany'), 'Lotus Tech');
      expect(key('joinShowsJobTitle'), findsNothing);
      expect(textOf(tester, 'joinShowsHeadline'), 'Building maps');
      expect(textOf(tester, 'joinShowsContact-0'), 'Email: me@example.com');
      expect(key('joinShowsContact-1'), findsNothing);
      expect(find.textContaining('+95 9 111'), findsNothing);
      expect(key('joinNameOnly'), findsNothing);
      await h.finish();
    });

    testWidgets('a person with no name is asked for one first, which is saved to the profile', (tester) async {
      final (h, api) = await open(tester, more: (a) => a.profile = {...a.profile, 'displayName': null});
      expect(key('joinNameField'), findsOneWidget);
      expect(key('joinShowsName'), findsNothing);
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your name.'), findsOneWidget);
      expect(api.listed, isEmpty);
      await tester.enterText(key('joinNameField'), '0912 345 6789');
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(find.text('Use a name, not a phone number.'), findsOneWidget);
      expect(api.saved, isEmpty, reason: 'refused before anything is sent');
      expect(api.listed, isEmpty);
      await tester.enterText(key('joinNameField'), 'Ko Min');
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(api.saved, [
        {'displayName': 'Ko Min'},
      ]);
      expect(api.listed, [true]);
      expect(key('joinSheet'), findsNothing);
      await h.finish();
    });

    testWidgets('the server refusing the name is handled: the sheet says so and nothing is listed', (tester) async {
      final (h, api) = await open(tester, more: (a) {
        a.profile = {...a.profile, 'displayName': ''};
        a.saveError = ApiException(400, 'Name looks like a phone number');
      });
      await tester.enterText(key('joinNameField'), 'Ko Min');
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(find.text('Use a name, not a phone number.'), findsOneWidget);
      expect(api.listed, isEmpty);
      await h.finish();
    });

    testWidgets('NAME_REQUIRED from the server turns the sheet into the name step', (tester) async {
      final (h, api) = await open(tester, more: (a) => a.listError = ApiException(400, 'Add your name in My profile first', reasonCode: 'NAME_REQUIRED'));
      expect(key('joinNameField'), findsNothing, reason: 'the profile had a name');
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(api.listed, [true]);
      expect(key('joinNameField'), findsOneWidget);
      expect(find.text('Save name and join'), findsOneWidget);
      expect(key('joinError'), findsNothing, reason: 'not an error: a question');
      await h.finish();
    });

    testWidgets('removed while the sheet was open says so', (tester) async {
      final (h, _) = await open(tester, more: (a) => a.listError = ApiException(403, 'removed', reasonCode: 'LISTING_REMOVED'));
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'joinError'), 'The organizer removed you from this list.');
      await h.finish();
    });

    testWidgets('Edit my profile opens My profile', (tester) async {
      final (h, _) = await open(tester);
      await tester.tap(key('joinEditProfile'));
      await tester.pumpAndSettle();
      expect(key('myProfileList'), findsOneWidget);
      await h.finish();
    });

    testWidgets('joining a listed-by-default event after hiding makes the person joined again', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(mode: 'DEFAULT_LISTED', more: (a) => a.listing = 'HIDDEN'), route: '/event/c1/guide');
      await reveal(tester, key('communityJoin'));
      await tester.tap(key('communityJoin'));
      await tester.pumpAndSettle();
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(api.listed, [true]);
      expect(api.source, 'JOINED');
      await h.finish();
    });
  });

  // ───── Who's attending ─────

  group("who's attending", () {
    testWidgets('lists people with what they show, never their contacts, and no gold button', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendees');
      expect(find.text('Aye Chan'), findsOneWidget);
      expect(find.text('Engineer · Lotus Tech'), findsOneWidget);
      expect(find.text('Building maps'), findsOneWidget);
      expect(find.text('Bo Bo'), findsOneWidget);
      expect(key('communityJoin'), findsOneWidget, reason: 'the card at the top');
      expect(goldButtons(tester), isEmpty);
      expect(api.queries, [null]);
      await h.finish();
    });

    testWidgets('a join from the page lists me and the list refreshes', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendees');
      await tester.tap(key('communityJoin'));
      await tester.pumpAndSettle();
      expect(goldButtons(tester), hasLength(1), reason: 'the sheet');
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(api.listed, [true]);
      expect(key('communityHide'), findsOneWidget);
      expect(goldButtons(tester), isEmpty);
      expect(api.peopleCalls, greaterThan(1), reason: 'the list was fetched again');
      await h.finish();
    });

    testWidgets('search asks the server after a short pause and shows the matches', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendees');
      await tester.enterText(key('attendeesSearch'), 'mand');
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.queries, [null], reason: 'not yet');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(api.queries.last, 'mand');
      expect(find.text('Cho Cho'), findsOneWidget);
      expect(find.text('Aye Chan'), findsNothing);
      await typeSearch(tester, 'zzz');
      expect(find.text('No one matches "zzz".'), findsOneWidget);
      await tester.tap(key('attendeesSearchClear'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Aye Chan'), findsOneWidget);
      await h.finish();
    });

    testWidgets('an empty list says so', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.people = []), route: '/event/c1/guide/attendees');
      expect(find.text('No one is on the list yet.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a long list shows more on request', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.pageSize = 2;
      }), route: '/event/c1/guide/attendees');
      expect(find.text('Cho Cho'), findsNothing);
      await see(tester, key('attendeesMore'));
      await tester.tap(key('attendeesMore'));
      await tester.pumpAndSettle();
      await see(tester, find.text('Cho Cho'));
      expect(find.text('Cho Cho'), findsOneWidget);
      expect(key('attendeesMore'), findsNothing);
      expect(api.peopleCalls, 2);
      await h.finish();
    });

    testWidgets('offline says "Connect to see this" with a retry', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.peopleNetwork = true), route: '/event/c1/guide/attendees');
      expect(find.text('Connect to see this'), findsOneWidget);
      expect(find.text('Aye Chan'), findsNothing);
      api.peopleNetwork = false;
      await tester.tap(key('attendeesRetry'));
      await tester.pumpAndSettle();
      expect(find.text('Aye Chan'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a closed list offers no join', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.readable = false), route: '/event/c1/guide/attendees');
      expect(key('communityJoin'), findsNothing, reason: 'cannot join a closed list');
      await h.finish();
    });

    testWidgets('my own row opens My profile, not a person page', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.people = [person('u1', 'Me Me'), aye]), route: '/event/c1/guide/attendees');
      expect(find.text('Me Me · You'), findsOneWidget);
      await tester.tap(key('attendee-u1'));
      await tester.pumpAndSettle();
      expect(key('myProfileList'), findsOneWidget);
      expect(api.personCalls, 0);
      await h.finish();
    });

    testWidgets('from the saved copy the list is not shown: "Connect to see this"', (tester) async {
      final (h, api) = await pumpCommunity(
        tester,
        prefs: seedPrefs(tickets: [ticketJson('tk-c1', 'c1')], saved: {'c1': (communityEvent('c1'), const [], base)}),
        setup: (a) {
          a.offline = true;
          a.tickets = [ticketJson('tk-c1', 'c1')];
        },
        route: '/event/c1/guide/attendees',
      );
      expect(find.text('Connect to see this'), findsOneWidget);
      expect(key('attendeesList'), findsNothing);
      expect(api.peopleCalls, 0);
      await h.finish();
    });

    testWidgets('a signed-out visitor is sent to sign in', (tester) async {
      final (h, api) = await pumpCommunity(tester, signedIn: false, setup: communitySetup(), route: '/event/c1/guide/attendees');
      expect(find.byType(TextField), findsWidgets, reason: 'the sign-in page');
      expect(api.peopleCalls, 0);
      await h.finish();
    });

    testWidgets('a holder without a usable ticket for this event goes back to the event page', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.tickets = [ticketJson('tk-x', 'c1', status: 'REFUNDED')]), route: '/event/c1/guide/attendees');
      expect(key('attendeesList'), findsNothing);
      expect(api.peopleCalls, 0);
      await h.finish();
    });
  });

  // ───── Person page ─────

  group('a person page', () {
    testWidgets('shows what they chose to show, with contacts that open mail, the dialler and the browser', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.persons['u-aye'] = {
          ...aye,
          'contacts': [
            contact('EMAIL', 'aye@example.com'),
            contact('PHONE', '+95 9 7900 12345', label: 'Office'),
            contact('LINK', 'https://example.com/aye'),
            contact('LINK', 'javascript:alert(1)'),
          ],
        };
      }), route: '/event/c1/guide/attendee/u-aye');
      expect(textOf(tester, 'personName'), 'Aye Chan');
      expect(textOf(tester, 'personWork'), 'Engineer · Lotus Tech');
      expect(textOf(tester, 'personHeadline'), 'Building maps');
      expect(key('privatePhotoImage'), findsOneWidget);
      expect(find.byType(CachedNetworkImage), findsNothing, reason: 'photos are shown from memory only');
      expect(api.photoPaths, ['/v1/me/events/c1/attendees/u-aye/photo?v=1']);
      expect(find.text('Office'), findsOneWidget);
      await tester.tap(key('contact-0'));
      await tester.tap(key('contact-1'));
      await tester.tap(key('contact-2'));
      await tester.pumpAndSettle();
      expect(h.opened, [Uri.parse('mailto:aye@example.com'), Uri.parse('tel:+959790012345'), Uri.parse('https://example.com/aye')]);
      expect(key('contact-3'), findsNothing, reason: 'a link that is not http(s) is plain text and never opens');
      expect(find.text('javascript:alert(1)'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a person who showed nothing shows the name and says so', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendee/u-bo');
      expect(textOf(tester, 'personName'), 'Bo Bo');
      expect(textOf(tester, 'personEmpty'), 'Bo Bo has not added any details.');
      expect(key('personWork'), findsNothing);
      expect(find.text('Contact'), findsNothing);
      expect(goldButtons(tester), isEmpty);
      await h.finish();
    });

    testWidgets('someone no longer on the list is gone', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendee/u-nobody');
      expect(find.text('This person is no longer on the list.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a failed person page offers a retry', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.personStatus = 500), route: '/event/c1/guide/attendee/u-bo');
      expect(find.text('Connect to see this'), findsOneWidget);
      api.personStatus = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'personName'), 'Bo Bo');
      await h.finish();
    });

    testWidgets('opening a person from the list', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendees');
      await tester.tap(key('attendee-u-cho'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'personName'), 'Cho Cho');
      await h.finish();
    });
  });

  // ───── My profile ─────

  group('my profile', () {
    Future<(Harness, CommunityApi)> openProfile(WidgetTester tester, {void Function(CommunityApi)? more, String lang = 'en', Future<PickedPhoto?> Function()? picker}) =>
        pumpCommunity(tester, lang: lang, picker: picker, setup: communitySetup(more: more), route: '/profile/me');

    testWidgets('is reached from the account screen', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup());
      h.router.go('/profile');
      await tester.pumpAndSettle();
      await tester.tap(key('myProfileTile'));
      await tester.pumpAndSettle();
      expect(key('myProfileList'), findsOneWidget);
      expect(textOf(tester, 'profileIntro'), contains('Your phone number is never shown'));
      await h.finish();
    });

    testWidgets('every show tick starts unticked and a save sends them off', (tester) async {
      final (h, api) = await openProfile(tester);
      for (final k in ['showCompany', 'showJobTitle', 'showHeadline']) {
        await tester.scrollUntilVisible(key(k), 200, scrollable: find.byType(Scrollable).first);
        expect(tester.widget<CheckboxListTile>(key(k)).value, isFalse, reason: k);
      }
      await tester.enterText(key('profileCompanyField'), 'Lotus Tech');
      await see(tester, key('profileSave'));
      expect(goldButtons(tester), hasLength(1));
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      final sent = api.saved.single;
      expect(sent['displayName'], 'Me Me');
      expect(sent['company'], 'Lotus Tech');
      expect(sent['showCompany'], false);
      expect(sent['showJobTitle'], false);
      expect(sent['showHeadline'], false);
      expect(sent['showPhoto'], false);
      expect(sent.containsKey('phone'), isFalse);
      expect(find.text('Saved'), findsOneWidget);
      await h.finish();
    });

    testWidgets('ticking a detail and adding contacts saves them with their own ticks', (tester) async {
      final (h, api) = await openProfile(tester);
      Future<void> see0(String k) => see(tester, key(k));
      await tester.enterText(key('profileJobTitleField'), 'Engineer');
      await see0('showJobTitle');
      await tester.tap(key('showJobTitle'));
      await tester.pump();
      await see0('contactAdd');
      await tester.tap(key('contactAdd'));
      await tester.pump();
      await tester.enterText(key('contactValue-0'), 'me@example.com');
      await see0('contactShow-0');
      await tester.tap(key('contactShow-0'));
      await tester.pump();
      await see0('contactAdd');
      await tester.tap(key('contactAdd'));
      await tester.pump();
      await see0('contactKind-1');
      await tester.tap(key('contactKind-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Link').last);
      await tester.pumpAndSettle();
      await tester.enterText(key('contactValue-1'), 'https://example.com/me');
      await see0('profileSave');
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      final sent = api.saved.single;
      expect(sent['showJobTitle'], true);
      expect(sent['jobTitle'], 'Engineer');
      expect(sent['contacts'], [
        {'kind': 'EMAIL', 'value': 'me@example.com', 'label': null, 'show': true},
        {'kind': 'LINK', 'value': 'https://example.com/me', 'label': null, 'show': false},
      ]);
      await h.finish();
    });

    testWidgets('a contact that does not fit its kind is refused before anything is sent', (tester) async {
      final (h, api) = await openProfile(tester);
      await see(tester, key('contactAdd'));
      await tester.tap(key('contactAdd'));
      await tester.pump();
      await tester.enterText(key('contactValue-0'), 'not an email');
      await see(tester, key('profileSave'));
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      expect(find.text('Check this contact detail.'), findsOneWidget);
      expect(api.saved, isEmpty);
      await h.finish();
    });

    testWidgets('at most three contacts', (tester) async {
      final (h, _) = await openProfile(tester);
      for (var i = 0; i < 3; i++) {
        await see(tester, key('contactAdd'));
        await tester.tap(key('contactAdd'));
        await tester.pump();
      }
      await see(tester, key('profileSave'));
      expect(key('contactAdd'), findsNothing);
      await h.finish();
    });

    testWidgets('a phone-like name is refused on the screen and nothing is sent', (tester) async {
      final (h, api) = await openProfile(tester);
      await tester.enterText(key('profileNameField'), '+95 9 790 000 001');
      await see(tester, key('profileSave'));
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      expect(api.saved, isEmpty);
      await see(tester, key('profileNameField'));
      expect(find.text('Use a name, not a phone number.'), findsOneWidget);
      await tester.enterText(key('profileNameField'), '');
      await see(tester, key('profileSave'));
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      await see(tester, key('profileNameField'));
      expect(find.text('Enter your name.'), findsOneWidget);
      expect(api.saved, isEmpty);
      await h.finish();
    });

    testWidgets("the server's refusal of a name is shown too", (tester) async {
      final (h, api) = await openProfile(tester, more: (a) => a.saveError = ApiException(400, 'Name must not look like a phone number'));
      await tester.enterText(key('profileNameField'), 'Ko Min');
      await see(tester, key('profileSave'));
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      expect(api.saved, hasLength(1));
      await see(tester, key('profileNameField'));
      expect(find.text('Use a name, not a phone number.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('delete asks first', (tester) async {
      final (h, api) = await openProfile(tester);
      await see(tester, key('profileDelete'));
      await tester.tap(key('profileDelete'));
      await tester.pumpAndSettle();
      expect(key('profileDeleteDialog'), findsOneWidget);
      expect(goldButtons(tester).where((e) => find.ancestor(of: find.byWidget(e.widget), matching: key('profileDeleteDialog')).evaluate().isNotEmpty), isEmpty);
      await tester.tap(key('profileDeleteNo'));
      await tester.pumpAndSettle();
      expect(api.deletes, 0);
      await tester.tap(key('profileDelete'));
      await tester.pumpAndSettle();
      await tester.tap(key('profileDeleteYes'));
      await tester.pumpAndSettle();
      expect(api.deletes, 1);
      expect(find.text('Your profile was deleted.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a photo that is too large, or not JPEG, PNG or WebP, is refused with a clear message and kept out of the upload', (tester) async {
      final bytes = <Uint8List>[
        Uint8List(maxProfilePhotoBytes + 1)..setAll(0, [0xFF, 0xD8, 0xFF]),
        Uint8List.fromList(List.filled(50, 0x47)), // not an image
      ];
      var n = 0;
      final (h, api) = await openProfile(tester, picker: () async => PickedPhoto(bytes[n++]));
      await see(tester, key('profilePhotoChoose'));
      await tester.tap(key('profilePhotoChoose'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'profilePhotoError'), 'That photo is over 5 MB. Choose a smaller one.');
      await tester.tap(key('profilePhotoChoose'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'profilePhotoError'), 'Only JPEG, PNG or WebP photos can be used.');
      expect(api.uploads, isEmpty);
      await h.finish();
    });

    testWidgets('a good photo uploads under a name that carries its type, shows from memory, and can be removed', (tester) async {
      final (h, api) = await openProfile(tester, picker: () async => PickedPhoto(pngBytes));
      await see(tester, key('profilePhotoChoose'));
      await tester.tap(key('profilePhotoChoose'));
      await tester.pumpAndSettle();
      expect(api.uploads, ['profile.png']);
      expect(key('profilePhotoError'), findsNothing);
      expect(key('privatePhotoImage'), findsOneWidget);
      expect(api.photoPaths, ['/v1/me/profile/photo?v=2']);
      expect(find.byType(CachedNetworkImage), findsNothing);
      await see(tester, key('showPhoto'));
      expect(tester.widget<CheckboxListTile>(key('showPhoto')).value, isFalse);
      await tester.tap(key('profilePhotoRemove'));
      await tester.pumpAndSettle();
      expect(key('showPhoto'), findsNothing);
      await h.finish();
    });

    testWidgets('a server refusal of the upload says so', (tester) async {
      final (h, _) = await openProfile(tester, picker: () async => PickedPhoto(pngBytes), more: (a) => a.uploadError = ApiException(413, 'too big'));
      await see(tester, key('profilePhotoChoose'));
      await tester.tap(key('profilePhotoChoose'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'profilePhotoError'), 'That photo is over 5 MB. Choose a smaller one.');
      await h.finish();
    });

    testWidgets('cancelling the picker changes nothing', (tester) async {
      final (h, api) = await openProfile(tester, picker: () async => null);
      await see(tester, key('profilePhotoChoose'));
      await tester.tap(key('profilePhotoChoose'));
      await tester.pumpAndSettle();
      expect(api.uploads, isEmpty);
      expect(key('profilePhotoError'), findsNothing);
      await h.finish();
    });

    test('photo type is read from the bytes, not from a name', () {
      expect(profilePhotoFileName([0xFF, 0xD8, 0xFF, 0xE0]), 'profile.jpg');
      expect(profilePhotoFileName(pngBytes), 'profile.png');
      expect(profilePhotoFileName([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]), 'profile.webp');
      expect(profilePhotoFileName([...'GIF89a'.codeUnits, 0, 0, 0, 0, 0, 0]), isNull);
      expect(profilePhotoFileName([]), isNull);
    });

    testWidgets('lists where I am listed with Hide me', (tester) async {
      final (h, api) = await openProfile(tester, more: (a) {
        a.listing = 'LISTED';
        a.source = 'DEFAULT';
      });
      await tester.scrollUntilVisible(key('profileHide-c1'), 200, scrollable: find.byType(Scrollable).first);
      expect(textOf(tester, 'profileListed-c1'), 'You are listed by name');
      await tester.tap(key('profileHide-c1'));
      await tester.pumpAndSettle();
      expect(api.listed, [false]);
      expect(key('profileHide-c1'), findsNothing);
      await h.finish();
    });

    testWidgets('signed out it goes to sign in', (tester) async {
      final (h, _) = await pumpCommunity(tester, signedIn: false, setup: communitySetup(), route: '/profile/me');
      expect(key('myProfileList'), findsNothing);
      await h.finish();
    });
  });

  // ───── The notice ─────

  group('the listed-by-default notice', () {
    testWidgets('is on the event page, in the register sheet, and is told as shown only then', (tester) async {
      final api = await pumpNotice(tester, listedExtra);
      expect(key('listedNotice'), findsOneWidget);
      expect(find.text(noticeText), findsOneWidget);
      await tester.tap(find.byKey(const Key('getTickets')).first);
      await tester.pumpAndSettle();
      expect(find.text(noticeText), findsNWidgets(2), reason: 'the page and the sheet');
      final inSheet = goldButtons(tester).where((e) => (e.widget as ButtonStyleButton).key == const Key('sheetSubmit'));
      expect(inSheet, hasLength(1));
      await tester.tap(key('sheetSubmit'));
      await tester.pumpAndSettle();
      expect(api.flags, [true]);
      expect(find.text(noticeText), findsNWidgets(2), reason: 'and in the confirmation (the page behind and the sheet)');
      expect(key('listedNotice'), findsNWidgets(2));
    });

    testWidgets('an opt-in event has no notice and sends false', (tester) async {
      final api = await pumpNotice(tester, optInExtra);
      expect(key('listedNotice'), findsNothing);
      await tester.tap(find.byKey(const Key('getTickets')).first);
      await tester.pumpAndSettle();
      expect(key('listedNotice'), findsNothing);
      await tester.tap(key('sheetSubmit'));
      await tester.pumpAndSettle();
      expect(api.flags, [false]);
      expect(key('listedNotice'), findsNothing);
    });

    testWidgets('a stale listed-by-default mode with community off shows nothing and sends false', (tester) async {
      final api = await pumpNotice(tester, {'community': false, 'attendeeListMode': 'DEFAULT_LISTED'});
      expect(key('listedNotice'), findsNothing);
      await tester.tap(find.byKey(const Key('getTickets')).first);
      await tester.pumpAndSettle();
      await tester.tap(key('sheetSubmit'));
      await tester.pumpAndSettle();
      expect(api.flags, [false]);
    });

    testWidgets('in Myanmar it is the Myanmar line', (tester) async {
      await pumpNotice(tester, listedExtra, lang: 'my');
      expect(find.text('ဤပွဲတွင် တက်ရောက်သူများ၏ အမည်ကို အခြားတက်ရောက်သူများအား ပြသပါသည်။ မိမိကိုယ်ကို အချိန်မရွေး ဖျောက်ထားနိုင်ပါသည်။'), findsOneWidget);
    });

    testWidgets('a paid order shows it at checkout and in the paid confirmation', (tester) async {
      final api = await pumpNotice(tester, listedExtra, route: '/event/e2');
      await tester.tap(find.byKey(const Key('getTickets')).first);
      await tester.pumpAndSettle();
      await tester.tap(key('sheetSubmit'));
      await tester.pumpAndSettle();
      expect(api.flags, [true]);
      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(key('listedNotice'), findsOneWidget);
      // paid
      api.orders['ord-1'] = {...api.orders['ord-1']!, 'status': 'PAID'};
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(key('paid'), findsOneWidget);
      expect(find.text(noticeText), findsOneWidget);
    });

    testWidgets('checkout of an event that does not list by default has no notice', (tester) async {
      final api = await pumpNotice(tester, optInExtra, route: '/event/e2');
      await tester.tap(find.byKey(const Key('getTickets')).first);
      await tester.pumpAndSettle();
      await tester.tap(key('sheetSubmit'));
      await tester.pumpAndSettle();
      expect(api.flags, [false]);
      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(key('listedNotice'), findsNothing);
    });

    Future<void> seatThenContinue(WidgetTester tester) async {
      await tester.tap(key('chooseSeats'));
      await tester.pumpAndSettle();
    }

    testWidgets('the seat picker shows it above Continue and sends true', (tester) async {
      final api = await pumpNotice(tester, listedExtra, route: '/event/seated');
      await seatThenContinue(tester);
      expect(key('listedNotice'), findsOneWidget);
      expect(tester.getTopLeft(key('listedNotice')).dy, lessThan(tester.getTopLeft(key('seatContinue')).dy));
      await tester.tap(key('bestAvailable'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bestFind')));
      await tester.pumpAndSettle();
      await tester.tap(key('seatContinue'));
      await tester.pumpAndSettle();
      expect(api.flags, [true]);
    });

    testWidgets('the seat picker of an opt-in event has no notice and sends false', (tester) async {
      final api = await pumpNotice(tester, optInExtra, route: '/event/seated');
      await seatThenContinue(tester);
      expect(key('listedNotice'), findsNothing);
      await tester.tap(key('bestAvailable'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bestFind')));
      await tester.pumpAndSettle();
      await tester.tap(key('seatContinue'));
      await tester.pumpAndSettle();
      expect(api.flags, [false]);
    });
  });

  // ───── Nothing of people stays behind ─────

  group('sign-out', () {
    testWidgets('sign-out leaves no person, post or photo', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.persons['u-aye'] = {...aye, 'contacts': [contact('EMAIL', 'aye@example.com')]};
      }), route: '/event/c1/guide/attendees');
      expect(find.text('Aye Chan'), findsOneWidget);
      await tester.tap(key('attendee-u-aye'));
      await tester.pumpAndSettle();
      expect(find.text('aye@example.com'), findsOneWidget);
      final c = h.container;
      expect(c.read(privatePhotoProvider), isNotEmpty);
      // What the phone holds on disk: no person, no contact, no photo.
      String disk() => h.prefs.getKeys().map((k) => '$k=${h.prefs.get(k)}').join('\n');
      for (final secret in ['Aye Chan', 'aye@example.com', 'u-aye', 'Lotus Tech', 'Building maps', 'photo?v=1']) {
        expect(disk(), isNot(contains(secret)), reason: 'on disk while signed in: $secret');
      }
      await c.read(sessionProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(c.read(privatePhotoProvider), isEmpty, reason: 'photos are forgotten');
      expect(c.exists(peopleProvider((eventId: 'c1', q: ''))), isFalse, reason: 'the list is forgotten');
      expect(c.exists(personProvider((eventId: 'c1', userId: 'u-aye'))), isFalse, reason: 'the person page is forgotten');
      expect(find.text('Aye Chan'), findsNothing);
      expect(find.text('aye@example.com'), findsNothing);
      for (final secret in ['Aye Chan', 'aye@example.com', 'u-aye', 'Lotus Tech', 'Building maps', 'photo?v=1']) {
        expect(disk(), isNot(contains(secret)), reason: 'on disk after sign-out: $secret');
      }
      expect(api.photoCalls, greaterThan(0));
      await h.finish();
    });

    testWidgets('a different person signing in finds no photo of the previous one', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(), route: '/event/c1/guide/attendees');
      final c = h.container;
      expect(c.read(privatePhotoProvider), isNotEmpty);
      api.meId = 'u2';
      await c.read(sessionProvider.notifier).signedIn(userId: 'u2');
      await tester.pump();
      await tester.pump();
      expect(c.read(privatePhotoProvider).keys.where((k) => k.contains('u-aye')), isEmpty);
      await h.finish();
    });

    test('a photo arriving after the user left is thrown away', () async {
      final store = MemoryTokenStore();
      await store.save('a', 'r');
      SharedPreferences.setMockInitialValues({});
      final sp = await SharedPreferences.getInstance();
      final api = CommunityApi(store);
      final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(sp), apiProvider.overrideWithValue(api)]);
      addTearDown(c.dispose);
      await c.read(sessionProvider.future);
      final cache = c.read(privatePhotoProvider.notifier);
      final pending = cache.load('/v1/me/events/c1/attendees/u-aye/photo?v=1');
      cache.clear(); // the user left while it was on its way
      await pending;
      expect(c.read(privatePhotoProvider), isEmpty);
    });
  });

  // ───── Large-text sweep: 390x844, text scale 2.0, EN and MY ─────

  Future<void> scrollThrough(WidgetTester tester) async {
    final count = find.byType(Scrollable).evaluate().length;
    for (var i = 0; i < count; i++) {
      if (i >= find.byType(Scrollable).evaluate().length) break;
      final f = find.byType(Scrollable).at(i);
      final horizontal = tester.state<ScrollableState>(f).axisDirection == AxisDirection.right;
      for (var k = 0; k < 8; k++) {
        await tester.drag(f, horizontal ? const Offset(-250, 0) : const Offset(0, -350), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  final longProfile = {
    'displayName': 'Daw Khin Thida Aung Myint Soe',
    'company': 'Golden Valley Agricultural Machinery and Trading Company Limited',
    'showCompany': true,
    'jobTitle': 'Deputy Director of International Partnerships and Supply',
    'showJobTitle': true,
    'headline': 'I help growers and buyers meet before the harvest season starts, every single year.',
    'showHeadline': true,
    'photoUrl': '/v1/me/profile/photo?v=1',
    'showPhoto': true,
    'contacts': [
      {'kind': 'EMAIL', 'value': 'khin.thida.aung.myint@goldenvalley-trading.example.com', 'label': 'Work email address for trade enquiries', 'show': true},
      {'kind': 'PHONE', 'value': '+95 9 7900 12345', 'label': null, 'show': false},
    ],
    'exists': true,
  };
  final longPerson = {
    ...person('u-long', 'Daw Khin Thida Aung Myint Soe', company: 'Golden Valley Agricultural Machinery and Trading Company Limited', jobTitle: 'Deputy Director of International Partnerships and Supply', headline: 'I help growers and buyers meet before the harvest season starts, every single year.', photoUrl: '/v1/me/events/c1/attendees/u-long/photo?v=1'),
    'contacts': [
      contact('EMAIL', 'khin.thida.aung.myint@goldenvalley-trading.example.com', label: 'Work email address for trade enquiries'),
      contact('PHONE', '+95 9 7900 12345', label: 'Office'),
      contact('LINK', 'https://goldenvalley-trading.example.com/about/our-people/khin-thida'),
    ],
  };

  final sweep = <String, ({String route, Future<void> Function(WidgetTester)? then, String mode})>{
    'my profile': (route: '/profile/me', then: null, mode: 'OPT_IN'),
    'my profile, photo error': (route: '/profile/me', then: null, mode: 'OPT_IN'),
    'guide community block': (route: '/event/c1/guide', then: (t) => reveal(t, key('guideCommunity')), mode: 'OPT_IN'),
    'guide community block, listed by default': (route: '/event/c1/guide', then: (t) => reveal(t, key('guideCommunity')), mode: 'DEFAULT_LISTED'),
    'join sheet': (
      route: '/event/c1/guide',
      then: (t) async {
        await reveal(t, key('communityJoin'));
        await t.tap(key('communityJoin'));
        await t.pumpAndSettle();
      },
      mode: 'OPT_IN',
    ),
    'attendee list': (route: '/event/c1/guide/attendees', then: null, mode: 'OPT_IN'),
    'attendee list, no match': (
      route: '/event/c1/guide/attendees',
      then: (t) => typeSearch(t, 'zzz'),
      mode: 'OPT_IN',
    ),
    'person page': (route: '/event/c1/guide/attendee/u-long', then: null, mode: 'OPT_IN'),
  };

  for (final lang in ['en', 'my']) {
    for (final entry in sweep.entries) {
      testWidgets('large text: ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = entry.value;
        final errors = <String>[];
        final (h, _) = await pumpCommunity(
          tester,
          lang: lang,
          setup: communitySetup(mode: c.mode, more: (a) {
            a.profile = longProfile;
            a.people = [longPerson, aye, bo];
            a.persons['u-long'] = longPerson;
            if (c.mode == 'DEFAULT_LISTED') {
              a.listing = 'LISTED';
              a.source = 'DEFAULT';
            }
          }),
          picker: entry.key == 'my profile, photo error' ? (() async => PickedPhoto(Uint8List(maxProfilePhotoBytes + 1)..setAll(0, [0xFF, 0xD8, 0xFF]))) : null,
        );
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        final previous = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('/lib/') || l.contains('package:user_app')).take(6).join(' / '));
        try {
          await h.go(c.route);
          await tester.pump(const Duration(milliseconds: 600));
          expect(errors, isEmpty, reason: 'opened');
          if (entry.key == 'my profile, photo error') {
            await see(tester, key('profilePhotoChoose'));
            await tester.tap(key('profilePhotoChoose'));
            await tester.pumpAndSettle();
            expect(key('profilePhotoError'), findsOneWidget);
          }
          if (c.then != null) {
            await c.then!(tester);
            expect(errors, isEmpty, reason: 'after action');
          }
          await scrollThrough(tester);
          expect(errors, isEmpty, reason: 'scrolled');
        } finally {
          FlutterError.onError = previous;
        }
        await h.finish();
      });
    }

    testWidgets('large text: the notice in the register sheet and on the event page has no overflow at 390x844, scale 2.0, $lang', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('/lib/') || l.contains('package:user_app')).take(6).join(' / '));
      try {
        await pumpNotice(tester, listedExtra, lang: lang, route: '/event/e2');
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.scrollUntilVisible(key('listedNotice'), 300, scrollable: find.byType(Scrollable).first);
        expect(errors, isEmpty, reason: 'page');
        await tester.tap(find.byKey(const Key('getTickets')).first);
        await tester.pumpAndSettle();
        await scrollThrough(tester);
        expect(errors, isEmpty, reason: 'sheet');
      } finally {
        FlutterError.onError = previous;
      }
    });
  }
}
