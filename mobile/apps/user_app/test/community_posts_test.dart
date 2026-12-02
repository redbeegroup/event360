import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:user_app/app/guide_providers.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:user_app/app/community_providers.dart';
import 'package:user_app/app/providers.dart';

import 'community_people_test.dart' show CommunityApi, aye, bo, communityEvent, contact, key, pumpNotice, person, textOf;
import 'event_guide_test.dart' show Harness, base, goldButtons, pumpGuide, reveal, seedPrefs, ticketJson;

// ───── Fixtures ─────

Map<String, dynamic> company(String id, String name,
        {String? nameMy, String? label, String? labelMy, String? desc, String? descMy, String? website, String? logo}) =>
    {
      'id': id,
      'name': name,
      'nameMy': nameMy,
      'logoUrl': logo,
      'description': desc,
      'descriptionMy': descMy,
      'website': website,
      'label': label,
      'labelMy': labelMy,
      'groupIds': <String>[],
    };

final lotus = company('co1', 'Lotus Tech',
    nameMy: 'ကြာပန်း တက်ခ်', label: 'Sponsor', labelMy: 'စပွန်ဆာ', desc: 'We make maps for delivery riders.', descMy: 'ပို့ဆောင်ရေးသမားများအတွက် မြေပုံများ ပြုလုပ်သည်။', website: 'https://lotus.example/about');
final mandalay = company('co2', 'Mandalay Foods', label: 'Exhibitor', desc: 'Dried fish and rice noodles.');
final shwe = company('co3', 'Shwe Print', label: 'Sponsor', website: 'https://user:secret@shwe.example/');
final plain = company('co4', 'Plain Co');

Map<String, dynamic> post(String id, String kind, String body, Map<String, dynamic> author, {int minutesAgo = 5, bool mine = false, bool reported = false}) => {
      'id': id,
      'kind': kind,
      'body': body,
      'createdAt': base.subtract(Duration(minutes: minutesAgo)).toIso8601String(),
      'author': author,
      'mine': mine,
      'reportedByMe': reported,
    };

final me = person('u1', 'Me Me', company: 'My Shop');

/// The community fake with posts: the server decides what is visible, who may post and what the limits are.
class PostsApi extends CommunityApi {
  PostsApi(super.store);

  bool needsLeads = true;
  bool postingOpen = true;
  bool companiesPublic = false;
  List<Map<String, dynamic>> posts = [];

  /// Authors who left the list: their posts are gone for everyone.
  final hiddenAuthors = <String>{};
  int postPageSize = 30;
  int emptyPostPagesFirst = 0;
  bool postsNetwork = false;
  ApiException? postsError, createError, deleteError, reportError;
  Completer<void>? postsGate, deleteGate, createGate, reportGate;
  int postsCalls = 0, deleteCalls = 0, reportCalls = 0;
  final postKinds = <String>[];
  final created = <(String, String)>[];
  final reports = <(String, String?)>[];
  int _n = 0;

  /// Everything the community asks for waits for this when set, and fails with a network error once [failAll] is set.
  Completer<void>? hold;
  bool failAll = false;

  /// The list a posts request will answer with is taken when it is asked, before it waits for [postsGate] (a slow server).
  Future<void> _wait() async {
    if (hold != null) await hold!.future;
    if (failAll) throw ApiException(null, 'Network error');
  }

  @override
  Future<List<EventListing>> myListings() async {
    await _wait();
    return super.myListings();
  }

  @override
  Future<CommunityState> community(String eventId) async {
    await _wait();
    return super.community(eventId);
  }

  @override
  Future<CommunityPage<CommunityPerson>> communityPeople(String eventId, {String? q, String? cursor}) async {
    await _wait();
    return super.communityPeople(eventId, q: q, cursor: cursor);
  }

  @override
  Future<CommunityPerson> communityPerson(String eventId, String userId) async {
    await _wait();
    return super.communityPerson(eventId, userId);
  }

  @override
  Future<MyProfile> myProfile() async {
    await _wait();
    return super.myProfile();
  }

  @override
  Future<Uint8List> privatePhoto(String path) async {
    await _wait();
    return super.privatePhoto(path);
  }

  List<Map<String, dynamic>> get visible => [for (final p in posts) if (!hiddenAuthors.contains((p['author'] as Map)['userId'])) p];

  @override
  Map<String, dynamic> stateJson() => {
        ...super.stateJson(),
        'needsLeads': needsLeads,
        'companiesPublic': companiesPublic,
        'postingOpen': readable && postingOpen,
        'counts': {
          'people': people.length,
          'needs': needsLeads ? visible.where((p) => p['kind'] == 'NEED').length : 0,
          'offers': needsLeads ? visible.where((p) => p['kind'] == 'OFFER').length : 0,
        },
        'myOpenPosts': visible.where((p) => p['mine'] == true).length,
      };

  @override
  Future<CommunityPage<CommunityPost>> communityPosts(String eventId, String kind, {String? cursor}) async {
    postsCalls++;
    postKinds.add(kind);
    await _wait();
    final snapshot = [for (final p in visible) if (p['kind'] == kind) p]; // as the server had it when asked
    if (postsGate != null) await postsGate!.future;
    if (offline || postsNetwork) throw ApiException(null, 'Network error');
    if (postsError != null) throw postsError!;
    if (!readable) throw ApiException(410, 'The community has closed', reasonCode: 'COMMUNITY_CLOSED');
    if (!needsLeads) throw ApiException(404, 'Needs and leads is off', reasonCode: 'NEEDS_LEADS_OFF');
    final all = snapshot;
    var from = 0;
    if (emptyPostPagesFirst > 0) {
      final n = cursor == null ? 0 : int.parse(cursor.substring(1));
      if (n < emptyPostPagesFirst) return CommunityPage(items: const [], nextCursor: 'e${n + 1}');
      cursor = null;
    }
    if (cursor != null) from = int.parse(cursor);
    final end = from + postPageSize;
    return CommunityPage(items: all.skip(from).take(postPageSize).map(CommunityPost.fromJson).toList(), nextCursor: end < all.length ? '$end' : null);
  }

  @override
  Future<CommunityPost> createPost(String eventId, String kind, String body) async {
    created.add((kind, body));
    if (createGate != null) await createGate!.future;
    if (createError != null) throw createError!;
    if (listing != 'LISTED') throw ApiException(403, 'Join the list first', reasonCode: 'JOIN_FIRST');
    if (visible.where((p) => p['mine'] == true).length >= 5) throw ApiException(409, 'Too many open posts', reasonCode: 'POST_LIMIT');
    final p = post('new-${_n++}', kind, body, me, minutesAgo: 0, mine: true);
    posts = [p, ...posts];
    return CommunityPost.fromJson(p);
  }

  @override
  Future<void> deletePost(String eventId, String postId) async {
    deleteCalls++;
    if (deleteGate != null) await deleteGate!.future;
    if (deleteError != null) throw deleteError!;
    posts = [for (final p in posts) if (p['id'] != postId) p];
  }

  @override
  Future<void> reportPost(String eventId, String postId, {String? reason}) async {
    reportCalls++;
    reports.add((postId, reason));
    if (reportGate != null) await reportGate!.future;
    if (reportError != null) throw reportError!;
    final i = posts.indexWhere((p) => p['id'] == postId);
    if (i < 0) throw ApiException(404, 'Not found');
    if (posts[i]['reportedByMe'] == true) throw ApiException(409, 'You already reported this post', reasonCode: 'ALREADY_REPORTED');
    posts = [...posts]..[i] = {...posts[i], 'reportedByMe': true};
  }
}

final needA = post('p1', 'NEED', 'Looking for a rice supplier in Mandalay', person('u-aye', 'Aye Chan', company: 'Lotus Tech', jobTitle: 'Engineer'), minutesAgo: 30);
final needB = post('p2', 'NEED', 'Need a booth designer', person('u-bo', 'Bo Bo'), minutesAgo: 10);
final needMine = post('p3', 'NEED', 'Need a translator for Thursday', me, minutesAgo: 20, mine: true);
final offerA = post('p4', 'OFFER', 'Free ride share to the airport', person('u-cho', 'Cho Cho', company: 'Mandalay Foods'), minutesAgo: 15);
final offerMine = post('p5', 'OFFER', 'Printing at cost for exhibitors', me, minutesAgo: 25, mine: true);

void Function(PostsApi) postsSetup({
  bool on = true,
  bool needs = true,
  bool open = true,
  String listing = 'LISTED',
  bool companiesPublic = false,
  List<Map<String, dynamic>> holderCompanies = const [],
  List<Map<String, dynamic>> publicCompanies = const [],
  List<Map<String, dynamic>>? posts,
  void Function(PostsApi)? more,
}) =>
    (a) {
      a.needsLeads = needs;
      a.postingOpen = open;
      a.companiesPublic = companiesPublic;
      a.listing = listing;
      a.source = listing == 'LISTED' ? 'JOINED' : null;
      a.companies = holderCompanies;
      a.posts = posts ?? [needB, needMine, needA, offerA, offerMine];
      a.eventData['c1'] = communityEvent('c1', on: on, extra: {if (on) ...{'needsLeads': needs, 'companiesPublic': companiesPublic, 'companies': publicCompanies}});
      a.tickets = [ticketJson('tk-c1', 'c1')];
      more?.call(a);
    };

