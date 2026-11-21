import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/fen_from_board.dart';
import '../analysis/move_eval_notifier.dart';
import '../connection/board_session_notifier.dart';
import '../game/state/game_ui_notifier.dart';
import 'ai_coach_prompt.dart';

/// Explicit mode from the surface that opened the coach (1v1, Stockfish, training).
final aiCoachModeOverrideProvider = StateProvider<AiCoachMode?>((ref) => null);

/// Last known Stockfish eval and PV. Empty until analysis or a game publishes one.
final aiCoachEngineHintProvider =
    StateProvider<AiCoachEngineHint?>((ref) => null);

/// Reads ai coach live context.
///
/// Takes [ref]. Returns `AiCoachLiveContext`. Dependencies are read when this body
/// runs and are not subscribed for rebuilds.
AiCoachLiveContext readAiCoachLiveContext(Ref ref) {
  final snap = ref.read(boardSessionNotifierProvider).snapshot;
  final eval = ref.read(moveEvalNotifierProvider);
  final hint = ref.read(aiCoachEngineHintProvider);
  final mode = ref.read(aiCoachModeOverrideProvider);
  final ui = ref.read(gameUiNotifierProvider);
  final lastEntry = eval.entries.isEmpty ? null : eval.entries.last;
  final hintedMove = (ui.hintFrom != null && ui.hintTo != null)
      ? '${ui.hintFrom}-${ui.hintTo}'
      : null;
  return assembleAiCoachLiveContext(
    fen: snap == null ? null : fenFromSnapshot(snap),
    moves: snap?.history.moves ?? const [],
    evalWhitePawns: lastEntry?.evalWhitePawns,
    evaluation: hint?.evaluation,
    bestLine: hint?.bestLine ?? hintedMove,
    lastMove: hint?.lastMove,
    openingActive: snap?.status.openingTraining?.active == true,
    modeOverride: mode,
  );
}
