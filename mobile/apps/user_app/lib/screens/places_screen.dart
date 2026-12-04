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
import '../widgets/dialog_actions.dart';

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
      body = placesLoadView(ref, async, eventId);
    } else {
      body = _PlacesBody(eventId: eventId, view: view);
    }
    final canSend = view != null && view.places.any((p) => p.canSend);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), title: Text(t.shMyPlaces)),
      body: body,
      bottomNavigationBar: canSend
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  key: const Key('sendPlaces'),
                  style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52))),
                  // Nothing is ticked there: the host chooses the places to send (and keeps one for themselves).
                  onPressed: () => context.push('/event/$eventId/places/send'),
                  child: Text(t.shSendPlaces, textAlign: TextAlign.center),
                ),
              ),
            )
          : null,
    );
  }
}

/// What shows while a host's places are not there: a spinner, "no places" for an event where the host has none (404), or a retry.
Widget placesLoadView(WidgetRef ref, AsyncValue<PlacesView> async, String eventId) {
  final t = L10n.of(ref.context);
  final error = async.error;
  if (async.isLoading || (async.hasValue && !async.hasError)) return const Center(child: CircularProgressIndicator());
  if (error is ApiException && error.isNotFound) return MessageView(icon: Icons.event_seat_outlined, message: t.shNoPlacesForEvent);
  return MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(eventPlacesProvider(eventId)));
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
    final sorted = [...view.places]..sort(comparePlaces);
    final tables = [...view.tables]..sort((a, b) => naturalCompare(a.key, b.key));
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
          if (view.changesCloseAt != null) _ChangesClose(view: view, lang: lang),
          const SizedBox(height: 12),
          for (final table in tables) _TablePicture(table: table, places: view.places, scheme: scheme),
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

