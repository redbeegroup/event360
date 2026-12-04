import 'dart:async';

import 'package:event360_core/event360_core.dart';
import 'package:event360_ui/event360_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/providers.dart';
import 'app/router.dart';
import 'l10n/app_localizations.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Uncaught errors go to Admin → Operations (not from debug runs on a developer machine)
  if (!kDebugMode) ErrorReporter(AppConfig.fromEnvironment(Event360App.user)).install();
  await Future.wait([initializeDateFormatting('en'), initializeDateFormatting('my')]);
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: const UserApp()));
}

class UserApp extends ConsumerStatefulWidget {
  const UserApp({super.key});

  @override
  ConsumerState<UserApp> createState() => _UserAppState();
}

class _UserAppState extends ConsumerState<UserApp> {
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    final push = ref.read(pushProvider);
    if (!push.supported) return;
    void register([String? token]) {
      if (ref.read(sessionProvider).value == null) return;
      registerPush(push, ref.read(apiProvider), ref.read(prefsProvider), token: token).catchError((_) {});
    }

    // Register the device whenever someone signs in (and when Firebase rotates the token)
    ref.listenManual(sessionProvider, (prev, next) {
      final id = next.value?.id;
      if (id != null && id.isNotEmpty && prev?.value?.id != id) register();
    }, fireImmediately: true);
    _subs.add(push.onTokenRefresh.listen(register));
    _subs.add(push.onForeground.listen((_) {
      ref.invalidate(inboxProvider);
      ref.invalidate(waitlistProvider); // an offer may have just arrived
    }));
    _subs.add(push.onOpenLink.listen(_open));
    push.initialLink().then((l) {
      if (l != null) _open(l);
    });
  }

  void _open(String link) {
    ref.invalidate(inboxProvider);
    ref.invalidate(waitlistProvider);
    ref.read(routerProvider).push(link);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    // Myanmar type rules (Noto Sans Myanmar, weights, line heights) follow the app language, not the phone's.
    final themeLocale = locale ?? const Locale('my');
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Event 360',
      debugShowCheckedModeBanner: false,
      theme: Event360Theme.light(locale: themeLocale),
      darkTheme: Event360Theme.dark(locale: themeLocale),
      locale: themeLocale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      // A phone that keeps a strip down one side (a folding iPhone's front screen) gets Back, the screen's actions and the tabs there
      builder: (context, child) => SideRailHost(
        listenable: router.routerDelegate,
        back: (context) {
          final matches = router.routerDelegate.currentConfiguration;
          if (matches.isEmpty) return null;
          final path = matches.last.matchedLocation;
          if (const {'/', '/explore', '/tickets', '/profile', '/language'}.contains(path)) return null;
          return SideRailItem(
            key: const Key('railBack'),
            icon: Icons.arrow_back,
            label: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => router.canPop() ? router.pop() : router.go(railBackFallback(path)),
          );
        },
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
