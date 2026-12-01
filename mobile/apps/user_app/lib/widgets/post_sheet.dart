import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/community_providers.dart';
import '../app/community_text.dart';
import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import 'community_section.dart';
import 'select_chip.dart';

/// Cuts what is typed to [max] code points (the server counts code points, not the grapheme clusters a text field counts by default,
/// which for Myanmar are fewer).
class RuneLimit extends TextInputFormatter {
  const RuneLimit(this.max);
  final int max;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.runes.length <= max) return newValue;
    final cut = String.fromCharCodes(newValue.text.runes.take(max));
    return TextEditingValue(text: cut, selection: TextSelection.collapsed(offset: cut.length));
  }
}

/// The sheet for a new post: Looking for or Offering, the text (280 at most, counted live) and the one gold button. Returns the post the
/// server made, or null when closed without posting.
Future<CommunityPost?> showPostSheet(BuildContext context, {required String eventId, required String kind}) => showModalBottomSheet<CommunityPost>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => PostSheet(eventId: eventId, kind: kind),
    );

class PostSheet extends ConsumerStatefulWidget {
  const PostSheet({super.key, required this.eventId, required this.kind});
  final String eventId;
  final String kind;

  @override
  ConsumerState<PostSheet> createState() => _PostSheetState();
}

class _PostSheetState extends ConsumerState<PostSheet> {
  final _text = TextEditingController();
  late String _kind = widget.kind;
  bool _busy = false;
  String? _error;
  PostProblem? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final body = _text.text.trim();
    if (body.isEmpty || _busy) return;
    final t = L10n.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _problem = null;
    });
    final navigator = Navigator.of(context);
    try {
      final made = await ref.read(apiProvider).createPost(widget.eventId, _kind, body);
      if (mounted) navigator.pop(made);
    } on ApiException catch (e) {
      final r = postRefusal(t, e);
      if (r.problem != PostProblem.generic) ref.invalidate(communityStateProvider); // the screen behind learns what changed (closed, off, not listed)
      if (mounted) {
        setState(() {
          _busy = false;
          _error = r.message;
          _problem = r.problem;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = t.communityTryAgain;
          _problem = PostProblem.generic;
        });
      }
    }
  }

  Future<void> _join() async {
    final joined = await showJoinSheet(context, widget.eventId);
    if (joined != null && mounted) {
      setState(() {
        _error = null;
        _problem = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final used = _text.text.runes.length;
    final canPost = _text.text.trim().isNotEmpty && !_busy;
    return SingleChildScrollView(
      key: const Key('postSheet'),
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.postSheetTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          selectChip(context, key: const Key('postKind-NEED'), label: Text(t.needsLooking), selected: _kind == 'NEED', onSelected: () => setState(() => _kind = 'NEED')),
          selectChip(context, key: const Key('postKind-OFFER'), label: Text(t.needsOffering), selected: _kind == 'OFFER', onSelected: () => setState(() => _kind = 'OFFER')),
        ]),
        const SizedBox(height: 12),
        TextField(
          key: const Key('postField'),
          controller: _text,
          minLines: 3,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: const [RuneLimit(maxPostLength)],
          decoration: InputDecoration(hintText: _kind == 'NEED' ? t.postHintNeed : t.postHintOffer),
          onChanged: (_) => setState(() {}),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(t.postCounter(formatCount(used, ref.watch(langProvider)), formatCount(maxPostLength, ref.watch(langProvider))), key: const Key('postCounter'), style: theme.textTheme.bodySmall),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, key: const Key('postError'), style: TextStyle(color: theme.colorScheme.error)),
          ),
        if (_problem == PostProblem.joinFirst)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(key: const Key('postJoin'), onPressed: _join, child: Text(t.communityJoin)),
          ),
        const SizedBox(height: 14),
        FilledButton(
          key: const Key('postSubmit'),
          style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54))),
          onPressed: canPost ? _submit : null,
          child: _busy ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: E360Colors.goldInk)) : Text(t.needsPost),
        ),
      ]),
    );
  }
}

/// Asks before reporting a post, with a reason that may be left empty. Returns null when cancelled; otherwise the reason (null when none).
Future<({String? reason})?> showReportDialog(BuildContext context) => showDialog<({String? reason})>(
      context: context,
      builder: (_) => const _ReportDialog(),
    );

class _ReportDialog extends StatefulWidget {
  const _ReportDialog();

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return AlertDialog(
      key: const Key('reportDialog'),
      scrollable: true,
      title: Text(t.postReportTitle),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.postReportBody),
        const SizedBox(height: 12),
        Text(t.postReportReason, style: Theme.of(context).textTheme.bodySmall), // a line of its own: a floating label would be cut off in a long language
        const SizedBox(height: 4),
        TextField(
          key: const Key('reportReason'),
          controller: _reason,
          minLines: 1,
          maxLines: 3,
          inputFormatters: const [RuneLimit(200)],
        ),
      ]),
      actions: [
        TextButton(key: const Key('reportCancel'), onPressed: () => Navigator.of(context).pop(), child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
        FilledButton(
          key: const Key('reportSend'),
          style: E360Buttons.navy,
          onPressed: () {
            final r = _reason.text.trim();
            Navigator.of(context).pop((reason: r.isEmpty ? null : r));
          },
          child: Text(t.postReport),
        ),
      ],
    );
  }
}