Future<(Harness, PostsApi)> pumpPosts(
  WidgetTester tester, {
  String lang = 'en',
  void Function(PostsApi)? setup,
  String? route,
  Map<String, Object> prefs = const {},
}) async {
  late PostsApi api;
  final h = await pumpGuide(
    tester,
    lang: lang,
    prefs: prefs,
    route: route,
    makeApi: (store) => api = PostsApi(store),
    setup: (a) => setup?.call(a as PostsApi),
  );
  return (h, api);
}

const needsRoute = '/event/c1/guide/needs';
const companiesRoute = '/event/c1/guide/companies';

Future<void> openTab(WidgetTester tester, String kind) async {
  await tester.tap(key('needsTab-$kind'));
  await tester.pumpAndSettle();
}

Future<void> typePost(WidgetTester tester, String text) async {
  await tester.enterText(key('postField'), text);
  await tester.pump();
}

/// Posts shown in the tab on screen, top to bottom.
List<String> shown(WidgetTester tester) {
  final ids = <String>[];
  for (final e in find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('post-')).evaluate()) {
    ids.add(((e.widget.key as ValueKey<String>).value).substring(5));
  }
  return ids;
}

const serverEnglish = 'SERVER ENGLISH TEXT';

/// Scrolls the page's list until [f] is on screen.
Future<void> see2(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

/// Scrolls the Looking for list until [f] is on screen (the first Scrollable of a tabbed page is the pager itself).
Future<void> seeNeeds(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.descendant(of: key('needsList-NEED'), matching: find.byType(Scrollable)).first);
  await tester.pumpAndSettle();
}

