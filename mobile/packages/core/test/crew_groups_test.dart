import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> manifestJson({List<Map<String, dynamic>>? groups, List<String>? groupIds}) => {
      'eventId': 'e1',
      'generatedAt': '2027-01-15T10:00:00.000Z',
      'publicKey': 'key',
      'ticketTypes': [
        {'id': 'tt', 'name': 'General', 'nameMy': null},
      ],
      if (groups != null) 'groups': groups,
      'tickets': [
        {'id': 't1', 'code': 'AAAAAAAA', 'tt': 'tt', 'v': 1, 'status': 'VALID', 'holderName': 'Su Su', 'phoneLast4': null, 'checkedInAt': null, if (groupIds != null) 'groupIds': groupIds},
      ],
    };

const _speakers = {'id': 'g1', 'name': 'Speakers', 'nameMy': 'ဆရာများ', 'color': '#ff0000'};
const _press = {'id': 'g2', 'name': 'Press', 'nameMy': null, 'color': null};

void main() {
  test('a manifest without groups keys loads with none', () {
    final m = CrewManifest.fromJson(manifestJson());
    expect(m.groups, isEmpty);
    expect(m.tickets.single.groupIds, isEmpty);
    expect(m.groupsOf(m.tickets.single), isEmpty);
  });

  test('round trip keeps groups and groupIds', () {
    final m = CrewManifest.fromJson(manifestJson(groups: [_speakers, _press], groupIds: ['g2', 'g1']));
    final back = CrewManifest.fromJson(m.toJson());
    expect(back.groups.map((g) => g.id), ['g1', 'g2']);
    expect(back.groups.first.nameMy, 'ဆရာများ');
    expect(back.groups.first.color, '#ff0000');
    expect(back.tickets.single.groupIds, ['g2', 'g1']);
  });

  test('groupsOf skips unknown ids and keeps manifest order', () {
    final m = CrewManifest.fromJson(manifestJson(groups: [_speakers, _press], groupIds: ['zzz', 'g2', 'g1']));
    expect(m.groupsOf(m.tickets.single).map((g) => g.id), ['g1', 'g2']);
  });

  test('crew tickets parse groups, missing means none', () {
    final base = {
      'id': 'x',
      'code': 'C',
      'status': 'VALID',
      'holderName': 'A',
      'ticketType': {'name': 'General'},
    };
    expect(CrewTicket.fromJson(base).groups, isEmpty);
    final t = CrewTicket.fromJson({...base, 'groups': [_speakers, _press]});
    expect(t.groups.map((g) => g.id), ['g1', 'g2']);
  });

  test('EventGroup.label picks the language', () {
    final g = EventGroup.fromJson(_speakers);
    expect(g.label('en'), (id: 'g1', text: 'Speakers', color: '#ff0000'));
    expect(g.label('my').text, 'ဆရာများ');
    expect(EventGroup.fromJson(_press).label('my').text, 'Press');
  });

  test('malformed groups never throw: null, non-list, non-map, missing name', () {
    for (final bad in <Object?>[null, 'x', 5, {'a': 1}, [null, 3, 'x', {'id': 'g'}, {'name': 'No id'}, {'id': 'g', 'name': ''}, {'id': 'g', 'name': 7}]]) {
      final m = CrewManifest.fromJson({...manifestJson(), 'groups': bad});
      expect(m.groups, isEmpty);
      final t = CrewTicket.fromJson({'id': 'x', 'code': 'C', 'status': 'VALID', 'holderName': 'A', 'ticketType': {'name': 'G'}, 'groups': bad});
      expect(t.groups, isEmpty);
    }
    final m = CrewManifest.fromJson({
      ...manifestJson(groups: [
        {'id': 'g1', 'name': 'Speakers', 'nameMy': 4, 'color': 9},
        {'id': 'g2'},
        _press,
      ]),
    });
    expect(m.groups.map((g) => g.id), ['g1', 'g2']);
    expect(m.groups.last.name, 'Press');
    expect(m.groups.first.nameMy, isNull);
    expect(m.groups.first.color, isNull);
    for (final bad in <Object?>[null, 'x', 5, {'a': 1}]) {
      final j = manifestJson();
      (j['tickets'] as List).first['groupIds'] = bad;
      expect(CrewManifest.fromJson(j).tickets.single.groupIds, isEmpty);
    }
    final j = manifestJson(groupIds: ['g1']);
    (j['tickets'] as List).first['groupIds'] = ['g1', 3, null];
    expect(CrewManifest.fromJson(j).tickets.single.groupIds, ['g1']);
  });
}
