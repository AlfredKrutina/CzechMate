import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_navigation.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_surface.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../../core/widgets/app_modal_sheet.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../l10n/app_localizations.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../connection/widgets/board_wifi_provision_sheet.dart';
import 'pill_link.dart';

/// Firmware `led_guidance_level` is 1..5. The sheet shows four labels:
/// 1 off, 2 first hint step, 3 legal + movable, 4–5 full help.
enum QuickLedGuide { off, errors, legal, full }

/// Quicks LED guide to level.
///
/// Takes [guide]. Returns `int`.
int quickLedGuideToLevel(QuickLedGuide guide) {
  switch (guide) {
    case QuickLedGuide.off:
      return 1;
    case QuickLedGuide.errors:
      return 2;
    case QuickLedGuide.legal:
      return 3;
    case QuickLedGuide.full:
      return 5;
  }
}

/// Quicks LED guide from level.
///
/// Takes [level]. Returns `QuickLedGuide`.
QuickLedGuide quickLedGuideFromLevel(int? level) {
  switch (level ?? 5) {
    case <= 1:
      return QuickLedGuide.off;
    case 2:
      return QuickLedGuide.errors;
    case 3:
      return QuickLedGuide.legal;
    default:
      return QuickLedGuide.full;
  }
}

/// Shows quick board sheet.
///
/// Takes [context]. Returns `Future<void>`. Asynchronous. The future completes when
/// the work finishes, and uncaught errors propagate to the caller.
Future<void> showQuickBoardSheet(BuildContext context) {
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    builder: (_) => const QuickBoardSheet(),
  );
}

class _Swatch {
  const _Swatch(this.label, this.color, this.r, this.g, this.b);
  final String Function(AppLocalizations l10n) label;
  final Color color;
  final int r;
  final int g;
  final int b;
}

const _swatches = <_Swatch>[
  _Swatch(_warm, Color(0xFFFFC48A), 255, 196, 138),
  _Swatch(_cool, Color(0xFFE8EEFF), 232, 238, 255),
  _Swatch(_amber, Color(0xFFFFB45A), 255, 180, 90),
  _Swatch(_blue, Color(0xFF8EB4FF), 142, 180, 255),
];

String _warm(AppLocalizations l10n) => l10n.lampPresetWarmWhite;
String _cool(AppLocalizations l10n) => l10n.lampPresetCoolWhite;
String _amber(AppLocalizations l10n) => l10n.lampPresetAmber;
String _blue(AppLocalizations l10n) => l10n.lampPresetCalmBlue;

/// Quick board sheet is a modal sheet.
///
/// Extends `ConsumerStatefulWidget`. Public operations include `QuickBoardSheet`,
/// `createState`. The paired state is created by `createState` and disposed with
/// the element.
class QuickBoardSheet extends ConsumerStatefulWidget {
  /// Creates a `QuickBoardSheet`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const QuickBoardSheet({super.key});

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<QuickBoardSheet> createState() => _QuickBoardSheetState();
}

class _QuickBoardSheetState extends ConsumerState<QuickBoardSheet> {
  double? _bright;
  bool _dragging = false;
  bool? _lampOverride;
  QuickLedGuide? _guideOverride;
  bool _busy = false;