/// The event page's entry sits under the register bar until the page is scrolled a little further.
Future<void> revealEventEntry(WidgetTester tester, String k) async {
  await tester.scrollUntilVisible(key(k), 300, scrollable: find.byType(Scrollable).first);
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('my');
  });

  // ───── Switch off ─────

  group('switch off', () {
    testWidgets('community off: no entries, nothing fetched, the pages send you back to the guide', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(on: false), route: '/event/c1/guide');
      expect(key('communityCompaniesEntry'), findsNothing);
      expect(key('communityNeedsEntry'), findsNothing);
      expect(api.communityCalls, 0);
      await h.go(needsRoute);
      expect(key('guideList'), findsOneWidget);
      await h.go(companiesRoute);
      expect(key('guideList'), findsOneWidget);
      expect(api.postsCalls, 0);
      await h.finish();
    });

    testWidgets('needs and leads off: no entry, no posts asked for; companies still show', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(needs: false, holderCompanies: [lotus]), route: '/event/c1/guide');
      await reveal(tester, key('guideCommunity'));
      expect(key('communityNeedsEntry'), findsNothing);
      expect(key('communityCompaniesEntry'), findsOneWidget);
      await h.go(needsRoute);
      expect(key('guideList'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(api.postsCalls, 0);
      await h.finish();
    });

    testWidgets('no companies: no entry and the page sends you back', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: '/event/c1/guide');
      await reveal(tester, key('guideCommunity'));
      expect(key('communityCompaniesEntry'), findsNothing);
      expect(key('communityNeedsEntry'), findsOneWidget);
      await h.go(companiesRoute);
      expect(key('guideList'), findsOneWidget);
      expect(key('companiesList'), findsNothing);
      expect(api.postsCalls, 0);
      await h.finish();
    });
  });

  // ───── Companies ─────

  group('companies', () {
    final holder = postsSetup(holderCompanies: [lotus, mandalay, shwe, plain]);

    testWidgets('the guide has an entry with the count; the list shows logo placeholder, name and label', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: holder, route: '/event/c1/guide');
      await reveal(tester, key('communityCompaniesEntry'));
      expect(find.text('Companies (4)'), findsOneWidget);
      await tester.tap(key('communityCompaniesEntry'));
      await tester.pumpAndSettle();
      expect(key('companiesList'), findsOneWidget);
      for (final n in ['Lotus Tech', 'Mandalay Foods', 'Shwe Print', 'Plain Co']) {
        expect(find.text(n), findsOneWidget);
      }
      expect(find.descendant(of: key('company-co1'), matching: find.text('Sponsor')), findsOneWidget);
      expect(find.descendant(of: key('company-co4'), matching: find.text('Sponsor')), findsNothing, reason: 'no label');
      expect(find.descendant(of: key('company-co4'), matching: find.text('Exhibitor')), findsNothing);
      expect(api.postsCalls, 0);
      await h.finish();
    });

    testWidgets('the label filter narrows the list and "All" brings it back', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: holder, route: companiesRoute);
      expect(key('companyFilter-all'), findsOneWidget);
      expect(key('companyFilter-Sponsor'), findsOneWidget);
      expect(key('companyFilter-Exhibitor'), findsOneWidget);
      await tester.tap(key('companyFilter-Sponsor'));
      await tester.pumpAndSettle();
      expect(find.text('Lotus Tech'), findsOneWidget);
      expect(find.text('Shwe Print'), findsOneWidget);
      expect(find.text('Mandalay Foods'), findsNothing);
      expect(find.text('Plain Co'), findsNothing);
      await tester.tap(key('companyFilter-Exhibitor'));
      await tester.pumpAndSettle();
      expect(find.text('Mandalay Foods'), findsOneWidget);
      expect(find.text('Lotus Tech'), findsNothing);
      await tester.tap(key('companyFilter-all'));
      await tester.pumpAndSettle();
      expect(find.text('Plain Co'), findsOneWidget);
      expect(find.text('Lotus Tech'), findsOneWidget);
      await h.finish();
    });

    testWidgets('no filter when no company has a label', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(holderCompanies: [plain]), route: companiesRoute);
      expect(key('companyFilter-all'), findsNothing);
      await h.finish();
    });

    testWidgets('in Myanmar the names and labels are the Myanmar ones where there are some', (tester) async {
      final (h, _) = await pumpPosts(tester, lang: 'my', setup: holder, route: companiesRoute);
      expect(find.text('ကြာပန်း တက်ခ်'), findsOneWidget);
      expect(find.text('စပွန်ဆာ'), findsWidgets);
      expect(find.text('Mandalay Foods'), findsOneWidget, reason: 'no Myanmar name: the English one');
      await h.finish();
    });

    testWidgets('the company page: description, label and a website that opens', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: holder, route: companiesRoute);
      await tester.tap(key('company-co1'));
      await tester.pumpAndSettle();
      expect(key('companyPage'), findsOneWidget);
      expect(textOf(tester, 'companyName'), 'Lotus Tech');
      expect(find.text('We make maps for delivery riders.'), findsOneWidget);
      expect(find.text('Sponsor'), findsOneWidget);
      await tester.tap(key('companyWebsite'));
      await tester.pumpAndSettle();
      expect(h.opened.map((u) => u.toString()), ['https://lotus.example/about']);
      expect(goldButtons(tester), isEmpty);
      await h.finish();
    });

    testWidgets('a website that is not plain http(s) (credentials, other schemes) has no link and opens nothing', (tester) async {
      final bad = [
        company('b1', 'Credentials Co', website: 'https://user:secret@shwe.example/'),
        company('b2', 'Script Co', website: 'javascript:alert(1)'),
        company('b3', 'File Co', website: 'file:///etc/passwd'),
        company('b4', 'Blank Co', website: '   '),
      ];
      final (h, _) = await pumpPosts(tester, setup: postsSetup(holderCompanies: bad), route: companiesRoute);
      for (final id in ['b1', 'b2', 'b3', 'b4']) {
        await tester.tap(key('company-$id'));
        await tester.pumpAndSettle();
        expect(key('companyPage'), findsOneWidget);
        expect(key('companyWebsite'), findsNothing, reason: id);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(h.opened, isEmpty);
      await h.finish();
    });

    testWidgets('a company that is not in the list any more says so', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: holder, route: '/event/c1/guide/company/zzz');
      expect(find.text('This company is no longer listed.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('offline the companies come from the saved copy and nothing else is asked for', (tester) async {
      final prefs = seedPrefs(tickets: [ticketJson('tk-c1', 'c1')], saved: {'c1': (communityEvent('c1'), const [], base)});
      final k = '${EventCache.prefix}c1';
      final j = jsonDecode(prefs[k] as String) as Map<String, dynamic>;
      j['companies'] = [lotus, mandalay];
      prefs[k] = jsonEncode(j);
      final (h, api) = await pumpPosts(tester, prefs: prefs, setup: (a) {
        a.offline = true;
        a.tickets = [ticketJson('tk-c1', 'c1')];
      }, route: '/event/c1/guide');
      await reveal(tester, key('guideCommunity'));
      expect(find.text('Connect to see this'), findsOneWidget);
      expect(find.text('Companies (2)'), findsOneWidget);
      expect(key('communityNeedsEntry'), findsNothing, reason: 'posts are never saved');
      await tester.tap(key('communityCompaniesEntry'));
      await tester.pumpAndSettle();
      expect(find.text('Lotus Tech'), findsOneWidget);
      expect(find.text('Mandalay Foods'), findsOneWidget);
      expect(api.postsCalls, 0);
      await h.finish();
    });
  });

  group('companies on the public event page', () {
    final shown = [lotus, mandalay];

    testWidgets('public: the event page has the entry (signed out too) and opens the list and a company', (tester) async {
      await pumpNotice(tester, {...optInExtraPublic, 'companies': shown}, signedIn: false);
      await revealEventEntry(tester, 'eventCompaniesEntry');
      expect(find.text('Companies (2)'), findsOneWidget);
      await tester.tap(key('eventCompaniesEntry'));
      await tester.pumpAndSettle();
      expect(key('companiesList'), findsOneWidget);
      expect(find.text('Lotus Tech'), findsOneWidget);
      await tester.tap(key('company-co1'));
      await tester.pumpAndSettle();
      expect(key('companyPage'), findsOneWidget);
      expect(find.text('We make maps for delivery riders.'), findsOneWidget);
    });

    testWidgets('not public: no entry, even if the response carried companies, and the page goes back to the event', (tester) async {
      final api = await pumpNotice(tester, {...optInExtraPublic, 'companiesPublic': false, 'companies': shown});
      expect(api.communityCalls, 0);
      await tester.scrollUntilVisible(find.text('Yangon Food Fair e1'), 300, scrollable: find.byType(Scrollable).first).catchError((_) {});
      expect(key('eventCompaniesEntry'), findsNothing);
      await pushRoute(tester, '/event/e1/companies');
      expect(key('companiesList'), findsNothing);
      expect(key('eventCompaniesEntry'), findsNothing);
    });

    testWidgets('community off: no entry', (tester) async {
      await pumpNotice(tester, {'community': false, 'companies': shown});
      expect(key('eventCompaniesEntry'), findsNothing);
    });

    testWidgets('public with no companies: no entry', (tester) async {
      await pumpNotice(tester, {...optInExtraPublic, 'companies': <Map<String, dynamic>>[]});
      expect(key('eventCompaniesEntry'), findsNothing);
    });

    testWidgets('holders-only companies are in the guide and not on the public page', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(holderCompanies: [lotus], publicCompanies: const []), route: '/event/c1');
      expect(key('eventCompaniesEntry'), findsNothing);
      await h.go('/event/c1/companies');
      expect(key('companiesList'), findsNothing);
      await h.go('/event/c1/guide');
      await reveal(tester, key('communityCompaniesEntry'));
      expect(find.text('Companies (1)'), findsOneWidget);
      await h.finish();
    });
  });

  // ───── Needs and leads ─────

  group('needs and leads', () {
    testWidgets('the guide entry counts the posts and opens two tabs, newest first', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: '/event/c1/guide');
      await reveal(tester, key('communityNeedsEntry'));
      expect(find.text('Needs and leads (5)'), findsOneWidget);
      await tester.tap(key('communityNeedsEntry'));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.descendant(of: key('needsTab-NEED'), matching: find.text('Looking for')), findsOneWidget);
      expect(find.descendant(of: key('needsTab-OFFER'), matching: find.text('Offering')), findsOneWidget);
      expect(shown(tester), ['p2', 'p3', 'p1'], reason: 'newest first: 10, 20, 30 minutes ago');
      expect(find.text('Need a booth designer'), findsOneWidget);
      expect(find.text('Bo Bo'), findsOneWidget);
      expect(find.text('Engineer · Lotus Tech'), findsOneWidget, reason: 'the author: job title and company as they chose to show them');
      expect(find.text('Aye Chan'), findsOneWidget);
      await openTab(tester, 'OFFER');
      expect(shown(tester), ['p4', 'p5']);
      expect(api.postKinds.toSet(), {'NEED', 'OFFER'});
      await h.finish();
    });

    testWidgets('an empty tab says so', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(posts: [needA]), route: needsRoute);
      await openTab(tester, 'OFFER');
      expect(find.text('No one is offering anything yet.'), findsOneWidget);
      await openTab(tester, 'NEED');
      expect(find.text('No one is looking for anything yet.'), findsNothing);
      await h.finish();
    });

    testWidgets('tapping an author opens their page; an author who left shows the "no longer on the list" page', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) {
        a.persons['u-aye'] = {...aye, 'contacts': [contact('EMAIL', 'aye@example.com')]};
      }), route: needsRoute);
      await tester.tap(key('postAuthor-p1'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'personName'), 'Aye Chan');
      await tester.pageBack();
      await tester.pumpAndSettle();
      api.personStatus = null;
      api.people = [bo];
      api.persons.clear();
      await tester.tap(key('postAuthor-p1'));
      await tester.pumpAndSettle();
      expect(find.text('This person is no longer on the list.'), findsOneWidget);
      await h.finish();
    });

    testWidgets('my own post opens my profile', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
      await tester.tap(key('postAuthor-p3'));
      await tester.pumpAndSettle();
      expect(key('myProfileList'), findsOneWidget);
      await h.finish();
    });

    testWidgets("a hidden author's posts are gone after a refresh", (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
      expect(find.text('Looking for a rice supplier in Mandalay'), findsOneWidget);
      api.hiddenAuthors.add('u-aye');
      await tester.fling(key('needsList-NEED'), const Offset(0, 400), 1500);
      await tester.pumpAndSettle();
      expect(find.text('Looking for a rice supplier in Mandalay'), findsNothing);
      expect(find.text('Aye Chan'), findsNothing);
      expect(shown(tester), ['p2', 'p3']);
      await h.finish();
    });

    testWidgets('when I hide myself from the list my posts are gone from the tabs', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: '/event/c1/guide');
      await h.go(needsRoute);
      expect(shown(tester), contains('p3'));
      await h.go('/event/c1/guide/attendees');
      await tester.tap(key('communityHide'));
      await tester.pumpAndSettle();
      api.hiddenAuthors.add('u1'); // the server drops a hidden person's posts
      await tester.pageBack();
      await tester.pumpAndSettle();
      await h.go(needsRoute);
      expect(shown(tester), isNot(contains('p3')));
      expect(find.byType(TabBar), findsOneWidget);
      await h.finish();
    });

    group('paging', () {
      testWidgets('a long list pages on the cursor; "Show more" adds the next page', (tester) async {
        final many = [for (var i = 0; i < 5; i++) post('n$i', 'NEED', 'Need number $i', bo, minutesAgo: i + 1)];
        final (h, api) = await pumpPosts(tester, setup: postsSetup(posts: many, more: (a) => a.postPageSize = 2), route: needsRoute);
        expect(shown(tester), ['n0', 'n1']);
        await seeNeeds(tester, key('needsMore-NEED'));
        await tester.tap(key('needsMore-NEED'));
        await tester.pumpAndSettle();
        expect(shown(tester).length, greaterThanOrEqualTo(4));
        await seeNeeds(tester, key('needsMore-NEED'));
        await tester.tap(key('needsMore-NEED'));
        await tester.pumpAndSettle();
        expect(key('needsMore-NEED'), findsNothing);
        await seeNeeds(tester, find.text('Need number 4'));
        expect(api.postsCalls, 3);
        await h.finish();
      });

      testWidgets('an empty page with a cursor is followed at once', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.emptyPostPagesFirst = 2), route: needsRoute);
        expect(shown(tester), ['p2', 'p3', 'p1']);
        expect(key('needsMore-NEED'), findsNothing);
        expect(api.postsCalls, 3, reason: 'two empty pages and the real one, for the tab that is open; the other tab is fetched when opened');
        await h.finish();
      });

      testWidgets('empty pages are followed a few times only, then "Show more" takes over (not "no one yet")', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.emptyPostPagesFirst = 40), route: needsRoute);
        expect(shown(tester), isEmpty);
        expect(find.text('No one is looking for anything yet.'), findsNothing);
        expect(key('needsMore-NEED'), findsOneWidget);
        expect(api.postKinds.where((k) => k == 'NEED').length, PeopleNotifier.maxEmptyPages);
        await h.finish();
      });

      testWidgets('a failed "Show more" keeps what is shown and offers it again', (tester) async {
        final many = [for (var i = 0; i < 4; i++) post('n$i', 'NEED', 'Need number $i', bo, minutesAgo: i + 1)];
        final (h, api) = await pumpPosts(tester, setup: postsSetup(posts: many, more: (a) => a.postPageSize = 2), route: needsRoute);
        await seeNeeds(tester, key('needsMore-NEED'));
        api.postsNetwork = true;
        await tester.tap(key('needsMore-NEED'));
        await tester.pumpAndSettle();
        expect(shown(tester), ['n0', 'n1']);
        expect(find.text("That didn't work. Check your connection and try again."), findsOneWidget);
        api.postsNetwork = false;
        await seeNeeds(tester, key('needsMore-NEED'));
        await tester.tap(key('needsMore-NEED'));
        await tester.pumpAndSettle();
        expect(find.text('Need number 3'), findsOneWidget);
        await h.finish();
      });
    });

    group('posting', () {
      testWidgets('a listed person sees one gold button, "Post"; the sheet starts on the tab I am on and counts characters', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        expect(goldButtons(tester).length, 1);
        expect(find.descendant(of: key('needsPost'), matching: find.text('Post')), findsOneWidget);
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        expect(key('postSheet'), findsOneWidget);
        expect(textOf(tester, 'postCounter'), '0/280');
        await typePost(tester, 'Need a cold room');
        expect(textOf(tester, 'postCounter'), '16/280');
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
        expect(key('postSheet'), findsNothing);
        expect(h.api, isA<PostsApi>());
        expect((h.api as PostsApi).created, [('NEED', 'Need a cold room')]);
        expect(shown(tester).first, startsWith('new-'));
        expect(find.text('Need a cold room'), findsOneWidget);
        expect(find.text('Me Me'), findsWidgets);
        await h.finish();
      });

      testWidgets('on the Offering tab the sheet offers; posting there lands in that tab; the kind can be switched', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        await openTab(tester, 'OFFER');
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        await typePost(tester, 'Spare banner stand');
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
        expect(api.created, [('OFFER', 'Spare banner stand')]);
        expect(shown(tester).first, startsWith('new-'));
        // Switch the kind in the sheet: the new post is a need and the screen follows it.
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        await tester.tap(key('postKind-NEED'));
        await tester.pump();
        await typePost(tester, 'A forklift for two hours');
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
        expect(api.created.last, ('NEED', 'A forklift for two hours'));
        expect(find.text('A forklift for two hours'), findsOneWidget);
        await h.finish();
      });

      testWidgets('the Post button is disabled for an empty or blank text', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(key('postSubmit')).onPressed, isNull);
        await typePost(tester, '    \n  ');
        expect(tester.widget<FilledButton>(key('postSubmit')).onPressed, isNull);
        await typePost(tester, ' hello ');
        expect(tester.widget<FilledButton>(key('postSubmit')).onPressed, isNotNull);
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
        expect(api.created, [('NEED', 'hello')], reason: 'trimmed');
        await h.finish();
      });

      testWidgets('280 characters at most: longer text is cut, and Myanmar counts code points not clusters', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        await typePost(tester, 'a' * 300);
        expect(textOf(tester, 'postCounter'), '280/280');
        await typePost(tester, 'မြန်မာ' * 50); // 6 code points, 3 clusters each: 300 code points
        expect(textOf(tester, 'postCounter'), '280/280');
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
        expect(api.created.single.$2.runes.length, 280);
        await h.finish();
      });

      testWidgets('the button shows it is busy and cannot be tapped twice', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.createGate = Completer()), route: needsRoute);
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        await typePost(tester, 'One post');
        await tester.tap(key('postSubmit'));
        await tester.pump();
        expect(find.descendant(of: key('postSubmit'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
        expect(tester.widget<FilledButton>(key('postSubmit')).onPressed, isNull);
        api.createGate!.complete();
        await tester.pumpAndSettle();
        expect(api.created.length, 1);
        await h.finish();
      });

      testWidgets('with 5 open posts the limit is said at once and no sheet opens', (tester) async {
        final mine = [for (var i = 0; i < 5; i++) post('m$i', 'NEED', 'Mine $i', me, minutesAgo: i + 1, mine: true)];
        final (h, api) = await pumpPosts(tester, setup: postsSetup(posts: mine), route: needsRoute);
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        expect(key('postSheet'), findsNothing);
        expect(find.text('You have 5 open posts. Delete one to post again.'), findsOneWidget);
        expect(api.created, isEmpty);
        await h.finish();
      });

      testWidgets('deleting one of five lets me post again', (tester) async {
        final mine = [for (var i = 0; i < 5; i++) post('m$i', 'NEED', 'Mine $i', me, minutesAgo: i + 1, mine: true)];
        final (h, api) = await pumpPosts(tester, setup: postsSetup(posts: mine), route: needsRoute);
        await tester.tap(key('postDelete-m0'));
        await tester.pumpAndSettle();
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        expect(key('postSheet'), findsOneWidget);
        await typePost(tester, 'Sixth, now fifth');
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
        expect(api.created.length, 1);
        await h.finish();
      });

      Future<void> postWith(WidgetTester tester, PostsApi api, ApiException e) async {
        api.createError = e;
        await tester.tap(key('needsPost'));
        await tester.pumpAndSettle();
        await typePost(tester, 'Hello there');
        await tester.tap(key('postSubmit'));
        await tester.pumpAndSettle();
      }

      final refusals = <String, (ApiException, String)>{
        'limit (stale count)': (ApiException(409, serverEnglish, reasonCode: 'POST_LIMIT'), 'You have 5 open posts. Delete one to post again.'),
        'rate limit': (ApiException(429, serverEnglish), 'You are posting too fast. Wait a minute and try again.'),
        'too long or empty': (ApiException(400, serverEnglish), 'Write between 1 and 280 characters.'),
        'posting closed': (ApiException(409, serverEnglish, reasonCode: 'POSTING_CLOSED'), 'Posting has closed for this event.'),
        'community closed': (ApiException(410, serverEnglish, reasonCode: 'COMMUNITY_CLOSED'), 'Posting has closed for this event.'),
        'needs and leads off': (ApiException(404, serverEnglish, reasonCode: 'NEEDS_LEADS_OFF'), 'Needs and leads is not available for this event.'),
        'a network failure': (ApiException(null, 'Network error'), "That didn't work. Check your connection and try again."),
        'a server error': (ApiException(500, serverEnglish), "That didn't work. Check your connection and try again."),
      };
      for (final r in refusals.entries) {
        testWidgets('refused: ${r.key} is said in the app language and the text stays', (tester) async {
          final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
          await postWith(tester, api, r.value.$1);
          expect(textOf(tester, 'postError'), r.value.$2);
          expect(find.textContaining(serverEnglish), findsNothing);
          expect(tester.widget<TextField>(key('postField')).controller!.text, 'Hello there');
          await h.finish();
        });
      }

      testWidgets('refused in Myanmar: no English from the server either', (tester) async {
        final (h, api) = await pumpPosts(tester, lang: 'my', setup: postsSetup(), route: needsRoute);
        await postWith(tester, api, ApiException(429, serverEnglish));
        expect(find.textContaining(serverEnglish), findsNothing);
        expect(textOf(tester, 'postError'), isNot('You are posting too fast. Wait a minute and try again.'));
        expect(textOf(tester, 'postError'), isNotEmpty);
        await h.finish();
      });

      for (final code in ['JOIN_FIRST', 'NAME_REQUIRED']) {
        testWidgets('$code: the sheet says to join first and offers the join flow; after joining I can post', (tester) async {
          final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
          await postWith(tester, api, ApiException(code == 'JOIN_FIRST' ? 403 : 400, serverEnglish, reasonCode: code));
          expect(textOf(tester, 'postError'), 'Join the attendee list first, then post.');
          expect(find.textContaining(serverEnglish), findsNothing);
          expect(key('postJoin'), findsOneWidget);
          api.createError = null;
          await tester.tap(key('postJoin'));
          await tester.pumpAndSettle();
          expect(key('joinSheet'), findsOneWidget);
          await tester.tap(key('joinSubmit'));
          await tester.pumpAndSettle();
          expect(key('joinSheet'), findsNothing);
          expect(key('postSheet'), findsOneWidget);
          expect(key('postError'), findsNothing);
          await tester.tap(key('postSubmit'));
          await tester.pumpAndSettle();
          expect(key('postSheet'), findsNothing);
          expect(api.created.length, 2);
          await h.finish();
        });
      }

      testWidgets('posting has closed (server): the screen drops the Post button afterwards', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        api.postingOpen = false;
        await postWith(tester, api, ApiException(409, serverEnglish, reasonCode: 'POSTING_CLOSED'));
        await tester.tapAt(const Offset(10, 10)); // the sheet's backdrop
        await tester.pumpAndSettle();
        expect(key('postSheet'), findsNothing);
        expect(key('needsPost'), findsNothing);
        expect(key('needsClosedNote'), findsOneWidget);
        await h.finish();
      });
    });

    group('who may post', () {
      testWidgets('someone who is not on the list is invited to join first: no Post button, no gold; joining brings Post', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(listing: 'NONE'), route: needsRoute);
        expect(key('needsPost'), findsNothing);
        expect(goldButtons(tester), isEmpty);
        expect(find.text('Join the attendee list to post. Your name is shown with your post.'), findsOneWidget);
        expect(shown(tester), isNotEmpty, reason: 'they can still read');
        await tester.tap(key('needsJoin'));
        await tester.pumpAndSettle();
        expect(key('joinSheet'), findsOneWidget);
        await tester.tap(key('joinSubmit'));
        await tester.pumpAndSettle();
        expect(api.listed, [true]);
        expect(key('needsJoin'), findsNothing);
        expect(key('needsPost'), findsOneWidget);
        expect(goldButtons(tester).length, 1);
        await h.finish();
      });

      testWidgets('hidden is invited too; a person with no name is asked for one by the join sheet', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(listing: 'HIDDEN', more: (a) => a.profile = {...a.profile, 'displayName': ''}), route: needsRoute);
        await tester.tap(key('needsJoin'));
        await tester.pumpAndSettle();
        expect(key('joinNameField'), findsOneWidget);
        await tester.enterText(key('joinNameField'), 'Kyaw Kyaw');
        await tester.tap(key('joinSubmit'));
        await tester.pumpAndSettle();
        expect(api.saved.single['displayName'], 'Kyaw Kyaw');
        expect(key('needsPost'), findsOneWidget);
        await h.finish();
      });

      testWidgets('removed by the organizer: a note, no join, no Post', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(listing: 'REMOVED'), route: needsRoute);
        expect(key('needsPost'), findsNothing);
        expect(key('needsJoin'), findsNothing);
        expect(find.text('The organizer removed you from this list.'), findsOneWidget);
        await h.finish();
      });

      testWidgets('posting closed (the event has ended): no Post button and no gold button, a note says why; the posts can still be read', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(open: false), route: needsRoute);
        expect(key('needsPost'), findsNothing);
        expect(goldButtons(tester), isEmpty);
        expect(find.text('Posting has closed for this event.'), findsOneWidget);
        expect(shown(tester), ['p2', 'p3', 'p1']);
        await h.finish();
      });

      testWidgets('closed and not listed: no invitation either', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(open: false, listing: 'NONE'), route: needsRoute);
        expect(key('needsJoin'), findsNothing);
        expect(key('needsPost'), findsNothing);
        await h.finish();
      });

      testWidgets('the list has closed (410): "This list has closed." and no Post', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.readable = false), route: needsRoute);
        expect(find.text('This list has closed.'), findsWidgets);
        expect(find.textContaining(serverEnglish), findsNothing);
        expect(key('needsPost'), findsNothing);
        await h.finish();
      });

      testWidgets('after the readable window the guide has no Needs entry', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.readable = false), route: '/event/c1/guide');
        expect(key('communityNeedsEntry'), findsNothing);
        await h.finish();
      });

      testWidgets('the server says needs and leads went off: back to the guide', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.postsError = ApiException(404, serverEnglish, reasonCode: 'NEEDS_LEADS_OFF')), route: needsRoute);
        expect(key('guideList'), findsOneWidget);
        await h.finish();
      });
    });

    group('delete and report', () {
      testWidgets('my posts have Delete and no Report; other people\'s have Report and no Delete', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        expect(key('postDelete-p3'), findsOneWidget);
        expect(key('postReport-p3'), findsNothing);
        expect(key('postReported-p3'), findsNothing);
        expect(key('postReport-p1'), findsOneWidget);
        expect(key('postReport-p2'), findsOneWidget);
        expect(key('postDelete-p1'), findsNothing);
        await h.finish();
      });

      testWidgets('delete: the post is gone at once, while the call is still on its way, and stays gone', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.deleteGate = Completer()), route: needsRoute);
        await tester.tap(key('postDelete-p3'));
        await tester.pump();
        expect(shown(tester), ['p2', 'p1']);
        expect(api.deleteCalls, 1);
        // a refresh while the call is on its way must not bring it back
        h.container.invalidate(postsProvider((eventId: 'c1', kind: 'NEED')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(shown(tester), ['p2', 'p1']);
        api.deleteGate!.complete();
        await tester.pumpAndSettle();
        expect(shown(tester), ['p2', 'p1']);
        expect(api.posts.where((p) => p['id'] == 'p3'), isEmpty);
        await h.finish();
      });

      testWidgets('delete: the same post cannot be deleted twice', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.deleteGate = Completer()), route: needsRoute);
        await tester.tap(key('postDelete-p3'));
        await tester.pump();
        expect(key('postDelete-p3'), findsNothing);
        api.deleteGate!.complete();
        await tester.pumpAndSettle();
        expect(api.deleteCalls, 1);
        await h.finish();
      });

      testWidgets('delete fails: the post comes back where it was, with a message', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) {
          a.deleteError = ApiException(500, serverEnglish);
          a.deleteGate = Completer();
        }), route: needsRoute);
        await tester.tap(key('postDelete-p3'));
        await tester.pump();
        expect(shown(tester), ['p2', 'p1']);
        api.deleteGate!.complete();
        await tester.pumpAndSettle();
        expect(shown(tester), ['p2', 'p3', 'p1']);
        expect(find.text('The post could not be deleted. It is back in the list.'), findsOneWidget);
        expect(find.textContaining(serverEnglish), findsNothing);
        expect(key('postDelete-p3'), findsOneWidget, reason: 'it can be tried again');
        await h.finish();
      });

      testWidgets('delete of a post that is already gone (404) stays gone, quietly', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.deleteError = ApiException(404, 'Not found')), route: needsRoute);
        await tester.tap(key('postDelete-p3'));
        await tester.pumpAndSettle();
        expect(shown(tester), ['p2', 'p1']);
        expect(find.text('The post could not be deleted. It is back in the list.'), findsNothing);
        await h.finish();
      });

      testWidgets('deleting frees the count in the guide entry', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(), route: '/event/c1/guide');
        await h.go(needsRoute);
        await tester.tap(key('postDelete-p3'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        await reveal(tester, key('communityNeedsEntry'));
        expect(find.text('Needs and leads (4)'), findsOneWidget);
        await h.finish();
      });

      testWidgets('report: asks first, sends the reason, and then shows "Reported" with no way to report again', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        await tester.tap(key('postReport-p1'));
        await tester.pumpAndSettle();
        expect(key('reportDialog'), findsOneWidget);
        expect(api.reportCalls, 0);
        await tester.enterText(key('reportReason'), 'Spam');
        expect(goldButtons(tester).where((e) => e.widget.key == const Key('reportSend')), isEmpty);
        await tester.tap(key('reportSend'));
        await tester.pumpAndSettle();
        expect(api.reports, [('p1', 'Spam')]);
        expect(key('reportDialog'), findsNothing);
        expect(key('postReport-p1'), findsNothing);
        expect(key('postReported-p1'), findsOneWidget);
        expect(find.text('Reported'), findsOneWidget);
        expect(find.text('Thank you. The organizer will review this post.'), findsOneWidget);
        expect(shown(tester), contains('p1'), reason: 'the post stays visible to the reporter');
        await h.finish();
      });

      testWidgets('report without a reason sends none; cancel sends nothing', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        await tester.tap(key('postReport-p2'));
        await tester.pumpAndSettle();
        await tester.tap(key('reportCancel'));
        await tester.pumpAndSettle();
        expect(api.reportCalls, 0);
        expect(key('postReport-p2'), findsOneWidget);
        await tester.tap(key('postReport-p2'));
        await tester.pumpAndSettle();
        await tester.tap(key('reportSend'));
        await tester.pumpAndSettle();
        expect(api.reports, [('p2', null)]);
        await h.finish();
      });

      testWidgets('a post I already reported (an earlier visit) shows "Reported" from the start', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(posts: [post('r1', 'NEED', 'Reported one', person('u-bo', 'Bo Bo'), reported: true)]), route: needsRoute);
        expect(key('postReported-r1'), findsOneWidget);
        expect(key('postReport-r1'), findsNothing);
        await h.finish();
      });

      testWidgets('ALREADY_REPORTED (reported from another phone) is said in our words and the post shows "Reported"', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.reportError = ApiException(409, serverEnglish, reasonCode: 'ALREADY_REPORTED')), route: needsRoute);
        await tester.tap(key('postReport-p1'));
        await tester.pumpAndSettle();
        await tester.tap(key('reportSend'));
        await tester.pumpAndSettle();
        expect(find.text('You already reported this post.'), findsOneWidget);
        expect(find.textContaining(serverEnglish), findsNothing);
        expect(key('postReported-p1'), findsOneWidget);
        await h.finish();
      });

      testWidgets('report fails: a message, and it can be tried again', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.reportError = ApiException(429, serverEnglish)), route: needsRoute);
        await tester.tap(key('postReport-p1'));
        await tester.pumpAndSettle();
        await tester.tap(key('reportSend'));
        await tester.pumpAndSettle();
        expect(find.text('You are posting too fast. Wait a minute and try again.'), findsNothing, reason: 'that wording is for posting');
        expect(find.text('Too many requests. Try again in a moment.'), findsOneWidget, reason: 'a 429 is not a connection problem');
        expect(find.textContaining(serverEnglish), findsNothing);
        expect(key('postReport-p1'), findsOneWidget);
        api.reportError = null;
        await tester.tap(key('postReport-p1'));
        await tester.pumpAndSettle();
        await tester.tap(key('reportSend'));
        await tester.pumpAndSettle();
        expect(key('postReported-p1'), findsOneWidget);
        await h.finish();
      });

      testWidgets('reporting a post that has gone (404) removes it', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        api.posts = [for (final p in api.posts) if (p['id'] != 'p1') p];
        await tester.tap(key('postReport-p1'));
        await tester.pumpAndSettle();
        await tester.tap(key('reportSend'));
        await tester.pumpAndSettle();
        expect(shown(tester), ['p2', 'p3']);
        expect(find.text('That post is gone.'), findsOneWidget);
        await h.finish();
      });
    });

    group('offline and privacy', () {
      testWidgets('with no connection the page says "Connect to see this" and fetches nothing', (tester) async {
        final prefs = seedPrefs(tickets: [ticketJson('tk-c1', 'c1')], saved: {'c1': (communityEvent('c1', extra: {'needsLeads': true}), const [], base)});
        final (h, api) = await pumpPosts(tester, prefs: prefs, setup: (a) {
          a.offline = true;
          a.tickets = [ticketJson('tk-c1', 'c1')];
        }, route: needsRoute);
        expect(find.text('Connect to see this'), findsOneWidget);
        expect(find.byType(TabBar), findsNothing);
        expect(api.postsCalls, 0);
        await h.finish();
      });

      testWidgets('losing the connection while on the page: a message and Try again, which works once back', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.postsNetwork = true), route: needsRoute);
        expect(find.text('Connect to see this'), findsOneWidget);
        expect(key('needsPost'), findsOneWidget, reason: 'the state itself was fetched');
        api.postsNetwork = false;
        await tester.tap(key('needsRetry-NEED'));
        await tester.pumpAndSettle();
        expect(shown(tester), ['p2', 'p3', 'p1']);
        await h.finish();
      });

      testWidgets('posts are never written to disk', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        await openTab(tester, 'OFFER');
        String disk() => h.prefs.getKeys().map((k) => '$k=${h.prefs.get(k)}').join('\n');
        for (final secret in ['Need a booth designer', 'Free ride share', 'Aye Chan', 'Bo Bo', 'Cho Cho', 'rice supplier', 'u-aye']) {
          expect(disk(), isNot(contains(secret)), reason: secret);
        }
        await h.finish();
      });

      testWidgets('sign-out drops the posts and the screen; nothing of them is on disk', (tester) async {
        final (h, _) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        final c = h.container;
        expect(c.exists(postsProvider((eventId: 'c1', kind: 'NEED'))), isTrue);
        await c.read(sessionProvider.notifier).signOut();
        await tester.pumpAndSettle();
        expect(c.exists(postsProvider((eventId: 'c1', kind: 'NEED'))), isFalse);
        expect(c.exists(postsProvider((eventId: 'c1', kind: 'OFFER'))), isFalse);
        expect(find.text('Need a booth designer'), findsNothing);
        expect(find.text('Aye Chan'), findsNothing);
        String disk() => h.prefs.getKeys().map((k) => '$k=${h.prefs.get(k)}').join('\n');
        for (final secret in ['Need a booth designer', 'Aye Chan', 'rice supplier', 'u-aye']) {
          expect(disk(), isNot(contains(secret)), reason: secret);
        }
        await h.finish();
      });

      testWidgets('a different person signing in finds none of the previous one\'s posts and is asked again', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
        final c = h.container;
        final before = api.postsCalls;
        api.meId = 'u2';
        api.posts = [post('z1', 'NEED', 'Only the new person sees this', bo)];
        api.listing = 'NONE';
        await c.read(sessionProvider.notifier).signedIn(userId: 'u2');
        await tester.pumpAndSettle();
        expect(find.text('Need a booth designer'), findsNothing);
        expect(api.postsCalls, greaterThan(before));
        expect(find.text('Only the new person sees this'), findsOneWidget);
        expect(key('needsPost'), findsNothing, reason: 'the new person is not listed');
        await h.finish();
      });

      testWidgets('a page that arrives after sign-out is not kept', (tester) async {
        final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: '/event/c1/guide');
        final c = h.container;
        final k = (eventId: 'c1', kind: 'NEED');
        api.postsGate = Completer();
        final sub = c.listen(postsProvider(k), (_, __) {});
        addTearDown(sub.close);
        await tester.pump();
        await c.read(sessionProvider.notifier).signOut();
        await tester.pumpAndSettle();
        api.postsGate!.complete();
        await tester.pumpAndSettle();
        expect(c.read(postsProvider(k)).value?.items ?? const [], isEmpty, reason: 'what arrived for the person who left is dropped');
        await h.finish();
      });
    });
  });

  // ───── Another person's data is never read ─────

  group("another person's data", () {
    // The previous value of a provider survives a rebuild and an error (Riverpod keeps it), so what belongs to another person must be
    // recognised by its owner: read straight from the providers, with the new person's fetch held open, failing, and after sign-out.
    final k = (eventId: 'c1', kind: 'NEED');
    final pk = (eventId: 'c1', q: '');
    final personKey = (eventId: 'c1', userId: 'u-aye');

    final providers = <String, ({Future<Object?> Function(ProviderContainer) warm, Object? Function(ProviderContainer) read})>{
      'posts': (warm: (c) => c.read(postsProvider(k).future), read: (c) => c.read(postsProvider(k)).value),
      'people': (warm: (c) => c.read(peopleProvider(pk).future), read: (c) => c.read(peopleProvider(pk)).value),
      'person page': (warm: (c) => c.read(personProvider(personKey).future), read: (c) => c.read(personProvider(personKey)).value),
      'community state': (warm: (c) => c.read(communityStateProvider('c1').future), read: (c) => c.read(communityStateProvider('c1')).value),
      'my profile': (warm: (c) => c.read(myProfileProvider.future), read: (c) => c.read(myProfileProvider).value),
      'where I am listed': (warm: (c) => c.read(myListingsProvider.future), read: (c) => c.read(myListingsProvider).value),
    };

    Future<(Harness, PostsApi, ProviderContainer)> warmed(WidgetTester tester, String name) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.persons['u-aye'] = {...aye, 'contacts': <Map<String, dynamic>>[]}), route: '/event/c1/guide');
      final c = h.container;
      final p = providers[name]!;
      final subs = [
        c.listen(postsProvider(k), (_, __) {}),
        c.listen(peopleProvider(pk), (_, __) {}),
        c.listen(personProvider(personKey), (_, __) {}),
        c.listen(communityStateProvider('c1'), (_, __) {}),
        c.listen(myProfileProvider, (_, __) {}),
        c.listen(myListingsProvider, (_, __) {}),
      ];
      addTearDown(() {
        for (final s in subs) {
          s.close();
        }
      });
      await p.warm(c);
      expect(ownedValue(p.read(c), c.read(communityUserProvider)), isNotNull, reason: 'the first person sees their own data');
      return (h, api, c);
    }

    for (final name in providers.keys) {
      testWidgets('$name: with the next person\'s fetch held open the old person\'s value is not read', (tester) async {
        final (h, api, c) = await warmed(tester, name);
        api.hold = Completer();
        api.meId = 'u2';
        await c.read(sessionProvider.notifier).signedIn(userId: 'u2');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(c.read(communityUserProvider), 'u2');
        expect(ownedValue(providers[name]!.read(c), c.read(communityUserProvider)), isNull);
        api.hold!.complete();
        await h.finish();
      });

      testWidgets('$name: when the next person\'s fetch fails the old person\'s value is not read either', (tester) async {
        final (h, api, c) = await warmed(tester, name);
        api.failAll = true;
        api.meId = 'u2';
        await c.read(sessionProvider.notifier).signedIn(userId: 'u2');
        await tester.pumpAndSettle();
        expect(ownedValue(providers[name]!.read(c), c.read(communityUserProvider)), isNull);
        await h.finish();
      });

      testWidgets('$name: after sign-out nothing is read', (tester) async {
        final (h, _, c) = await warmed(tester, name);
        await c.read(sessionProvider.notifier).signOut();
        await tester.pumpAndSettle();
        expect(ownedValue(providers[name]!.read(c), c.read(communityUserProvider)), isNull);
        await h.finish();
      });
    }

    testWidgets("the guide's community state and companies are not read for another person", (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(holderCompanies: [lotus]), route: '/event/c1/guide');
      final c = h.container;
      final sub = c.listen(guideProvider('c1'), (_, __) {});
      addTearDown(sub.close);
      final mine = guideFor(c.read(guideProvider('c1')).value, c.read(communityUserProvider));
      expect(mine?.community, isNotNull);
      expect(mine?.companies, isNotEmpty);
      api.eventGate = Completer();
      api.meId = 'u2';
      await c.read(sessionProvider.notifier).signedIn(userId: 'u2');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(c.read(communityUserProvider), 'u2');
      expect(guideFor(c.read(guideProvider('c1')).value, c.read(communityUserProvider)), isNull);
      api.eventGate!.complete();
      await h.finish();
    });

    testWidgets("photos of the previous person are not read for the next", (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
      final c = h.container;
      const path = '/v1/me/events/c1/attendees/u-aye/photo?v=1';
      await c.read(privatePhotoProvider.notifier).load(path);
      expect(c.read(privatePhotoProvider.notifier).bytesFor(path), isNotNull);
      api.hold = Completer();
      api.meId = 'u2';
      await c.read(sessionProvider.notifier).signedIn(userId: 'u2');
      await tester.pump();
      expect(c.read(privatePhotoProvider.notifier).bytesFor(path), isNull);
      api.hold!.complete();
      await h.finish();
    });
  });

  // ───── Review fixes ─────

  group('review fixes', () {
    testWidgets('leaving the screen while a report is on its way does not throw', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.reportGate = Completer()), route: needsRoute);
      await tester.tap(key('postReport-p1'));
      await tester.pumpAndSettle();
      await tester.tap(key('reportSend'));
      await tester.pump();
      await tester.pageBack(); // away from the page; its lists are dropped
      await tester.pumpAndSettle();
      api.reportGate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await h.finish();
    });

    testWidgets('a post I deleted does not come back from a refresh that was asked for before the delete', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
      api.postsGate = Completer();
      h.container.invalidate(postsProvider((eventId: 'c1', kind: 'NEED'))); // asked now: the server still has p3
      await tester.pump();
      await tester.tap(key('postDelete-p3'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(api.posts.where((p) => p['id'] == 'p3'), isEmpty);
      api.postsGate!.complete();
      await tester.pumpAndSettle();
      expect(shown(tester), ['p2', 'p1']);
      await h.finish();
    });

    testWidgets('"Show more" does not bring back a post I deleted', (tester) async {
      final many = [for (var i = 0; i < 4; i++) post('n$i', 'NEED', 'Need number $i', me, minutesAgo: i + 1, mine: true)];
      final (h, api) = await pumpPosts(tester, setup: postsSetup(posts: many, more: (a) => a.postPageSize = 2), route: needsRoute);
      await tester.tap(key('postDelete-n0'));
      await tester.pumpAndSettle();
      await seeNeeds(tester, key('needsMore-NEED'));
      await tester.tap(key('needsMore-NEED'));
      await tester.pumpAndSettle();
      expect(shown(tester), isNot(contains('n0')));
      expect(api.posts.length, 3);
      await h.finish();
    });

    testWidgets('a double tap on Delete deletes once and says nothing', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.deleteGate = Completer()), route: needsRoute);
      await tester.tap(key('postDelete-p3'));
      await tester.tap(key('postDelete-p3'), warnIfMissed: false);
      await tester.pump();
      api.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(api.deleteCalls, 1);
      expect(find.text('The post could not be deleted. It is back in the list.'), findsNothing);
      expect(shown(tester), ['p2', 'p1']);
      await h.finish();
    });

    testWidgets('a report refused because needs and leads went off says so, keeps the post and asks the state again', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(more: (a) => a.reportError = ApiException(404, serverEnglish, reasonCode: 'NEEDS_LEADS_OFF')), route: needsRoute);
      final before = api.communityCalls;
      await tester.tap(key('postReport-p1'));
      await tester.pumpAndSettle();
      await tester.tap(key('reportSend'));
      await tester.pumpAndSettle();
      expect(find.text('Needs and leads is not available for this event.'), findsOneWidget);
      expect(find.text('That post is gone.'), findsNothing);
      expect(shown(tester), contains('p1'));
      expect(api.communityCalls, greaterThan(before));
      await h.finish();
    });

    for (final lang in ['en', 'my']) {
      testWidgets('long page titles take two lines and the bar grows with the text, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final (h, _) = await pumpPosts(tester, lang: lang, setup: postsSetup(holderCompanies: [lotus]));
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        for (final route in [needsRoute, companiesRoute, '/event/c1/guide/attendees']) {
          await h.go(route);
          final title = find.descendant(of: find.byType(AppBar), matching: find.byType(Text)).first;
          expect(tester.widget<Text>(title).maxLines, 2, reason: route);
          expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis, reason: route);
        }
        await h.finish();
      });
    }

    testWidgets('a post made while the other tab is still being fetched shows in that tab', (tester) async {
      final (h, api) = await pumpPosts(tester, setup: postsSetup(), route: needsRoute);
      api.postsGate = Completer();
      await tester.tap(key('needsTab-OFFER')); // fetching (a spinner that never settles); the server's answer is taken now, before the post
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(key('needsTab-NEED'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(key('needsPost'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(key('postKind-OFFER'));
      await tester.pump();
      await typePost(tester, 'A late offer');
      await tester.tap(key('postSubmit'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      api.postsGate!.complete();
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('needsList-OFFER'), matching: find.text('A late offer')), findsOneWidget);
      await h.finish();
    });
  });

  // ───── Run-through fixes ─────

  group('run-through fixes', () {
    for (final lang in ['en', 'my']) {
      testWidgets('the report reason has its own wrapping label (not a floating one that is cut off) at 2x, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final (h, _) = await pumpPosts(tester, lang: lang, setup: postsSetup(), route: needsRoute);
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        await seeNeeds(tester, key('postReport-p1'));
        await tester.tap(key('postReport-p1'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(key('reportReason')).decoration!.labelText, isNull);
        final label = find.descendant(of: key('reportDialog'), matching: find.byWidgetPredicate((w) => w is Text && w.data == (lang == 'en' ? 'Reason (optional)' : 'အကြောင်းရင်း (မဖြည့်လည်းရ)')));
        expect(label, findsOneWidget);
        expect(tester.widget<Text>(label).maxLines, isNull);
        expect(tester.getSize(label).width, lessThanOrEqualTo(tester.getSize(key('reportReason')).width + 1));
        await h.finish();
      });

      testWidgets('my profile: the short line is several lines with a counter that stops at 160, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final (h, api) = await pumpPosts(tester, lang: lang, setup: postsSetup(more: (a) => a.profile = {...a.profile, 'headline': 'I help growers and buyers meet before the harvest season starts every year', 'showHeadline': true}));
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        await h.go('/profile/me');
        await see2(tester, key('profileHeadlineField'));
        final field = tester.widget<TextField>(key('profileHeadlineField'));
        expect(field.minLines, 2);
        expect(field.maxLines, greaterThanOrEqualTo(3));
        expect(find.descendant(of: key('profileHeadlineField'), matching: find.byType(EditableText)), findsOneWidget);
        await tester.enterText(key('profileHeadlineField'), 'မြန်မာ' * 40); // 240 code points
        await tester.pump();
        expect(tester.widget<Text>(key('profileHeadlineCounter')).data, lang == 'en' ? '160/160' : '၁၆၀/၁၆၀');
        // it shows more than one line: taller than a single-line field
        expect(tester.getSize(find.descendant(of: key('profileHeadlineField'), matching: find.byType(EditableText))).height, greaterThan(60), reason: 'two lines of 2x text, not one');
        expect(api.saved, isEmpty);
        await h.finish();
      });
    }

    testWidgets('the person page gives every contact kind an icon', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(more: (a) {
        a.persons['u-aye'] = {...aye, 'contacts': [contact('EMAIL', 'aye@example.com'), contact('PHONE', '+95 9 7900 12345'), contact('LINK', 'https://example.com/aye'), contact('PHONE', 'not a number')]};
      }), route: '/event/c1/guide/attendee/u-aye');
      for (final i in [0, 1, 2, 3]) {
        expect(find.descendant(of: key('personPage'), matching: find.byIcon(const [Icons.mail_outline, Icons.call_outlined, Icons.open_in_new, Icons.call_outlined][i])), findsWidgets);
      }
      expect(find.byIcon(Icons.call_outlined), findsNWidgets(2));
      expect(find.byIcon(Icons.mail_outline), findsOneWidget);
      expect(find.byIcon(Icons.open_in_new), findsOneWidget);
      await h.finish();
    });
  });

  // ───── Search ─────

  group('search', () {
    testWidgets('in the guide the companies are found, holders-only ones included; a hit opens the company; people and posts never', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(holderCompanies: [lotus, mandalay]), route: '/event/c1/guide');
      await tester.tap(key('eventSearchAction'));
      await tester.pumpAndSettle();
      await tester.enterText(key('eventSearchField'), 'lotus');
      await tester.pumpAndSettle();
      expect(key('searchGroup-company'), findsOneWidget);
      expect(find.text('Companies'), findsOneWidget);
      expect(key('searchHit-company-0'), findsOneWidget);
      for (final q in ['Aye Chan', 'Bo Bo', 'rice supplier', 'booth designer', 'aye@example.com']) {
        await tester.enterText(key('eventSearchField'), q);
        await tester.pumpAndSettle();
        expect(key('searchGroup-company'), findsNothing, reason: q);
        expect(key('eventSearchNoResults'), findsOneWidget, reason: 'nothing of people or posts is searched: $q');
      }
      await tester.enterText(key('eventSearchField'), 'dried fish');
      await tester.pumpAndSettle();
      await tester.tap(key('searchHit-company-1'));
      await tester.pumpAndSettle();
      expect(key('companyPage'), findsOneWidget);
      expect(textOf(tester, 'companyName'), 'Mandalay Foods');
      await h.finish();
    });

    testWidgets('in the guide, an event with only companies is searchable', (tester) async {
      final (h, _) = await pumpPosts(tester, setup: postsSetup(needs: false, holderCompanies: [lotus]), route: '/event/c1/guide');
      expect(key('eventSearchAction'), findsOneWidget);
      await h.finish();
    });

    testWidgets('on the public page they are found when public, and the hit opens the public company page', (tester) async {
      await pumpNotice(tester, {...optInExtraPublic, 'companies': [lotus]}, signedIn: false);
      await tester.tap(key('eventSearchAction'));
      await tester.pumpAndSettle();
      await tester.enterText(key('eventSearchField'), 'maps');
      await tester.pumpAndSettle();
      expect(key('searchHit-company-0'), findsOneWidget);
      await tester.tap(key('searchHit-company-0'));
      await tester.pumpAndSettle();
      expect(key('companyPage'), findsOneWidget);
      expect(find.text('We make maps for delivery riders.'), findsOneWidget);
    });

    testWidgets('on the public page, companies that are not public are neither shown nor searchable', (tester) async {
      await pumpNotice(tester, {...optInExtraPublic, 'companiesPublic': false, 'companies': [lotus]});
      expect(key('eventSearchAction'), findsNothing, reason: 'nothing else on this event to search');
      expect(key('eventSearchActionPinned'), findsNothing);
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

  final longCompany = company('long', 'Golden Valley Agricultural Machinery and Trading Company Limited',
      nameMy: 'ရွှေချိုင့်ဝှမ်း စိုက်ပျိုးရေးစက်ကိရိယာနှင့် ကုန်သွယ်ရေး ကုမ္ပဏီလီမိတက်',
      label: 'Platinum sponsor of the whole conference',
      labelMy: 'ညီလာခံတစ်ခုလုံး၏ ပလက်တီနမ် စပွန်ဆာ',
      desc: 'We have been importing and servicing tractors, pumps and milling machines for growers across the delta and the dry zone for more than forty years, and we bring spare parts to every event we attend.',
      descMy: 'မြစ်ဝကျွန်းပေါ်နှင့် ပိုင်းဒေသရှိ တောင်သူများအတွက် ထွန်စက်၊ ရေစုပ်စက်နှင့် ဆန်ကြိတ်စက်များကို နှစ်ငါးဆယ်နီးပါး တင်သွင်းပြီး ပြုပြင်ပေးလျက်ရှိသည်။',
      website: 'https://goldenvalley-trading.example.com/events/yangon-food-fair/our-stand/hall-b');
  final longAuthor = person('u-long', 'Daw Khin Thida Aung Myint Soe', company: 'Golden Valley Agricultural Machinery and Trading Company Limited', jobTitle: 'Deputy Director of International Partnerships and Supply');
  const longText =
      'Looking for a cold-chain trucking partner who can move chilled fish from Pathein to Yangon overnight twice a week, with temperature logs and a driver who speaks Burmese and some English, starting next month.';
  final longPosts = [
    post('l1', 'NEED', longText, longAuthor, minutesAgo: 3),
    post('l2', 'NEED', 'Short one', person('u-bo', 'Bo Bo'), minutesAgo: 6, reported: true),
    post('l3', 'NEED', longText, me, minutesAgo: 9, mine: true),
    post('l4', 'OFFER', longText, longAuthor, minutesAgo: 3),
    post('l5', 'OFFER', longText, me, minutesAgo: 9, mine: true),
  ];

  final sweep = <String, ({String route, Future<void> Function(WidgetTester)? then, void Function(PostsApi)? more, bool signedOut})>{
    'companies list': (route: companiesRoute, then: null, more: null, signedOut: false),
    'companies list, filtered': (route: companiesRoute, then: (t) async {
      await t.tap(key('companyFilter-all'));
      await t.pumpAndSettle();
    }, more: null, signedOut: false),
    'company page': (route: '/event/c1/guide/company/long', then: null, more: null, signedOut: false),
    'company page, no link': (route: '/event/c1/guide/company/co4', then: null, more: null, signedOut: false),
    'guide community block': (route: '/event/c1/guide', then: (t) => reveal(t, key('communityCompaniesEntry')), more: null, signedOut: false),
    'needs, looking for': (route: needsRoute, then: null, more: null, signedOut: false),
    'needs, offering': (route: needsRoute, then: (t) => openTab(t, 'OFFER'), more: null, signedOut: false),
    'needs, empty': (route: needsRoute, then: (t) => openTab(t, 'OFFER'), more: (a) => a.posts = [], signedOut: false),
    'needs, not on the list': (route: needsRoute, then: null, more: (a) {
      a.listing = 'NONE';
      a.source = null;
    }, signedOut: false),
    'needs, closed': (route: needsRoute, then: null, more: (a) => a.postingOpen = false, signedOut: false),
    'needs, connection lost': (route: needsRoute, then: null, more: (a) => a.postsNetwork = true, signedOut: false),
    'post sheet': (route: needsRoute, then: (t) async {
      await t.tap(key('needsPost'));
      await t.pumpAndSettle();
      await t.enterText(key('postField'), longText);
      await t.pump();
    }, more: null, signedOut: false),
    'post sheet, refused': (route: needsRoute, then: (t) async {
      await t.tap(key('needsPost'));
      await t.pumpAndSettle();
      await t.enterText(key('postField'), longText);
      await t.ensureVisible(key('postSubmit'));
      await t.pumpAndSettle();
      await t.tap(key('postSubmit'));
      await t.pumpAndSettle();
      expect(key('postError'), findsOneWidget);
      expect(key('postJoin'), findsOneWidget);
    }, more: (a) => a.createError = ApiException(403, 'x', reasonCode: 'JOIN_FIRST'), signedOut: false),
    'report dialog': (route: needsRoute, then: (t) async {
      await t.ensureVisible(key('postReport-l1'));
      await t.pumpAndSettle();
      await t.tap(key('postReport-l1'));
      await t.pumpAndSettle();
      await t.enterText(key('reportReason'), 'This is an advertisement for something else entirely and it keeps being posted again');
      await t.pump();
    }, more: null, signedOut: false),
    'report refused': (route: needsRoute, then: (t) async {
      await t.ensureVisible(key('postReport-l1'));
      await t.pumpAndSettle();
      await t.tap(key('postReport-l1'));
      await t.pumpAndSettle();
      await t.tap(key('reportSend'));
      await t.pumpAndSettle();
    }, more: (a) => a.reportError = ApiException(500, 'x'), signedOut: false),
  };

  for (final lang in ['en', 'my']) {
    for (final entry in sweep.entries) {
      testWidgets('large text: ${entry.key} has no overflow at 390x844, scale 2.0, $lang', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = entry.value;
        final errors = <String>[];
        final (h, _) = await pumpPosts(
          tester,
          lang: lang,
          setup: postsSetup(holderCompanies: [longCompany, lotus, mandalay, plain], posts: longPosts, more: c.more),
        );
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        final previous = FlutterError.onError;
        FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('/lib/') || l.contains('package:user_app')).take(6).join(' / '));
        try {
          await h.go(c.route);
          await tester.pump(const Duration(milliseconds: 600));
          expect(errors, isEmpty, reason: 'opened');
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

    testWidgets('large text: the public companies list, company page and the event page entry have no overflow at 390x844, scale 2.0, $lang', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.toDiagnosticsNode().toStringDeep().split('\n').where((l) => l.contains('overflowed') || l.contains('/lib/') || l.contains('package:user_app')).take(6).join(' / '));
      try {
        await pumpNotice(tester, {...optInExtraPublic, 'companies': [longCompany, lotus]}, lang: lang, signedIn: false);
        tester.view.physicalSize = const Size(390 * 3, 844 * 3);
        await revealEventEntry(tester, 'eventCompaniesEntry');
        expect(errors, isEmpty, reason: 'event page');
        await tester.tap(key('eventCompaniesEntry'));
        await tester.pumpAndSettle();
        await scrollThrough(tester);
        expect(errors, isEmpty, reason: 'list');
        await tester.tap(key('company-long'));
        await tester.pumpAndSettle();
        await scrollThrough(tester);
        expect(errors, isEmpty, reason: 'company page');
      } finally {
        FlutterError.onError = previous;
      }
    });
  }
}

const optInExtraPublic = {'community': true, 'attendeeListMode': 'OPT_IN', 'needsLeads': false, 'companiesPublic': true};

/// Pushes a route on the app's router from a test that has no harness.
Future<void> pushRoute(WidgetTester tester, String route) async {
  GoRouter.of(tester.element(find.byType(Scaffold).first)).push(route);
  await tester.pumpAndSettle();
}
