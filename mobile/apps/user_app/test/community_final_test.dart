import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:user_app/app/providers.dart';
import 'package:user_app/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'community_people_test.dart' show CommunityApi, NoticeApi, communityEvent, communitySetup, key, listedExtra, pumpCommunity, see, textOf;
import 'community_posts_test.dart' show PostsApi, mandalay, needA, needsRoute, postsSetup, typePost;
import 'event_guide_test.dart' show Harness, pumpGuide, reveal, ticketJson;
import 'widget_test.dart' show FakeApi, phoneScreen;

const english = 'SERVER ENGLISH';

ApiException limit(String? code) => ApiException(429, english, reasonCode: code);

const viewLimitText = "You've viewed a lot of profiles today. Try again tomorrow.";
const postDayText = "You've reached today's posting limit for this event.";
const tooManyText = 'Too many requests. Try again in a moment.';
const connectionText = "That didn't work. Check your connection and try again.";

/// The community fake with errors that can be injected on the people, person and posts calls.
class RateApi extends PostsApi {
  RateApi(super.store);
  ApiException? personErr, peopleErr, morePeopleErr;
  Object? communityErr;

  @override
  Future<CommunityPerson> communityPerson(String eventId, String userId) async {
    if (personErr != null) throw personErr!;
    return super.communityPerson(eventId, userId);
  }

  @override
  Future<CommunityPage<CommunityPerson>> communityPeople(String eventId, {String? q, String? cursor}) async {
    if (peopleErr != null) throw peopleErr!;
    if (cursor != null && morePeopleErr != null) throw morePeopleErr!;
    return super.communityPeople(eventId, q: q, cursor: cursor);
  }

  @override
  Future<CommunityState> community(String eventId) async {
    if (communityErr != null) throw communityErr!;
    return super.community(eventId);
  }
}

Future<(Harness, RateApi)> pumpRate(WidgetTester tester, {String lang = 'en', void Function(RateApi)? setup, String? route}) async {
  late RateApi api;
  final h = await pumpGuide(
    tester,
    lang: lang,
    route: route,
    makeApi: (store) => api = RateApi(store),
    setup: (a) => postsSetup(more: (p) => setup?.call(p as RateApi))(a as RateApi),
  );
  return (h, api);
}

