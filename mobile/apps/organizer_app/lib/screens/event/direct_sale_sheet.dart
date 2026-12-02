import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/errors.dart';
import '../../app/format.dart';
import '../../app/providers.dart';
import '../../l10n/app_localizations.dart';
import 'seats_tab.dart' show isMyanmarMobile;

/// What the organizer typed for a direct sale.
class DirectSaleDraft {
  const DirectSaleDraft({required this.seats, required this.phone, required this.buyerName, required this.amountMmk, required this.method, this.note});
  final List<String> seats;
  final String phone, buyerName, method;
  final int amountMmk;
  final String? note;
}

enum SaleResult { saved, closed, feeChanged, failed }

/// How a save ended. [closed]: the map changed under the sale (the tab said so and refreshed); [feeChanged]: nothing was saved and
/// [preview] holds the new fee when the server sent it.
class SaleOutcome {
  const SaleOutcome(this.result, {this.message, this.preview});
  final SaleResult result;
  final String? message;
  final DirectSalePreview? preview;
}

const _methods = ['BANK_TRANSFER', 'CASH', 'OTHER'];

String methodText(L10n t, String m) => switch (m) {
      'BANK_TRANSFER' => t.dsMethodBANK_TRANSFER,
      'CASH' => t.dsMethodCASH,
      _ => t.dsMethodOTHER,
    };

/// "3" or "2.5": a rate in basis points as a percentage, in the language's own digits (Myanmar digits in Burmese, as prices are).
String rateText(int bp, [String lang = 'en']) => NumberFormat('#0.##', lang == 'my' ? 'my' : 'en').format(bp / 100);

/// The amount typed as whole kyats (commas and spaces allowed), or null.
int? parseKyats(String input) {
  final s = input.replaceAll(RegExp(r'[,\s]'), '');
  if (!RegExp(r'^\d{1,10}$').hasMatch(s)) return null;
  final n = int.parse(s);
  return n > 1000000000 ? null : n;
}

/// Record a direct sale: the buyer and the amount, then a check step that shows the listed price, the rate and the fee, and only then
/// the gold Save. The requests run through [preview] and [save] (the tab owns the refresh); while one runs the sheet cannot be dismissed.
class DirectSaleSheet extends ConsumerStatefulWidget {
  const DirectSaleSheet({super.key, required this.seats, required this.summary, required this.preview, required this.save});
  final List<String> seats;

  /// "2 tables · 3 places selected" and the like.
  final String summary;
  final Future<DirectSalePreview> Function(DirectSaleDraft draft) preview;
  final Future<SaleOutcome> Function(DirectSaleDraft draft, int expectedFeeMmk) save;

  @override
  ConsumerState<DirectSaleSheet> createState() => _DirectSaleSheetState();
}

