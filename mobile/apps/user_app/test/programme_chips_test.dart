import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'community_posts_test.dart' show companiesRoute, lotus, mandalay, needsRoute, postsSetup, pumpPosts;
import 'conference_guide_test.dart' show confNow, confSetup;
import 'event_guide_test.dart' show pumpGuide;

double _lum(Color c) => c.computeLuminance();
double _contrast(Color a, Color b) {
  final l1 = math.max(_lum(a), _lum(b)), l2 = math.min(_lum(a), _lum(b));
  return (l1 + 0.05) / (l2 + 0.05);
}

/// The label's resolved text colour and the chip's resolved fill.
(Color text, Color fill) _chipColors(WidgetTester tester, String key) {
  final chip = find.byKey(Key(key));
  final widget = tester.widget<ChoiceChip>(chip);
  final label = tester.widget<RichText>(find.descendant(of: chip, matching: find.byType(RichText)).first);
  final ctx = tester.element(chip);
  final theme = Theme.of(ctx);
  final selected = widget.selected;
  final fill = selected ? (theme.chipTheme.selectedColor ?? theme.colorScheme.primary) : (theme.chipTheme.backgroundColor ?? theme.colorScheme.surfaceContainerHighest);
  final text = label.text.style?.color ?? theme.colorScheme.onSurface; // what the chip really paints its label with
  return (text, fill);
}

void main() {
  for (final lang in ['en', 'my']) {
    testWidgets('programme chips: the label reads on the chip in both states ($lang)', (tester) async {
      final h = await pumpGuide(tester, lang: lang, now: confNow, setup: confSetup(), route: '/event/conf/guide/programme');
      for (final selectedKey in ['programmeMine', 'programmeAll']) {
        await tester.tap(find.byKey(Key(selectedKey)));
        await tester.pumpAndSettle();
        for (final k in ['programmeMine', 'programmeAll']) {
          final (text, fill) = _chipColors(tester, k);
          expect(tester.widget<ChoiceChip>(find.byKey(Key(k))).selected, k == selectedKey);
          expect(_contrast(text, fill), greaterThan(4.5), reason: '$k ($lang) with $selectedKey selected: $text on $fill');
        }
      }
      await h.finish();
    });
  }

  // The same check for every chip that has a selected state in the community screens.
  for (final lang in ['en', 'my']) {
    testWidgets('companies filter chips: the label reads on the chip in both states ($lang)', (tester) async {
      final (h, _) = await pumpPosts(tester, lang: lang, setup: postsSetup(holderCompanies: [lotus, mandalay]), route: companiesRoute);
      final keys = ['companyFilter-all', 'companyFilter-${lang == 'en' ? 'Sponsor' : 'စပွန်ဆာ'}', 'companyFilter-Exhibitor'];
      for (final selectedKey in keys) {
        await tester.tap(find.byKey(Key(selectedKey)));
        await tester.pumpAndSettle();
        for (final k in keys) {
          final (text, fill) = _chipColors(tester, k);
          expect(tester.widget<ChoiceChip>(find.byKey(Key(k))).selected, k == selectedKey);
          expect(_contrast(text, fill), greaterThan(4.5), reason: '$k ($lang) with $selectedKey selected: $text on $fill');
        }
      }
      await h.finish();
    });

    testWidgets('post kind chips: the label reads on the chip in both states ($lang)', (tester) async {
      final (h, _) = await pumpPosts(tester, lang: lang, setup: postsSetup(), route: needsRoute);
      await tester.tap(find.byKey(const Key('needsPost')));
      await tester.pumpAndSettle();
      for (final selectedKey in ['postKind-OFFER', 'postKind-NEED']) {
        await tester.tap(find.byKey(Key(selectedKey)));
        await tester.pumpAndSettle();
        for (final k in ['postKind-NEED', 'postKind-OFFER']) {
          final (text, fill) = _chipColors(tester, k);
          expect(tester.widget<ChoiceChip>(find.byKey(Key(k))).selected, k == selectedKey);
          expect(_contrast(text, fill), greaterThan(4.5), reason: '$k ($lang) with $selectedKey selected: $text on $fill');
        }
      }
      await h.finish();
    });
  }
}
