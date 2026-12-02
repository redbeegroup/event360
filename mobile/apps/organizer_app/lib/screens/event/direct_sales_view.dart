import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/errors.dart';
import '../../app/format.dart';
import '../../app/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/lang_button.dart' show compactFilled;
import 'common.dart';
import 'direct_sale_sheet.dart' show methodText;
import 'key_guard.dart';
import 'seats_tab.dart' show refreshSeating;

/// The direct sales of an event, newest first, with Cancel for owners and managers (not once the event has started). Finance sees
/// the list only.
class DirectSalesView extends ConsumerStatefulWidget {
  const DirectSalesView({super.key, required this.k, required this.canEdit, required this.eventStarted, this.eventCancelled = false});
  final EventKey k;
  final bool canEdit, eventStarted;

  /// The event is cancelled: nothing can be sold there, so a cancel does not ask where the seats go (they stay on hold).
  final bool eventCancelled;

  @override
  ConsumerState<DirectSalesView> createState() => _DirectSalesViewState();
}

class _DirectSalesViewState extends ConsumerState<DirectSalesView> {
  bool _busy = false, _dialogOpen = false;

  Future<void> _refresh() async {
    ref.invalidate(directSalesProvider(widget.k));
    try {
      await ref.read(directSalesProvider(widget.k).future);
    } catch (_) {}
  }

  Future<void> _cancel(DirectSale s) async {
    if (_dialogOpen || _busy) return;
    final t = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final c = ProviderScope.containerOf(context, listen: false);
    final epoch = ref.read(sessionEpochProvider);
    _dialogOpen = true;
    final String? outcome;
    try {
      outcome = await showDialog<String>(
        context: context,
        builder: (ctx) => OrgKeyGuard(orgId: widget.k.orgId, epoch: epoch, child: _CancelDialog(sale: s, plain: widget.eventCancelled)),
      );
    } finally {
      _dialogOpen = false;
    }
    if (outcome == null || !mounted || _busy) return;
    final api = ref.read(apiProvider);
    setState(() => _busy = true);
    try {
      await api.cancelDirectSale(widget.k.orgId, widget.k.eventId, s.orderId, outcome);
      say(messenger, t.directCancelDone);
    } catch (e) {
      say(messenger, errorText(t, e));
    } finally {
      // Whatever happened, show the sale and the map as they are now
      refreshSeating(c, widget.k);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final async = ref.watch(directSalesProvider(widget.k));
    final list = async.value;
    if (list == null) {
      return async.hasError ? loadError(t, _refresh, async.error!) : const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: list.isEmpty
          ? ListView(padding: const EdgeInsets.all(24), children: [Text(t.directEmpty, key: const Key('noDirectSales'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)])
          : ListView.builder(
              key: const Key('directSaleList'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              itemCount: list.length,
              itemBuilder: (_, i) => _tile(context, t, theme, lang, list[i]),
            ),
    );
  }

  Widget _tile(BuildContext context, L10n t, ThemeData theme, String lang, DirectSale s) {
    final seats = compactSeatLines(t, s, lang).join('; ');
    final outcome = s.cancelOutcome == 'ON_HOLD' ? t.directOutcomeOnHold : s.cancelOutcome == 'ON_SALE' ? t.directOutcomeOnSale : null;
    final small = theme.textTheme.bodySmall;
    final card = Container(
      key: Key('directSale-${s.orderId}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: theme.colorScheme.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.buyerName, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        if (s.buyerPhone.isNotEmpty) Text(s.buyerPhone, style: small),
        const SizedBox(height: 4),
        Text(t.tablesAndPlaces(s.tables, formatAmount(s.tables, lang), s.places, formatAmount(s.places, lang)), style: theme.textTheme.bodyMedium),
        if (seats.isNotEmpty)
          InkWell(
            key: Key('directSeats-${s.orderId}'),
            onTap: () => showDialog<void>(context: context, builder: (_) => _SeatsDialog(sale: s)),
            child: Text(seats, style: small, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        const SizedBox(height: 4),
        Text('${t.directAmountLine(formatMmk(s.amountMmk, lang))} · ${methodText(t, s.method)}', key: Key('directAmount-${s.orderId}'), style: theme.textTheme.bodyMedium),
        if (s.feeBp > 0) Text(t.directFeeLine(formatMmk(s.feeMmk, lang), formatMmk(s.listedPriceMmk, lang)), key: Key('directFee-${s.orderId}'), style: small),
        if (s.note != null && s.note!.isNotEmpty) Text(s.note!, style: small),
        Text([if (s.recordedBy != null) t.directRecordedBy(s.recordedBy!), formatDayTime(s.createdAt, lang)].join(' · '), style: small),
        const SizedBox(height: 6),
        if (s.isCancelled)
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            E360Badge(t.orderStatus_CANCELLED, kind: E360BadgeKind.neutral),
            if (outcome != null) Text(outcome, key: Key('directOutcome-${s.orderId}'), style: small),
          ])
        else if (widget.canEdit && !widget.eventStarted)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(key: Key('directCancel-${s.orderId}'), style: E360Buttons.outline, onPressed: _busy ? null : () => _cancel(s), child: Text(t.directCancelSale)),
          ),
      ]),
    );
    return s.isCancelled ? Opacity(opacity: 0.6, child: card) : card;
  }
}

/// Asks where the seats go (back on sale, or on hold for the organizer), then confirms. Pops the chosen outcome, or null.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.sale, required this.plain});
  final DirectSale sale;
  final bool plain;
  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  late String? _outcome = widget.plain ? 'ON_HOLD' : null;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    Widget choice(String value, String label) => ListTile(
          key: Key('cancelOutcome-$value'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(_outcome == value ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          title: Text(label),
          onTap: () => setState(() => _outcome = value),
        );
    return AlertDialog(
      key: const Key('directCancelDialog'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.plain ? t.directCancelAskPlain : t.directCancelAsk, key: const Key('directCancelAsk')),
          if (widget.sale.seats.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SeatLabels(sale: widget.sale),
          ],
          if (!widget.plain) ...[
            const SizedBox(height: 8),
            choice('ON_SALE', t.directBackOnSale),
            choice('ON_HOLD', t.directKeepHold),
          ],
        ]),
      ),
      actions: [
        TextButton(key: const Key('directKeep'), onPressed: () => Navigator.of(context).pop(), child: Text(t.directKeepSale)),
        FilledButton(key: const Key('directCancelConfirm'), style: compactFilled, onPressed: _outcome == null ? null : () => Navigator.of(context).pop(_outcome), child: Text(t.directCancelSale)),
      ],
    );
  }
}

