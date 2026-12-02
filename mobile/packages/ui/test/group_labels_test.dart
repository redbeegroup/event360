import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(Widget child, {Brightness b = Brightness.light}) =>
    MaterialApp(theme: b == Brightness.dark ? Event360Theme.dark() : Event360Theme.light(), home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('GroupLabels matches the buyer chip: sizes, colours, keys', (tester) async {
    await tester.pumpWidget(host(const GroupLabels(labels: [
      (id: 'g1', text: 'Speakers', color: '#ff0000'),
      (id: 'g2', text: 'Press', color: null),
    ])));
    expect(find.byKey(const Key('groupChip-g1')), findsOneWidget);
    expect(find.byKey(const Key('groupChip-g2')), findsOneWidget);
    expect(find.text('Speakers'), findsOneWidget);
    final scheme = Theme.of(tester.element(find.byType(GroupLabels))).colorScheme;

    final box = tester.widget<Container>(find.byKey(const Key('groupChip-g1')));
    expect(box.padding, const EdgeInsets.symmetric(horizontal: 10, vertical: 4));
    final deco = box.decoration! as BoxDecoration;
    const red = Color(0xFFFF0000);
    expect(deco.color, red.withValues(alpha: 0.14));
    expect(deco.borderRadius, BorderRadius.circular(999));
    expect((deco.border! as Border).top.color, red.withValues(alpha: 0.6));
    final dot = tester.widget<Container>(find.descendant(of: find.byKey(const Key('groupChip-g1')), matching: find.byType(Container)).first);
    expect(dot.constraints, const BoxConstraints.tightFor(width: 8, height: 8));
    expect((dot.decoration! as BoxDecoration).color, red);
    expect((dot.decoration! as BoxDecoration).shape, BoxShape.circle);
    final text = tester.widget<Text>(find.text('Speakers'));
    expect(text.style?.color, scheme.onSurface);
    expect(text.softWrap, true);

    // No colour: the neutral outline
    final neutral = (tester.widget<Container>(find.byKey(const Key('groupChip-g2'))).decoration! as BoxDecoration).color;
    expect(neutral, scheme.outline.withValues(alpha: 0.14));
  });

  testWidgets('GroupLabels: textColor overrides, empty renders nothing, bad colours fall back', (tester) async {
    await tester.pumpWidget(host(const GroupLabels(labels: [], textColor: Colors.black)));
    expect(find.byType(Wrap), findsNothing);
    await tester.pumpWidget(host(const GroupLabels(textColor: Colors.black, labels: [
      (id: 'a', text: 'A', color: 'red'),
      (id: 'b', text: 'B', color: '#12345'),
      (id: 'c', text: 'C', color: ''),
      (id: 'd', text: 'D', color: '#GGGGGG'),
      (id: 'e', text: 'E', color: '  #00ff00 '),
      (id: 'f', text: 'F', color: '#80ff0000'),
      (id: 'blank', text: '  ', color: '#ff0000'),
      (id: 'none', text: '', color: null),
    ])));
    expect(find.byKey(const Key('groupChip-blank')), findsNothing);
    expect(find.byKey(const Key('groupChip-none')), findsNothing);
    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(find.text('A')).style?.color, Colors.black);
    final scheme = Theme.of(tester.element(find.byType(GroupLabels))).colorScheme;
    for (final id in ['a', 'b', 'c', 'd', 'f']) {
      expect((tester.widget<Container>(find.byKey(Key('groupChip-$id'))).decoration! as BoxDecoration).color, scheme.outline.withValues(alpha: 0.14));
    }
    expect((tester.widget<Container>(find.byKey(const Key('groupChip-e'))).decoration! as BoxDecoration).color, const Color(0xFF00FF00).withValues(alpha: 0.14));
  });

  test('groupColor parses #rrggbb without 64-bit tricks', () {
    expect(groupColor('#ff8000'), const Color(0xFFFF8000));
    expect(groupColor('ff8000'), const Color(0xFFFF8000));
    expect(groupColor(null), isNull);
    expect(groupColor('#fff'), isNull);
    expect(groupColor('zzzzzz'), isNull);
  });

  testWidgets('GroupLabels solid: white with dark text whatever the group colour, so it shows on a coloured card', (tester) async {
    await tester.pumpWidget(host(const ColoredBox(
      color: Color(0xFF1F6F5C),
      child: GroupLabels(solid: true, labels: [(id: 'g1', text: 'Tech', color: '#2E7D6B')]),
    )));
    final deco = tester.widget<Container>(find.byKey(const Key('groupChip-g1'))).decoration! as BoxDecoration;
    expect(deco.color, Colors.white);
    final ink = tester.widget<Text>(find.text('Tech')).style!.color!;
    expect(ink.computeLuminance() < 0.1, isTrue, reason: 'dark text on the white label');
    expect((deco.color!.computeLuminance() + 0.05) / (ink.computeLuminance() + 0.05) > 7, isTrue);
  });
}
