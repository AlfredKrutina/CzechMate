import 'package:flutter/widgets.dart';

import '../../core/analysis/move_evaluation.dart';
import '../../core/models/game_end_report_model.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/utils/fen_from_board.dart';
import '../../l10n/app_localizations.dart';
import '../game/widgets/launcher_copy.dart';
import 'game_share_metrics.dart';
import 'share_studio_sheet.dart';

/// Opens Share Studio for a finished game. Missing engine evals stay
/// unclassified instead of looking like blunders.
Future<void> openShareStudio(
  BuildContext context,
  GameSnapshot snap, {
  List<MoveEvalHistoryEntry> evals = const [],
}) {
  final l10n = AppLocalizations.of(context)!;
  final copy = LauncherCopy.of(context);
  final model = GameEndReportModel.fromSnapshot(snap);
  final result = switch (model.result) {
    GameResultState.whiteWon => l10n.resultWhiteWins,
    GameResultState.blackWon => l10n.resultBlackWins,
    GameResultState.draw => l10n.resultDraw,
    GameResultState.unknown => model.reason,
  };
  return ShareStudioSheet.open(
    context,
    metrics: shareMetricsFromSnapshot(snap, evals: evals),
    game: ShareGameSummary(
      whiteName: copy.white,
      blackName: copy.black,
      result: result,
      eco: '—',
      openingName: model.reason.trim().isEmpty ? '—' : model.reason.trim(),
      timeControl: shareTimeControlLabel(snap),
      length: Duration(seconds: model.durationSec),
      finalFen: shareFinalFen(snap),
    ),
  );
}

GameShareMetrics shareMetricsFromSnapshot(
  GameSnapshot snap, {
  List<MoveEvalHistoryEntry> evals = const [],
}) {
  final byIndex = <int, MoveEvalHistoryEntry>{
    for (final entry in evals) entry.moveIndex1Based: entry,
  };
  final samples = <ShareMoveSample>[];
  final moves = snap.history.moves;
  for (var i = 0; i < moves.length; i++) {
    final move = moves[i];
    final san = move.san?.trim();
    final before = byIndex[i]?.evalWhitePawns;
    final after = byIndex[i + 1]?.evalWhitePawns;
    samples.add(
      ShareMoveSample(
        san: (san != null && san.isNotEmpty)
            ? san
            : '${move.from ?? '?'}→${move.to ?? '?'}',
        whiteMoved: i.isEven,
        evalBeforeWhiteCp: before == null ? null : before * 100,
        evalAfterWhiteCp: after == null ? null : after * 100,
      ),
    );
  }
  return GameShareMetrics.fromMoves(samples);
}

String shareFinalFen(GameSnapshot snap) {
  final real = snap.status.fen?.trim();
  if (real != null && real.isNotEmpty) return real;
  return fenFromSnapshot(snap);
}

String shareTimeControlLabel(GameSnapshot snap) {
  final timer = snap.clock;
  if (timer == null || !timer.isTimeControlEnabled) return '—';
  final minutes = timer.config.initialTimeMs ~/ 60000;
  final increment = timer.config.incrementMs ~/ 1000;
  if (minutes <= 0 && increment <= 0) return '—';
  return '$minutes+$increment';
}
