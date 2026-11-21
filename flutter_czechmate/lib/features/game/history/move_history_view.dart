import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/context_l10n.dart';
import '../../../core/models/game_snapshot.dart';
import '../../analysis/move_eval_notifier.dart';
import '../../connection/board_session_notifier.dart';
import '../../share/share_from_snapshot.dart';
import '../state/game_ui_notifier.dart';
import '../widgets/launcher_copy.dart';

/// Move history view.
///
/// Extends `ConsumerWidget`. Public operations include `MoveHistoryView`, `build`.
/// Flutter rebuilds it when the configuration or a watched provider changes.
class MoveHistoryView extends ConsumerWidget {
  /// Creates a `MoveHistoryView`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const MoveHistoryView({super.key});

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context], [ref]. Returns `Widget`. Watched providers rebuild this
  /// object when they change.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ui = ref.watch(gameUiNotifierProvider);
    final session = ref.watch(boardSessionNotifierProvider);
    final snap = session.snapshot;
    final raw = snap?.history.moves;
    final moves =
        raw == null ? <GameHistoryMove>[] : List<GameHistoryMove>.of(raw);
    final notifier = ref.read(gameUiNotifierProvider.notifier);
    final finished = snap?.status.isGameFinished == true;
    final share = finished && snap != null
        ? Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => openShareStudio(
                  context,
                  snap,
                  evals: ref.read(moveEvalNotifierProvider).entries,
                ),
                icon: const Icon(Icons.ios_share_rounded),
                label: Text(
                  LauncherCopy.of(context).shareResult,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          )
        : null;
    if (moves.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(l10n.moveHistoryEmpty),
            ),
          ),
          if (share != null) share,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Card(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: moves.length + 1,
          itemBuilder: (context, listIndex) {
            if (listIndex == 0) {
              return ListTile(
                dense: true,
                leading: Icon(
                  Icons.radio_button_checked,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(l10n.moveHistoryCurrentPosition),
                selected: !ui.sandboxMode && ui.historyReviewMoveIndex == null,
                enabled: !ui.sandboxMode,
                onTap: ui.sandboxMode
                    ? null
                    : () => notifier.setHistoryReviewIndex(null, snap),
              );
            }
            final chronologicalIndex = moves.length - listIndex;
            final m = moves[chronologicalIndex];
            final label = m.san ?? '${m.from ?? '?'}→${m.to ?? '?'}';
            final moveNo = chronologicalIndex + 1;
            return ListTile(
              dense: true,
              enabled: !ui.sandboxMode,
              selected: !ui.sandboxMode &&
                  ui.historyReviewMoveIndex == chronologicalIndex,
              title: Text('$moveNo. $label'),
              subtitle: m.piece != null
                  ? Text(l10n.moveHistoryPieceSubtitle(m.piece!))
                  : null,
              onTap: ui.sandboxMode
                  ? null
                  : () => notifier.setHistoryReviewIndex(
                        chronologicalIndex,
                        snap,
                      ),
            );
          },
        ),
          ),
        ),
        if (share != null) share,
      ],
    );
  }
}
