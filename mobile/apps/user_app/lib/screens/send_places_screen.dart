import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/format.dart';
import '../app/places_providers.dart';
import '../app/places_text.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';

/// Send places to guests: pick the places, one row per place (phone, optional name), then Send. Afterwards a sheet offers the
/// ready-made message through the phone's share menu.
class SendPlacesScreen extends ConsumerStatefulWidget {
  const SendPlacesScreen({super.key, required this.eventId, this.ticketIds = const []});
  final String eventId;

  /// The places ticked when the screen opens.
  final List<String> ticketIds;
  @override
  ConsumerState<SendPlacesScreen> createState() => _SendPlacesScreenState();
}

class _SendPlacesScreenState extends ConsumerState<SendPlacesScreen> {
  late final Set<String> _picked = {...widget.ticketIds};
  final _phones = <String, TextEditingController>{};
  final _names = <String, TextEditingController>{};
  final _rowErrors = <String, String>{};
  bool _alsoText = false;
  bool _busy = false;

  /// Sent: the button stays off while the message sheet is open, with no spinner behind it.
  bool _done = false;
  String? _error;

  /// How many pasted numbers found no empty row.
  String? _pasteNote;

  @override
  void dispose() {
    for (final c in [..._phones.values, ..._names.values]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _phone(String id) => _phones.putIfAbsent(id, TextEditingController.new);
  TextEditingController _name(String id) => _names.putIfAbsent(id, TextEditingController.new);

  Future<void> _paste(List<PlaceItem> sendable) async {
    final t = L10n.of(context);
    final text = await showDialog<String>(context: context, builder: (_) => _PasteDialog(t: t));
    if (text == null || !mounted) return;
    final guests = parsePastedGuests(text);
    if (guests.isEmpty) return;
    setState(() {
      // A row that already has a number keeps it: the pasted ones fill the empty rows in order.
      final empty = sendable.where((p) => _picked.contains(p.ticketId) && _phone(p.ticketId).text.trim().isEmpty).toList();
      for (var i = 0; i < guests.length && i < empty.length; i++) {
        final id = empty[i].ticketId;
        _phone(id).text = guests[i].phone;
        if (guests[i].name != null && _name(id).text.trim().isEmpty) _name(id).text = guests[i].name!;
        _rowErrors.remove(id);
      }
      final left = guests.length - empty.length;
      _pasteNote = left > 0 ? t.shPasteLeftOut(formatCount(left, ref.read(langProvider))) : null;
      _error = null;
    });
  }

  Future<void> _send(PlacesView view, List<PlaceItem> sendable) async {
    final t = L10n.of(context);
    final rows = sendable.where((p) => _picked.contains(p.ticketId)).toList();
    final toSend = <PlaceToSend>[];
    final bad = <String, String>{};
    for (final p in rows) {
      final phone = normalizePhoneInput(_phone(p.ticketId).text);
      if (!isValidMyanmarPhone(phone)) {
        bad[p.ticketId] = t.shErrInvalidPhone;
        continue;
      }
      // The same number on two rows is fine (a guest may get several places); your own number is not.
      final mine = ref.read(sessionProvider).value?.phone;
      if (mine != null && mine.isNotEmpty && phoneCore(mine) == phoneCore(phone)) {
        bad[p.ticketId] = t.shErrOwnNumber;
        continue;
      }
      final name = _name(p.ticketId).text.trim();
      toSend.add((ticketId: p.ticketId, phone: phone, name: name.isEmpty ? null : name));
    }
    setState(() {
      _rowErrors
        ..clear()
        ..addAll(bad);
      _error = null;
      _pasteNote = null;
    });
    if (bad.isNotEmpty || toSend.isEmpty) return;
    setState(() => _busy = true);
    try {
      final sent = await ref.read(apiProvider).sendPlaces(widget.eventId, toSend, alsoText: _alsoText && view.textsPerPlace > 0 && view.textsLeftToday > 0);
      refreshPlaces(ref, widget.eventId);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = true;
      });
      final message = placesMessage(t, view, sent > 0 ? sent : toSend.length, ref.read(langProvider));
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => MessageSheet(message: message),
      );
      if (mounted) context.canPop() ? context.pop() : context.go('/event/${widget.eventId}/places');
    } catch (e) {
      refreshPlaces(ref, widget.eventId);
      if (mounted) {
        setState(() {
          _busy = false;
          _error = placeErrorText(t, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final async = ref.watch(eventPlacesProvider(widget.eventId));
    final view = ref.owned(async);
    final title = Text(t.shSendPlaces);
    if (view == null) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: async.isLoading || (async.hasValue && !async.hasError)
            ? const Center(child: CircularProgressIndicator())
            : MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(eventPlacesProvider(widget.eventId))),
      );
    }
    final sendable = view.places.where((p) => p.canSend).toList()
      ..sort((a, b) {
        final c = (a.tableKey ?? '').compareTo(b.tableKey ?? '');
        return c != 0 ? c : (a.place ?? 1 << 20).compareTo(b.place ?? 1 << 20);
      });
    String label(PlaceItem p) {
      final seat = pickLang(lang, p.seatLabel, p.seatLabelMy);
      final base = p.place != null ? t.shPlaceNumber(formatCount(p.place!, lang)) : (seat.isNotEmpty ? seat : pickLang(lang, p.ticketTypeName, p.ticketTypeNameMy));
      return p.place != null && seat.isNotEmpty ? '$base · $seat' : base;
    }

    final rows = sendable.where((p) => _picked.contains(p.ticketId)).toList();
    return Scaffold(
      appBar: AppBar(title: title),
      body: ListView(
        key: const Key('sendList'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(pickLang(lang, view.eventTitle, view.eventTitleMy), style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          Text(t.shChoosePlaces, style: theme.textTheme.titleSmall),
          for (final p in sendable)
            CheckboxListTile(
              key: Key('pick-${p.ticketId}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _picked.contains(p.ticketId),
              onChanged: _busy ? null : (v) => setState(() => v == true ? _picked.add(p.ticketId) : _picked.remove(p.ticketId)),
              title: Text(label(p)),
            ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text(t.shGuestsHeading, style: theme.textTheme.titleSmall)),
            ]),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('pasteNumbers'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _busy ? null : () => _paste(sendable),
                icon: const Icon(Icons.content_paste),
                label: Text(t.shPasteNumbers),
              ),
            ),
            for (final p in rows)
              Padding(
                key: Key('sendRow-${p.ticketId}'),
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(label(p), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  TextField(
                    key: Key('sendPhone-${p.ticketId}'),
                    controller: _phone(p.ticketId),
                    keyboardType: TextInputType.phone,
                    enabled: !_busy,
                    decoration: InputDecoration(labelText: t.phoneNumber, hintText: '09xxxxxxxxx', errorText: _rowErrors[p.ticketId], errorMaxLines: 4),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: Key('sendName-${p.ticketId}'),
                    controller: _name(p.ticketId),
                    enabled: !_busy,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(labelText: t.shNameOptional),
                  ),
                ]),
              ),
          ],
          // Only when the server allows texts. Nothing here says which guests already use the app.
          if (view.textsPerPlace > 0) ...[
            CheckboxListTile(
              key: const Key('alsoText'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _alsoText && view.textsLeftToday > 0,
              onChanged: _busy || view.textsLeftToday <= 0 ? null : (v) => setState(() => _alsoText = v ?? false),
              title: Text(t.shAlsoText(formatCount(view.textsLeftToday, lang))),
            ),
            if (view.textsLeftToday <= 0) Text(t.shAlsoTextNone, key: const Key('alsoTextNone'), style: theme.textTheme.bodySmall),
          ],
          if (_pasteNote != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_pasteNote!, key: const Key('pasteNote'), style: theme.textTheme.bodySmall)),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, key: const Key('sendError'), style: TextStyle(color: theme.colorScheme.error))),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('sendConfirm'),
            style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52))),
            onPressed: _busy || _done || rows.isEmpty ? null : () => _send(view, sendable),
            child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)) : Text(t.send),
          ),
        ],
      ),
    );
  }
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog({required this.t});
  final L10n t;
  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _text = TextEditingController();
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return AlertDialog(
      title: Text(t.shPasteTitle),
      content: SingleChildScrollView(
        child: TextField(key: const Key('pasteField'), controller: _text, autofocus: true, minLines: 4, maxLines: 8, keyboardType: TextInputType.multiline, decoration: InputDecoration(hintText: t.shPasteHint)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.cancel)),
        FilledButton(key: const Key('pasteApply'), style: E360Buttons.navy, onPressed: () => Navigator.of(context).pop(_text.text), child: Text(t.shPasteApply)),
      ],
    );
  }
}

/// After a send: the ready-made message, to share through the phone's own apps.
class MessageSheet extends ConsumerWidget {
  const MessageSheet({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t.shSentTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(t.shSentBody),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
            child: SelectableText(message, key: const Key('shareMessage')),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('shareMessageButton'),
            style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52))),
            onPressed: () async {
              try {
                await ref.read(shareTextProvider)(message);
              } catch (_) {}
            },
            child: Text(t.shShareMessage, textAlign: TextAlign.center),
          ),
          TextButton(key: const Key('shareClose'), style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => Navigator.of(context).pop(), child: Text(t.shClose)),
        ]),
      ),
    );
  }
}
