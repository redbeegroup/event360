import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / ((la > lb ? lb : la) + 0.05);
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('selected chips stay readable on the primary fill (${dark ? 'dark' : 'light'})', (tester) async {
      var taps = 0;
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        theme: dark ? Event360Theme.dark() : Event360Theme.light(),
        home: Scaffold(
          body: Builder(builder: (c) {
            ctx = c;
            return Column(children: [
              selectChip(c, key: const Key('c'), label: const Text('Speakers'), selected: true, onSelected: () => taps++),
              selectFilterChip(c, key: const Key('f'), label: const Text('Not in'), selected: true, onSelected: (_) => taps++),
              selectChip(c, key: const Key('u'), label: const Text('Press'), selected: false, onSelected: () => taps++),
            ]);
          }),
        ),
      ));
      final fill = Theme.of(ctx).chipTheme.selectedColor!;
      final choice = tester.widget<ChoiceChip>(find.byKey(const Key('c')));
      final filter = tester.widget<FilterChip>(find.byKey(const Key('f')));
      for (final (label, tick) in [(choice.labelStyle!.color!, choice.checkmarkColor!), (filter.labelStyle!.color!, filter.checkmarkColor!)]) {
        expect(contrast(label, fill), greaterThanOrEqualTo(4.5));
        expect(contrast(tick, fill), greaterThanOrEqualTo(4.5));
      }
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('u'))).labelStyle, isNull, reason: 'unselected keeps the theme label');
      await tester.tap(find.byKey(const Key('u')));
      await tester.tap(find.byKey(const Key('f')));
      expect(taps, 2);
    });
  }

  testWidgets('a chip without a handler is disabled but still readable when selected', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: Event360Theme.light(),
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return selectChip(c, key: const Key('d'), label: const Text('Cash'), selected: true, onSelected: null);
      })),
    ));
    final chip = tester.widget<ChoiceChip>(find.byKey(const Key('d')));
    expect(chip.onSelected, isNull);
    expect(chip.labelStyle!.color, Theme.of(ctx).colorScheme.onPrimary);
  });
}
