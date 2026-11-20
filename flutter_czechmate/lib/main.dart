import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_providers.dart';
import 'core/config/coach_env_config.dart';
import 'core/constants/app_environment.dart';
import 'core/layout/form_factor.dart';
import 'core/theme/app_motion.dart';
import 'core/theme/app_theme.dart';
import 'core/services/prefs_repository.dart';
import 'core/localization/locale_bridge.dart';
import 'l10n/app_localizations.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/shell/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppEnvironment.staging) {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint('[staging][FlutterError] ${details.exceptionAsString()}');
      debugPrint('[staging][stack] ${details.stack}');
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('[staging][async] $error');
      debugPrint(stack.toString());
      return false;
    };
  }
  await CoachEnvConfig.load();
  final prefs = await SharedPreferences.getInstance();
  await PrefsRepository(prefs).migrateLegacyConnectionModeToAutoIfNeeded();
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const CzechMateApp(),
    ),
  );
}

class CzechMateApp extends ConsumerWidget {
  const CzechMateApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsRepositoryProvider);
    final appearance = prefs.appearance;

    final themeMode =
        appearance == 'light' ? ThemeMode.light : ThemeMode.dark;
    final lightTheme = AppTheme.light();
    final darkTheme = AppTheme.dark();

    return MaterialApp(
      onGenerateTitle: (ctx) =>
          AppLocalizations.of(ctx)?.appTitle ?? 'CzechMate',
      locale: switch (prefs.uiLanguage) {
        'cs' => const Locale('cs'),
        'en' => const Locale('en'),
        _ => null,
      },
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: (locales, supported) {
        final device = locales?.first ?? const Locale('en');
        final resolved = resolvedLocaleForPrefs(prefs, device);
        for (final s in supported) {
          if (s.languageCode == resolved.languageCode) return s;
        }
        return supported.first;
      },
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        if (!isDesktopEmbedder()) return child;
        final mq = MediaQuery.of(context);
        final scaled = mq.textScaler.clamp(
          minScaleFactor: 0.92,
          maxScaleFactor: 1.06,
        );
        return MediaQuery(
          data: mq.copyWith(textScaler: scaled),
          child: child,
        );
      },
      home: const _StartupRouter(),
    );
  }
}

class _StartupRouter extends ConsumerStatefulWidget {
  const _StartupRouter();
  @override
  ConsumerState<_StartupRouter> createState() => _StartupRouterState();
}

class _StartupRouterState extends ConsumerState<_StartupRouter> {
  bool _decided = false;
  bool _showOnboarding = false;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    final seen = prefs.getBool('czechmate.onboardingSeen') ?? false;
    _showOnboarding = !seen;
    _decided = true;
  }

  @override
  Widget build(BuildContext context) {
    late final Widget page;
    late final Key pageKey;
    if (!_decided) {
      pageKey = const ValueKey<String>('startup_loading');
      page = const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    } else if (_showOnboarding) {
      pageKey = const ValueKey<String>('startup_onboarding');
      page = OnboardingScreen(onDone: () async {
        await ref
            .read(sharedPreferencesProvider)
            .setBool('czechmate.onboardingSeen', true);
        if (mounted) setState(() => _showOnboarding = false);
      });
    } else {
      pageKey = const ValueKey<String>('startup_main');
      page = const AppShell();
    }
    return AnimatedSwitcher(
      duration: AppMotion.crossFade + const Duration(milliseconds: 40),
      switchInCurve: AppMotion.standardCurve,
      switchOutCurve: AppMotion.reverseCurve,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      child: KeyedSubtree(
        key: pageKey,
        child: page,
      ),
    );
  }
}

