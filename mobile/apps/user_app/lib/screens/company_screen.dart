import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/guide_providers.dart';
import '../app/providers.dart';
import '../l10n/app_localizations.dart';
import '../widgets/community_gate.dart';
import 'companies_screen.dart';

/// One company in the guide.
class CompanyScreen extends StatelessWidget {
  const CompanyScreen({super.key, required this.eventId, required this.companyId});
  final String eventId;
  final String companyId;

  @override
  Widget build(BuildContext context) => CommunityGate(
        eventId: eventId,
        from: '/event/$eventId/guide/company/$companyId',
        title: L10n.of(context).communityCompanies,
        savedCopyOk: true,
        builder: (context, event, data) => CompanyPage(company: data.companies.where((c) => c.id == companyId).firstOrNull),
      );
}

/// One company on the public event page.
class PublicCompanyScreen extends ConsumerWidget {
  const PublicCompanyScreen({super.key, required this.idOrSlug, required this.companyId});
  final String idOrSlug;
  final String companyId;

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
    return CompanyPage(company: companies.where((c) => c.id == companyId).firstOrNull);
  }
}

/// A company's page: logo, name, label, description and website. A null [company] is one that is not in the list any more.
class CompanyPage extends ConsumerWidget {
  const CompanyPage({super.key, required this.company});
  final EventCompany? company;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final theme = Theme.of(context);
    final lang = ref.watch(langProvider);
    final c = company;
    if (c == null) {
      return Scaffold(appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(t.communityCompanies)), body: MessageView(icon: Icons.business_outlined, message: t.companyGone));
    }
    final name = pickLang(lang, c.name, c.nameMy);
    final label = companyLabel(c, lang);
    final description = pickLang(lang, (c.description ?? '').isEmpty ? null : c.description, (c.descriptionMy ?? '').isEmpty ? null : c.descriptionMy);
    // The same link check as for a person's contact link: http or https, a host, no credentials; anything else is not offered.
    final link = (c.website ?? '').trim().isEmpty ? null : contactUri(ProfileContact(kind: 'LINK', value: c.website!));

    Future<void> open() async {
      final messenger = ScaffoldMessenger.of(context);
      final failed = t.openFailed;
      var ok = false;
      try {
        ok = await ref.read(urlOpenerProvider)(link!);
      } catch (_) {}
      if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
    }

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !SideRailScope.activeOf(context), toolbarHeight: communityBarHeight(context), title: communityTitle(name)),
      body: ListView(
        key: const Key('companyPage'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Center(child: CompanyLogo(c, lang: lang, size: 88)),
          const SizedBox(height: 12),
          Text(name, key: const Key('companyName'), textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          if (label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(label, key: const Key('companyLabel'), textAlign: TextAlign.center, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
            ),
          if (description.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 16), child: Text(description, key: const Key('companyDescription'), style: theme.textTheme.bodyLarge)),
          if (link != null)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: OutlinedButton(
                key: const Key('companyWebsite'),
                style: E360Buttons.outline,
                onPressed: open,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.open_in_new, size: 18),
                  const SizedBox(width: 8),
                  Flexible(child: Text(t.companyWebsite, textAlign: TextAlign.center)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
