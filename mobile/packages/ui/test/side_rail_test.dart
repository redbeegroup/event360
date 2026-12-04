import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app({required EdgeInsets padding, required Widget home, SideRailItem? back}) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(padding: padding, viewPadding: padding),
        child: SideRailHost(back: (_) => back, child: child!),
      ),
      home: home,
    );

void main() {
  testWidgets('a wide side strip holds Back, the screen actions and the tabs', (tester) async {
    final taps = <String>[];
    late bool active;
    await tester.pumpWidget(app(
      padding: const EdgeInsets.only(right: 83),
      back: SideRailItem(key: const Key('back'), icon: Icons.arrow_back, label: 'Back', onPressed: () => taps.add('back')),
      home: Builder(builder: (context) {
        active = SideRailScope.activeOf(context);
        return SideRailItems(
          top: [SideRailItem(key: const Key('share'), icon: Icons.ios_share, label: 'Share', onPressed: () => taps.add('share'))],
          bottom: [SideRailItem(key: const Key('tab'), icon: Icons.home, label: 'Discover', selected: true, onPressed: () => taps.add('tab'))],
          child: const SizedBox.expand(key: Key('app')),
        );
      }),
    ));
    await tester.pump();
    expect(active, isTrue);
    expect(tester.getSize(find.byKey(const Key('app'))).width, 800 - 83);
    // In the strip, under the room left for the clock, Back first; tabs at the foot
    final back = tester.getRect(find.byKey(const Key('back')));
    final share = tester.getRect(find.byKey(const Key('share')));
    final tab = tester.getRect(find.byKey(const Key('tab')));
    expect(back.left, greaterThanOrEqualTo(800 - 83));
    expect(back.top, greaterThanOrEqualTo(168));
    expect(share.top, greaterThan(back.top));
    expect(tab.top, greaterThan(share.bottom));
    expect(tab.bottom, lessThanOrEqualTo(600));
    for (final k in ['back', 'share', 'tab']) {
      await tester.tap(find.byKey(Key(k)));
    }
    expect(taps, ['back', 'share', 'tab']);
    expect(find.bySemanticsLabel('Discover'), findsOneWidget);
  });

  testWidgets('a screen that is covered or gone gives its buttons back', (tester) async {
    await tester.pumpWidget(app(
      padding: const EdgeInsets.only(right: 83),
      home: Builder(
        builder: (context) => SideRailItems(
          top: [SideRailItem(key: const Key('share'), icon: Icons.ios_share, label: 'Share', onPressed: () {})],
          child: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Text('next'))),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('share')), findsOneWidget);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('share')), findsNothing);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('share')), findsOneWidget);
  });

  testWidgets('no rail on an ordinary screen or beside a narrow notch', (tester) async {
    for (final right in [0.0, 44.0]) {
      late bool active;
      await tester.pumpWidget(app(
        padding: EdgeInsets.only(right: right),
        back: SideRailItem(key: const Key('back'), icon: Icons.arrow_back, label: 'Back', onPressed: () {}),
        home: Builder(builder: (context) {
          active = SideRailScope.activeOf(context);
          return const SizedBox.expand(key: Key('app'));
        }),
      ));
      await tester.pump();
      expect(active, isFalse);
      expect(find.byKey(const Key('back')), findsNothing);
      expect(tester.getSize(find.byKey(const Key('app'))).width, 800 - right);
    }
  });
}
