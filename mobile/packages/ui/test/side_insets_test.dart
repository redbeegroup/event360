import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('keeps the app out of a side strip and leaves the top to the screens', (tester) async {
    late EdgeInsets seen;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 80, right: 83), viewPadding: const EdgeInsets.only(top: 80, right: 83)),
        child: SideInsets(child: child!),
      ),
      home: Builder(builder: (context) {
        seen = MediaQuery.paddingOf(context);
        return const SizedBox.expand(key: Key('app'));
      }),
    ));
    final size = tester.getSize(find.byKey(const Key('app')));
    expect(size.width, 800 - 83);
    expect(tester.getTopLeft(find.byKey(const Key('app'))), Offset.zero);
    expect(seen, const EdgeInsets.only(top: 80));
  });

  testWidgets('does nothing on an ordinary screen', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SideInsets(child: SizedBox.expand(key: Key('app')))));
    expect(tester.getSize(find.byKey(const Key('app'))).width, 800);
  });
}
