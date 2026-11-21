import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/glass_surface.dart';
import '../../../core/widgets/pressable_scale.dart';
import 'launcher_copy.dart';

/// Four one-tap actions for an active game. The last button opens the menu.
class FocusGameDock extends StatelessWidget {
  /// Creates a `FocusGameDock`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [onHint],
  /// [onUndo], [onClockOrRotate], [showTabletopClock], [onResign], and 4 more
  /// arguments.
  const FocusGameDock({
    super.key,
    required this.onHint,
    required this.onUndo,
    required this.onClockOrRotate,
    this.showTabletopClock = true,
    this.onResign,
    this.onOfferDraw,
    this.onPause,
    this.onNewGame,
    this.onCoach,
    this.hintBusy = false,
  });

  /// The on hint.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback`.
  final VoidCallback onHint;
  /// The on undo.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback`.
  final VoidCallback onUndo;
  /// The on clock or rotate.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback`.
  final VoidCallback onClockOrRotate;

  /// Clock opens tabletop mode. When false, the same slot rotates the board.
  final bool showTabletopClock;
  /// The on resign.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onResign;
  /// The on offer draw.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onOfferDraw;
  /// The on pause.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onPause;
  /// The on new game.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onNewGame;
  /// The on coach.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onCoach;

  /// True while the engine is searching. The hint button shows a spinner.
  final bool hintBusy;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    final copy = LauncherCopy.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: GlassSurface(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          borderRadius: const BorderRadius.all(Radius.circular(28)),
          child: Row(
            children: [
              _DockButton(
                icon: Icons.lightbulb_outline_rounded,
                label: copy.hint,
                busy: hintBusy,
                onPressed: hintBusy ? () {} : onHint,
              ),
              _DockButton(
                icon: Icons.undo_rounded,
                label: copy.undo,
                onPressed: onUndo,
              ),
              _DockButton(
                icon: showTabletopClock
                    ? Icons.timer_outlined
                    : Icons.screen_rotation_rounded,
                label: showTabletopClock ? copy.clock : copy.rotate,
                semanticsLabel: copy.clockOrRotate,
                onPressed: onClockOrRotate,
              ),
              _DockButton(
                key: const Key('focus-dock-menu'),
                icon: Icons.more_horiz_rounded,
                label: copy.more,
                semanticsLabel: copy.more,
                onPressed: () => _openMenu(context, copy),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMenu(BuildContext context, LauncherCopy copy) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _action(
              sheetContext,
              icon: Icons.flag_outlined,
              label: copy.resign,
              onPressed: onResign,
              destructive: true,
            ),
            _action(
              sheetContext,
              icon: Icons.handshake_outlined,
              label: copy.draw,
              onPressed: onOfferDraw,
            ),
            _action(
              sheetContext,
              icon: Icons.pause_rounded,
              label: copy.pause,
              onPressed: onPause,
            ),
            _action(
              sheetContext,
              icon: Icons.restart_alt_rounded,
              label: copy.newGame,
              onPressed: onNewGame,
            ),
            _action(
              sheetContext,
              icon: Icons.auto_awesome_outlined,
              label: copy.coach,
              onPressed: onCoach,
            ),
            const SizedBox(height: 8),
          ],
          ),
        );
      },
    );
  }

  Widget _action(
    BuildContext sheetContext, {
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool destructive = false,
  }) {
    final cs = Theme.of(sheetContext).colorScheme;
    final color = destructive ? cs.error : null;
    return ListTile(
      enabled: onPressed != null,
      leading: Icon(icon, color: color),
      title: Text(label, style: color == null ? null : TextStyle(color: color)),
      onTap: onPressed == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              Navigator.of(sheetContext).pop();
              onPressed();
            },
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.semanticsLabel,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final String? semanticsLabel;
  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Expanded(
      child: PressableScale(
        child: Semantics(
          button: true,
          label: semanticsLabel ?? label,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: busy
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      onPressed();
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    busy
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: cs.primary,
                            ),
                          )
                        : Icon(icon, color: cs.onSurface),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
