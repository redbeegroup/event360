import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/community_providers.dart';
import '../app/community_text.dart';
import '../app/format.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/community_gate.dart';
import '../widgets/community_section.dart';
import '../widgets/post_sheet.dart';
import '../widgets/private_photo.dart';

/// Needs and leads: "Looking for" and "Offering", newest first. Fetched live every time, never saved: offline it says "Connect to see this".
class NeedsScreen extends StatelessWidget {
  const NeedsScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context) => CommunityGate(
        eventId: eventId,
        from: '/event/$eventId/guide/needs',
        title: L10n.of(context).communityNeeds,
        builder: (context, event, data) => event.needsLeads ? _NeedsBody(eventId: event.id) : LeaveTo('/event/${event.id}/guide'),
      );
}

const _kinds = ['NEED', 'OFFER'];

class _NeedsBody extends ConsumerStatefulWidget {
  const _NeedsBody({required this.eventId});
  final String eventId;

  @override
  ConsumerState<_NeedsBody> createState() => _NeedsBodyState();
}

class _NeedsBodyState extends ConsumerState<_NeedsBody> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));
  bool _leaving = false;

  /// What the server answered to my last join: shown at once, until a newer state comes in from the refresh.
  CommunityState? _applied;
  CommunityState? _appliedFor;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _leave(String to) {
    if (_leaving) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(to);
    });
  }

  CommunityState? _state(AsyncValue<CommunityState> a) {
    final v = ref.owned(a);
    return _applied != null && identical(_appliedFor, v) ? _applied : v;
  }

  Future<void> _join() async {
    final fresh = ownedValue(ref.read(communityStateProvider(widget.eventId)).value, ref.read(communityUserProvider));
    final s = await showJoinSheet(context, widget.eventId);
    if (s != null && mounted) {
      setState(() {
        _applied = s;
        _appliedFor = fresh;
      });
    }
  }

  Future<void> _post(CommunityState s) async {
    final t = L10n.of(context);
    if (s.myOpenPosts >= maxOpenPosts) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.postLimit)));
      return;
    }
    final made = await showPostSheet(context, eventId: widget.eventId, kind: _kinds[_tabs.index]);
    if (made == null || !mounted) return;
    final key = (eventId: widget.eventId, kind: made.kind);
    if (ref.exists(postsProvider(key)) && !ref.read(postsProvider(key).notifier).addFirst(made)) ref.invalidate(postsProvider(key)); // not loaded yet: ask again, the answer has the post
    final at = _kinds.indexOf(made.kind);
    if (at >= 0 && at != _tabs.index) _tabs.animateTo(at);
    refreshCommunityCounts(ref);
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final id = widget.eventId;
    final stateAsync = ref.watch(communityStateProvider(id));
    final s = _state(stateAsync);
    final stateError = stateAsync.hasError && ref.owned(stateAsync) == null ? stateAsync.error : null;
    if (stateError is ApiException && (stateError.isForbidden || stateError.isUnauthorized || stateError.isNotFound)) _leave('/event/$id/guide');
    if (s != null && !s.needsLeads) _leave('/event/$id/guide'); // switched off meanwhile

    final listed = s?.listingState == 'LISTED';
    Widget? header;
    if (s != null) {
      if (s.listingState == 'REMOVED') {
        header = _Note(key: const Key('needsRemoved'), text: t.communityRemoved);
      } else if (!s.postingOpen) {
        header = _Note(key: const Key('needsClosedNote'), text: t.needsClosed);
      } else if (!listed && s.canJoin) {
        header = Material(
          color: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t.needsJoinFirst, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 10),
              OutlinedButton(key: const Key('needsJoin'), style: E360Buttons.outline, onPressed: _join, child: Text(t.communityJoin)),
            ]),
          ),
        );
      }
    }
    final canPost = s != null && s.needsLeads && s.postingOpen && listed;

    final tabHeight = MediaQuery.textScalerOf(context).scale(46).clamp(46.0, 110.0);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), 
        toolbarHeight: communityBarHeight(context),
        title: communityTitle(t.communityNeeds),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(key: const Key('needsTab-NEED'), height: tabHeight, text: t.needsLooking),
            Tab(key: const Key('needsTab-OFFER'), height: tabHeight, text: t.needsOffering),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final k in _kinds) _PostsTab(key: Key('needsTab-body-$k'), eventId: id, kind: k, header: header, onLeave: () => _leave('/event/$id/guide')),
        ],
      ),
      bottomNavigationBar: canPost
          ? Material(
              color: theme.colorScheme.surface,
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant))),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: FilledButton(
                      key: const Key('needsPost'),
                      style: E360Buttons.gold.copyWith(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(54))),
                      onPressed: () => _post(s),
                      child: Text(t.needsPost),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
      child: Padding(padding: const EdgeInsets.all(14), child: Text(text, style: theme.textTheme.bodyMedium)),
    );
  }
}

class _PostsTab extends ConsumerStatefulWidget {
  const _PostsTab({super.key, required this.eventId, required this.kind, required this.header, required this.onLeave});
  final String eventId;
  final String kind;
  final Widget? header;
  final VoidCallback onLeave;

  @override
  ConsumerState<_PostsTab> createState() => _PostsTabState();
}