/// When the organizer closes taking back and sending to someone else; after that, what the host can still do.
class _ChangesClose extends ConsumerWidget {
  const _ChangesClose({required this.view, required this.lang});
  final PlacesView view;
  final String lang;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final at = view.changesCloseAt!;
    // The server's answer decides: a place that can still be taken back means open, the cut-off reason on a place means closed.
    // The phone clock (which can be wrong) is used only when the server gives nothing to decide from.
    final closed = view.places.any((p) => p.canTakeBack)
        ? false
        : view.places.any((p) => p.takeBackBlock == 'PLACE_CHANGES_CLOSED')
            ? true
            : !ref.read(nowProvider)().isBefore(at);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(closed ? t.tcChangesClosed : changesCloseText(t, at, lang), key: const Key('placesChangesClose'), style: Theme.of(context).textTheme.bodyMedium),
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
    // A table sold by the seat has places that are not the host's: they are drawn neutral (not in the legend), never as "given away".
    final here = places.where((p) => p.tableKey == table.key).toList();
    final colors = [
      for (var n = 1; n <= table.places; n++)
        switch (here.where((p) => p.place == n).firstOrNull) {
          final p? => placeStateColor(p.state, scheme),
          null => placeNotYoursColor(scheme),
        },
    ];
    final yours = here.where((p) => p.state != PlaceState.givenAway).length;
    final label = yours >= table.places ? t.shTableSemantics(table.label, formatCount(table.places, lang)) : t.shTableSemanticsYours(table.label, formatCount(table.places, lang), formatCount(yours, lang));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Center(
        child: Semantics(
          key: Key('tablePicture-${table.key}'),
          label: label,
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
        actions: dialogActions(c,
            cancel: TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(t.cancel)),
            confirm: FilledButton(key: const Key('takeBackConfirm'), style: E360Buttons.navy, onPressed: () => Navigator.of(c).pop(true), child: Text(t.shTakeBack))),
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
        actions: dialogActions(c,
            cancel: TextButton(onPressed: () => Navigator.of(c).pop(false), child: Text(t.cancel)),
            confirm: FilledButton(key: const Key('giveAwayConfirm'), style: E360Buttons.navy, onPressed: () => Navigator.of(c).pop(true), child: Text(t.shGiveAwayConfirm))),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => ref.read(apiProvider).releasePlace(widget.eventId, widget.place.ticketId), t.shGivenAway);
  }

  /// The send-to-someone-else form, or with [rename] the same form to change the name of the guest who has the place.
  Future<void> _sendElse({bool rename = false}) async {
    final t = L10n.of(context);
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _SendElseDialog(eventId: widget.eventId, view: widget.view, place: widget.place, rename: rename),
    );
    if (done == true) {
      if (mounted) _say(rename ? t.shNameChanged : t.shSentElse);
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
    // Not for a guest who has arrived: it could only be greyed out.
    final giveAwayShown = sentOut;
    final blockText = p.canRelease ? null : placeReasonText(t, p.releaseBlock);
    final changesClosedText = !p.canTakeBack && p.takeBackBlock == 'PLACE_CHANGES_CLOSED' ? placeReasonText(t, p.takeBackBlock) : null;
    final renameShown = sentOut && p.canRename;
    ButtonStyle small(ButtonStyle s) => s.copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 44)), padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)));
    // At large text the label would not fit beside the title without breaking inside a word: it goes on a line of its own.
    final largeText = MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.3;
    final titleBlock = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: theme.textTheme.titleMedium),
      if (p.place != null || seat.isNotEmpty) Text([if (p.place != null && seat.isNotEmpty) seat, type].join(' · '), style: theme.textTheme.bodySmall),
    ]);
    final statePill = Container(
      key: Key('placeState-${p.ticketId}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20), border: Border.all(color: color)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _Dot(color),
        const SizedBox(width: 6),
        Flexible(child: Text(placeStateText(t, p.state), style: theme.textTheme.labelMedium)),
      ]),
    );
    return Card(
      key: Key('place-${p.ticketId}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (largeText) ...[
            titleBlock,
            const SizedBox(height: 6),
            Align(alignment: AlignmentDirectional.centerStart, child: statePill),
          ] else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: titleBlock),
              const SizedBox(width: 8),
              // Never narrower than its label: a word is not broken in the middle.
              statePill,
            ]),
          if (p.name != null && p.name!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.name!, key: Key('placeName-${p.ticketId}'), style: theme.textTheme.bodyMedium)),
          if (p.phone != null && p.phone!.isNotEmpty) Text(p.phone!, key: Key('placePhone-${p.ticketId}'), style: theme.textTheme.bodySmall),
          if (p.canTakeBack || renameShown || giveAwayShown)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, runSpacing: 10, children: [
                if (p.canTakeBack)
                  OutlinedButton(key: Key('placeTakeBack-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy ? null : _takeBack, child: Text(t.shTakeBack)),
                if (renameShown)
                  OutlinedButton(key: Key('placeRename-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy ? null : () => _sendElse(rename: true), child: Text(t.shChangeName)),
                if (sentOut && p.canTakeBack)
                  OutlinedButton(key: Key('placeSendElse-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy ? null : _sendElse, child: Text(t.shSendElse)),
                if (giveAwayShown && (p.canRelease || blockText != null))
                  OutlinedButton(key: Key('placeGiveAway-${p.ticketId}'), style: small(E360Buttons.outline), onPressed: _busy || !p.canRelease ? null : _giveAway, child: Text(t.shGiveAway)),
              ]),
            ),
          if (changesClosedText != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(changesClosedText, key: Key('placeBlocked-${p.ticketId}'), style: theme.textTheme.bodySmall)),
          if (giveAwayShown && blockText != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(blockText, key: Key('placeGiveAwayWhy-${p.ticketId}'), style: theme.textTheme.bodySmall)),
        ]),
      ),
    );
  }
}

/// One row form: take the place back and send it to someone else. With [rename], the same form to change the name only: the server renames
/// when the number is the guest's own (nothing else changes and nobody is told), so the number is asked for again.
class _SendElseDialog extends ConsumerStatefulWidget {
  const _SendElseDialog({required this.eventId, required this.view, required this.place, this.rename = false});
  final String eventId;
  final PlacesView view;
  final PlaceItem place;
  final bool rename;
  @override
  ConsumerState<_SendElseDialog> createState() => _SendElseDialogState();
}

