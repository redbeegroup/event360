import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/format.dart';
import '../../app/providers.dart';
import '../../l10n/app_localizations.dart';
import 'common.dart';

/// Localized order status; an unknown value from a newer API shows as it is.
String orderStatusLabel(L10n t, String s) => switch (s) {
      'PENDING_PAYMENT' => t.orderStatus_PENDING_PAYMENT,
      'PAID' => t.orderStatus_PAID,
      'CONFIRMED' => t.orderStatus_CONFIRMED,
      'EXPIRED' => t.orderStatus_EXPIRED,
      'CANCELLED' => t.orderStatus_CANCELLED,
      'REFUNDED' => t.orderStatus_REFUNDED,
      'FAILED' => t.orderStatus_FAILED,
      _ => s,
    };

// ───────────── Overview ─────────────

class OverviewTab extends ConsumerStatefulWidget {
  const OverviewTab({super.key, required this.k, this.onAllOrders});
  final EventKey k;

  /// Opens the Sales tab (the event screen owns the tab controller).
  final VoidCallback? onAllOrders;
  @override
  ConsumerState<OverviewTab> createState() => _OverviewState();
}

class _OverviewState extends ConsumerState<OverviewTab> {
  Timer? _timer;
  DateTime _updated = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(dashboardProvider(widget.k));
    ref.invalidate(attendanceProvider(widget.k));
    ref.invalidate(recentOrdersProvider(widget.k));
    ref.invalidate(waitlistProvider(widget.k));
    if (mounted) setState(() => _updated = DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final dash = ref.watch(dashboardProvider(widget.k));
    final att = ref.watch(attendanceProvider(widget.k)).value;
    final orders = ref.watch(recentOrdersProvider(widget.k)).value ?? const <RecentOrder>[];
    // A failing waitlist request only hides the card
    final waitlist = ref.watch(waitlistProvider(widget.k)).value;
    return dash.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, __) => loadError(t, _refresh, e),
      data: (d) {
        final tot = d.totals;
        Widget tile(String label, String value, {String? key}) => StatTile(label: label, value: value, valueKey: key == null ? null : Key(key));
        Widget bar(String name, int value, int of, {bool tables = false}) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Text(name)), const SizedBox(width: 8), Flexible(child: Text(tables ? t.tablesOf(formatAmount(value, lang), formatAmount(of, lang)) : '${formatAmount(value, lang)} / ${formatAmount(of, lang)}', textAlign: TextAlign.end, style: theme.textTheme.bodySmall))]),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: of == 0 ? 0 : value / of, minHeight: 8),
                ),
              ]),
            );
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(padding: const EdgeInsets.all(12), children: [
            // Two tiles per row, as tall as the taller one (long amounts wrap instead of overflowing)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: tile(t.ticketsSold, '${formatAmount(tot.ticketsSold, lang)} / ${formatAmount(tot.capacity, lang)}', key: 'sold')),
                const SizedBox(width: 10),
                Expanded(child: tile(t.revenue, formatMmk(tot.revenueMmk, lang), key: 'revenue')),
              ]),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: tile(t.checkedIn, att == null ? formatAmount(tot.checkedIn, lang) : '${formatAmount(att.checkedIn, lang)} / ${formatAmount(att.registered, lang)}', key: 'checkedIn'),
                ),
                const SizedBox(width: 10),
                Expanded(child: tile(t.ordersAndRegistrations, formatAmount(tot.orders, lang))),
              ]),
            ),
            const SizedBox(height: 8),
            Text(t.byTicketType, style: theme.textTheme.titleMedium),
            for (final tt in d.ticketTypes) bar(tt.name, tt.sold, tt.quota, tables: tt.isTable),
            if (d.directSales case final ds?) ...[const SizedBox(height: 8), DirectSalesCard(line: ds, lang: lang)],
            if (d.seatTotals case final st?) ...[
              const SizedBox(height: 12),
              Text(t.seatsTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              // Three tiles per row; the label sits on top, the count below it
              LayoutBuilder(builder: (_, c) {
                final w = (c.maxWidth - 2 * 10) / 3;
                return Wrap(key: const Key('seatCounts'), spacing: 10, runSpacing: 10, children: [
                  for (final (label, n) in [(t.seatsAvailable, st.available), (t.seatsHeld, st.held), (t.seatsGuest, st.guest), (t.seatsSold, st.sold), (t.seatsComp, st.comp), if (st.offered > 0) (t.seatsOffered, st.offered)])
                    SizedBox(width: w, child: StatTile(label: label, value: formatAmount(n, lang), small: true)),
                ]);
              }),
            ],
            if (att != null && att.byGate.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(t.byGate, style: theme.textTheme.titleMedium),
              for (final g in att.byGate)
                ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.door_front_door_outlined), title: Text(g.gate ?? t.noGate), trailing: Text(formatAmount(g.checkedIn, lang))),
            ],
            if (waitlist != null && waitlist.types.any((w) => w.waiting + w.offered > 0)) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('waitlistCard'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: theme.colorScheme.outlineVariant)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.waitlistTitle, style: theme.textTheme.titleMedium),
                  for (final w in waitlist.types.where((w) => w.waiting + w.offered > 0))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(lang == 'my' && (w.nameMy ?? '').isNotEmpty ? w.nameMy! : w.name),
                        Text(t.waitlistLine(formatAmount(w.waiting, lang), formatAmount(w.offered, lang)), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ]),
                    ),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text(t.recentOrders, style: theme.textTheme.titleMedium)),
              if (widget.onAllOrders != null) TextButton(key: const Key('allOrdersLink'), onPressed: widget.onAllOrders, child: Text(t.allOrders)),
            ]),
            if (orders.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(t.noOrders)),
            for (final o in orders.take(10))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${t.ticketCount(o.quantity, formatAmount(o.quantity, lang))} · ${formatMmk(o.totalMmk, lang)}'),
                subtitle: Text([o.buyer ?? '', formatDayTime(o.createdAt, lang)].where((s) => s.isNotEmpty).join(' · ')),
                trailing: E360Badge(orderStatusLabel(t, o.status), kind: o.status == 'PAID' ? E360BadgeKind.success : E360BadgeKind.neutral),
              ),
            const SizedBox(height: 8),
            Text(t.updatedAt(formatTime(_updated, lang)), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          ]),
        );
      },
    );
  }
}

