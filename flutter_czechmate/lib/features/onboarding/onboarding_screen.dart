import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app_providers.dart';
import '../../core/platform/host_runtime_permissions.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/localization/context_l10n.dart';
import '../../l10n/app_localizations.dart';
import 'board_guide.dart';

/// Onboarding screen is a full-screen route.
///
/// Extends `ConsumerStatefulWidget`. Public operations include `OnboardingScreen`,
/// `createState`. The paired state is created by `createState` and disposed with
/// the element.
class OnboardingScreen extends ConsumerStatefulWidget {
  /// Creates a `OnboardingScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [onDone],
  /// [guideOnly].
  const OnboardingScreen({super.key, this.onDone, this.guideOnly = false});

  /// Called when user dismisses onboarding. Null = use Navigator.pop.
  final VoidCallback? onDone;

  /// Only the board guide chapter (opened again from Help / Settings).
  final bool guideOnly;

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _introCount = 5;

  /// Full tour: name, permissions, introductory slides, then the board guide.
  int get _guideOffset => widget.guideOnly ? 0 : 2 + _introCount;
  int get _totalSteps => _guideOffset + kBoardGuideSteps.length;
  bool get _isNameStep => !widget.guideOnly && _step == 0;
  bool get _isPermissionsStep => !widget.guideOnly && _step == 1;

  int _step = 0;
  late final TextEditingController _nameCtrl;
  bool _nameLoaded = false;

  bool? _photosGranted;
  bool? _bleGranted;
  bool? _wifiGranted;
  bool _permBootstrapDone = false;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  bool get _isMacOs => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

  bool get _isLinux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  bool get _isMobileNative => _isAndroid || _isIos;

