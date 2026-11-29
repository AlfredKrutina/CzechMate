import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/context_l10n.dart';
import '../../connection/board_session_notifier.dart';
import '../../connection/board_session_state.dart';
import '../../../app_providers.dart';

/// Firmware timer triple stored as `p:noTimeLimit` or `c:<minutes>:<increment>`.
///
/// A missing value is blitz 5+0 (firmware type 6), the same default as a new game.
({int type, int? minutes, int? increment}) firmwareTimeFromSaved(String? raw) {
  if (raw == null || raw.isEmpty) {
    return (type: 6, minutes: null, increment: null);
  }
  if (raw == 'p:noTimeLimit') {
    return (type: 0, minutes: null, increment: null);
  }
  if (raw.startsWith('c:')) {
    final parts = raw.split(':');
    final minutes = parts.length > 1 ? int.tryParse(parts[1]) : null;
    final increment = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
    if (minutes != null) {
      return (type: 14, minutes: minutes, increment: increment);
    }
  }
  return (type: 6, minutes: null, increment: null);
}

/// Starts another game with the last time control. Returns false when no board
/// transport is up; command failures propagate to the caller.
Future<bool> startSameTimeRematch(WidgetRef ref) async {
  final session = ref.read(boardSessionNotifierProvider);
  if (session.transport == BoardTransport.none) return false;
  final time = firmwareTimeFromSaved(
    ref.read(prefsRepositoryProvider).lastNewGameTimeControl,
  );
  await ref.read(boardSessionNotifierProvider.notifier).startNewGameWithTimeControl(
        type: time.type,
        customMinutes: time.minutes,
        customIncrement: time.increment,
      );
  return true;
}

/// Fixed-height rematch control. The label is localized; the key is stable.
class SameTimeRematchButton extends StatelessWidget {
  const SameTimeRematchButton({
    super.key,
    required this.onPressed,
    this.expand = true,
  });

  final VoidCallback? onPressed;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final button = Tooltip(
      message: l10n.gameRematchSameTime,
      child: FilledButton.tonalIcon(
        key: const Key('game-rematch'),
        onPressed: onPressed,
        icon: const Icon(Icons.replay_rounded),
        label: Text(
          l10n.gameRematch,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    if (!expand) return button;
    return SizedBox(height: 40, width: double.infinity, child: button);
  }
}
