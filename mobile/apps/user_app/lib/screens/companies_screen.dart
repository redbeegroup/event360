import 'package:cached_network_image/cached_network_image.dart';
import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/community_gate.dart';
import '../widgets/select_chip.dart';

/// The companies a visitor of the public event page may see: only when the organizer made them public. Holders-only companies come from the
/// guide (the holder's community answer) and never through here.
List<EventCompany> publicCompanies(EventSummary? e) => e != null && e.community && e.companiesPublic ? e.companies : const [];

/// Where a company opens: inside the guide (holders), or the public event page's own pages.
String companyPath(String eventId, String companyId, {required bool inGuide}) =>
    '/event/${Uri.encodeComponent(eventId)}/${inGuide ? 'guide/' : ''}company/${Uri.encodeComponent(companyId)}';

String companiesPath(String eventId, {required bool inGuide}) => '/event/${Uri.encodeComponent(eventId)}/${inGuide ? 'guide/' : ''}companies';

String companyLabel(EventCompany c, String lang) => pickLang(lang, (c.label ?? '').isEmpty ? null : c.label, (c.labelMy ?? '').isEmpty ? null : c.labelMy);

/// Companies in the guide. They are saved with the event, so this works offline too.
class CompaniesScreen extends StatelessWidget {
  const CompaniesScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context) => CommunityGate(
        eventId: eventId,
        from: '/event/$eventId/guide/companies',
        title: L10n.of(context).communityCompanies,
        savedCopyOk: true,
        builder: (context, event, data) => data.companies.isEmpty
            ? LeaveTo('/event/${event.id}/guide') // none (or switched off): nothing to show here
            : _CompaniesPage(eventId: event.id, companies: data.companies, inGuide: true),
      );
}

/// Companies on the public event page, when the organizer made them public.
class PublicCompaniesScreen extends ConsumerWidget {
  const PublicCompaniesScreen({super.key, required this.idOrSlug});
  final String idOrSlug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final event = ref.watch(eventProvider(idOrSlug));
    final e = event.value;
    if (e == null) {
      return Scaffold(
        appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(t.communityCompanies)),
        body: event.hasError
            ? MessageView(icon: Icons.wifi_off, message: t.loadError, actionLabel: t.retry, onAction: () => ref.invalidate(eventProvider(idOrSlug)))
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final companies = publicCompanies(e);
    if (companies.isEmpty) return LeaveTo('/event/${e.id}');
    return _CompaniesPage(eventId: e.id, companies: companies, inGuide: false);
  }
}

class _CompaniesPage extends ConsumerStatefulWidget {
  const _CompaniesPage({required this.eventId, required this.companies, required this.inGuide});
  final String eventId;
  final List<EventCompany> companies;
  final bool inGuide;

  @override
  ConsumerState<_CompaniesPage> createState() => _CompaniesPageState();
}

class _CompaniesPageState extends ConsumerState<_CompaniesPage> {
  String? _filter; // a label in the app language; null: all

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final labels = companyLabels(widget.companies, lang);
    final filter = labels.contains(_filter) ? _filter : null;
    final shown = [for (final c in widget.companies) if (filter == null || companyLabel(c, lang) == filter) c];
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(t.communityCompanies)),
      body: ListView(
        key: const Key('companiesList'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (labels.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(spacing: 8, runSpacing: 4, children: [
                selectChip(context, key: const Key('companyFilter-all'), label: Text(t.companiesAll), selected: filter == null, onSelected: () => setState(() => _filter = null)),
                for (final l in labels) selectChip(context, key: Key('companyFilter-$l'), label: Text(l), selected: filter == l, onSelected: () => setState(() => _filter = l)),
              ]),
            ),
          for (final c in shown)
            InkWell(
              key: Key('company-${c.id}'),
              onTap: () => context.push(companyPath(widget.eventId, c.id, inGuide: widget.inGuide)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(children: [
                    CompanyLogo(c, lang: lang),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(pickLang(lang, c.name, c.nameMy), style: theme.textTheme.titleSmall),
                        if (companyLabel(c, lang).isNotEmpty) Text(companyLabel(c, lang), style: theme.textTheme.bodySmall),
                      ]),
                    ),
                    const Icon(Icons.chevron_right),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The company's logo in a rounded square; its first letter when it has none or it does not load. Logos are public pictures (they are
/// saved with the event), unlike people's photos.
class CompanyLogo extends StatelessWidget {
  const CompanyLogo(this.company, {super.key, required this.lang, this.size = 48});
  final EventCompany company;
  final String lang;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = pickLang(lang, company.name, company.nameMy).trim();
    final letter = name.isEmpty ? '' : String.fromCharCode(name.runes.first);
    final scaled = MediaQuery.textScalerOf(context).scale(size * 0.4).clamp(0.0, size * 0.7);
    final fallback = Center(child: Text(letter, style: theme.textTheme.titleMedium?.copyWith(fontSize: scaled, color: theme.colorScheme.onSecondaryContainer)));
    final url = company.logoUrl;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: size,
          height: size,
          color: theme.colorScheme.secondaryContainer,
          child: url == null || url.isEmpty
              ? fallback
              : CachedNetworkImage(imageUrl: url, fit: BoxFit.contain, placeholder: (_, __) => fallback, errorWidget: (_, __, ___) => fallback),
        ),
      ),
    );
  }
}
