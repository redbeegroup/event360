import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/community_providers.dart';
import '../../app/errors.dart';
import '../../app/format.dart';
import '../../app/providers.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/lang_button.dart' show compactFilled;
import 'common.dart';
import 'key_guard.dart';
import 'person_sheet.dart';

enum CommunityView { people, posts }

/// The event's community, for owners and managers: its settings (read only, they are changed in the portal) and, one page at a time,
/// the attendee list and the posts, with Remove and Restore. Nothing is fetched beyond what is on screen, nothing is exported, and
/// nothing is written anywhere (see community_providers.dart).
class CommunityTab extends ConsumerWidget {
  const CommunityTab({super.key, required this.k, required this.detail, this.initialView = CommunityView.people});
  final EventKey k;
  final OrgEventDetail detail;
  final CommunityView initialView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = ref.watch(communityKeyProvider(k.eventId));
    if (key == null || key.orgId != k.orgId) return const Center(child: CircularProgressIndicator());
    // A new key (another organization, another session) is a new body: no search text, view or scroll position carries over.
    return _Body(key: ValueKey(key), ck: key, detail: detail, initialView: initialView);
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({super.key, required this.ck, required this.detail, required this.initialView});
  final CommunityKey ck;
  final OrgEventDetail detail;
  final CommunityView initialView;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> with AutomaticKeepAliveClientMixin {
  static const _debounce = Duration(milliseconds: 350);
  late CommunityView _view = widget.initialView;
  // A view is fetched only once the organizer looks at it (and then kept while the tab is open).
  late bool _postsSeen = widget.initialView == CommunityView.posts;
  late bool _peopleSeen = widget.initialView == CommunityView.people;
  final _search = TextEditingController();
  Timer? _timer;
  final _restoring = <String>{};
  final _removingPost = <String>{};
  bool _dialogOpen = false;

  @override
  bool get wantKeepAlive => true;

  CommunityKey get _ck => widget.ck;

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _timer?.cancel();
    _timer = Timer(_debounce, () {
      if (mounted) ref.read(staffPeopleProvider(_ck).notifier).search(text.trim());
    });
  }

  /// Still the key this tab (and every sheet or dialog it opened) belongs to.
  bool get _same => ref.read(communityKeyProvider(_ck.eventId)) == _ck;

  /// Pulling down fetches the shown list's first page again and also the event's settings: when the community was switched off in the
  /// portal, or the organizer may not see it any more, the tab leaves with a short message instead of staying for good.
  Future<void> _refresh() async {
    final t = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ek = (orgId: _ck.orgId, eventId: _ck.eventId);
    Object? detailError;
    OrgEventDetail? detail;
    try {
      detail = await ref.refresh(orgEventDetailProvider(ek).future);
    } catch (e) {
      detailError = e;
    }
    final refused = detailError is ApiException && (detailError.status == 403 || detailError.status == 404);
    if (refused || (detail != null && !detail.community)) {
      say(messenger, t.communityUnavailable);
      return;
    }
    if (!mounted || !_same) return;
    final err = _view == CommunityView.people ? await ref.read(staffPeopleProvider(_ck).notifier).refresh() : await ref.read(staffPostsProvider(_ck).notifier).refresh();
    if (err != null) say(messenger, communityErrorText(t, err));
  }

  Future<void> _restore(StaffPerson p) async {
    if (_restoring.contains(p.userId) || !_same) return;
    final t = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final api = ref.read(apiProvider);
    final people = ref.read(staffPeopleProvider(_ck).notifier);
    final posts = ref.exists(staffPostsProvider(_ck)) ? ref.read(staffPostsProvider(_ck).notifier) : null;
    setState(() => _restoring.add(p.userId));
    try {
      await api.staffRestorePerson(_ck.orgId, _ck.eventId, p.userId);
      // Worked: the row leaves, and the pages and the place the organizer reached stay (nothing is fetched again).
      people.dropRestored(p.userId);
      posts?.setAuthorState(p.userId, 'HIDDEN');
    } catch (e) {
      // A refusal: what is on screen may be wrong, so the list is fetched again.
      if (isCommunityGone(e)) unawaited(people.refresh());
      say(messenger, communityErrorText(t, e));
    } finally {
      if (mounted) setState(() => _restoring.remove(p.userId));
    }
  }

  Future<void> _removePost(StaffPost post) async {
    if (_removingPost.contains(post.id) || _dialogOpen || !_same) return;
    final t = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    _dialogOpen = true;
    bool? ok;
    try {
      ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => CommunityKeyGuard(
          k: _ck,
          child: AlertDialog(
            content: Text(t.communityRemovePostConfirm),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(t.cancel)),
              FilledButton(key: const Key('communityPostRemoveConfirm'), style: compactFilled, onPressed: () => Navigator.of(ctx).pop(true), child: Text(t.communityRemove)),
            ],
          ),
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (ok != true || !mounted || !_same) return;
    final api = ref.read(apiProvider);
    final posts = ref.read(staffPostsProvider(_ck).notifier);
    setState(() => _removingPost.add(post.id));
    try {
      final done = await api.staffRemovePost(_ck.orgId, _ck.eventId, post.id);
      posts.replace(done); // worked: the post shows as removed, the pages stay as they are
    } catch (e) {
      if (isCommunityGone(e)) unawaited(posts.refresh());
      say(messenger, communityErrorText(t, e));
    } finally {
      if (mounted) setState(() => _removingPost.remove(post.id));
    }
  }