class _PostsTabState extends ConsumerState<_PostsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  PostsKey get _key => (eventId: widget.eventId, kind: widget.kind);

  Future<void> _delete(CommunityPost p) async {
    final messenger = ScaffoldMessenger.of(context);
    final t = L10n.of(context);
    final notifier = ref.read(postsProvider(_key).notifier);
    final ok = await notifier.delete(p.id);
    if (ok == null || !mounted) return; // nothing to do (already on its way), or this page is gone
    if (ok) {
      refreshCommunityCounts(ref);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(rateLimitText(t, notifier.lastDeleteError) ?? t.postDeleteFailed)));
    }
  }

  Future<void> _report(CommunityPost p) async {
    final t = L10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showReportDialog(context);
    if (choice == null || !mounted) return;
    final notifier = ref.read(postsProvider(_key).notifier);
    String say;
    try {
      await ref.read(apiProvider).reportPost(widget.eventId, p.id, reason: choice.reason);
      if (mounted) notifier.markReported(p.id);
      say = t.postReportDone;
    } on ApiException catch (e) {
      if (e.reasonCode == 'ALREADY_REPORTED') {
        if (mounted) notifier.markReported(p.id);
        say = t.postAlreadyReported;
      } else if (e.reasonCode == 'NEEDS_LEADS_OFF') {
        if (mounted) ref.invalidate(communityStateProvider(widget.eventId)); // the page learns it has to leave
        say = t.needsOff;
      } else if (e.isNotFound) {
        if (mounted) notifier.remove(p.id);
        say = t.postGone;
      } else {
        say = actionFailedText(t, e);
      }
    }
    messenger.showSnackBar(SnackBar(content: Text(say)));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final id = widget.eventId;
    final posts = ref.watch(postsProvider(_key));
    final value = ref.owned(posts); // never what a previous person's fetch left behind
    final err = posts.hasError && value == null ? posts.error : null;
    if (err is ApiException && (err.isForbidden || err.isNotFound || err.isUnauthorized)) widget.onLeave(); // no ticket any more, or needs and leads went off

    Widget stateBlock(Widget child) => Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: child));
    Widget message(String text, {VoidCallback? retry}) => stateBlock(Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
          if (retry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(key: Key('needsRetry-${widget.kind}'), style: E360Buttons.outline, onPressed: retry, child: Text(t.retry)),
          ],
        ]));

    final List<Widget> rest;
    if (value == null) {
      if (err is ApiException && err.isGone) {
        rest = [message(t.communityClosed)];
      } else if (posts.hasError) {
        final limited = rateLimitText(t, err);
        void retry() => ref.invalidate(postsProvider(_key));
        rest = [limited != null ? message(limited, retry: isViewLimit(err) ? null : retry) : message(t.communityConnect, retry: retry)];
      } else {
        rest = [stateBlock(const CircularProgressIndicator())];
      }
    } else if (value.items.isEmpty && value.next == null) {
      rest = [message(widget.kind == 'NEED' ? t.needsEmptyLooking : t.needsEmptyOffering)];
    } else {
      rest = [
        for (final p in value.items)
          _PostCard(
            key: Key('post-${p.id}'),
            post: p,
            onAuthor: () => context.push(p.mine ? '/profile/me' : '/event/${Uri.encodeComponent(id)}/guide/attendee/${Uri.encodeComponent(p.author.userId)}'),
            onDelete: () => _delete(p),
            onReport: () => _report(p),
          ),
        if (value.next != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (value.moreFailed) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(actionFailedText(t, value.moreError), textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error))),
              OutlinedButton(
                key: Key('needsMore-${widget.kind}'),
                style: E360Buttons.outline,
                onPressed: () => ref.read(postsProvider(_key).notifier).loadMore(),
                child: Text(t.attendeesMore),
              ),
            ]),
          ),
      ];
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref.read(privatePhotoProvider.notifier).retryFailed();
        ref.invalidate(communityStateProvider(id));
        ref.invalidate(postsProvider(_key));
        await ref.read(postsProvider(_key).future).catchError((_) => PostsState());
      },
      child: ListView(
        key: Key('needsList-${widget.kind}'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (widget.header != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: widget.header),
          ...rest,
        ],
      ),
    );
  }
}

class _PostCard extends ConsumerWidget {
  const _PostCard({super.key, required this.post, required this.onAuthor, required this.onDelete, required this.onReport});
  final CommunityPost post;
  final VoidCallback onAuthor;
  final VoidCallback onDelete;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final a = post.author;
    final work = [if ((a.jobTitle ?? '').isNotEmpty) a.jobTitle!, if ((a.company ?? '').isNotEmpty) a.company!].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.colorScheme.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              key: Key('postAuthor-${post.id}'),
              onTap: onAuthor,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  PrivatePhoto(a.photoUrl, name: a.name, size: 40),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.name, style: theme.textTheme.titleSmall),
                      if (work.isNotEmpty) Text(work, style: theme.textTheme.bodySmall),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Text(post.body, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                Text('${formatDay(post.createdAt, lang)} · ${formatTime(post.createdAt, lang)}', style: theme.textTheme.bodySmall),
                if (post.mine)
                  TextButton.icon(key: Key('postDelete-${post.id}'), onPressed: onDelete, icon: const Icon(Icons.delete_outline, size: 18), label: Text(t.postDelete))
                else if (post.reportedByMe)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(t.postReported, key: Key('postReported-${post.id}'), style: theme.textTheme.labelLarge))
                else
                  TextButton.icon(key: Key('postReport-${post.id}'), onPressed: onReport, icon: const Icon(Icons.flag_outlined, size: 18), label: Text(t.postReport)),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}
