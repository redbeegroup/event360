import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// Bottom sheet to choose the groups of one guest: a tick per group of the event, and one gold Save.
/// [onSave] runs the request (in the tab, so the refresh survives the sheet) and returns the text to show when it was refused,
/// or null when it worked, which closes the sheet. While it runs nothing can be sent again or closed.
class GroupPickerSheet extends StatefulWidget {
  const GroupPickerSheet({super.key, required this.guestName, required this.groups, required this.selected, required this.lang, required this.onSave});
  final String guestName;
  final List<EventGroup> groups;
  final Set<String> selected;
  final String lang;
  final Future<String?> Function(List<String> groupIds) onSave;

  @override
  State<GroupPickerSheet> createState() => _GroupPickerSheetState();
}

class _GroupPickerSheetState extends State<GroupPickerSheet> {
  late final Set<String> _ticked = {...widget.selected};
  bool _busy = false;
  String? _error;

  /// The ticks of groups the event still has, and whether they differ from what the guest has now (nothing to save otherwise).
  bool get _changed {
    final now = {for (final g in widget.groups) if (_ticked.contains(g.id)) g.id};
    final before = {for (final g in widget.groups) if (widget.selected.contains(g.id)) g.id};
    return now.length != before.length || !now.containsAll(before);
  }

  Future<void> _save() async {
    if (_busy || !_changed) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // In the event's order, whatever order the ticks came in.
    final error = await widget.onSave([for (final g in widget.groups) if (_ticked.contains(g.id)) g.id]);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(t.groupsPickerTitle(widget.guestName), style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(t.groupsPickerHint, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final g in widget.groups)
              CheckboxListTile(
                key: Key('groupTick-${g.id}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _ticked.contains(g.id),
                onChanged: _busy ? null : (v) => setState(() => v == true ? _ticked.add(g.id) : _ticked.remove(g.id)),
                title: Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: groupColor(g.color) ?? theme.colorScheme.outline, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(g.label(widget.lang).text)),
                ]),
              ),
            if (_error != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, key: const Key('groupsError'), style: TextStyle(color: theme.colorScheme.error))),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('groupsSave'),
              style: E360Buttons.gold,
              onPressed: _busy || !_changed ? null : _save,
              child: _busy
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(key: Key('groupsSaving'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Flexible(child: Text(t.groupsSave)),
                    ])
                  : Text(t.groupsSave),
            ),
          ]),
        ),
      ),
    );
  }
}
