import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/context_l10n.dart';
import '../../core/models/game_status_models.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_surface.dart';
import '../../l10n/app_localizations.dart';
import '../connection/board_session_notifier.dart';
import 'pill_link.dart';
import 'quick_board_sheet.dart';

/// Piece letter from firmware `piece_to_char`, or a short English name.
String? localizedPieceName(AppLocalizations l10n, String? raw) {
  final token = raw?.trim();
  if (token == null || token.isEmpty) return null;
  switch (token.toLowerCase()) {
    case 'p':
    case 'pawn':
      return l10n.piecePawn;
    case 'n':
    case 'knight':
      return l10n.pieceKnight;
    case 'b':
    case 'bishop':
      return l10n.pieceBishop;
    case 'r':
    case 'rook':
      return l10n.pieceRook;
    case 'q':
    case 'queen':
      return l10n.pieceQueen;
    case 'k':
    case 'king':
      return l10n.pieceKing;
    default:
      return token;
  }
}

String? _square(String? raw) {
  final t = raw?.trim();
  if (t == null || t.isEmpty) return null;
  return t.toUpperCase();
}

/// Instruction for `error_recovery`. Piece text only when [ErrorStateJson.piece]
/// arrived; otherwise the squares, then a generic line.
String recoveryInstruction(AppLocalizations l10n, ErrorStateJson? error) {
  final piece = localizedPieceName(l10n, error?.piece);
  final invalid = _square(error?.invalidPos);
  final original = _square(error?.originalPos);
  if (piece != null) {
    return l10n.pillErrorPiece(piece, invalid ?? '—', original ?? '—');
  }
  if (invalid != null || original != null) {
    return l10n.pillErrorSquares(invalid ?? '—', original ?? '—');
  }
  return l10n.pillErrorGeneric;
}

/// Floating connection pill. One tap opens the quick board sheet.
class DynamicStatusPill extends ConsumerStatefulWidget {
  const DynamicStatusPill({super.key});

  @override
  ConsumerState<DynamicStatusPill> createState() => _DynamicStatusPillState();
}

class _DynamicStatusPillState extends ConsumerState<DynamicStatusPill>
    with TickerProviderStateMixin {
  late final AnimationController _tone = AnimationController(
    vsync: this,
    value: 0,
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool? _recovery;
  bool? _connecting;

  @override
  void dispose() {
    _tone.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _scheduleMotion({required bool recovery, required bool connecting}) {
    if (_recovery == recovery && _connecting == connecting) return;
    _recovery = recovery;
    _connecting = connecting;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppMotion.springTo(
        _tone,
        target: recovery ? 1 : 0,
        reduced: AppMotion.reduced(context),
      );
      final pulse = connecting && !recovery && !AppMotion.reduced(context);
      if (pulse) {
        if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
      } else {
        _pulse.stop();
        _pulse.value = 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(boardSessionNotifierProvider);
    final plane =
        ref.read(boardSessionNotifierProvider.notifier).transportPlane;
    final link = pillLinkFor(plane);
    final status = session.snapshot?.status;
    final recovery = status?.boardRuntime == BoardRuntimeState.errorRecovery;
    final lampOn = status?.lightState == true;
    final connecting = link == PillLink.connecting;

    _scheduleMotion(recovery: recovery, connecting: connecting);

    final (icon, color, label) = switch (link) {
      PillLink.wifi => (Icons.wifi_rounded, AppPalette.wifi, l10n.pillLinkWifi),
      PillLink.ble => (
          Icons.bluetooth_rounded,
          AppPalette.ble,
          l10n.pillLinkBle
        ),
      PillLink.connecting => (
          Icons.wifi_find_rounded,
          AppPalette.connecting,
          l10n.pillLinkConnecting
        ),
      PillLink.offline => (
          Icons.wifi_off_rounded,
          AppPalette.offline,
          l10n.pillLinkOffline
        ),
    };

    final scheme = Theme.of(context).colorScheme;
    final maxWidth = MediaQuery.sizeOf(context).width - 24;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: AnimatedBuilder(
          animation: Listenable.merge([_tone, _pulse]),
          builder: (context, _) {
            final tone = _tone.value;
            final tint = Color.lerp(
              scheme.brightness == Brightness.dark
                  ? AppPalette.elevated.withValues(alpha: 0.72)
                  : Colors.white.withValues(alpha: 0.78),
              AppPalette.recovery.withValues(alpha: 0.88),
              tone,
            );
            final iconColor = Color.lerp(color, Colors.white, tone)!;
            final textColor = Color.lerp(scheme.onSurface, Colors.white, tone)!;
            return PressablePill(
              onTap: () {
                AppHaptics.light();
                showQuickBoardSheet(context);
              },
              child: AnimatedSize(
                duration: AppMotion.resolve(context, AppMotion.stateChange),
                curve: AppMotion.standardCurve,
                alignment: Alignment.topCenter,
                child: GlassSurface(
                  tint: tint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Opacity(
                        opacity: connecting ? 0.45 + (_pulse.value * 0.55) : 1,
                        child: Icon(icon, size: 16, color: iconColor),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                    color: textColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            if (lampOn)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: const BoxDecoration(
                                        color: AppPalette.lamp,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        l10n.pillLampOn,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: Color.lerp(
                                                AppPalette.lamp,
                                                Colors.white,
                                                tone * 0.35,
                                              ),
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (recovery)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  recoveryInstruction(l10n, status?.errorState),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(color: textColor),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class PressablePill extends StatefulWidget {
  const PressablePill({super.key, required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  State<PressablePill> createState() => _PressablePillState();
}

class _PressablePillState extends State<PressablePill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: AppMotion.resolve(context, AppMotion.microInteraction),
          curve: AppMotion.standardCurve,
          child: widget.child,
        ),
      ),
    );
  }
}
