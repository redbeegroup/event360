import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

ScheduleItem s(String id, DateTime a, DateTime b, {List<String> groups = const [], List<String> performers = const []}) =>
    ScheduleItem(id: id, title: id, startsAt: a, endsAt: b, groupIds: groups, performerIds: performers);

DateTime u(int d, int h, [int m = 0]) => DateTime.utc(2027, 1, d, h, m);

MyTicket tk(String id, List<String> groupIds) => MyTicket(
      id: id,
      status: 'VALID',
      ticketTypeName: 'GA',
      eventId: 'e1',
      eventTitle: 'E',
      startsAt: u(15, 1),
      endsAt: u(15, 9),
      organizer: 'O',
      groups: [for (final g in groupIds) EventGroup(id: g, name: g)],
    );

void main() {
  test('holderGroupIds is the union over tickets', () {
    expect(holderGroupIds([tk('a', ['g1', 'g2']), tk('b', ['g2', 'g3']), tk('c', [])]), {'g1', 'g2', 'g3'});
    expect(holderGroupIds(const []), isEmpty);
  });

  group('myProgramme', () {
    final all = s('all', u(15, 3), u(15, 4));
    final a1 = s('a1', u(15, 5), u(15, 6), groups: ['A']);
    final a2 = s('a2', u(15, 2), u(15, 3, 30), groups: ['A', 'B']);
    final b1 = s('b1', u(15, 3), u(15, 5), groups: ['B']);
    final c1 = s('c1', u(15, 1), u(15, 2), groups: ['C']);
    final sessions = [a1, all, c1, b1, a2];
    List<String> ids(List<ScheduleItem> l) => l.map((x) => x.id!).toList();

    test('no groups sees only the sessions for everyone', () {
      expect(ids(myProgramme(sessions, {})), ['all']);
    });
    test('one group: everyone plus the group, start order', () {
      expect(ids(myProgramme(sessions, {'A'})), ['a2', 'all', 'a1']);
    });
    test('several groups: no duplicates, overlaps in start order', () {
      final r = myProgramme(sessions, {'A', 'B'});
      expect(ids(r), ['a2', 'all', 'b1', 'a1']);
      expect(r.length, r.toSet().length);
    });
    test('does not change its input', () {
      final copy = [...sessions];
      myProgramme(sessions, {'A'});
      expect(sessions, copy);
    });
  });

  group('yangonDay and programmeDays', () {
    test('yangonDay is the date at UTC+6:30', () {
      expect(yangonDay(DateTime.utc(2027, 1, 15, 17, 29)), '2027-01-15');
      expect(yangonDay(DateTime.utc(2027, 1, 15, 17, 30)), '2027-01-16');
      expect(yangonDay(DateTime.utc(2027, 1, 1, 0, 0)), '2027-01-01');
    });

    test('23:30 and 00:30 Yangon fall on two days', () {
      final late = s('late', DateTime.utc(2027, 1, 15, 17), DateTime.utc(2027, 1, 15, 17, 20)); // 23:30
      final early = s('early', DateTime.utc(2027, 1, 15, 18), DateTime.utc(2027, 1, 15, 18, 20)); // 00:30 next day
      final days = programmeDays([early, late], const []);
      expect(days.map((d) => d.day), ['2027-01-15', '2027-01-16']);
      expect(days[0].sessions.single.id, 'late');
      expect(days[1].sessions.single.id, 'early');
    });

    test('a session crossing midnight stays on its start day', () {
      final x = s('x', DateTime.utc(2027, 1, 15, 16), DateTime.utc(2027, 1, 15, 20)); // 22:30 to 02:30
      final days = programmeDays([x], const []);
      expect(days.length, 1);
      expect(days.single.day, '2027-01-15');
    });

    test('a note-only day appears, notes attach, days ascending, sessions in start order', () {
      final n1 = DayNote(day: '2027-01-14', body: 'Arrivals');
      final n2 = DayNote(day: '2027-01-15', body: 'Day one');
      final late = s('late', u(15, 5), u(15, 6));
      final soon = s('soon', u(15, 2), u(15, 3));
      final days = programmeDays([late, soon], [n2, n1]);
      expect(days.map((d) => d.day), ['2027-01-14', '2027-01-15']);
      expect(days[0].sessions, isEmpty);
      expect(days[0].note!.body, 'Arrivals');
      expect(days[1].note!.body, 'Day one');
      expect(days[1].sessions.map((x) => x.id), ['soon', 'late']);
    });

    test('a day with sessions and no note has a null note; empty input is []', () {
      expect(programmeDays([s('a', u(15, 2), u(15, 3))], const []).single.note, isNull);
      expect(programmeDays(const [], const []), isEmpty);
    });
  });

  test('sessionsOfPerformer by start', () {
    final x = s('x', u(15, 5), u(15, 6), performers: ['p1']);
    final y = s('y', u(15, 2), u(15, 3), performers: ['p2', 'p1']);
    final z = s('z', u(15, 3), u(15, 4), performers: ['p2']);
    expect(sessionsOfPerformer([x, y, z], 'p1').map((e) => e.id), ['y', 'x']);
    expect(sessionsOfPerformer([x, y, z], 'none'), isEmpty);
  });

  test('groupsOf keeps event order and skips unknown ids', () {
    final groups = [EventGroup(id: 'a', name: 'A'), EventGroup(id: 'b', name: 'B'), EventGroup(id: 'c', name: 'C')];
    expect(groupsOf(['c', 'zzz', 'a'], groups).map((g) => g.id), ['a', 'c']);
    expect(groupsOf(const [], groups), isEmpty);
  });
}
