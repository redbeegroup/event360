import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/checkin_controller.dart';
import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/result_card.dart';
import '../widgets/undo.dart';
import '../widgets/lang_button.dart';

/// Find a guest by name, phone digits or ticket code when their QR can't be scanned.
class LookupScreen extends ConsumerStatefulWidget {
  const LookupScreen({super.key});
  @override
  ConsumerState<LookupScreen> createState() => _LookupScreenState();
}

class _LookupScreenState extends ConsumerState<LookupScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<CrewTicket>? _results;

  /// Found from the saved list (offline): its table counts say "at least" for as long as these results show.
  bool _approx = false;
  bool _loading = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v));
  }

  Future<void> _search(String v) async {
    if (v.trim().length < 2) {
      setState(() => _results = null);
      return;
    }
    setState(() => _loading = true);
    try {
      final r = await ref.read(checkinProvider.notifier).search(v);
      final approx = !ref.read(checkinProvider).online;
      if (mounted) {
        setState(() {
          _results = r;
          _approx = approx;
        });
      }
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _checkIn(CrewTicket tk) async {
    final t = L10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(t.confirmCheckIn(tk.holderName)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
          FilledButton(style: compactFilled, onPressed: () => Navigator.pop(c, true), child: Text(t.checkIn)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // The door notice waits while this card is open
    final ctrl = ref.read(checkinProvider.notifier);
    ctrl.holdNotice();
    var shown = false;
    try {
      final out = await ctrl.checkIn(tk);
      if (!mounted) return; // staff left meanwhile: the result stays for the scan screen to show
      shown = true;
      await showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
            child: ResultCard(outcome: out, lang: ref.read(langProvider), onClose: () => Navigator.pop(c)),
          ),
        ),
      );
    } finally {
      if (shown) ctrl.dismissResult(); // the card was shown in the dialog; the scan screen has nothing of it to show
      ctrl.releaseNotice();
    }
    if (!mounted) return;
    await _search(_q.text);
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final local = ref.watch(checkinProvider.select((s) => s.localChecked));
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final okBg = dark ? E360DarkColors.successBadgeBg : E360Colors.successBadgeBg;
    final okInk = dark ? E360DarkColors.success : E360Colors.success;
    return Scaffold(
      appBar: AppBar(title: Text(t.lookup)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            key: const Key('lookupInput'),
            controller: _q,
            autofocus: true,
            onChanged: _onChanged,
            onSubmitted: _search,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.searchHint),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _results == null
              ? const SizedBox.shrink()
              : _results!.isEmpty
                  ? Center(child: Text(t.noResults))
                  : ListView.separated(
                      itemCount: _results!.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final tk = _results![i];
                        final inside = tk.isCheckedIn || local.containsKey(tk.id);
                        final ci = tk.checkedIn;
                        final action = switch (tk.status) {
                          'VALID' when !inside => FilledButton(style: compactFilled, onPressed: () => _checkIn(tk), child: Text(t.checkIn)),
                          'CHECKED_IN' => OutlinedButton(style: E360Buttons.outline, onPressed: () => confirmUndo(context, ref, tk.id, tk.holderName).then((_) => _search(_q.text)), child: Text(t.undo)),
                          'VALID' => E360Badge(t.offlineChecked, kind: E360BadgeKind.success),
                          _ => E360Badge(resultStyle(t, ScanOutcome(result: tk.status)).title),
                        };
                        // Large text: the action moves under the details instead of squeezing beside them
                        final large = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
                        final details = [
                          if (tk.seat != null && tk.seat!.isNotEmpty) pickLang(lang, tk.seat, tk.seatMy),
                          pickLang(lang, tk.ticketTypeName, tk.ticketTypeNameMy),
                          '#${tk.code}',
                          if (tk.phoneLast4 != null && !tk.holderName.contains(tk.phoneLast4!)) '••${tk.phoneLast4}',
                          if (inside && ci != null) t.checkedInAt(formatTime(ci.at, lang)),
                        ].join(' · ');
                        final sharing = sharingLines(t, lang, tk, approximate: _approx);
                        final lines = [
                          if (sharing.table != null) Text(sharing.table!, key: Key('lookupTable-${tk.id}')),
                          if (sharing.guestOf != null) Text(sharing.guestOf!, key: Key('lookupGuestOf-${tk.id}')),
                        ];
                        final groups = tk.groups.isEmpty ? null : GroupLabels(key: Key('lookupGroups-${tk.id}'), labels: [for (final g in tk.groups) g.label(lang)]);
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: inside ? okBg : theme.colorScheme.surfaceContainerHighest,
                            child: Icon(inside ? Icons.check : Icons.confirmation_number_outlined, color: inside ? okInk : theme.colorScheme.primary),
                          ),
                          title: Text(tk.holderName, style: theme.textTheme.titleSmall),
                          subtitle: large
                              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(details), ...lines, if (groups != null) ...[const SizedBox(height: 6), groups], const SizedBox(height: 8), action])
                              : groups == null && lines.isEmpty
                                  ? Text(details)
                                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(details), ...lines, if (groups != null) ...[const SizedBox(height: 6), groups]]),
                          trailing: large ? null : action,
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}
