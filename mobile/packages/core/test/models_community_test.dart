import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'models_conference_test.dart' show eventJson;

Map<String, dynamic> companyJson([Map<String, dynamic> extra = const {}]) => {
      'id': 'c1',
      'name': 'Acme',
      'nameMy': null,
      'logoKey': 'k',
      'logoUrl': 'https://cdn/x.png',
      'description': 'Pumps',
      'descriptionMy': null,
      'website': 'https://acme.example',
      'label': 'Sponsor',
      'labelMy': null,
      'groupIds': ['g1'],
      ...extra,
    };

Map<String, dynamic> personJson([Map<String, dynamic> extra = const {}]) => {
      'userId': 'u1',
      'name': 'Ko Aung',
      'company': 'Acme',
      'jobTitle': null,
      'headline': null,
      'photoUrl': '/v1/me/events/e1/attendees/u1/photo?v=1',
      'listedByDefault': false,
      ...extra,
    };

void main() {
  group('EventSummary community fields', () {
    test('missing keys default off', () {
      final e = EventSummary.fromJson(eventJson());
      expect(e.community, isFalse);
      expect(e.attendeeListMode, 'OPT_IN');
      expect(e.needsLeads, isFalse);
      expect(e.companiesPublic, isFalse);
      expect(e.companies, isEmpty);
    });
    test('community false alone changes nothing else', () {
      final e = EventSummary.fromJson(eventJson(extra: {'community': false}));
      expect(e.community, isFalse);
      expect(e.companies, isEmpty);
    });
    test('present keys parse', () {
      final e = EventSummary.fromJson(eventJson(extra: {
        'community': true,
        'attendeeListMode': 'DEFAULT_LISTED',
        'needsLeads': true,
        'companiesPublic': true,
        'companies': [companyJson()],
      }));
      expect(e.community, isTrue);
      expect(e.attendeeListMode, 'DEFAULT_LISTED');
      expect(e.needsLeads, isTrue);
      expect(e.companiesPublic, isTrue);
      expect(e.companies.single.name, 'Acme');
    });
  });

  group('defensive parsing', () {
    test('a person with no name or id does not throw', () {
      final p = CommunityPerson.fromJson({'userId': 'u1', 'name': null});
      expect(p.name, '');
      expect(CommunityPerson.fromJson({}).userId, '');
    });
    test('a post whose author is null or missing its fields still parses', () {
      for (final author in [null, <String, dynamic>{}, {'userId': 'u', 'name': null}]) {
        final post = CommunityPost.fromJson({'id': 'p', 'kind': 'NEED', 'body': 'b', 'createdAt': '2027-01-15T03:00:00.000Z', 'author': author});
        expect(post.author.name, '');
      }
    });
    test('one malformed company is skipped, the event and the others load', () {
      final e = EventSummary.fromJson(eventJson(extra: {
        'companies': [
          companyJson(),
          {'oops': 1},
          'not a map',
          companyJson({'id': 'c2', 'name': 'Zeta'}),
        ],
      }));
      expect(e.companies.map((c) => c.id), ['c1', 'c2']);
    });
  });

  group('EventCompany', () {
    test('round trip; unknown keys such as logoKey are ignored', () {
      final c = EventCompany.fromJson(companyJson());
      expect(c.logoUrl, 'https://cdn/x.png');
      expect(c.groupIds, ['g1']);
      expect(EventCompany.fromJson(c.toJson()).toJson(), c.toJson());
      expect(c.toJson().containsKey('logoKey'), isFalse);
    });
    test('only id and name are required', () {
      final c = EventCompany.fromJson({'id': 'c', 'name': 'N'});
      expect(c.groupIds, isEmpty);
      expect(c.label, isNull);
    });
  });

  group('profile models', () {
    test('MyProfile of someone with no profile', () {
      final p = MyProfile.fromJson({'displayName': null, 'company': null, 'jobTitle': null, 'headline': null, 'photoUrl': null, 'contacts': [], 'showCompany': false, 'showJobTitle': false, 'showHeadline': false, 'showPhoto': false, 'exists': false});
      expect(p.exists, isFalse);
      expect(p.contacts, isEmpty);
    });
    test('MyProfile round trip with contacts', () {
      final j = {
        'displayName': 'Ko Aung',
        'company': 'Acme',
        'jobTitle': 'CTO',
        'headline': 'Hi',
        'photoUrl': '/v1/me/profile/photo?v=3',
        'contacts': [
          {'kind': 'EMAIL', 'value': 'a@b.co', 'label': null, 'show': true},
          {'kind': 'PHONE', 'value': '09 123', 'label': 'Work', 'show': false},
        ],
        'showCompany': true,
        'showJobTitle': false,
        'showHeadline': true,
        'showPhoto': true,
        'exists': true,
      };
      final p = MyProfile.fromJson(j);
      expect(p.contacts[1].show, isFalse);
      expect(p.contacts[1].label, 'Work');
      expect(MyProfile.fromJson(p.toJson()).toJson(), p.toJson());
    });
    test('missing keys do not throw', () {
      final p = MyProfile.fromJson({});
      expect(p.exists, isFalse);
      expect(p.showPhoto, isFalse);
    });
    test('a contact on the person route has no show flag and counts as shown', () {
      expect(ProfileContact.fromJson({'kind': 'LINK', 'value': 'https://x.example', 'label': null}).show, isTrue);
    });
  });

  group('community models', () {
    test('CommunityPerson without contacts (list rows)', () {
      final p = CommunityPerson.fromJson(personJson());
      expect(p.contacts, isEmpty);
      expect(p.listedByDefault, isFalse);
      expect(p.jobTitle, isNull);
    });
    test('CommunityPerson with contacts (person route)', () {
      final p = CommunityPerson.fromJson(personJson({'listedByDefault': true, 'contacts': [{'kind': 'EMAIL', 'value': 'a@b.co', 'label': null}]}));
      expect(p.listedByDefault, isTrue);
      expect(p.contacts.single.value, 'a@b.co');
    });
    test('CommunityState flattens the server shape', () {
      final s = CommunityState.fromJson({
        'listing': {'state': 'LISTED', 'source': 'DEFAULT'},
        'canJoin': false,
        'attendeeListMode': 'DEFAULT_LISTED',
        'needsLeads': true,
        'companiesPublic': false,
        'readable': true,
        'postingOpen': true,
        'counts': {'people': 12, 'needs': 3, 'offers': 4},
        'myOpenPosts': 2,
        'companies': [companyJson()],
      });
      expect(s.listingState, 'LISTED');
      expect(s.listingSource, 'DEFAULT');
      expect([s.people, s.needs, s.offers, s.myOpenPosts], [12, 3, 4, 2]);
      expect(s.companies.single.id, 'c1');
      expect(s.canJoin, isFalse);
    });
    test('CommunityState skips a malformed company instead of failing', () {
      final s = CommunityState.fromJson({
        'readable': true,
        'companies': [companyJson(), {'id': 5}, 'junk', null, companyJson()..['id'] = 'c2'],
      });
      expect(s.companies.map((c) => c.id), ['c1', 'c2']);
      expect(s.readable, isTrue);
    });
    test('CommunityState with nothing set is closed and empty', () {
      final s = CommunityState.fromJson({});
      expect(s.listingState, 'NONE');
      expect(s.listingSource, isNull);
      expect(s.attendeeListMode, 'OPT_IN');
      expect(s.readable, isFalse);
      expect(s.people, 0);
      expect(s.companies, isEmpty);
    });
    test('CommunityPost and CommunityPage', () {
      final post = CommunityPost.fromJson({
        'id': 'p1',
        'kind': 'NEED',
        'body': 'Looking for a printer',
        'createdAt': '2027-01-15T03:00:00.000Z',
        'author': personJson(),
        'mine': true,
        'reportedByMe': false,
      });
      expect(post.createdAt, DateTime.utc(2027, 1, 15, 3));
      expect(post.author.name, 'Ko Aung');
      expect(post.mine, isTrue);
      final page = CommunityPage<CommunityPost>.fromJson({'items': [], 'nextCursor': null}, CommunityPost.fromJson);
      expect(page.items, isEmpty);
      expect(page.nextCursor, isNull);
    });
  });

  group('ApiException.isGone', () {
    test('410 only', () {
      expect(ApiException(410, 'x').isGone, isTrue);
      expect(ApiException(404, 'x').isGone, isFalse);
    });
  });
}