/// "Paid outside Event 360": sales the organizer recorded themselves, on a line of their own. The amount is what they typed; the card
/// says it is not part of sales, commission or what Event 360 owes.
class DirectSalesCard extends StatelessWidget {
  const DirectSalesCard({super.key, required this.line, required this.lang});
  final DirectSalesLine line;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    return Container(
      key: const Key('directSalesCard'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: theme.colorScheme.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.paidOutside, key: const Key('paidOutsideTitle'), style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(t.paidOutsideLine(line.count, formatAmount(line.count, lang), line.places, formatAmount(line.places, lang)), key: const Key('paidOutsideLine'), style: theme.textTheme.bodyMedium),
        Text(formatMmk(line.amountMmk, lang), key: const Key('paidOutsideAmount'), style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(t.paidOutsideCaption, style: theme.textTheme.bodySmall),
      ]),
    );
  }
}

/// Overview number tile: label on top, the number big in the display font.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.valueKey, this.small = false, this.oneLine = false});
  final String label;
  final String value;
  final Key? valueKey;
  final bool small;

  /// Keeps the value on one line, shrinking it when it does not fit.
  final bool oneLine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final my = Localizations.localeOf(context).languageCode == 'my';
    final size = small ? (my ? 20.0 : 22.0) : (my ? 22.0 : 26.0);
    return Container(
      padding: EdgeInsets.all(small ? 12 : 14),
      decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: theme.colorScheme.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        if (oneLine)
          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(value, key: valueKey, maxLines: 1, style: theme.textTheme.titleLarge?.copyWith(fontSize: size)))
        else
          Text(value, key: valueKey, style: theme.textTheme.titleLarge?.copyWith(fontSize: size)),
      ]),
    );
  }
}
