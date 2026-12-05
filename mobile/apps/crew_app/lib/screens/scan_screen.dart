import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/checkin_controller.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/qr_scanner_view.dart';
import '../widgets/result_card.dart';
import '../widgets/undo.dart';
import '../widgets/lang_button.dart';

/// The door: camera + big result card, attendance counter, offline banner, and a text box for handheld scanners.
class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});
  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  Timer? _hide;

  /// Whether this screen is holding the door notice back because its result card is on screen.
  bool _holding = false;

  /// Door staff are using the manual input (a keyboard-wedge scanner types into it): it was the last control focused
  /// here. Followed as focus moves, not read when the notice comes: a click outside a text field (closing a result
  /// card with a mouse, or any tap on the web) drops its focus without staff choosing anything else, and the notice
  /// takes it too; neither changes this. Focusing another control (the lookup field, a dialog's button) does.
  bool _inputInUse = false;

  void _followFocus() {
    final f = FocusManager.instance.primaryFocus;
    if (f == null || f is FocusScopeNode) return; // focus dropped to nothing in particular
    _inputInUse = identical(f, _focus);
  }

  /// After the notice or a result card has gone: the input gets its focus back if staff were using it, once the frame
  /// (and the tap's own focus handling) has settled. Never on a screen where staff had not been typing (no surprise
  /// keyboard on a phone), and not while another screen is on top.
  void _restoreInput() {
    if (!_inputInUse) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_inputInUse || _focus.hasFocus) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final st = ref.read(checkinProvider);
      if (st.noticeDue || st.last != null) return;
      _focus.requestFocus();
    });
  }

  /// A finger tap outside the input puts the on-screen keyboard away, as people expect on a phone: the input stops
  /// being "in use" until staff tap it again. Not while a result card is showing (that tap closes the card), and not
  /// for a mouse click (a desk with a handheld scanner keeps typing into the input).
  bool _fingerTapOutside(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch && e.kind != PointerDeviceKind.stylus) return false;
    if (ref.read(checkinProvider).last != null) return false;
    _inputInUse = false;
    _focus.unfocus();
    return true;
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_followFocus);
  }

  /// Accepted results clear themselves so the next guest can step up; problems stay until tapped. This covers every
  /// result shown here, also one left by the lookup screen.
  void _onResult(ScanOutcome? was, ScanOutcome? now) {
    if (identical(was, now)) return;
    _hide?.cancel();
    if (now == null) _restoreInput(); // the card was closed (a click on it may have taken the input's focus)
    if (now == null || !now.accepted) return;
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && identical(ref.read(checkinProvider).last, now)) ref.read(checkinProvider.notifier).dismissResult();
    });
  }

  void _onNoticeDue(bool? was, bool due) {
    if (!due && was == true) _restoreInput();
  }
  CheckinController? _ctrl;

  /// The notice waits only while a result card is ACTUALLY visible here: its card is shown (the lookup screen clears the card it showed in its own dialog).
  void _syncHold(bool visible) {
    if (visible == _holding) return;
    _holding = visible;
    final ctrl = _ctrl ?? ref.read(checkinProvider.notifier);
    _ctrl = ctrl;
    Future.microtask(() {
      try {
        visible ? ctrl!.holdNotice() : ctrl!.releaseNotice();
      } catch (_) {
        // the controller went away with its session
      }
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_followFocus);
    _syncHold(false);
    _hide?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _handle(String raw) async {
    // While the door notice is up nothing is scanned: no check-in, no result card
    if (ref.read(checkinProvider).noticeDue) return;
    final ctrl = ref.read(checkinProvider.notifier);
    try {
      final out = await ctrl.scan(raw);
      if (out == null || !mounted) return;
      out.accepted ? HapticFeedback.lightImpact() : HapticFeedback.heavyImpact();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L10n.of(context).sessionEnded)));
        await ref.read(sessionProvider.notifier).signOut();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final session = ref.watch(sessionProvider);
    final st = ref.watch(checkinProvider);
    ref.listen(checkinProvider.select((s) => s.noticeDue), _onNoticeDue);
    ref.listen<ScanOutcome?>(checkinProvider.select((s) => s.last), _onResult);
    final event = session?.event;
    if (event == null) return const SizedBox.shrink();
    final last = st.last;
    _syncHold(last != null);
    final total = st.registered;
    final pct = total == 0 ? 0.0 : (st.checkedIn / total).clamp(0.0, 1.0);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final success = dark ? E360DarkColors.success : E360Colors.success;
    final warnInk = dark ? E360DarkColors.amberInk : E360Colors.amberInk;
    final warnBg = dark ? E360DarkColors.amberBg : E360Colors.amberBg;

    final banners = <Widget>[
      if (!st.online)
        MaterialBanner(
          backgroundColor: warnBg,
          dividerColor: Colors.transparent,
          leading: Icon(Icons.cloud_off, color: warnInk),
          content: Text(t.offlineBanner(st.pending.length), style: TextStyle(color: warnInk, fontWeight: FontWeight.w600)),
          actions: [TextButton(onPressed: () => ref.read(checkinProvider.notifier).refresh(), child: Text(t.retry))],
        ),
      if (st.syncFailing)
        MaterialBanner(
          backgroundColor: warnBg,
          dividerColor: Colors.transparent,
          leading: Icon(Icons.error_outline, color: warnInk),
          content: Text(t.tcSyncFailing, style: TextStyle(color: warnInk, fontWeight: FontWeight.w600)),
          actions: [TextButton(onPressed: () => ref.read(checkinProvider.notifier).refresh(), child: Text(t.retry))],
        ),
      if (st.conflicts.isNotEmpty)
        MaterialBanner(
          backgroundColor: warnBg,
          dividerColor: Colors.transparent,
          leading: Icon(Icons.warning_amber_rounded, color: warnInk),
          // Only duplicates keep the old words; any other problem (invalid, cancelled, refunded) says some check-ins were not valid.
          content: Text('${st.conflicts.every((c) => c.result == 'ALREADY_CHECKED_IN') ? t.syncConflict : t.syncNotValid}: ${st.conflicts.map((c) => c.ticket?.holderName ?? '?').join(', ')}', style: TextStyle(color: warnInk)),
          actions: [TextButton(onPressed: () => ref.read(checkinProvider.notifier).clearConflicts(), child: Text(t.ok))],
        ),
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(pickLang(lang, event.title, event.titleMy), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Text([if (session!.gate.isNotEmpty) session.gate, session.deviceName].join(' · '), style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          IconButton(tooltip: t.lookup, icon: const Icon(Icons.person_search), onPressed: () => context.push('/lookup')),
          IconButton(tooltip: t.activity, icon: const Icon(Icons.history), onPressed: () => context.push('/activity')),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'lang') await ref.read(langProvider.notifier).toggle();
              if (v == 'switch') await afterNotice(ref, () => ref.read(sessionProvider.notifier).changeEventOrGate());
              if (v == 'out') await afterNotice(ref, () => ref.read(sessionProvider.notifier).signOut());
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'lang', child: Text(t.language)),
              PopupMenuItem(value: 'switch', child: Text(t.switchEvent)),
              PopupMenuItem(value: 'out', child: Text(t.signOut)),
            ],
          ),
        ],
      ),
      body: Column(children: [
        // Attendance
        DecoratedBox(
          decoration: BoxDecoration(color: scheme.surface, border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(children: [
              Row(children: [
                Icon(Icons.groups, size: 22, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(t.attendance(st.checkedIn, total), key: const Key('attendance'), style: theme.textTheme.titleMedium)),
                if (st.pending.isNotEmpty) Flexible(child: Text(t.pendingSync(st.pending.length), key: const Key('pendingCount'), textAlign: TextAlign.end, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700))),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(8), color: success, backgroundColor: scheme.surfaceContainerHighest),
            ]),
          ),
        ),
        // With large text the banners scroll inside a third of the screen so the camera keeps room
        if (MediaQuery.textScalerOf(context).scale(1) >= 1.5)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.35),
            child: SingleChildScrollView(child: Column(children: banners)),
          )
        else
          ...banners,
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            QrScannerView(onCode: _handle, paused: st.busy || st.noticeDue),
            if (st.busy) const Center(child: CircularProgressIndicator()),
            if (last == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 16,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(22)),
                    child: Text(t.pointCamera, style: const TextStyle(color: Colors.white)),
                  ),
                ),
              ),
            if (last != null)
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                bottom: 12,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ResultCard(
                  key: const Key('result'),
                  outcome: last,
                  lang: lang,
                  onClose: () => ref.read(checkinProvider.notifier).dismissResult(),
                  onUndo: last.accepted && !last.offline && last.ticket != null
                      ? () => confirmUndo(context, ref, last.ticket!.id, last.ticket!.holderName)
                      : null,
                  ),
                ),
              ),
          ]),
        ),
        // Typed codes and handheld (keyboard-wedge) scanners
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(children: [
              Expanded(
                // While staff use the input, a tap or click elsewhere on this screen leaves its focus where it is (a
                // keyboard scanner's next code must reach it, also while a result card shows); otherwise the
                // framework's own tap-outside behaviour applies. Choosing another control or screen still moves it.
                child: Actions(
                  actions: {EditableTextTapOutsideIntent: _KeepFocusWhileInUse(() => _inputInUse, _fingerTapOutside)},
                  child: TextField(
                    key: const Key('manualInput'),
                    controller: _input,
                    focusNode: _focus,
                    decoration: InputDecoration(isDense: true, hintText: t.typeOrScan, prefixIcon: const Icon(Icons.keyboard)),
                    onSubmitted: (v) {
                      _input.clear();
                      _handle(v);
                      _focus.requestFocus();
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: compactFilled,
                onPressed: () {
                  final v = _input.text;
                  _input.clear();
                  _handle(v);
                },
                child: Text(t.submit),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The manual input's tap-outside action: nothing while staff use the input, the framework's default otherwise.
class _KeepFocusWhileInUse extends Action<EditableTextTapOutsideIntent> {
  _KeepFocusWhileInUse(this.inUse, this.fingerTap);
  final bool Function() inUse;

  /// Handles a finger tap outside; true when it has dealt with it.
  final bool Function(PointerDownEvent event) fingerTap;

  @override
  Object? invoke(EditableTextTapOutsideIntent intent) {
    if (inUse()) {
      fingerTap(intent.pointerDownEvent);
      return null;
    }
    return callingAction?.invoke(intent);
  }
}