final _tableWord = RegExp(r'Table|စားပွဲ');

/// The places of a sale in a short form: a whole table as "Ballroom · Table 12 (10 places)", loose seats of one row or table as
/// "Stalls · Row A · Seats 3, 4". The server labels are "Section · Row or Table · Seat n"; the number of whole tables is
/// [DirectSale.tables], taken from the biggest groups that are tables. The full labels are in [_SeatsDialog].
List<String> compactSeatLines(L10n t, DirectSale s, String lang) {
  final groups = <String, List<String>>{};
  for (final x in s.seats) {
    final parts = pickLang(lang, x.label, x.labelMy).split(' · ');
    final name = parts.length > 1 ? parts.sublist(0, parts.length - 1).join(' · ') : '';
    final last = parts.last;
    final number = last.contains(' ') ? last.substring(last.lastIndexOf(' ') + 1) : last;
    groups.putIfAbsent(name, () => []).add(number);
  }
  final tableNames = [for (final e in groups.entries) if (e.value.length > 1 && _tableWord.hasMatch(e.key)) e.key]
    ..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
  final whole = tableNames.take(s.tables).toSet();
  return [
    for (final e in groups.entries)
      if (whole.contains(e.key))
        t.directTableLine(e.key, e.value.length, formatAmount(e.value.length, lang))
      else
        t.directSeatsLine(e.key, e.value.length, e.value.join(', ')),
  ];
}

class _SeatLabels extends StatelessWidget {
  const _SeatLabels({required this.sale});
  final DirectSale sale;
  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return Text([for (final x in sale.seats) pickLang(lang, x.label, x.labelMy)].join('\n'), key: const Key('directSeatsFull'), style: Theme.of(context).textTheme.bodySmall);
  }
}

class _SeatsDialog extends StatelessWidget {
  const _SeatsDialog({required this.sale});
  final DirectSale sale;
  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return AlertDialog(
      key: const Key('directSeatsDialog'),
      title: Text(t.directSeatsTitle),
      content: SingleChildScrollView(child: _SeatLabels(sale: sale)),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.done))],
    );
  }
}
