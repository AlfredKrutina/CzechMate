import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_navigation.dart';
import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/quiet_list.dart';
import '../coach/coach_level_selector.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../connection/widgets/board_wifi_provision_sheet.dart';
import '../game/state/game_ui_notifier.dart';
import '../help/help_screen.dart';
import '../onboarding/onboarding_screen.dart';
import 'app_update_banner.dart';
import 'coach_ai_settings_screen.dart';
import 'firmware_settings_screen.dart';
import 'firmware_update_availability.dart';
import 'home_assistant_mqtt_screen.dart';
import 'settings_about_page.dart';
import 'settings_board_appearance_page.dart';
import 'settings_board_light_page.dart';
import 'settings_connection_page.dart';
import 'settings_diagnostics_page.dart';
import 'settings_factory_page.dart';
import 'settings_ip_filter_page.dart';
import 'settings_watch_page.dart';

/// Four groups: Board, App, Coach and AI, Advanced.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _devTitleTapCount = 0;
  DateTime? _devTitleLastTap;

  void _onAppBarTitleTapForDevUnlock() {
    final now = DateTime.now();
    if (_devTitleLastTap == null ||
        now.difference(_devTitleLastTap!) > const Duration(milliseconds: 600)) {
      _devTitleTapCount = 1;
    } else {
      _devTitleTapCount++;
    }
    _devTitleLastTap = now;
    if (_devTitleTapCount >= 7) {
      _devTitleTapCount = 0;
      unawaited(
          ref.read(prefsRepositoryProvider).setDeveloperModeUnlocked(true));
      if (!mounted) return;
      setState(() {});
      showAppSnackBar(
        context,
        context.l10n.settingsDeveloperModeUnlockedSnack,
        duration: const Duration(seconds: 2),
      );
    }
  }

  void _pushPage(Widget page) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  Future<void> _setAppearance(String v) async {
    await ref.read(prefsRepositoryProvider).setAppearance(v);
    ref.invalidate(prefsRepositoryProvider);
  }

  Future<void> _setLanguage(String v) async {
    await ref.read(prefsRepositoryProvider).setUiLanguage(v);
    ref.invalidate(prefsRepositoryProvider);
  }

  Future<void> _setFeedback(bool v) async {
    final p = ref.read(prefsRepositoryProvider);
    await p.setHapticsEnabled(v);
    await p.setSoundEffectsEnabled(v);
    ref.invalidate(prefsRepositoryProvider);
  }

  Future<void> _setAutoSummary(bool v) async {
    await ref.read(prefsRepositoryProvider).setEndgameReportAutoOpen(v);
    ref.invalidate(prefsRepositoryProvider);
  }

  Future<void> _forgetBoard() async {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.settingsForgetBoard),
        content: Text(l10n.settingsForgetBoardConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.settingsForgetBoard),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(boardSessionNotifierProvider.notifier).forgetBoard();
    ref.read(connectionModeUiRefreshProvider.notifier).state++;
    if (!mounted) return;
    showAppSnackBar(context, l10n.settingsForgetBoardDone);
  }

  Future<void> _setDemoMode(bool v) async {
    final session = ref.read(boardSessionNotifierProvider.notifier);
    if (v) {
      await session.connectMock();
    } else {
      await ref.read(prefsRepositoryProvider).setUseMockBoard(false);
      session.disconnect();
    }
    ref.invalidate(prefsRepositoryProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(mainNavTabIndexProvider, (previous, next) {
      if (next == AppMainTab.settings && previous != AppMainTab.settings) {
        ref.invalidate(appUpdateSuggestionProvider);
      }
    });
    ref.listen<AsyncValue<List<ConnectivityResult>>>(
      networkConnectivityProvider,
      (previous, next) {
        if (ref.read(mainNavTabIndexProvider) != AppMainTab.settings) return;
        final online = next.maybeWhen(
          data: (results) =>
              results.isNotEmpty &&
              results.any((r) => r != ConnectivityResult.none),
          orElse: () => false,
        );
        if (!online) return;
        final wasOffline = previous?.maybeWhen(
              data: (results) =>
                  results.isEmpty ||
                  results.every((r) => r == ConnectivityResult.none),
              orElse: () => true,
            ) ??
            true;
        if (wasOffline) ref.invalidate(appUpdateSuggestionProvider);
      },
    );

    ref.watch(connectionModeUiRefreshProvider);
    final prefs = ref.watch(prefsRepositoryProvider);
    final ui = ref.watch(gameUiNotifierProvider);
    final session = ref.watch(boardSessionNotifierProvider);
    final firmwareSnap = ref.watch(firmwareUpdateAvailabilityProvider);
    final appUpdateSnap = ref.watch(appUpdateSuggestionProvider);
    final appUpdateHighlight = appUpdateSnap.maybeWhen(
      data: (s) {
        if (s == null) return false;
        final lv = s.manifest.latestVersion.trim();
        return prefs.appUpdateBannerDismissedLatest != lv;
      },
      orElse: () => false,
    );
    final l10n = context.l10n;
    final language = switch (prefs.uiLanguage) {
      'en' => 'en',
      'cs' => 'cs',
      _ => Localizations.localeOf(context).languageCode == 'cs' ? 'cs' : 'en',
    };
    final connectionValue = switch (session.transport) {
      BoardTransport.none => l10n.settingsLinkDisconnected,
      _ when session.busy => l10n.settingsLinkConnecting,
      BoardTransport.wifi => l10n.transportWifi,
      BoardTransport.ble => l10n.transportBluetooth,
      BoardTransport.mock => l10n.uiDemo,
    };

    final hPad = isDesktopEmbedder() ? 24.0 : 16.0;

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: _onAppBarTitleTapForDevUnlock,
          behavior: HitTestBehavior.opaque,
          child: Text(l10n.navSettings),
        ),
      ),
      body: desktopSettingsDetailBody(
        ListView(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 40),
          children: [
            const AppUpdateSettingsCallout(),
            QuietGroup(
              title: l10n.settingsBoardGroupConnectivity,
              children: [
                QuietRow(
                  icon: Icons.wifi_rounded,
                  title: l10n.settingsBoardWifiNetworks,
                  onTap: () => showBoardWifiProvisionSheet(context),
                ),
                QuietRow(
                  icon: Icons.bluetooth_searching_rounded,
                  title: l10n.settingsBoardPairNew,
                  value: connectionValue,
                  onTap: () => pushBoardDiscoveryRoute(context),
                ),
                QuietRow(
                  icon: Icons.link_rounded,
                  title: l10n.uiConnection,
                  onTap: () => _pushPage(const SettingsConnectionPage()),
                ),
                QuietRow(
                  icon: Icons.phonelink_erase_rounded,
                  title: l10n.settingsForgetBoard,
                  destructive: true,
                  onTap: _forgetBoard,
                ),
              ],
            ),
            QuietGroup(
              title: l10n.settingsBoardGroupHome,
              children: [
                QuietRow(
                  icon: Icons.home_work_outlined,
                  title: l10n.settingsTileSmartHomeTitle,
                  onTap: () => _pushPage(const HomeAssistantMqttScreen()),
                ),
              ],
            ),
            QuietGroup(
              title: l10n.settingsBoardGroupLight,
              children: [
                QuietRow(
                  icon: Icons.timer_outlined,
                  title: l10n.lampStudioAutoOff,
                  onTap: () => _pushPage(const SettingsBoardLightPage()),
                ),
                QuietRow(
                  icon: Icons.tune_rounded,
                  title: l10n.settingsBoardFineCalibration,
                  onTap: () => _pushPage(const SettingsBoardLightPage()),
                ),
              ],
            ),
            QuietGroup(
              title: l10n.settingsBoardGroupAi,
              children: [
                QuietRow(
                  icon: Icons.psychology_outlined,
                  title: l10n.uiCoachAi,
                  onTap: () => _pushPage(const CoachAiSettingsScreen()),
                ),
                QuietRow(
                  icon: Icons.show_chart_rounded,
                  title: l10n.uiMoveEval,
                  trailing: Switch(
                    value: ui.moveEvaluationEnabled,
                    onChanged: (v) => ref
                        .read(gameUiNotifierProvider.notifier)
                        .setMoveEvaluationEnabled(v),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: CoachExplanationLevelBar(),
                ),
              ],
            ),
            QuietGroup(
              title: l10n.settingsBoardGroupSystem,
              children: [
                QuietRow(
                  icon: Icons.system_update_alt_outlined,
                  title: l10n.uiFirmware,
                  value: firmwareSnap.updateAvailable ? l10n.uiFirmwareNew : null,
                  badge: firmwareSnap.updateAvailable,
                  onTap: () => _pushPage(const FirmwareSettingsScreen()),
                ),
                QuietRow(
                  icon: Icons.sensors_outlined,
                  title: l10n.settingsHallRestTitle,
                  onTap: () async {
                    try {
                      await ref
                          .read(boardSessionNotifierProvider.notifier)
                          .postHallRest();
                      if (!context.mounted) return;
                      showGlassSnackBar(
                        context,
                        context.l10n.settingsHallRestStarted,
                      );
                    } catch (_) {
                      if (!context.mounted) return;
                      showGlassSnackBar(
                        context,
                        context.l10n.settingsHallRestFailed,
                        errorStyle: true,
                      );
                    }
                  },
                ),
                QuietRow(
                  icon: Icons.restart_alt_rounded,
                  title: l10n.settingsFactoryDialogTitle,
                  destructive: true,
                  onTap: () => _pushPage(const SettingsFactoryPage()),
                ),
              ],
            ),
            _AdvancedBoardGroup(
              title: l10n.settingsGroupAdvanced,
              children: [
                QuietRow(
                  icon: Icons.smart_toy_outlined,
                  title: l10n.uiDemo,
                  trailing: Switch(
                    value: prefs.useMockBoard,
                    onChanged: _setDemoMode,
                  ),
                ),
                QuietRow(
                  icon: Icons.insights_outlined,
                  title: l10n.settingsLinkDiagTitle,
                  onTap: () => _pushPage(const SettingsDiagnosticsPage()),
                ),
                QuietRow(
                  icon: Icons.filter_alt_outlined,
                  title: l10n.settingsBoardIpFilter,
                  onTap: () => _pushPage(const SettingsIpFilterPage()),
                ),
                QuietRow(
                  icon: Icons.watch_outlined,
                  title: l10n.settingsBoardWatch,
                  onTap: () => _pushPage(const SettingsWatchPage()),
                ),
              ],
            ),
            QuietGroup(
              title: l10n.settingsGroupApp,
              children: [
                _InlineSegment<String>(
                  icon: Icons.contrast_rounded,
                  label: l10n.settingsAppearanceTitle,
                  value: prefs.appearance == 'light' ? 'light' : 'dark',
                  segments: [
                    ButtonSegment(
                      value: 'dark',
                      tooltip: l10n.uiThemeDark,
                      icon: const Icon(Icons.dark_mode_outlined, size: 18),
                    ),
                    ButtonSegment(
                      value: 'light',
                      tooltip: l10n.uiThemeLight,
                      icon: const Icon(Icons.light_mode_outlined, size: 18),
                    ),
                  ],
                  onChanged: _setAppearance,
                ),
                _InlineSegment<String>(
                  icon: Icons.translate_rounded,
                  label: l10n.settingsLanguage,
                  value: language,
                  segments: const [
                    ButtonSegment(value: 'cs', label: Text('CS')),
                    ButtonSegment(value: 'en', label: Text('EN')),
                  ],
                  onChanged: _setLanguage,
                ),
                QuietRow(
                  icon: Icons.vibration_rounded,
                  title: l10n.settingsFeedbackTitle,
                  trailing: Switch(
                    value: prefs.hapticsEnabled || prefs.soundEffectsEnabled,
                    onChanged: _setFeedback,
                  ),
                ),
                QuietRow(
                  icon: Icons.summarize_outlined,
                  title: l10n.uiGameSummary,
                  trailing: Switch(
                    value: prefs.endgameReportAutoOpen,
                    onChanged: _setAutoSummary,
                  ),
                ),
                QuietRow(
                  icon: Icons.grid_on_outlined,
                  title: l10n.uiBoardDisplay,
                  onTap: () => _pushPage(const SettingsBoardAppearancePage()),
                ),
              ],
            ),
            QuietGroup(
              title: l10n.uiGroupMore,
              children: [
                QuietRow(
                  icon: Icons.flag_circle_outlined,
                  title: l10n.helpBoardGuideTitle,
                  onTap: () =>
                      _pushPage(const OnboardingScreen(guideOnly: true)),
                ),
                QuietRow(
                  icon: Icons.help_outline,
                  title: l10n.settingsNavHelp,
                  onTap: () => _pushPage(const HelpScreen()),
                ),
                QuietRow(
                  icon: Icons.info_outline,
                  title: l10n.settingsTileAboutTitle,
                  badge: appUpdateHighlight,
                  onTap: () => _pushPage(const SettingsAboutPage()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Board → Advanced. Collapsed until the user opens it.
class _AdvancedBoardGroup extends StatefulWidget {
  const _AdvancedBoardGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  State<_AdvancedBoardGroup> createState() => _AdvancedBoardGroupState();
}

class _AdvancedBoardGroupState extends State<_AdvancedBoardGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Material(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Icon(Icons.unfold_more_rounded, color: cs.onSurfaceVariant),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (_open)
              for (var i = 0; i < widget.children.length; i++) ...[
                const Divider(height: 1, indent: 56),
                widget.children[i],
              ],
          ],
        ),
      ),
    );
  }
}

/// Label on the left, compact segmented control on the right, one row.
class _InlineSegment<T> extends StatelessWidget {
  const _InlineSegment({
    required this.icon,
    required this.label,
    required this.value,
    required this.segments,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final T value;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return QuietRow(
      icon: icon,
      title: label,
      trailing: SegmentedButton<T>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        segments: segments,
        selected: {value},
        onSelectionChanged: (s) {
          if (s.isNotEmpty) onChanged(s.first);
        },
      ),
    );
  }
}