class _DirectSaleSheetState extends ConsumerState<DirectSaleSheet> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String _method = 'BANK_TRANSFER';
  bool _busy = false;
  DirectSalePreview? _checked;
  DirectSaleDraft? _draft;
  bool _feeChanged = false;
  String? _phoneError, _nameError, _amountError, _error;

  @override
  void dispose() {
    for (final c in [_phone, _name, _amount, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _check() async {
    if (_busy) return;
    final t = L10n.of(context);
    final phone = _phone.text.trim(), name = _name.text.trim();
    final amount = parseKyats(_amount.text);
    setState(() {
      _phoneError = phone.isEmpty ? t.fieldRequired : (!isMyanmarMobile(phone) ? t.phoneInvalid : null);
      _nameError = name.isEmpty ? t.fieldRequired : null;
      _amountError = _amount.text.trim().isEmpty ? t.fieldRequired : (amount == null ? t.amountInvalid : null);
      _error = null;
    });
    if (_phoneError != null || _nameError != null || amount == null) return;
    final draft = DirectSaleDraft(seats: widget.seats, phone: phone, buyerName: name, amountMmk: amount, method: _method, note: _note.text.trim());
    setState(() => _busy = true);
    try {
      final p = await widget.preview(draft);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _draft = draft;
        _checked = p;
        _feeChanged = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (e is ApiException && e.status == 400 && e.reasonCode == null) {
          _phoneError = t.phoneInvalid; // the server's own phone rule
        } else {
          _error = errorText(t, e);
        }
      });
    }
  }

  Future<void> _save() async {
    final draft = _draft, checked = _checked;
    if (_busy || draft == null || checked == null) return;
    final t = L10n.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final nav = Navigator.of(context);
    final out = await widget.save(draft, checked.feeMmk);
    if (!mounted) return;
    switch (out.result) {
      case SaleResult.saved || SaleResult.closed:
        nav.pop();
      case SaleResult.feeChanged:
        var p = out.preview;
        if (p == null) {
          try {
            p = await widget.preview(draft);
          } catch (e) {
            if (!mounted) return;
            setState(() {
              _busy = false;
              _error = errorText(t, e);
            });
            return;
          }
          if (!mounted) return;
        }
        setState(() {
          _busy = false;
          _checked = p;
          _feeChanged = true;
        });
      case SaleResult.failed:
        setState(() {
          _busy = false;
          _error = out.message;
        });
    }
  }

  Widget _row(BuildContext context, String key, String label, String value, {bool bold = false}) {
    final theme = Theme.of(context);
    final style = bold ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(label, style: style)),
        const SizedBox(width: 12),
        Flexible(child: Text(value, key: Key(key), textAlign: TextAlign.end, style: style)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final p = _checked;
    final draft = _draft;
    Widget err() => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error!, key: const Key('sheetError'), style: TextStyle(color: theme.colorScheme.error)),
        );
    final List<Widget> body;
    if (p == null || draft == null) {
      body = [
        Text(t.directSaleRecord, key: const Key('directSaleTitle'), style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(widget.summary, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        Text(t.directSaleHelp, key: const Key('directSaleHelp'), style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        TextField(
          key: const Key('dsPhone'),
          controller: _phone,
          enabled: !_busy,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: t.buyerPhoneField, errorText: _phoneError),
          onChanged: (_) => _phoneError == null ? null : setState(() => _phoneError = null),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('dsName'),
          controller: _name,
          enabled: !_busy,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(200)],
          decoration: InputDecoration(labelText: t.buyerNameField, errorText: _nameError),
          onChanged: (_) => _nameError == null ? null : setState(() => _nameError = null),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('dsAmount'),
          controller: _amount,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: t.amountPaidField, errorText: _amountError),
          onChanged: (_) => _amountError == null ? null : setState(() => _amountError = null),
        ),
        const SizedBox(height: 12),
        Text(t.methodField, style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final m in _methods)
            selectChip(
              context,
              key: Key('dsMethod-$m'),
              label: Text(methodText(t, m)),
              selected: _method == m,
              onSelected: _busy ? null : () => setState(() => _method = m),
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
          key: const Key('dsNote'),
          controller: _note,
          enabled: !_busy,
          inputFormatters: [LengthLimitingTextInputFormatter(200)],
          decoration: InputDecoration(labelText: t.saleNoteField),
        ),
        if (_error != null) err(),
        const SizedBox(height: 16),
        // The gold button of this sheet is Save, on the next step
        FilledButton(key: const Key('dsCheck'), style: E360Buttons.navy, onPressed: _busy ? null : _check, child: Text(t.directCheck)),
      ];
    } else {
      body = [
        Text(t.directCheckTitle, key: const Key('dsCheckTitle'), style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(t.tablesAndPlaces(p.tables, formatAmount(p.tables, lang), p.places, formatAmount(p.places, lang)), key: const Key('dsCheckCount'), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text('${draft.buyerName} · ${draft.phone}', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 12),
        if (_feeChanged)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(t.directFeeChanged, key: const Key('dsFeeChanged'), style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error, fontWeight: FontWeight.w700)),
          ),
        _row(context, 'dsAmountTyped', t.directAmountTyped, formatMmk(draft.amountMmk, lang)),
        _row(context, 'dsMethodShown', t.methodField, methodText(t, draft.method)),
        const Divider(height: 20),
        _row(context, 'dsListed', t.directListed, formatMmk(p.listedPriceMmk, lang)),
        if (p.feeBp > 0) ...[
          _row(context, 'dsRate', t.directRate, t.directRateValue(rateText(p.feeBp, lang))),
          _row(context, 'dsFee', t.directFee, formatMmk(p.feeMmk, lang), bold: true),
        ] else
          _row(context, 'dsFee', t.directFee, t.directNoFee, bold: true),
        const SizedBox(height: 8),
        Text(t.directFeeNote, key: const Key('dsFeeNote'), style: theme.textTheme.bodySmall),
        if (_error != null) err(),
        const SizedBox(height: 16),
        FilledButton(key: const Key('dsSave'), style: E360Buttons.gold, onPressed: _busy ? null : _save, child: Text(t.directSave)),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('dsBack'),
          style: E360Buttons.outline,
          onPressed: _busy ? null : () => setState(() {
            _checked = null;
            _feeChanged = false;
            _error = null;
          }),
          child: Text(t.directBack),
        ),
      ];
    }
    return PopScope(
      canPop: !_busy,
      child: SingleChildScrollView(
        key: const Key('directSaleSheet'),
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (_busy) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(key: Key('dsBusy'))),
          ...body,
        ]),
      ),
    );
  }
}
