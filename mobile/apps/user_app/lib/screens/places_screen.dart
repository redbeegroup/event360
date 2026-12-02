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

/// "My places": the host's view of the places they hold or sent for one event. It needs a connection: other people's names and numbers
/// are never saved on the phone.
class PlacesScreen extends ConsumerWidget {
  const PlacesScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final async = ref.watch(eventPlacesProvider(eventId));
    final view = ref.owned(async);
    Widget body;
    if (view == null) {
      body = async.isLoading || (async.hasValue && !async.hasError)
          ? const Center(child: CircularProgressIndicator())
          : MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(eventPlacesProvider(eventId)));
    } else {
      body = _PlacesBody(eventId: eventId, view: view);
    }
    final canSend = view != null && view.places.any((p) => p.canSend);
    return Scaffold(
      appBar: AppBar(title: Text(t.shMyPlaces)),
      body: body,
      bottomNavigationBar: canSend
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  key: const Key('sendPlaces'),
                  style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52))),
                  onPressed: () => context.push('/event/$eventId/places/send?t=${view.places.where((p) => p.canSend).map((p) => p.ticketId).join(',')}'),
                  child: Text(t.shSendPlaces, textAlign: TextAlign.center),
                ),
              ),
            )
          : null,
    );
  }
}

class _PlacesBody extends ConsumerWidget {
  const _PlacesBody({required this.eventId, required this.view});
  final String eventId;
  final PlacesView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sorted = [...view.places]..sort((a, b) {
        final c = (a.tableKey ?? '').compareTo(b.tableKey ?? '');
        return c != 0 ? c : (a.place ?? 1 << 20).compareTo(b.place ?? 1 << 20);
      });
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(eventPlacesProvider(eventId));
        await ref.read(eventPlacesProvider(eventId).future).catchError((_) => view);
      },
      child: ListView(
        key: const Key('placesList'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(pickLang(lang, view.eventTitle, view.eventTitleMy), key: const Key('placesEvent'), style: theme.textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(formatEventDate(view.startsAt, lang), style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          for (final table in view.tables) _TablePicture(table: table, places: view.places, scheme: scheme),
          Wrap(
            key: const Key('placesLegend'),
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final s in PlaceState.values)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  _Dot(placeStateColor(s, scheme)),
                  const SizedBox(width: 6),
                  Flexible(child: Text(placeStateText(t, s), style: theme.textTheme.bodySmall)),
                ]),
            ],
          ),
          const SizedBox(height: 12),
          if (sorted.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(t.shNoPlaces, textAlign: TextAlign.center)),
          for (final p in sorted) _PlaceRow(eventId: eventId, view: view, place: p),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(width: 14, height: 14, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// One table with each place coloured by its state. The picture draws on a canvas, so it gets a text label of its own.
class _TablePicture extends StatelessWidget {
  const _TablePicture({required this.table, required this.places, required this.scheme});
  final PlacesTable table;
  final List<PlaceItem> places;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final colors = [
      for (var n = 1; n <= table.places; n++)
        placeStateColor(places.where((p) => p.tableKey == table.key && p.place == n).firstOrNull?.state ?? PlaceState.givenAway, scheme),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Center(
        child: Semantics(
          key: Key('tablePicture-${table.key}'),
          label: t.shTableSemantics(table.label, formatCount(table.places, lang)),
          image: true,
          child: ExcludeSemantics(
            child: TablePicture(shape: table.shape == 'RECT' ? TableShape.rect : TableShape.round, places: table.places, placeColors: colors, label: table.label, size: 220),
          ),
        ),
      ),
    );
  }
}

class _PlaceRow extends ConsumerStatefulWidget {
  const _PlaceRow({required this.eventId, required this.view, required this.place});
  final String eventId;
  final PlacesView view;
  final PlaceItem place;
  @override
  ConsumerState<_PlaceRow> createState() => _PlaceRowState();
}

class _PlaceRowState extends ConsumerState<_PlaceRow> {
  bool _busy = false;

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Runs a places call: shows what happened in the app's words, then reads the places again whatever the answer (a refusal usually
  /// means the place changed under us).
  Future<void> _run(Future<void> Function() call, String done) async {
    final t = L10n.of(context);
    setState(() => _busy = true);
    try {
      await call();
      if (mounted) _say(done);
    } catch (e) {
      if (mounted) _say(placeErrorText(t, e));
    }
    refreshPlaces(ref, widget.eventId);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _takeBack() async {
    final t = L10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.shTakeBackTitle),
        content: Text(t.shTakeBackBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(t.cancel)),
          FilledButton(key: const Key('takeBackConfirm'), style: E360Buttons.navy, onPressed: () => Navigator.of(c).pop(true), child: Text(t.shTakeBack)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => ref.read(apiProvider).takeBackPlace(widget.eventId, widget.place.ticketId), t.shTakenBack);
  }

