import 'dart:convert' show jsonEncode;
import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _Script implements HttpClientAdapter {
  _Script(this.body);
  final String body;
  final seen = <String>[];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? s, Future<void>? c) async {
    seen.add('${o.method} ${o.uri.path}${o.uri.hasQuery ? '?${o.uri.query}' : ''} ${o.data ?? ''}');
    return ResponseBody.fromString(body, 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

(Event360Api, _Script) api(String body) {
  final a = _Script(body);
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = a;
  return (Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), MemoryTokenStore(), dio: dio), a);
}

Map<String, dynamic> row({Object? groups, Object? by}) => {
      'id': 't1',
      'status': 'VALID',
      'createdAt': '2026-11-20T04:00:00.000Z',
      'isComplimentary': false,
      'ticketType': {'name': 'Standing'},
      if (groups != null) 'groups': groups,
      if (by != null) 'groupsOverridden': by,
    };

void main() {
  test('Attendee: groups and groupsOverridden are optional', () {
    final a = Attendee.fromJson(row());
    expect(a.groups, isEmpty);
    expect(a.groupsOverridden, isFalse);
    final b = Attendee.fromJson(row(groups: [
      {'id': 'g1', 'name': 'VIP', 'nameMy': 'ဗီအိုင်ပီ', 'color': '#ff0000'},
    ], by: true));
    expect(b.groups.single.id, 'g1');
    expect(b.groups.single.nameMy, 'ဗီအိုင်ပီ');
    expect(b.groupsOverridden, isTrue);
  });

  test('OrgEventDetail: missing keys read as off, no groups, OPT_IN', () {
    final d = OrgEventDetail.fromJson({'id': 'e1', 'status': 'PUBLISHED'});
    expect(d.conferenceGuide, isFalse);
    expect(d.community, isFalse);
    expect(d.needsLeads, isFalse);
    expect(d.companiesPublic, isFalse);
    expect(d.groups, isEmpty);
    expect(d.attendeeListMode, 'OPT_IN');
  });

  test('OrgEventDetail: reads the settings and the groups (extra keys ignored)', () {
    final d = OrgEventDetail.fromJson({
      'conferenceGuide': true,
      'community': true,
      'needsLeads': true,
      'companiesPublic': true,
      'attendeeListMode': 'DEFAULT_LISTED',
      'groups': [
        {'id': 'g1', 'name': 'VIP', 'nameMy': null, 'color': null, 'ticketTypeIds': ['a']},
      ],
    });
    expect(d.conferenceGuide && d.community && d.needsLeads && d.companiesPublic, isTrue);
    expect(d.attendeeListMode, 'DEFAULT_LISTED');
    expect(d.groups.single.name, 'VIP');
  });

  test('orgEventDetail asks the organizer event endpoint', () async {
    final (a, s) = api('{"conferenceGuide":true,"groups":[{"id":"g1","name":"VIP"}]}');
    final d = await a.orgEventDetail('o1', 'e1');
    expect(s.seen.single, startsWith('GET /v1/organizations/o1/events/e1 '));
    expect(d.groups.single.id, 'g1');
  });

  test('attendeesInGroup sends group=<id>', () async {
    final (a, s) = api('[${_json(row(groups: [], by: false))}]');
    final list = await a.attendeesInGroup('o1', 'e1', 'g1');
    expect(s.seen.single, startsWith('GET /v1/organizations/o1/events/e1/attendees?group=g1'));
    expect(list.single.id, 't1');
  });

  test('setTicketGroups PUTs groupIds; resetTicketGroups DELETEs; both answer TicketGroups', () async {
    final (a, s) = api('{"ticketId":"t1","groups":[{"id":"g1","name":"VIP","nameMy":null,"color":null}],"groupsOverridden":true}');
    final set = await a.setTicketGroups('o1', 'e1', 't1', ['g1']);
    expect(s.seen.last, 'PUT /v1/organizations/o1/events/e1/tickets/t1/groups {groupIds: [g1]}');
    expect(set.ticketId, 't1');
    expect(set.groups.single.id, 'g1');
    expect(set.groupsOverridden, isTrue);
    final (b, s2) = api('{"ticketId":"t1","groups":[],"groupsOverridden":false}');
    final reset = await b.resetTicketGroups('o1', 'e1', 't1');
    expect(s2.seen.single, startsWith('DELETE /v1/organizations/o1/events/e1/tickets/t1/groups'));
    expect(reset.groups, isEmpty);
    expect(reset.groupsOverridden, isFalse);
  });
}

String _json(Map<String, dynamic> m) => jsonEncode(m);
