import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_navigation.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/game_status_models.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_surface.dart';
import '../../l10n/app_localizations.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../connection/connection_orchestrator.dart';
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

bool _blankRecoverySquare(String? raw) {
  final t = raw?.trim().toLowerCase();
  if (t == null || t.isEmpty) return true;
  return t == 'invalid_pos' || t == 'invalid' || t == 'none' || t == '-' || t == '—';
}

/// Instruction for `error_recovery`. Same or empty squares ask to align pieces
/// on the marked fields instead of "return the piece from X to X".
String recoveryInstruction(AppLocalizations l10n, ErrorStateJson? error) {
  final invalidRaw = error?.invalidPos;
  final originalRaw = error?.originalPos;
  final invalidBlank = _blankRecoverySquare(invalidRaw);
  final originalBlank = _blankRecoverySquare(originalRaw);
  final same = !invalidBlank &&
      !originalBlank &&
      invalidRaw!.trim().toLowerCase() == originalRaw!.trim().toLowerCase();
  if ((invalidBlank && originalBlank) || same) {
    return l10n.pillErrorAlignPieces;
  }
  final piece = localizedPieceName(l10n, error?.piece);
  final invalid = _square(invalidRaw);
  final original = _square(originalRaw);
  if (piece != null) {
    return l10n.pillErrorPiece(piece, invalid ?? '—', original ?? '—');
  }
  if (invalid != null || original != null) {
    return l10n.pillErrorSquares(invalid ?? '—', original ?? '—');
  }
  return l10n.pillErrorAlignPieces;
}

/// Compact glass control in the top-right corner of [AppShell].
///
/// Disconnected or searching: Bluetooth icon and "Connect" (pulses while
/// searching) and opens board discovery. Connected over BLE or Wi-Fi: lamp
/// icon plus a channel dot and opens the quick board sheet.
class DynamicStatusPill extends ConsumerStatefulWidget {
  /// Creates a `DynamicStatusPill`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const DynamicStatusPill({super.key});

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<DynamicStatusPill> createState() => _DynamicStatusPillState();
}

class _DynamicStatusPillState extends ConsumerState<DynamicStatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  bool _linked(BoardSessionState session, PillLink link) {
    if (session.transport == BoardTransport.mock) return true;
    if (session.bleGattConnected) return true;
    if (link == PillLink.wifi || link == PillLink.ble) return true;
    return session.transport == BoardTransport.wifi &&
        (session.webSocketActive ||
            session.pollingActive ||
            session.wifiChannelActive);
  }

  bool _wifiChannel(TransportPlane plane, BoardSessionState session) {
    if (plane == TransportPlane.wifiData) return true;
    if (session.bleGattConnected &&
        plane != TransportPlane.wifiData) {
      return false;
    }
    return session.transport == BoardTransport.wifi && session.wifiChannelActive;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(boardSessionNotifierProvider);
    final plane =
        ref.read(boardSessionNotifierProvider.notifier).transportPlane;
    final link = pillLinkFor(plane);
    final linked = _linked(session, link);
    final searching = !linked && (session.busy || link == PillLink.connecting);
    final wifi = linked && _wifiChannel(plane, session);
    final pulseOn = searching && !AppMotion.reduced(context);
    if (pulseOn != _pulse.isAnimating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (pulseOn) {
          if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
        } else {
          _pulse.stop();
          _pulse.value = 1;
        }
      });
    }

    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        return PressablePill(
          onTap: () {
            AppHaptics.light();
            if (linked) {
              showQuickBoardSheet(context);
            } else {
              pushBoardDiscoveryRoute(context);
            }
          },
          onLongPress: () {
            AppHaptics.medium();
            pushBoardDiscoveryRoute(context);
          },
          child: GlassSurface(
            borderRadius: const BorderRadius.all(Radius.circular(22)),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: linked
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.lightbulb_rounded,
                        size: 18,
                        color: AppPalette.lamp,
                      ),
                      if (session.transport != BoardTransport.mock) ...[
                        const SizedBox(width: 6),
                        Icon(
                          wifi ? Icons.wifi_rounded : Icons.bluetooth_rounded,
                          size: 14,
                          color: wifi ? AppPalette.wifi : AppPalette.ble,
                        ),
                      ],
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Opacity(
                        opacity: searching ? 0.45 + (_pulse.value * 0.55) : 1,
                        child: Icon(
                          Icons.bluetooth_rounded,
                          size: 18,
                          color: searching
                              ? AppPalette.connecting
                              : scheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        l10n.quickConnect,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// Pressable pill.
///
/// Extends `StatefulWidget`. Public operations include `PressablePill`,
/// `createState`. The paired state is created by `createState` and disposed with
/// the element.
class PressablePill extends StatefulWidget {
  /// Creates a `PressablePill`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [child],
  /// [onTap].
  const PressablePill({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
  });

  /// The child.
  ///
  /// Final field. The value is fixed after initialization. Type `Widget`.
  final Widget child;
  /// The on tap.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback`.
  final VoidCallback onTap;
  /// Optional long press callback.
  final VoidCallback? onLongPress;

  /// Creates the mutable state paired with this widget.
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
        onLongPress: widget.onLongPress,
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
