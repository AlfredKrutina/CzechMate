import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_navigation.dart';
import '../../app_providers.dart';
import '../../core/constants/app_environment.dart';
import '../../core/layout/form_factor.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/services/watch_command_binding.dart';
import '../../core/theme/app_motion.dart';
import '../connection/board_session_notifier.dart';
import '../game/game_screen.dart';
import '../game/state/running_game.dart';
import '../learn/learn_hub_screen.dart';
import '../settings/firmware_update_availability.dart';
import '../settings/firmware_update_daily_prompt.dart';
import '../settings/settings_screen.dart';
import 'status_pill.dart';

/// Three tabs (Play, Train, Board) with the dynamic pill on every one.
class AppShell extends ConsumerStatefulWidget {
  /// Creates a `AppShell`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const AppShell({super.key});

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  bool _autoFocusedRunningGame = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (AppEnvironment.staging) debugPrint('[staging] resume prefs');
      ref.read(boardSessionNotifierProvider.notifier).tryResumeFromPrefs();
      ensureWatchInboundBinding(ref);
      unawaited(_consumeAndroidNotificationClockActions());
      unawaited(_refreshFirmwareOfferAndMaybePrompt());
      if (!kIsWeb && (Platform.isIOS || Platform.isAndroid)) {
        unawaited(_primeHomeScreenWidget(ref));
      }
    });
  }

  Future<void> _primeHomeScreenWidget(WidgetRef r) async {
    final hw = r.read(boardHomeWidgetSyncProvider);
    await hw.ensureInitialized();
    final sess = r.read(boardSessionNotifierProvider);
    final live = r.read(liveActivityServiceProvider);
    await hw.syncPayload(live.extensionPayload(sess));
  }

  Future<void> _refreshFirmwareOfferAndMaybePrompt() async {
    await ref.read(firmwareUpdateAvailabilityProvider.notifier).refresh();
    if (!mounted) return;
    await FirmwareUpdateDailyPrompt.tryShow(context, ref);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(boardSessionNotifierProvider.notifier).tryResumeFromPrefs();
      unawaited(_consumeAndroidNotificationClockActions());
      unawaited(_refreshFirmwareOfferAndMaybePrompt());
    }
  }

  Future<void> _consumeAndroidNotificationClockActions() async {
    final cmd = await ref
        .read(liveActivityServiceProvider)
        .consumePendingAndroidClockAction();
    if (cmd == null) return;
    final notifier = ref.read(boardSessionNotifierProvider.notifier);
    switch (cmd) {
      case 'pause':
        await notifier.postTimerPause();
        break;
      case 'resume':
        await notifier.postTimerResume();
        break;
    }
  }

  Widget _framed(Widget child) {
    return Stack(
      children: [
        Positioned.fill(
          child: child,
        ),
        const Positioned(
          top: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 4, 8, 0),
              child: DynamicStatusPill(),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    ref.listen<FirmwareAvailState>(firmwareUpdateAvailabilityProvider,
        (prev, next) {
      if (next.loading ||
          !next.updateAvailable ||
          next.boardOtaSupported == false) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(FirmwareUpdateDailyPrompt.tryShow(context, ref));
      });
    });

    ref.listen<int>(mainNavTabIndexProvider, (prev, next) {
      if (prev == next) return;
      unawaited(ref.read(prefsRepositoryProvider).setLastMainTab(next));
    });

    ref.listen<bool>(
      boardSessionNotifierProvider
          .select((s) => boardHasRunningGame(s.snapshot?.status)),
      (prev, next) {
        if (_autoFocusedRunningGame || !next) return;
        _autoFocusedRunningGame = true;
        if (AppEnvironment.staging) {
          debugPrint('[staging] running game on board -> Play tab');
        }
        ref.read(mainNavTabIndexProvider.notifier).state = AppMainTab.game;
      },
    );

    final tab = ref.watch(mainNavTabIndexProvider);
    final fwSnap = ref.watch(firmwareUpdateAvailabilityProvider);
    final fwBadge = fwSnap.updateAvailable && !fwSnap.loading;

    Widget settingsIcon(IconData icon) {
      if (!fwBadge) return Icon(icon);
      return Badge(
        backgroundColor: Theme.of(context).colorScheme.error,
        smallSize: 8,
        child: Icon(icon),
      );
    }

    const tabPages = [
      GameScreen(),
      TrainScreen(),
      SettingsScreen(),
    ];

    final items = <({IconData icon, IconData selected, String label})>[
      (
        icon: Icons.sports_esports_outlined,
        selected: Icons.sports_esports_rounded,
        label: l10n.shellNavPlay,
      ),
      (
        icon: Icons.extension_outlined,
        selected: Icons.extension_rounded,
        label: l10n.navTrain,
      ),
      (
        icon: Icons.grid_view_outlined,
        selected: Icons.grid_view_rounded,
        label: l10n.shellNavBoard,
      ),
    ];

    void select(int i) {
      if (i == tab) return;
      AppHaptics.selection();
      ref.read(mainNavTabIndexProvider.notifier).state = i;
    }

    final size = MediaQuery.sizeOf(context);
    final desktopShell = useDesktopNavigationShell(size);
    final phoneLandscape = !desktopShell &&
        size.width > size.height &&
        size.height < 560;
    final indexed = _FadeIndexedStack(index: tab, children: tabPages);

    List<NavigationRailDestination> railDestinations() => [
          for (var i = 0; i < items.length; i++)
            NavigationRailDestination(
              icon: i == AppMainTab.settings
                  ? settingsIcon(items[i].icon)
                  : Icon(items[i].icon),
              selectedIcon: i == AppMainTab.settings
                  ? settingsIcon(items[i].selected)
                  : Icon(items[i].selected),
              label: Text(items[i].label),
            ),
        ];

    if (phoneLandscape) {
      return Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: select,
                minWidth: 64,
                labelType: NavigationRailLabelType.selected,
                groupAlignment: 0,
                destinations: railDestinations(),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: _framed(indexed),
              ),
            ),
          ],
        ),
      );
    }

    if (!desktopShell) {
      return Scaffold(
        body: _framed(indexed),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: select,
          animationDuration: AppMotion.resolve(context, AppMotion.stateChange),
          destinations: [
            for (var i = 0; i < items.length; i++)
              NavigationDestination(
                tooltip: items[i].label,
                icon: i == AppMainTab.settings
                    ? settingsIcon(items[i].icon)
                    : Icon(items[i].icon),
                selectedIcon: i == AppMainTab.settings
                    ? settingsIcon(items[i].selected)
                    : Icon(items[i].selected),
                label: items[i].label,
              ),
          ],
        ),
      );
    }

    final railExtended = size.width >= 1280;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NavigationRail(
            selectedIndex: tab,
            onDestinationSelected: select,
            extended: railExtended,
            minExtendedWidth: 212,
            labelType: railExtended
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            destinations: railDestinations(),
          ),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxW = desktopContentMaxWidth(constraints.maxWidth);
                final w = math.min(constraints.maxWidth, maxW);
                return Padding(
                  padding: desktopContentPadding(true),
                  child: Center(
                    child: SizedBox(
                      width: w,
                      height: constraints.maxHeight,
                      child: _framed(indexed),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FadeIndexedStack extends StatefulWidget {
  const _FadeIndexedStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<_FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AppMotion.crossFade,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant _FadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (AppMotion.reduced(context)) {
        _c.value = 1;
      } else {
        _c.value = 0;
        AppMotion.springTo(_c, target: 1, reduced: false);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: FadeTransition(
        opacity: Tween(begin: 0.4, end: 1.0).animate(_c),
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.012), end: Offset.zero)
              .animate(_c),
          child: IndexedStack(index: widget.index, children: widget.children),
        ),
      ),
    );
  }
}
