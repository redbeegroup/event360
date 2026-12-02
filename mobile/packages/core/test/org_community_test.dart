import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _Script implements HttpClientAdapter {
  _Script(this.body, {this.bytes});
  final String body;
  final List<int>? bytes;
  final seen = <String>[];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? s, Future<void>? c) async {
    seen.add('${o.method} ${o.uri.path}${o.uri.hasQuery ? '?${o.uri.query}' : ''} ${o.data ?? ''}');
    if (bytes != null) return ResponseBody.fromBytes(bytes!, 200, headers: {Headers.contentTypeHeader: ['image/jpeg']});
    return ResponseBody.fromString(body, 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

(Event360Api, _Script) api(Object body, {List<int>? bytes}) {
  final a = _Script(jsonEncode(body), bytes: bytes);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = a;
  return (Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), MemoryTokenStore(), dio: dio), a);
}

const org = '11111111-1111-4111-8111-111111111111';
const ev = '22222222-2222-4222-8222-222222222222';
const user = '33333333-3333-4333-8333-333333333333';
const photo = '/v1/organizations/$org/events/$ev/community/attendees/$user/photo?v=abc_DEF-123';

void main() {
  test('StaffPerson: a listed person keeps what the server showed', () {
    final p = StaffPerson.fromJson({
      'userId': 'u1',
      'name': 'Aye Aye',
      'company': 'Acme',
      'jobTitle': 'CTO',
      'headline': 'Hello',
      'photoUrl': photo,
      'listedByDefault': true,
      'state': 'LISTED',
      'source': 'DEFAULT',
      'visible': true,
      'removedAt': null,
    });
    expect(p.name, 'Aye Aye');
    expect(p.company, 'Acme');
    expect(p.jobTitle, 'CTO');
    expect(p.headline, 'Hello');
    expect(p.photoUrl, photo);
    expect(p.listedByDefault, isTrue);
    expect(p.removed, isFalse);
    expect(p.contacts, isEmpty, reason: 'contacts come only from the one-person call');
  });

  test('StaffPerson: a removed person is bare, whatever the server sent', () {
    final p = StaffPerson.fromJson({
      'userId': 'u2',
      'name': 'Zaw',
      'company': 'Secret Ltd',
      'jobTitle': 'Boss',
      'headline': 'x',
      'photoUrl': photo,
      'contacts': [
        {'kind': 'EMAIL', 'value': 'a@b.c', 'label': null},
      ],
      'listedByDefault': false,
      'state': 'REMOVED',
      'source': 'JOINED',
      'visible': false,
      'removedAt': '2026-12-01T04:00:00.000Z',
    });
    expect(p.removed, isTrue);
    expect(p.name, 'Zaw');
    expect(p.company, isNull);
    expect(p.jobTitle, isNull);
    expect(p.headline, isNull);
    expect(p.photoUrl, isNull);
    expect(p.contacts, isEmpty);
    expect(p.removedAt, DateTime.utc(2026, 12, 1, 4));
  });

  test('StaffPerson: contacts of the one-person call, label optional; missing keys are safe', () {
    final p = StaffPerson.fromJson({
      'userId': 'u1',
      'name': 'Aye',
      'state': 'LISTED',
      'contacts': [
        {'kind': 'EMAIL', 'value': 'aye@example.com', 'label': 'Work'},
        {'kind': 'PHONE', 'value': '09 123', 'label': null},
      ],
    });
    expect(p.contacts.map((c) => c.value), ['aye@example.com', '09 123']);
    expect(p.contacts.first.label, 'Work');
    final bare = StaffPerson.fromJson({});
    expect(bare.name, '');
    expect(bare.contacts, isEmpty);
  });

  test('StaffPost: counts only (reasons are not read), marks and isLive', () {
    final p = StaffPost.fromJson({
      'id': 'p1',
      'kind': 'NEED',
      'body': 'Looking for a venue',
      'createdAt': '2026-12-01T04:00:00.000Z',
      'author': {'userId': 'u1', 'name': 'Aye', 'company': 'Acme', 'jobTitle': null, 'headline': null, 'photoUrl': null, 'listedByDefault': false, 'state': 'LISTED'},
      'removedAt': null,
      'deletedByAuthor': false,
      'reports': {'count': 3, 'reasons': ['spam', 'rude']},
    });
    expect(p.reportCount, 3);
    expect(p.isLive, isTrue);
    expect(p.author.canOpen, isTrue);
    expect(p.author.company, 'Acme');
    final removed = StaffPost.fromJson({
      'id': 'p2',
      'kind': 'OFFER',
      'body': 'b',
      'createdAt': '2026-12-01T04:00:00.000Z',
      'author': {'userId': 'u1', 'name': 'Aye', 'state': 'LISTED'},
      'removedAt': '2026-12-02T04:00:00.000Z',
      'deletedByAuthor': false,
      'reports': {'count': 0, 'reasons': []},
    });
    expect(removed.isLive, isFalse);
    final byAuthor = StaffPost.fromJson({
      'id': 'p3',
      'kind': 'OFFER',
      'body': 'b',
      'createdAt': '2026-12-01T04:00:00.000Z',
      'author': {'userId': 'u1', 'name': 'Aye', 'state': 'LISTED'},
      'removedAt': null,
      'deletedByAuthor': true,
    });
    expect(byAuthor.isLive, isFalse);
    expect(byAuthor.reportCount, 0);
  });

  test('StaffPostAuthor: opens only when listed and named; others keep only the name', () {
    for (final state in ['HIDDEN', 'REMOVED', 'NONE']) {
      final a = StaffPostAuthor.fromJson({'userId': 'u', 'name': 'Aye', 'company': 'Acme', 'jobTitle': 'x', 'headline': 'y', 'photoUrl': photo, 'state': state});
      expect(a.canOpen, isFalse, reason: state);
      expect(a.name, 'Aye');
      expect(a.company, isNull);
      expect(a.jobTitle, isNull);
      expect(a.headline, isNull);
      expect(a.photoUrl, isNull);
    }
    expect(StaffPostAuthor.fromJson({'userId': 'u', 'name': '', 'state': 'LISTED'}).canOpen, isFalse);
    expect(StaffPostAuthor.fromJson({'userId': 'u', 'name': 'A', 'state': 'LISTED'}).canOpen, isTrue);
  });

  test('staffPeople: one page, q and cursor as given, next cursor kept', () async {
    final (a, s) = api({
      'items': [
        {'userId': 'u1', 'name': 'Aye', 'state': 'LISTED', 'source': 'JOINED', 'visible': true},
      ],
      'nextCursor': 'abc',
    });
    final page = await a.staffPeople(org, ev, q: 'ay', cursor: 'c1');
    expect(s.seen.single, startsWith('GET /v1/organizations/$org/events/$ev/community/attendees?q=ay&cursor=c1'));
    expect(page.items.single.name, 'Aye');
    expect(page.nextCursor, 'abc');
    final (b, t) = api({'items': [], 'nextCursor': null});
    await b.staffPeople(org, ev);
    expect(t.seen.single, startsWith('GET /v1/organizations/$org/events/$ev/community/attendees '));
  });

  test('staffPerson, remove, restore and the posts calls use the staff routes', () async {
    final (a, s) = api({'userId': user, 'name': 'Aye', 'state': 'LISTED', 'source': 'JOINED', 'visible': true, 'contacts': []});
    final p = await a.staffPerson(org, ev, user);
    expect(s.seen.single, startsWith('GET /v1/organizations/$org/events/$ev/community/attendees/$user '));
    expect(p.name, 'Aye');

    final (b, t) = api({'userId': user, 'state': 'REMOVED', 'source': 'JOINED'});
    final l = await b.staffRemovePerson(org, ev, user);
    expect(t.seen.single, startsWith('POST /v1/organizations/$org/events/$ev/community/attendees/$user/remove'));
    expect(l.state, 'REMOVED');
    expect(l.source, 'JOINED');
    expect(l.userId, user);
    await b.staffRestorePerson(org, ev, user);
    expect(t.seen.last, startsWith('POST /v1/organizations/$org/events/$ev/community/attendees/$user/restore'));

    final (c, u) = api({'items': [], 'nextCursor': 'x'});
    final page = await c.staffPosts(org, ev, cursor: 'k');
    expect(u.seen.single, startsWith('GET /v1/organizations/$org/events/$ev/community/posts?cursor=k'));
    expect(page.nextCursor, 'x');

    final (d, v) = api({
      'id': 'p1',
      'kind': 'NEED',
      'body': 'b',
      'createdAt': '2026-12-01T04:00:00.000Z',
      'author': {'userId': 'u', 'name': 'A', 'state': 'LISTED'},
      'removedAt': '2026-12-02T04:00:00.000Z',
      'deletedByAuthor': false,
      'reports': {'count': 1, 'reasons': []},
    });
    final post = await d.staffRemovePost(org, ev, 'p1');
    expect(v.seen.single, startsWith('POST /v1/organizations/$org/events/$ev/community/posts/p1/remove'));
    expect(post.isLive, isFalse);
  });

  test('staffPhoto: bytes from the staff photo route only', () async {
    final (a, s) = api('', bytes: [1, 2, 3]);
    final b = await a.staffPhoto(photo);
    expect(b, Uint8List.fromList([1, 2, 3]));
    expect(s.seen.single, startsWith('GET /v1/organizations/$org/events/$ev/community/attendees/$user/photo?v=abc_DEF-123'));
    for (final bad in [
      '/v1/me/events/$ev/attendees/$user/photo?v=1',
      '/v1/organizations/$org/events/$ev/community/attendees/$user',
      '/v1/organizations/$org/events/$ev/community/posts/x/photo',
      '/v1/organizations/$org/events/$ev/community/attendees/$user/photo?v=1&x=2',
      '/v1/organizations/$org/events/$ev/community/attendees/../photo',
      '/v1/organizations/$org/events/$ev/community/attendees/%2e%2e/photo',
      'https://evil.example/v1/organizations/$org/events/$ev/community/attendees/$user/photo',
      '//evil.example/v1/organizations/$org/events/$ev/community/attendees/$user/photo',
    ]) {
      expect(() => a.staffPhoto(bad), throwsArgumentError, reason: bad);
    }
    expect(s.seen, hasLength(1), reason: 'nothing else was sent');
  });
}