  /// BLE cards in onboarding (mobile + desktop with flutter_blue_plus).
  bool get _showsBleOnboardingCards =>
      _isAndroid || _isIos || _isMacOs || _isLinux;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_nameLoaded && !widget.guideOnly) {
      _nameLoaded = true;
      final s =
          ref.read(prefsRepositoryProvider).profileDisplayNameStoredOrNull;
      if (s != null && s.isNotEmpty) {
        _nameCtrl.text = s;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  List<_IntroSlide> _introSlides(AppLocalizations l10n) => [
        _IntroSlide(
          icon: Icons.check_box_outline_blank,
          iconColor: Colors.blueAccent,
          title: l10n.onboard1Title,
          body: l10n.onboard1Body,
        ),
        _IntroSlide(
          icon: Icons.cable,
          iconColor: Colors.orange,
          title: l10n.onboard2Title,
          body: l10n.onboard2Body,
        ),
        _IntroSlide(
          icon: Icons.lightbulb_outline,
          iconColor: Colors.amber,
          title: l10n.onboard3Title,
          body: l10n.onboard3Body,
        ),
        _IntroSlide(
          icon: Icons.sports_esports,
          iconColor: Colors.deepPurple,
          title: l10n.onboard4Title,
          body: l10n.onboard4Body,
        ),
        _IntroSlide(
          icon: Icons.school,
          iconColor: Colors.green,
          title: l10n.onboard5Title,
          body: l10n.onboard5Body,
        ),
      ];

  Future<void> _persistName() async {
    await ref
        .read(prefsRepositoryProvider)
        .setProfileDisplayName(_nameCtrl.text);
    ref.invalidate(prefsRepositoryProvider);
  }

  Future<void> _refreshPhotoStatus() async {
    if (!_isMobileNative) return;
    final g = await Permission.photos.isGranted;
    if (mounted) setState(() => _photosGranted = g);
  }

  Future<void> _refreshBleStatus() async {
    if (!_showsBleOnboardingCards) return;
    final snap = await blePermissionGrantedSnapshot();
    if (mounted) setState(() => _bleGranted = snap);
  }

  Future<void> _refreshWifiStatus() async {
    if (!_isAndroid) return;
    final n = await Permission.nearbyWifiDevices.status;
    if (n.isGranted) {
      if (mounted) setState(() => _wifiGranted = true);
      return;
    }
    final loc = await Permission.locationWhenInUse.status;
    if (mounted) setState(() => _wifiGranted = loc.isGranted);
  }

  Future<void> _requestPhotos() async {
    if (!_isMobileNative) return;
    final r = await Permission.photos.request();
    await _refreshPhotoStatus();
    if (!mounted) return;
    if (!r.isGranted && r != PermissionStatus.limited) {
      showAppSnackBar(context, context.l10n.onboardingPermDeniedSnack);
    }
  }

  Future<void> _requestBle() async {
    if (!_showsBleOnboardingCards) return;
    await ensureBlePermissionsForScan();
    await _refreshBleStatus();
    if (!mounted) return;
    final ok = _bleGranted == true;
    if (!ok) {
      showAppSnackBar(context, context.l10n.onboardingPermDeniedSnack);
    }
  }

  Future<void> _requestWifi() async {
    if (_isAndroid) {
      final ok = await ensureWifiSsidReadPermissions();
      await _refreshWifiStatus();
      if (!mounted) return;
      if (!ok) {
        showAppSnackBar(context, context.l10n.onboardingPermDeniedSnack);
      }
    }
  }

  void _ensurePermBootstrap() {
    if (!_isPermissionsStep || _permBootstrapDone) return;
    _permBootstrapDone = true;
    if (_isWindows) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_isMobileNative) await _refreshPhotoStatus();
      if (_showsBleOnboardingCards) await _refreshBleStatus();
      if (_isAndroid) await _refreshWifiStatus();
    });
  }

  Future<void> _next() async {
    if (_isNameStep) {
      await _persistName();
      if (!mounted) return;
    }
    if (_step < _totalSteps - 1) {
      setState(() => _step++);
      return;
    }
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _back() {
    if (_step == 0) return;
    setState(() => _step--);
  }

  Future<void> _finishOrSkip() async {
    if (_isNameStep) await _persistName();
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.of(context).pop();
    }
  }

  Widget _buildNameStep(AppLocalizations l10n, ThemeData theme) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(height: 16),
            Icon(Icons.person_outline,
                size: 88, color: theme.colorScheme.primary),
            const SizedBox(height: 24),
            Text(
              l10n.onboardingYourNameTitle,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              l10n.onboardingYourNameSubtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),
            TextField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l10n.onboardingNameHint,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => unawaited(_next()),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _permissionsHeader(AppLocalizations l10n, ThemeData theme) {
    return [
      Icon(Icons.shield_outlined,
          size: 72, color: theme.colorScheme.primary),
      const SizedBox(height: 16),
      Text(
        l10n.onboardingPermissionsTitle,
        style: theme.textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.bold),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 8),
      Text(
        l10n.onboardingPermissionsSubtitle,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 24),
    ];
  }

  Widget _buildPermissionsStep(AppLocalizations l10n, ThemeData theme) {
    if (_isWindows) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._permissionsHeader(l10n, theme),
            Text(
              l10n.onboardingPermissionsDesktopWindowsBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      );
    }

    if (_isMacOs || _isLinux) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._permissionsHeader(l10n, theme),
            _PermissionCard(
              icon: Icons.bluetooth_searching,
              title: l10n.onboardingPermBleTitle,
              body: l10n.onboardingPermBleBody,
              granted: _bleGranted,
              actionLabel: l10n.onboardingPermBleAllow,
              onAction: _requestBle,
              onOpenSettings: () => openAppSettings(),
              settingsLabel: l10n.onboardingOpenSettings,
              grantedLabel: l10n.onboardingPermGrantedShort,
            ),
            const SizedBox(height: 12),
            _PermissionCard(
              icon: Icons.wifi,
              title: l10n.onboardingPermWifiTitle,
              body: l10n.onboardingPermWifiBodyDesktop,
              granted: null,
              actionLabel: '',
              onAction: null,
              onOpenSettings: null,
              settingsLabel: null,
              grantedLabel: null,
              infoOnly: true,
            ),
          ],
        ),
      );
    }

    if (_isMobileNative) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._permissionsHeader(l10n, theme),
            _PermissionCard(
              icon: Icons.photo_library_outlined,
              title: l10n.onboardingPermPhotosTitle,
              body: l10n.onboardingPermPhotosBody,
              granted: _photosGranted,
              actionLabel: l10n.onboardingPermPhotosAllow,
              onAction: _requestPhotos,
              onOpenSettings: () => openAppSettings(),
              settingsLabel: l10n.onboardingOpenSettings,
              grantedLabel: l10n.onboardingPermGrantedShort,
            ),
            const SizedBox(height: 12),
            _PermissionCard(
              icon: Icons.bluetooth_searching,
              title: l10n.onboardingPermBleTitle,
              body: l10n.onboardingPermBleBody,
              granted: _bleGranted,
              actionLabel: l10n.onboardingPermBleAllow,
              onAction: _requestBle,
              onOpenSettings: () => openAppSettings(),
              settingsLabel: l10n.onboardingOpenSettings,
              grantedLabel: l10n.onboardingPermGrantedShort,
            ),
            const SizedBox(height: 12),
            if (_isAndroid)
              _PermissionCard(
                icon: Icons.wifi,
                title: l10n.onboardingPermWifiTitle,
                body: l10n.onboardingPermWifiBodyAndroid,
                granted: _wifiGranted,
                actionLabel: l10n.onboardingPermWifiAllow,
                onAction: _requestWifi,
                onOpenSettings: () => openAppSettings(),
                settingsLabel: l10n.onboardingOpenSettings,
                grantedLabel: l10n.onboardingPermGrantedShort,
              )
            else
              _PermissionCard(
                icon: Icons.wifi,
                title: l10n.onboardingPermWifiTitle,
                body: l10n.onboardingPermWifiBodyIos,
                granted: null,
                actionLabel: '',
                onAction: null,
                onOpenSettings: null,
                settingsLabel: null,
                grantedLabel: null,
                infoOnly: true,
              ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._permissionsHeader(l10n, theme),
          Text(
            l10n.onboardingPermissionsDesktopBody,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final intros = _introSlides(l10n);
    final introIndex = _step - 2;
    final guideIndex = _step - _guideOffset;

    _ensurePermBootstrap();

    late final Widget body;
    if (_isNameStep) {
      body = _buildNameStep(l10n, theme);
    } else if (_isPermissionsStep) {
      body = _buildPermissionsStep(l10n, theme);
    } else if (guideIndex >= 0) {
      body = BoardGuideStepView(
        key: ValueKey<String>(kBoardGuideSteps[guideIndex].id),
        step: kBoardGuideSteps[guideIndex],
        index: guideIndex,
        count: kBoardGuideSteps.length,
      );
    } else {
      final slide = intros[introIndex.clamp(0, intros.length - 1)];
      body = SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Align(
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(slide.icon, size: 100, color: slide.iconColor),
              const SizedBox(height: 32),
              Text(
                slide.title,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                slide.body,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      );
    }

    final lastStep = _step >= _totalSteps - 1;
    final primaryLabel = lastStep
        ? (widget.guideOnly ? l10n.boardGuideDone : l10n.onboardingStart)
        : l10n.onboardingNext;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          if (!_isNameStep) unawaited(_next());
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          if (!_isNameStep) _back();
        },
        if (widget.guideOnly)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              unawaited(_finishOrSkip()),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.guideOnly
                ? l10n.boardGuideTitle
                : l10n.onboardingWelcomeTitle),
            automaticallyImplyLeading: false,
            actions: [
              TextButton(
                onPressed: () => unawaited(_finishOrSkip()),
                child: Text(
                    widget.guideOnly ? l10n.commonClose : l10n.onboardingSkip),
              ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: KeyedSubtree(
                        key: ValueKey<int>(_step),
                        child: body,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    label: l10n.boardGuideStepCounter(_step + 1, _totalSteps),
                    child: ExcludeSemantics(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        runSpacing: 6,
                        children: List.generate(
                          _totalSteps,
                          (i) => Container(
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _step == i
                                  ? theme.colorScheme.primary
                                  : Colors.grey.withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Row(
                        children: [
                          OutlinedButton(
                            onPressed: _step == 0 ? null : _back,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 16),
                            ),
                            child: Text(l10n.boardGuideBack),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: PressableScale(
                              child: FilledButton(
                                onPressed: () => unawaited(_next()),
                                style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.all(16)),
                                child: Text(primaryLabel),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IntroSlide {
  const _IntroSlide({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final Color iconColor;
  final String title;
  final String body;
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.icon,
    required this.title,
    required this.body,
    this.granted,
    required this.actionLabel,
    required this.onAction,
    required this.onOpenSettings,
    required this.settingsLabel,
    required this.grantedLabel,
    this.infoOnly = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool? granted;
  final String actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onOpenSettings;
  final String? settingsLabel;
  final String? grantedLabel;
  final bool infoOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = granted == true;
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                if (ok && grantedLabel != null)
                  Text(
                    grantedLabel!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(body, style: theme.textTheme.bodySmall),
            if (!infoOnly && onAction != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: ok ? null : onAction,
                    child: Text(actionLabel),
                  ),
                  if (!ok && onOpenSettings != null && settingsLabel != null)
                    TextButton(
                      onPressed: onOpenSettings,
                      child: Text(settingsLabel!),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
