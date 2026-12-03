import 'package:event360_core/event360_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/checkin_controller.dart';
import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';

/// Why the server did not accept a scan the device let in, in plain words.
String noticeReason(L10n t, RejectedScan r) => r.result == 'TRANSFERRED'
    ? t.tcWhyTransferred
    : syncReason(t, ScanOutcome(result: r.result, reason: r.reason));

/// The reasons are worded to go mid-sentence ("Not valid after sync — this place went to someone else"); on a line of
/// their own in the notice they start with a capital (Myanmar has no capitals and is unchanged).
String asSentence(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Sits above every screen (in the app's `builder`). While a rejected scan has not been dismissed and no result card is
/// open, a full-screen notice covers the app: no tap outside, no back gesture, one button.
class DoorNoticeGate extends ConsumerStatefulWidget {
  const DoorNoticeGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<DoorNoticeGate> createState() => _DoorNoticeGateState();
}

class _DoorNoticeGateState extends ConsumerState<DoorNoticeGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The back gesture is taken while the notice is up.
  @override
  Future<bool> didPopRoute() async => ref.read(checkinProvider).noticeDue;

  @override
  Widget build(BuildContext context) {
    final due = ref.watch(checkinProvider.select((s) => s.noticeDue));
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: due, child: ExcludeSemantics(excluding: due, child: widget.child)),
      if (due) const Positioned.fill(child: _DoorNotice()),
    ]);
  }
}

class _DoorNotice extends ConsumerWidget {
  const _DoorNotice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final rejected = ref.watch(checkinProvider.select((s) => s.rejected));
    final theme = Theme.of(context);
    return Material(
      key: const Key('doorNotice'),
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        child: Column(children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.warning_amber_rounded, color: theme.colorScheme.error, size: 32),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t.tcNoticeTitle, style: theme.textTheme.titleLarge)),
                ]),
                const SizedBox(height: 10),
                Text(t.tcNoticeIntro, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 16),
                for (final r in rejected) _RejectedCard(r, lang: lang),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  ref.read(checkinProvider.notifier).dismissNotice();
                },
                child: Text(t.tcNoticeDismiss, textAlign: TextAlign.center),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _RejectedCard extends StatelessWidget {
  const _RejectedCard(this.r, {required this.lang});
  final RejectedScan r;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final seat = (lang == 'my' && (r.shownSeatMy ?? '').isNotEmpty ? r.shownSeatMy : r.shownSeat) ?? '';
    final name = (r.shownName ?? '').trim();
    return Container(
      key: Key('rejected-${r.clientId}'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.error.withValues(alpha: 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (seat.isNotEmpty) Text(seat, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(name.isEmpty ? t.tcNoticeNoName : t.tcNoticeShown(name)),
        const SizedBox(height: 4),
        Text(asSentence(noticeReason(t, r)), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        if (r.holderNow != null) ...[
          const SizedBox(height: 4),
          Text(t.tcNoticeNow(r.holderNow!)),
        ],
      ]),
    );
  }
}