class _SendElseDialogState extends ConsumerState<_SendElseDialog> {
  final _phone = TextEditingController();
  late final _name = TextEditingController(text: widget.rename ? widget.place.name ?? '' : '');
  String? _error, _nameError;
  bool _busy = false;
  bool _alsoText = false;

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _canText => !widget.rename && textablePlaces(widget.view, [widget.place]) > 0;

  Future<void> _send() async {
    final t = L10n.of(context);
    final phone = compactPhone(_phone.text);
    final name = _name.text.trim();
    String? phoneError;
    if (!isValidMyanmarPhone(phone)) {
      phoneError = t.shErrInvalidPhone;
    } else if (isOwnNumber(ref.read(sessionProvider).value?.phone, phone)) {
      phoneError = t.shErrOwnNumber;
    } else if (widget.rename && !_isGuestNumber(phone)) {
      // Another number would move the place to someone else instead of changing a name.
      phoneError = t.shErrOtherNumber;
    }
    final nameError = nameLooksLikePhone(name) ? t.shErrNameLooksPhone : null;
    if (phoneError != null || nameError != null) {
      return setState(() {
        _error = phoneError;
        _nameError = nameError;
      });
    }
    // Nothing changed: there is nothing to save, so close quietly (the server would answer SAME_GUEST, which only confuses).
    if (widget.rename && name == (widget.place.name ?? '').trim()) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _busy = true;
      _error = _nameError = null;
    });
    try {
      // A rename sends the name as typed, empty included (the server clears it); a send leaves an empty name out.
      await ref.read(apiProvider).sendPlaceTo(widget.eventId, widget.place.ticketId, phone, name: widget.rename || name.isNotEmpty ? name : null, alsoText: _alsoText && _canText);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final nameRefused = e is ApiException && e.reasonCode == 'NAME_LOOKS_LIKE_PHONE';
      setState(() {
        _busy = false;
        if (nameRefused) {
          _nameError = placeErrorText(t, e);
        } else {
          _error = placeErrorText(t, e, sending: !widget.rename);
        }
      });
      refreshPlaces(ref, widget.eventId);
    }
  }

  /// The guest's number as the host sees it is masked ("•••• 1111"): the typed one must end in the same digits.
  bool _isGuestNumber(String phone) {
    final tail = RegExp(r'\d+$').firstMatch(latinDigits(widget.place.phone ?? ''))?.group(0) ?? '';
    return tail.isEmpty || phone.endsWith(tail);
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final rename = widget.rename;
    return AlertDialog(
      title: Text(rename ? t.shChangeName : t.shSendElse),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rename ? t.shChangeNameBody : t.shSendElseBody),
          const SizedBox(height: 12),
          TextField(
            key: const Key('sendElsePhone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            enabled: !_busy,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(labelText: t.phoneNumber, hintText: '09xxxxxxxxx', helperText: rename ? widget.place.phone : null, errorText: _error, errorMaxLines: 4),
          ),
          SizedBox(height: rename ? 20 : 8),
          TextField(
            key: const Key('sendElseName'),
            controller: _name,
            enabled: !_busy,
            maxLength: maxGuestNameLength,
            buildCounter: noCounter,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            decoration: InputDecoration(labelText: t.shNameOptional, errorText: _nameError, errorMaxLines: 4),
          ),
          if (!rename && widget.view.textsPerPlace > 0) ...[
            CheckboxListTile(
              key: const Key('sendElseText'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _alsoText && _canText,
              onChanged: _busy || !_canText ? null : (v) => setState(() => _alsoText = v ?? false),
              title: Text(t.shAlsoText(formatCount(widget.view.textsLeftToday, lang))),
            ),
            if (!_canText) Text(widget.view.textsLeftToday <= 0 ? t.shAlsoTextNone : t.shAlsoTextNoneThis, style: theme.textTheme.bodySmall),
          ],
        ]),
      ),
      actions: dialogActions(context,
          cancel: TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: Text(t.cancel)),
          confirm: FilledButton(key: const Key('sendElseConfirm'), style: E360Buttons.navy, onPressed: _busy ? null : _send, child: Text(rename ? t.profileSave : t.send))),
    );
  }
}

/// No "12/60" counter under a name field (the length is still limited).
Widget? noCounter(BuildContext context, {required int currentLength, required bool isFocused, required int? maxLength}) => null;