  void _openPerson(String userId) => showStaffPersonSheet(context, _ck, userId);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = L10n.of(context);
    final lang = ref.watch(langProvider);
    final theme = Theme.of(context);
    final people = _peopleSeen ? ref.watch(staffPeopleProvider(_ck)) : null;
    final posts = _postsSeen ? ref.watch(staffPostsProvider(_ck)) : null;
    final children = <Widget>[
      _settings(t, theme),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<CommunityView>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: CommunityView.people, label: Text(t.communityPeople, key: const Key('communityViewPeople'), textAlign: TextAlign.center)),
            ButtonSegment(value: CommunityView.posts, label: Text(t.communityPosts, key: const Key('communityViewPosts'), textAlign: TextAlign.center)),
          ],
          selected: {_view},
          onSelectionChanged: (v) => setState(() {
            _view = v.first;
            if (_view == CommunityView.posts) {
              _postsSeen = true;
            } else {
              _peopleSeen = true;
            }
          }),
        ),
      ),
      const SizedBox(height: 12),
      if (_view == CommunityView.people) ..._peopleView(t, theme, people!) else ..._postsView(t, lang, theme, posts!),
    ];
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(key: const Key('communityList'), physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: children),
    );
  }

  /// The settings, read only: one tap opens them. They are changed in the portal, which the line under the title says.
  Widget _settings(L10n t, ThemeData theme) {
    final d = widget.detail;
    Widget line(String s) => Align(alignment: AlignmentDirectional.centerStart, child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(s)));
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const Key('communitySettings'),
          leading: const Icon(Icons.lock_outline),
          title: Text(t.communitySettingsTitle, style: theme.textTheme.titleSmall),
          subtitle: Text(t.communityPortalNote, style: theme.textTheme.bodySmall),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          children: [
            line(d.attendeeListMode == 'DEFAULT_LISTED' ? t.communityModeDefault : t.communityModeOptIn),
            line(d.needsLeads ? t.communityNeedsOn : t.communityNeedsOff),
            line(d.companiesPublic ? t.communityCompaniesPublic : t.communityCompaniesTicketHolders),
          ],
        ),
      ),
    );
  }

  /// A failed load in plain words, with Retry only where asking again can help.
  Widget _problem(L10n t, Object error, VoidCallback retry) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(children: [
          Icon(communityRetryable(error) ? (isNetworkError(error) ? Icons.wifi_off : Icons.error_outline) : Icons.info_outline, size: 40),
          const SizedBox(height: 12),
          Text(communityErrorText(t, error), key: const Key('communityError'), textAlign: TextAlign.center),
          if (communityRetryable(error)) ...[
            const SizedBox(height: 12),
            OutlinedButton(key: const Key('communityRetry'), style: E360Buttons.outline, onPressed: retry, child: Text(t.retry)),
          ],
        ]),
      );

  Widget _loadMore(L10n t, ThemeData theme, {required String id, required bool loading, required Object? error, required VoidCallback onTap}) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(communityErrorText(t, error), key: Key('${id}Error'), style: TextStyle(color: theme.colorScheme.error))),
          OutlinedButton(
            key: Key(id),
            style: E360Buttons.outline,
            onPressed: loading ? null : onTap,
            child: loading
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 10),
                    Flexible(child: Text(t.communityLoadMore)),
                  ])
                : Text(t.communityLoadMore),
          ),
        ]),
      );

  // ───── People ─────

  List<Widget> _peopleView(L10n t, ThemeData theme, AsyncValue<StaffPeopleState> async) {
    final data = ownedValue(async, _ck);
    final provider = staffPeopleProvider(_ck);
    return [
      TextField(
        key: const Key('communitySearch'),
        controller: _search,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(hintText: t.communitySearchHint, prefixIcon: const Icon(Icons.search)),
        onChanged: _typed,
      ),
      const SizedBox(height: 8),
      if (async.hasError && !async.isLoading)
        _problem(t, async.error!, () => ref.invalidate(provider))
      else if (data == null)
        const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: Center(child: CircularProgressIndicator(key: Key('communityLoading'))))
      else ...[
        if (data.searching) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(key: Key('communitySearching'))),
        if (data.items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(data.next == null ? t.communityNoPeople : t.communityEmptyPage, key: const Key('communityNoPeople'), textAlign: TextAlign.center),
          ),
        for (final p in data.items) ...[_personRow(t, theme, p), const Divider(height: 1)],
        if (data.next != null)
          _loadMore(t, theme,
              id: 'communityLoadMore', loading: data.loadingMore, error: data.moreError, onTap: () => ref.read(provider.notifier).loadMore()),
      ],
    ];
  }

  Widget _personRow(L10n t, ThemeData theme, StaffPerson p) {
    final name = p.name.isEmpty ? t.communityNoName : p.name;
    if (p.removed) {
      final busy = _restoring.contains(p.userId);
      return Padding(
        key: Key('communityRemovedRow-${p.userId}'),
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            E360Badge(t.communityRemovedTag, key: Key('communityRemovedTag-${p.userId}')),
            // No confirmation: restoring only makes them able to join the list themselves again
            OutlinedButton(
              key: Key('communityRestore-${p.userId}'),
              style: E360Buttons.outline,
              onPressed: busy ? null : () => _restore(p),
              child: busy
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Flexible(child: Text(t.communityRestore)),
                    ])
                  : Text(t.communityRestore),
            ),
          ]),
        ]),
      );
    }
    final work = [if (p.jobTitle != null) p.jobTitle!, if (p.company != null) p.company!].join(' · ');
    return InkWell(
      key: Key('communityRow-${p.userId}'),
      onTap: () => _openPerson(p.userId),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: theme.textTheme.titleMedium),
                if (work.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(work, style: theme.textTheme.bodyMedium)),
                if (p.listedByDefault) Padding(padding: const EdgeInsets.only(top: 6), child: E360Badge(t.communityDefaultMark, key: Key('communityDefault-${p.userId}'))),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }

  // ───── Posts ─────

  List<Widget> _postsView(L10n t, String lang, ThemeData theme, AsyncValue<StaffPostsState> async) {
    final data = ownedValue(async, _ck);
    final provider = staffPostsProvider(_ck);
    if (async.hasError && !async.isLoading) return [_problem(t, async.error!, () => ref.invalidate(provider))];
    if (data == null) return const [Padding(padding: EdgeInsets.symmetric(vertical: 48), child: Center(child: CircularProgressIndicator(key: Key('communityLoading'))))];
    return [
      if (async.isLoading) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator()),
      if (data.items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(data.next == null ? t.communityNoPosts : t.communityEmptyPage, key: const Key('communityNoPosts'), textAlign: TextAlign.center),
        ),
      for (final p in data.items) ...[_postCard(t, lang, theme, p), const Divider(height: 1)],
      if (data.next != null)
        _loadMore(t, theme, id: 'communityPostsLoadMore', loading: data.loadingMore, error: data.moreError, onTap: () => ref.read(provider.notifier).loadMore()),
    ];
  }

  Widget _postCard(L10n t, String lang, ThemeData theme, StaffPost p) {
    final a = p.author;
    final busy = _removingPost.contains(p.id);
    final authorName = a.name.isEmpty ? t.communityNoName : a.name;
    final authorLine = [authorName, if (a.company != null) a.company!].join(' · ');
    final dim = !p.isLive;
    final card = Padding(
      key: Key('communityPost-${p.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(p.kind == 'OFFER' ? t.communityPostOffer : t.communityPostNeed, style: theme.textTheme.titleSmall),
          if (p.reportCount > 0) E360Badge(t.communityReportsN(p.reportCount), kind: E360BadgeKind.gold, key: Key('communityReports-${p.id}')),
          if (p.removedAt != null) E360Badge(t.communityRemovedTag, key: Key('communityPostRemoved-${p.id}')),
          if (p.deletedByAuthor) E360Badge(t.communityPostByAuthor, key: Key('communityPostByAuthor-${p.id}')),
        ]),
        const SizedBox(height: 4),
        Text(formatDayTime(p.createdAt, lang), style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        Text(p.body),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (a.canOpen)
            // Only a listed person with a name has a page to open
            InkWell(
              key: Key('communityPostAuthor-${p.id}'),
              onTap: () => _openPerson(a.userId),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(widthFactor: 1, heightFactor: 1, child: Text(authorLine, style: TextStyle(color: theme.colorScheme.primary, decoration: TextDecoration.underline))),
              ),
            )
          else
            Text(authorLine, key: Key('communityPostAuthor-${p.id}')),
          if (a.state == 'REMOVED') E360Badge(t.communityRemovedTag, key: Key('communityAuthorRemoved-${p.id}')),
          if (a.state == 'HIDDEN' || a.state == 'NONE') E360Badge(t.communityNotListed, key: Key('communityNotListed-${p.id}')),
        ]),
        if (p.isLive)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: Key('communityPostRemove-${p.id}'),
                style: E360Buttons.outline,
                onPressed: busy ? null : () => _removePost(p),
                child: busy
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(key: Key('communityPostBusy-${p.id}'), width: 18, height: 18, child: const CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 10),
                        Flexible(child: Text(t.communityRemovePost)),
                      ])
                    : Text(t.communityRemovePost),
              ),
            ),
          ),
      ]),
    );
    return dim ? Opacity(opacity: 0.7, child: card) : card;
  }
}
