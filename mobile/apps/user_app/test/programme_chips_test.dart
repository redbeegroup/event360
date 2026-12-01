import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'community_posts_test.dart' show companiesRoute, lotus, mandalay, needsRoute, postsSetup, pumpPosts;
import 'conference_guide_test.dart' show confNow, confSetup;
import 'event_guide_test.dart' show pumpGuide;
import 'widget_test.dart' show pumpApp;

double _lum(Color c) => c.computeLuminance();
double _contrast(Color a, Color b) {
  final l1 = math.max(_lum(a), _lum(b)), l2 = math.min(_lum(a), _lum(b));
  return (l1 + 0.05) / (l2 + 0.05);
}

/// The label's resolved text colour and the chip's resolved fill.
(Color text, Color fill) _chipColors(WidgetTester tester, String key) {
  final chip = find.byKey(Key(key));
  return _colorsOf(tester, chip, tester.widget<ChoiceChip>(chip).selected);
}

(Color text, Color fill) _colorsOf(WidgetTester tester, Finder chip, bool selected) {
  final label = tester.widget<RichText>(find.descendant(of: chip, matching: find.byType(RichText)).first);
  final ctx = tester.element(chip);
  final theme = Theme.of(ctx);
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

  // The Explore tab: "Free only" (a FilterChip) and the category chips.
  for (final lang in ['en', 'my']) {
    testWidgets('explore chips: the label reads on the chip in both states ($lang)', (tester) async {
      await pumpApp(tester, lang: lang);
      GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/explore');
      await tester.pumpAndSettle();
      final free = find.byKey(const Key('exploreFreeOnly'));
      final row = find.descendant(of: find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal), matching: find.byType(Scrollable)); // the chip row
      final all = find.byKey(const Key('exploreCategory-all'));
      final category = find.byKey(const Key('exploreCategory-lifestyle-social'));
      Future<void> show(Finder f) async {
        await tester.drag(row.first, const Offset(3000, 0)); // back to the start
        await tester.pumpAndSettle();
        if (f == category) {
          await tester.scrollUntilVisible(f, 100, scrollable: row.first);
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
        }
      }

      bool isOn(Finder f) => f == free ? tester.widget<FilterChip>(f).selected : tester.widget<ChoiceChip>(f).selected;
      Future<void> check(String why) async {
        for (final f in [free, all, category]) {
          await show(f);
          final (text, fill) = _colorsOf(tester, f, isOn(f));
          expect(_contrast(text, fill), greaterThan(4.5), reason: '$why ($lang) $f selected=${isOn(f)}: $text on $fill');
        }
      }

      await show(free);
      expect(isOn(free), isFalse);
      await check('start');
      await show(free);
      await tester.tap(free);
      await tester.pumpAndSettle();
      await show(free);
      expect(isOn(free), isTrue);
      await check('free only on');
      await show(category);
      await tester.tap(category);
      await tester.pumpAndSettle();
      expect(isOn(category), isTrue);
      await check('category picked');

      await show(all);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(isOn(all), isTrue);
      await check('all picked');
    });
  }
}