  bool _canCommand(BoardSessionState session) {
    if (session.transport == BoardTransport.wifi &&
        (session.wifiBaseUrl?.trim().isNotEmpty ?? false)) {
      return true;
    }
    return session.transport == BoardTransport.ble || session.bleGattConnected;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        userFacingErrorSummary(context.l10n, e),
        errorStyle: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(boardSessionNotifierProvider);
    final plane =
        ref.read(boardSessionNotifierProvider.notifier).transportPlane;
    final status = session.snapshot?.status;
    final can = _canCommand(session);
    final lampOn = _lampOverride ?? (status?.lightState == true);
    final remoteBright = (status?.brightness ?? 40).toDouble().clamp(0, 100);
    final bright = _dragging ? (_bright ?? remoteBright) : remoteBright;
    final remoteGuide = quickLedGuideFromLevel(status?.ledGuidanceLevel);
    if (_guideOverride != null && _guideOverride == remoteGuide) {
      _guideOverride = null;
    }
    final guide = _guideOverride ?? remoteGuide;
    final link = pillLinkFor(plane);
    final live = link == PillLink.wifi || link == PillLink.ble;
    final r = status?.lightR ?? 255;
    final g = status?.lightG ?? 196;
    final b = status?.lightB ?? 138;

    final linkLabel = switch (link) {
      PillLink.wifi => l10n.pillLinkWifi,
      PillLink.ble => l10n.pillLinkBle,
      PillLink.connecting => l10n.pillLinkConnecting,
      PillLink.offline => l10n.pillLinkOffline,
    };

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: GlassSurface(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.quickBoardTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.quickLampTitle),
              value: lampOn,
              onChanged: !can || _busy
                  ? null
                  : (on) {
                      AppHaptics.light();
                      setState(() => _lampOverride = on);
                      _run(() => ref
                          .read(boardSessionNotifierProvider.notifier)
                          .postBoardLightCommand(
                            lampState: on,
                            r: r,
                            g: g,
                            b: b,
                          ));
                    },
            ),
            Text(l10n.quickLampColor,
                style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final swatch in _swatches)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: _ColorDot(
                      color: swatch.color,
                      tooltip: swatch.label(l10n),
                      selected: (r - swatch.r).abs() < 12 &&
                          (g - swatch.g).abs() < 12 &&
                          (b - swatch.b).abs() < 12,
                      onTap: !can || _busy
                          ? null
                          : () {
                              AppHaptics.selection();
                              setState(() => _lampOverride = true);
                              _run(() => ref
                                  .read(boardSessionNotifierProvider.notifier)
                                  .postBoardLightCommand(
                                    lampState: true,
                                    r: swatch.r,
                                    g: swatch.g,
                                    b: swatch.b,
                                  ));
                            },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              l10n.quickBrightness,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    min: 0,
                    max: 100,
                    divisions: 20,
                    value: bright.toDouble(),
                    label: bright.round().toString(),
                    onChanged: !can || _busy
                        ? null
                        : (v) => setState(() {
                              _dragging = true;
                              _bright = v;
                            }),
                    onChangeEnd: !can || _busy
                        ? null
                        : (v) {
                            AppHaptics.selection();
                            setState(() => _dragging = false);
                            _run(() => ref
                                .read(boardSessionNotifierProvider.notifier)
                                .postBoardBrightness(v.round()));
                          },
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${bright.round()}',
                    textAlign: TextAlign.end,
                    style: AppType.tabular(
                      Theme.of(context).textTheme.titleMedium ??
                          const TextStyle(),
                    ),
                  ),
                ),
              ],
            ),
            Text(l10n.quickGuidance,
                style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            _GuideSegments(
              selected: guide,
              enabled: can && !_busy,
              labels: [
                l10n.guideOff,
                l10n.guideErrors,
                l10n.guideLegal,
                l10n.guideFull,
              ],
              onChanged: (next) {
                AppHaptics.selection();
                final previous = _guideOverride;
                setState(() => _guideOverride = next);
                _run(() async {
                  try {
                    await ref
                        .read(boardSessionNotifierProvider.notifier)
                        .setBoardLedGuidance(quickLedGuideToLevel(next));
                  } catch (e) {
                    if (mounted) setState(() => _guideOverride = previous);
                    rethrow;
                  }
                });
              },
            ),
            const SizedBox(height: 16),
            Text(
              live ? '${l10n.quickLinkLive} · $linkLabel' : linkLabel,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () {
                      AppHaptics.light();
                      final nav = Navigator.of(context, rootNavigator: true);
                      final host = nav.overlay?.context;
                      nav.pop();
                      if (host == null) return;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!host.mounted) return;
                        pushBoardDiscoveryRoute(host);
                      });
                    },
              icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
              label: Text(l10n.quickPairSwitchBoard),
            ),
            const SizedBox(height: 8),
            if (session.staWifiReady)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.quickWifiStatus(
                        session.bleStaSsid!.trim(),
                        session.bleStaIp!.trim(),
                      ),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () {
                            AppHaptics.light();
                            final nav = Navigator.of(context, rootNavigator: true);
                            final host = nav.overlay?.context;
                            nav.pop();
                            if (host == null) return;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!host.mounted) return;
                              showBoardWifiProvisionSheet(host);
                            });
                          },
                    child: Text(l10n.quickWifiChange),
                  ),
                ],
              )
            else
              FilledButton(
                onPressed: _busy
                    ? null
                    : () {
                        AppHaptics.medium();
                        final openWifi = live;
                        final nav = Navigator.of(context, rootNavigator: true);
                        final host = nav.overlay?.context;
                        nav.pop();
                        if (host == null) return;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!host.mounted) return;
                          if (openWifi) {
                            showBoardWifiProvisionSheet(host);
                          } else {
                            pushBoardDiscoveryRoute(host);
                          }
                        });
                      },
                child: Text(live ? l10n.quickSetupWifi : l10n.quickConnect),
              ),
            if (!can)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l10n.lampNeedsConnection,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String tooltip;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final checkOnLight =
        ThemeData.estimateBrightnessForColor(color) == Brightness.light;
    return Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : AppPalette.hairline(Theme.of(context).brightness),
                  width: selected ? 3 : 1,
                ),
              ),
            ),
            if (selected)
              Icon(
                Icons.check_rounded,
                size: 20,
                color: checkOnLight ? Colors.black87 : Colors.white,
              ),
          ],
        ),
      ),
    );
  }
}

class _GuideSegments extends StatelessWidget {
  const _GuideSegments({
    required this.selected,
    required this.enabled,
    required this.labels,
    required this.onChanged,
  });

  final QuickLedGuide selected;
  final bool enabled;
  final List<String> labels;
  final ValueChanged<QuickLedGuide> onChanged;

  @override
  Widget build(BuildContext context) {
    const values = QuickLedGuide.values;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 4),
              child: _Seg(
                label: labels[i],
                selected: values[i] == selected,
                enabled: enabled,
                color: scheme,
                onTap: () => onChanged(values[i]),
              ),
            ),
          ),
      ],
    );
  }
}

class _Seg extends StatelessWidget {
  const _Seg({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final ColorScheme color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? color.primary.withValues(alpha: 0.18)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppPalette.hairline(color.brightness)),
      ),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: selected ? color.onSurface : color.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  height: 1.15,
                ),
          ),
        ),
      ),
    );
  }
}