  Future<void> _giveAway() async {
    final t = L10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t.shGiveAwayTitle),
        content: Text(t.shGiveAwayBody, key: const Key('giveAwayWarning')),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(t.cancel)),
          FilledButton(key: const Key('giveAwayConfirm'), style: E360Buttons.navy, onPressed: () => Navigator.of(c).pop(true), child: Text(t.shGiveAwayConfirm)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => ref.read(apiProvider).releasePlace(widget.eventId, widget.place.ticketId), t.shGivenAway);
  }

  Future<void> _sendElse() async {
    final t = L10n.of(context);
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _SendElseDialog(eventId: widget.eventId, view: widget.view, place: widget.place),
    );
    if (done == true) {
      if (mounted) _say(t.shSentElse);
      refreshPlaces(ref, widget.eventId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final p = widget.place;
    final color = placeStateColor(p.state, theme.colorScheme);
    final seat = pickLang(lang, p.seatLabel, p.seatLabelMy);
    final type = pickLang(lang, p.ticketTypeName, p.ticketTypeNameMy);
    final title = p.place != null ? t.shPlaceNumber(formatCount(p.place!, lang)) : (seat.isNotEmpty ? seat : type);
    final sentOut = p.state == PlaceState.sent || p.state == PlaceState.opened;
    final giveAwayShown = sentOut || p.state == PlaceState.arrived;
    final blockText = p.canRelease ? null : placeReasonText(t, p.releaseBlock);
    ButtonStyle small(ButtonStyle s) => s.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 44)), padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)));
    return Card(
      key: Key('place-${p.ticketId}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 3,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleMedium),
                if (p.place != null || seat.isNotEmpty) Text([if (p.place != null && seat.isNotEmpty) seat, type].join(' · '), style: theme.textTheme.bodySmall),
              ]),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: Container(
                key: Key('placeState-${p.ticketId}'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20), border: Border.all(color: color)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _Dot(color),
                  const SizedBox(width: 6),
                  Flexible(child: Text(placeStateText(t, p.state), style: theme.textTheme.labelMedium)),
                ]),
              ),
            ),
          ]),
          if (p.name != null && p.name!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.name!, key: Key('placeName-${p.ticketId}'), style: theme.textTheme.bodyMedium)),
          if (p.phone != null && p.phone!.isNotEmpty) Text(p.phone!, key: Key('placePhone-${p.ticketId}'), style: theme.textTheme.bodySmall),
          if (p.canTakeBack || giveAwayShown)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, runSpacing: 4, children: [
                if (p.canTakeBack)
                  OutlinedButton(key: Key('placeTakeBack-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy ? null : _takeBack, child: Text(t.shTakeBack)),
                if (sentOut && p.canTakeBack)
                  OutlinedButton(key: Key('placeSendElse-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy ? null : _sendElse, child: Text(t.shSendElse)),
                if (giveAwayShown && (p.canRelease || blockText != null))
                  OutlinedButton(key: Key('placeGiveAway-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy || !p.canRelease ? null : _giveAway, child: Text(t.shGiveAway)),
              ]),
            ),
          if (giveAwayShown && blockText != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(blockText, key: Key('placeGiveAwayWhy-${p.ticketId}'), style: theme.textTheme.bodySmall)),
        ]),
      ),
    );
  }
}

/// One row form: take the place back and send it to someone else.
class _SendElseDialog extends ConsumerStatefulWidget {
  const _SendElseDialog({required this.eventId, required this.view, required this.place});
  final String eventId;
  final PlacesView view;
  final PlaceItem place;
  @override
  ConsumerState<_SendElseDialog> createState() => _SendElseDialogState();
}

class _SendElseDialogState extends ConsumerState<_SendElseDialog> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _alsoText = false;

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = L10n.of(context);
    final phone = normalizePhoneInput(_phone.text);
    if (!isValidMyanmarPhone(phone)) return setState(() => _error = t.shErrInvalidPhone);
    final mine = ref.read(sessionProvider).value?.phone;
    if (mine != null && mine.isNotEmpty && phoneCore(mine) == phoneCore(phone)) return setState(() => _error = t.shErrOwnNumber);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = _name.text.trim();
      await ref.read(apiProvider).sendPlaceTo(widget.eventId, widget.place.ticketId, phone, name: name.isEmpty ? null : name, alsoText: _alsoText);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = placeErrorText(t, e);
      });
      refreshPlaces(ref, widget.eventId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    return AlertDialog(
      title: Text(t.shSendElse),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.shSendElseBody),
          const SizedBox(height: 12),
          TextField(
            key: const Key('sendElsePhone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: t.phoneNumber, hintText: '09xxxxxxxxx', errorText: _error, errorMaxLines: 4),
          ),
          const SizedBox(height: 8),
          TextField(key: const Key('sendElseName'), controller: _name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: t.shNameOptional)),
          if (widget.view.textsPerPlace > 0)
            CheckboxListTile(
              key: const Key('sendElseText'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _alsoText,
              onChanged: _busy ? null : (v) => setState(() => _alsoText = v ?? false),
              title: Text(t.shAlsoText(formatCount(widget.view.textsLeftToday, lang))),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: Text(t.cancel)),
        FilledButton(key: const Key('sendElseConfirm'), style: E360Buttons.navy, onPressed: _busy ? null : _send, child: Text(t.send)),
      ],
    );
  }
}
