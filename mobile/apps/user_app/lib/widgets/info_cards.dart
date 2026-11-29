import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/guide_providers.dart';
import '../l10n/app_localizations.dart';

/// The icon for one of the organizer's fixed set of card icon names.
IconData infoCardIcon(String name) => switch (name) {
      'wifi' => Icons.wifi,
      'arrival' => Icons.flight_land_outlined,
      'hotel' => Icons.hotel_outlined,
      'dress' => Icons.checkroom_outlined,
      'food' => Icons.restaurant_outlined,
      'map' => Icons.map_outlined,
      'parking' => Icons.local_parking,
      'schedule' => Icons.schedule,
      'star' => Icons.star_outline,
      'emergency' => Icons.local_hospital_outlined,
      'team' => Icons.groups_outlined,
      _ => Icons.info_outline,
    };

/// The conference Info block: the outlined Emergency and Event team buttons (when those cards exist), then the other cards as a
/// two-column grid. Tapping any of them opens the card ([showInfoCardSheet]). Never a gold button.
class InfoSection extends StatelessWidget {
  const InfoSection({super.key, required this.cards, required this.lang});
  final List<InfoCard> cards;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final emergency = cards.where((c) => c.kind == 'EMERGENCY').firstOrNull;
    final contact = cards.where((c) => c.kind == 'CONTACT').firstOrNull;
    final grid = cards.where((c) => c != emergency && c != contact).toList();

    Widget button(Key key, IconData icon, String label, InfoCard c) => OutlinedButton.icon(
          key: key,
          style: E360Buttons.outline,
          onPressed: () => showInfoCardSheet(context, c, lang),
          icon: Icon(icon),
          label: Text(label, textAlign: TextAlign.center),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (emergency != null || contact != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (emergency != null) Expanded(child: button(const Key('infoEmergency'), Icons.local_hospital_outlined, t.emergency, emergency)),
              if (emergency != null && contact != null) const SizedBox(width: 12),
              if (contact != null) Expanded(child: button(const Key('infoContact'), Icons.groups_outlined, t.eventTeam, contact)),
            ]),
          ),
        ),
      if (grid.isNotEmpty)
        LayoutBuilder(builder: (context, box) {
          const gap = 12.0;
          final w = (box.maxWidth - gap) / 2;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final c in grid) SizedBox(width: w, child: _InfoTile(card: c, lang: lang)),
          ]);
        }),
    ]);
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.card, required this.lang});
  final InfoCard card;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
      child: InkWell(
        key: Key('infoCard-${card.id}'),
        onTap: () => showInfoCardSheet(context, card, lang),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 96),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(infoCardIcon(card.icon), color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              Text(pickLang(lang, card.title, card.titleMy), style: theme.textTheme.titleSmall),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One card in a sheet: title, text (selectable, so a Wi-Fi code can be copied) and its phone numbers. A number dials on tap;
/// on the web build it is selectable text, as in the organizer app's guest sheet.
Future<void> showInfoCardSheet(BuildContext context, InfoCard card, String lang) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _InfoCardSheet(card: card, lang: lang),
  );
}

class _InfoCardSheet extends ConsumerWidget {
  const _InfoCardSheet({required this.card, required this.lang});
  final InfoCard card;
  final String lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = L10n.of(context);
    final body = pickLang(lang, card.body, card.bodyMy);

    Future<void> dial(String number) async {
      final messenger = ScaffoldMessenger.of(context);
      final failed = t.openFailed;
      var ok = false;
      try {
        ok = await ref.read(urlOpenerProvider)(Uri(scheme: 'tel', path: number.replaceAll(RegExp(r'\s+'), '')));
      } catch (_) {}
      if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
    }

    return SingleChildScrollView(
      key: const Key('infoCardSheet'),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 4, right: 10), child: Icon(infoCardIcon(card.icon), color: theme.colorScheme.primary)),
          Expanded(child: Text(pickLang(lang, card.title, card.titleMy), style: theme.textTheme.titleLarge)),
        ]),
        if (body.isNotEmpty) ...[const SizedBox(height: 12), SelectableText(body, style: theme.textTheme.bodyLarge)],
        for (var i = 0; i < card.phones.length; i++) ...[
          const SizedBox(height: 8),
          _PhoneRow(key: ValueKey('phoneRow-${card.id}-$i'), cardId: card.id, index: i, phone: card.phones[i], lang: lang, onDial: dial, callLabel: t.infoCallNumber(card.phones[i].number)),
        ],
      ]),
    );
  }
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow({super.key, required this.cardId, required this.index, required this.phone, required this.lang, required this.onDial, required this.callLabel});
  final String cardId;
  final int index;
  final InfoPhone phone;
  final String lang;
  final Future<void> Function(String number) onDial;
  final String callLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = pickLang(lang, phone.label, phone.labelMy);
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (label.isNotEmpty) Text(label, style: theme.textTheme.bodySmall),
      kIsWeb
          ? SelectableText(phone.number, key: Key('infoPhone-$cardId-$index'), style: theme.textTheme.titleMedium)
          : Text(phone.number, style: theme.textTheme.titleMedium),
    ]);
    final row = Row(children: [
      Expanded(child: text),
      if (!kIsWeb) Icon(Icons.call_outlined, color: theme.colorScheme.primary),
    ]);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: kIsWeb
          ? Padding(padding: const EdgeInsets.all(12), child: row)
          : InkWell(
              key: Key('infoPhone-$cardId-$index'),
              onTap: () => onDial(phone.number),
              child: Semantics(
                label: callLabel,
                child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Padding(padding: const EdgeInsets.all(12), child: row)),
              ),
            ),
    );
  }
}