Matcher get noWifi => findsNothing;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  // ───── 1. 429 reason codes ─────

  group('429 wording', () {
    final cases = <String, (ApiException, String)>{
      'VIEW_LIMIT': (limit('VIEW_LIMIT'), viewLimitText),
      'another 429': (limit(null), tooManyText),
    };

    for (final c in cases.entries) {
      testWidgets('person page: ${c.key} is a message, never a connection problem', (tester) async {
        final (h, _) = await pumpRate(tester, setup: (a) => a.personErr = c.value.$1, route: '/event/c1/guide/attendee/u-aye');
        expect(find.text(c.value.$2), findsOneWidget);
        expect(find.byIcon(Icons.wifi_off), noWifi);
        expect(find.text('Connect to see this'), findsNothing);
        if (c.key == 'VIEW_LIMIT') expect(find.text('Retry'), findsNothing, reason: 'nothing to retry until tomorrow');
        expect(find.textContaining(english), findsNothing);
        await h.finish();
      });

      testWidgets('attendee list: ${c.key} is a message, never a connection problem', (tester) async {
        final (h, _) = await pumpRate(tester, setup: (a) => a.peopleErr = c.value.$1, route: '/event/c1/guide/attendees');
        expect(find.text(c.value.$2), findsOneWidget);
        expect(find.text('Connect to see this'), findsNothing);
        if (c.key == 'VIEW_LIMIT') expect(key('attendeesRetry'), findsNothing);
        await h.finish();
      });

      testWidgets('attendee list "Show more": ${c.key}', (tester) async {
        final (h, _) = await pumpRate(tester, setup: (a) {
          a.pageSize = 1;
          a.morePeopleErr = c.value.$1;
        }, route: '/event/c1/guide/attendees');
        await see(tester, key('attendeesMore'));
        await tester.tap(key('attendeesMore'));
        await tester.pumpAndSettle();
        await see(tester, find.text(c.value.$2));
        expect(find.text(c.value.$2), findsOneWidget);
        expect(find.text(connectionText), findsNothing);
        await h.finish();
      });

      testWidgets('posts list: ${c.key}', (tester) async {
        final (h, _) = await pumpRate(tester, setup: (a) => a.postsError = c.value.$1, route: needsRoute);
        expect(find.text(c.value.$2), findsOneWidget);
        expect(find.byIcon(Icons.wifi_off), noWifi);
        expect(find.text('Connect to see this'), findsNothing);
        if (c.key == 'VIEW_LIMIT') expect(key('needsRetry-NEED'), findsNothing);
        await h.finish();
      });
    }

    testWidgets('Myanmar: the daily view limit is in Myanmar', (tester) async {
      final (h, _) = await pumpRate(tester, lang: 'my', setup: (a) => a.personErr = limit('VIEW_LIMIT'), route: '/event/c1/guide/attendee/u-aye');
      expect(find.text('ယနေ့ ပရိုဖိုင်များစွာ ကြည့်ပြီးပါပြီ။ မနက်ဖြန် ထပ်ကြိုးစားပါ။'), findsOneWidget);
      await h.finish();
    });

    Future<void> postWith(WidgetTester tester, RateApi api, ApiException e) async {
      api.createError = e;
      await tester.tap(key('needsPost'));
      await tester.pumpAndSettle();
      await typePost(tester, 'Hello there');
      await tester.tap(key('postSubmit'));
      await tester.pumpAndSettle();
    }

    testWidgets('posting: POST_LIMIT_DAY says the daily limit', (tester) async {
      final (h, api) = await pumpRate(tester, route: needsRoute);
      await postWith(tester, api, limit('POST_LIMIT_DAY'));
      expect(textOf(tester, 'postError'), postDayText);
      await h.finish();
    });

    testWidgets('join: a 429 is not "check your connection"', (tester) async {
      final (h, api) = await pumpRate(tester, setup: (a) => a.listing = 'NONE', route: '/event/c1/guide');
      api.listError = limit(null);
      await reveal(tester, key('communityJoin'));
      await tester.tap(key('communityJoin'));
      await tester.pumpAndSettle();
      await tester.tap(key('joinSubmit'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'joinError'), tooManyText);
      await h.finish();
    });

    testWidgets('hide: a 429 is not "check your connection"', (tester) async {
      final (h, api) = await pumpRate(tester, route: '/event/c1/guide');
      api.listError = limit(null);
      await reveal(tester, key('communityHide'));
      await tester.tap(key('communityHide'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'communityError'), tooManyText);
      await h.finish();
    });

    testWidgets('delete: a 429 is said, and the post is back', (tester) async {
      final (h, api) = await pumpRate(tester, route: needsRoute);
      api.deleteError = limit(null);
      await tester.tap(key('postDelete-p3'));
      await tester.pumpAndSettle();
      expect(find.text(tooManyText), findsOneWidget);
      expect(find.text('The post could not be deleted. It is back in the list.'), findsNothing);
      expect(key('post-p3'), findsOneWidget);
      await h.finish();
    });

    testWidgets('report: a 429 is said (daily wording for its code)', (tester) async {
      final (h, api) = await pumpRate(tester, route: needsRoute);
      api.reportError = limit('POST_LIMIT_DAY');
      await tester.tap(key('postReport-p1'));
      await tester.pumpAndSettle();
      await tester.tap(key('reportSend'));
      await tester.pumpAndSettle();
      expect(find.text(postDayText), findsOneWidget);
      expect(find.text(connectionText), findsNothing);
      await h.finish();
    });

    testWidgets('a real connection failure still says check your connection', (tester) async {
      final (h, api) = await pumpRate(tester, route: needsRoute);
      api.deleteError = ApiException(null, 'Network error');
      await tester.tap(key('postDelete-p3'));
      await tester.pumpAndSettle();
      expect(find.text('The post could not be deleted. It is back in the list.'), findsOneWidget);
      await h.finish();
    });
  });

  // ───── 2. a community parse error does not take down the guide ─────

  group('community unavailable', () {
    for (final (label, err) in [('a parse error', FormatException('bad json')), ('a type error', StateError('x')), ('a server error', ApiException(500, 'boom'))]) {
      testWidgets('$label: the guide renders and the community block says connect', (tester) async {
        final (h, _) = await pumpRate(tester, setup: (a) => a.communityErr = err, route: '/event/c1/guide');
        expect(key('guideList'), findsOneWidget);
        expect(find.text('Event c1'), findsWidgets);
        await reveal(tester, key('communityConnect'));
        expect(key('communityConnect'), findsOneWidget);
        await h.finish();
      });
    }
  });

  group('a malformed company in the community state', () {
    testWidgets('is skipped: the guide, the community block and the other company stay', (tester) async {
      final (h, _) = await pumpRate(tester, setup: (a) => a.companies = [mandalay, {'id': 5, 'name': null}], route: '/event/c1/guide');
      await reveal(tester, key('communityCompaniesEntry'));
      expect(find.text('Companies (1)'), findsOneWidget);
      await h.finish();
    });
  });

  // ───── 3. every listed event, from one request ─────

  group('where you are listed', () {
    Map<String, dynamic> item(int i, {String state = 'LISTED', String source = 'JOINED'}) => {
          'eventId': 'e$i',
          'title': 'Event $i',
          'titleMy': 'ပွဲ $i',
          'startsAt': communityEvent('e$i')['startsAt'],
          'endsAt': communityEvent('e$i')['endsAt'],
          'state': state,
          'source': source,
        };

    testWidgets('ten listed events are all named, from one request and no per-event fetch', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.tickets = []; // no ticket is read: the listings come from the one request alone
        a.listingsItems = [for (var i = 0; i < 10; i++) item(i), item(10, state: 'HIDDEN'), item(11, state: 'REMOVED')];
      }), route: '/profile/me');
      for (var i = 0; i < 10; i++) {
        await see(tester, key('profileListed-e$i')); // the list is lazy: each row is scrolled to
        expect(key('profileHide-e$i'), findsOneWidget, reason: 'e$i');
      }
      expect(key('profileListed-e10'), findsNothing, reason: 'hidden is not listed');
      expect(key('profileListed-e11'), findsNothing, reason: 'removed is not listed');
      expect(key('profileMoreEvents'), findsNothing);
      expect(find.textContaining('more event'), findsNothing);
      expect(api.listingsCalls, 1);
      expect(api.communityCalls, 0, reason: 'no per-event fetch');
      await h.finish();
    });

    testWidgets('a listing by default says so, and the title follows the app language', (tester) async {
      final (h, _) = await pumpCommunity(tester, lang: 'my', setup: communitySetup(more: (a) => a.listingsItems = [item(1, source: 'DEFAULT')]), route: '/profile/me');
      await see(tester, key('profileListed-e1'));
      expect(find.text('ပွဲ 1'), findsOneWidget);
      await h.finish();
    });

    testWidgets('offline says to connect, with a retry', (tester) async {
      final (h2, api2) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.communityNetwork = true;
        a.listingsItems = [item(1)];
      }), route: '/profile/me');
      await see(tester, key('profileListingsFailed'));
      expect(find.text('Connect to see this'), findsOneWidget);
      expect(key('profileListed-e1'), findsNothing);
      api2.communityNetwork = false;
      await tester.tap(key('profileListingsRetry'));
      await tester.pumpAndSettle();
      await see(tester, key('profileListed-e1'));
      expect(api2.listingsCalls, greaterThanOrEqualTo(2), reason: 'the retry asks again');
      await h2.finish();
    });

    testWidgets('a server that does not know the route (404) says it could not load, with a retry, never "listed nowhere"', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.listingsStatus = 404), route: '/profile/me');
      await see(tester, key('profileListingsFailed'));
      expect(key('profileListingsRetry'), findsOneWidget);
      expect(find.text('Where you are listed'), findsOneWidget);
      api.listingsStatus = null;
      api.listingsItems = [item(1)];
      await tester.tap(key('profileListingsRetry'));
      await tester.pumpAndSettle();
      await see(tester, key('profileListed-e1'));
      expect(key('profileListingsFailed'), findsNothing);
      await h.finish();
    });

    testWidgets('a 200 with no items shows no listed section and no error', (tester) async {
      final (h, _) = await pumpCommunity(tester, setup: communitySetup(more: (a) => a.listingsItems = []), route: '/profile/me');
      await see(tester, key('profileDelete'));
      expect(key('profileListingsFailed'), findsNothing);
      expect(find.text('Where you are listed'), findsNothing);
      await h.finish();
    });

    testWidgets('a change in my tickets (purchase, refund, transfer) asks for the listings again', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.tickets = [ticketJson('tk-c1', 'c1')];
        a.listingsItems = [];
      }), route: '/profile/me');
      await see(tester, key('profileDelete'));
      final before = api.listingsCalls;
      // the same tickets again: no new request
      h.container.invalidate(myTicketsProvider);
      await tester.pumpAndSettle();
      expect(api.listingsCalls, before, reason: 'unchanged tickets do not reload the listings');
      // a second ticket arrives, and the server now lists me on e1
      api.tickets = [ticketJson('tk-c1', 'c1'), ticketJson('tk-c2', 'c1')];
      api.listingsItems = [item(1)];
      h.container.invalidate(myTicketsProvider);
      await tester.pumpAndSettle();
      await see(tester, key('profileListed-e1'));
      expect(api.listingsCalls, greaterThan(before));
      await h.finish();
    });
  });

  // ───── 4. hiding hides posts too ─────

  group('hide also hides posts', () {
    testWidgets('guide card: said when I have open posts', (tester) async {
      final (h, _) = await pumpRate(tester, route: '/event/c1/guide');
      await reveal(tester, key('communityHide'));
      expect(find.text('Hiding yourself also hides your posts.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('attendee list card: said when I have open posts', (tester) async {
      final (h, _) = await pumpRate(tester, route: '/event/c1/guide/attendees');
      expect(find.text('Hiding yourself also hides your posts.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('not said when I have none', (tester) async {
      final (h, _) = await pumpRate(tester, setup: (a) => a.posts = [needA], route: '/event/c1/guide/attendees');
      expect(key('communityHide'), findsOneWidget);
      expect(find.text('Hiding yourself also hides your posts.'), findsNothing);
      await h.finish();
    });
  });

  // ───── 5. wording ─────

  group('profile wording', () {
    testWidgets('intro, show line and the photo line', (tester) async {
      final (h, api) = await pumpCommunity(tester, setup: communitySetup(more: (a) {
        a.profile = {...a.profile, 'photoUrl': '/v1/me/profile/photo?v=1', 'showPhoto': false};
      }), route: '/profile/me');
      expect(textOf(tester, 'profileIntro'), contains("Your account's phone number is never shown. A contact number you add and tick is."));
      expect(find.text('Shown at every event where you are listed.'), findsOneWidget);
      expect(key('profilePhotoVisibleNow'), findsNothing, reason: 'only when "show photo" is ticked');
      await see(tester, key('showPhoto'));
      await tester.tap(key('showPhoto'));
      await tester.pumpAndSettle();
      expect(find.text('A new photo is visible to others as soon as it uploads.'), findsOneWidget);
      expect(api.saved, isEmpty);
      await h.finish();
    });
  });

  // ───── 7 and 8. contact forms ─────

  group('contact forms', () {
    Future<(Harness, CommunityApi)> withContact(WidgetTester tester, String kind, String value) async {
      final r = await pumpCommunity(tester, setup: communitySetup(), route: '/profile/me');
      await see(tester, key('contactAdd'));
      await tester.tap(key('contactAdd'));
      await tester.pumpAndSettle();
      if (kind != 'EMAIL') {
        await tester.tap(key('contactKind-0'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(kind == 'PHONE' ? 'Phone' : 'Link').last);
        await tester.pumpAndSettle();
      }
      await tester.enterText(key('contactValue-0'), value);
      await see(tester, key('profileSave'));
      await tester.tap(key('profileSave'));
      await tester.pumpAndSettle();
      return r;
    }

    testWidgets('a phone typed in Myanmar digits is accepted and saved in Latin digits', (tester) async {
      final (h, api) = await withContact(tester, 'PHONE', '၀၉ ၁၂၃ ၄၅၆ ၇၈၉');
      expect(find.text('Check this contact detail.'), findsNothing);
      expect(api.saved.single['contacts'], [
        {'kind': 'PHONE', 'value': '09 123 456 789', 'label': null, 'show': false}
      ]);
      await h.finish();
    });

    testWidgets('a link without a scheme gets https:// and is saved', (tester) async {
      final (h, api) = await withContact(tester, 'LINK', 'linkedin.com/in/x');
      expect((api.saved.single['contacts'] as List).single['value'], 'https://linkedin.com/in/x');
      expect(tester.widget<TextField>(key('contactValue-0')).controller!.text, 'https://linkedin.com/in/x');
      await h.finish();
    });

    testWidgets('a link that still fails says what to enter', (tester) async {
      final (h, api) = await withContact(tester, 'LINK', 'not a link');
      expect(api.saved, isEmpty);
      expect(find.text('Enter a web address, for example https://example.com'), findsOneWidget);
      await h.finish();
    });

    testWidgets('a link with another scheme is refused, not given https://', (tester) async {
      final (h, api) = await withContact(tester, 'LINK', 'javascript:alert(1)');
      expect(api.saved, isEmpty);
      expect(find.text('Enter a web address, for example https://example.com'), findsOneWidget);
      await h.finish();
    });
  });

  // ───── 6. free waitlist offer ─────

  group('waitlist offer confirmation', () {
    Future<NoticeApi> offer(WidgetTester tester, {String listing = 'LISTED', String? source = 'DEFAULT', Map<String, dynamic> extra = listedExtra}) async {
      phoneScreen(tester);
      SharedPreferences.setMockInitialValues({'lang': 'en'});
      final sp = await SharedPreferences.getInstance();
      final store = MemoryTokenStore();
      await store.save('a', 'r');
      final api = NoticeApi(store, extra: extra)
        ..listing = listing
        ..source = source
        ..waitlist = [FakeApi.waitlistRow('w1', status: 'OFFERED', event: 'e1', type: 'tt-e1', offeredQty: 2, left: const Duration(minutes: 23, milliseconds: 900))];
      await tester.pumpWidget(ProviderScope(overrides: [prefsProvider.overrideWithValue(sp), apiProvider.overrideWithValue(api)], child: const UserApp()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('offerBanner')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('offerSubmit')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      return api;
    }

    const notice = 'This event lists attendees by name to other attendees. You can hide yourself at any time.';

    testWidgets('a free offer on a listed-by-default event says it, when the server lists me by default', (tester) async {
      await offer(tester);
      expect(find.textContaining(notice), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    for (final (label, listing, source) in [('hidden already', 'HIDDEN', 'JOINED'), ('listed by myself', 'LISTED', 'JOINED'), ('no listing', 'NONE', null)]) {
      testWidgets('nothing is said when I am $label', (tester) async {
        await offer(tester, listing: listing, source: source);
        expect(find.textContaining(notice), findsNothing);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
