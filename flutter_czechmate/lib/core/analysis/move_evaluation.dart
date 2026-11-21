import '../../l10n/app_localizations.dart';

/// How a played move compares with the engine's choice.
///
/// Mirrors iOS `MoveGrade`. [MoveGrade.error] is reserved for callers that
/// could not classify a move; [MoveEvaluation.classify] never returns it.
enum MoveGrade {
  /// Played move matches the engine move.
  best,

  /// Loss of at most 0.20 pawns from the mover's perspective.
  good,

  /// Loss above 0.20 and at most 0.50 pawns, or no eval was available.
  inaccuracy,

  /// Loss above 0.50 and at most 1.00 pawns.
  mistake,

  /// Loss above 1.00 pawns.
  blunder,

  /// Classification failed. Not produced by [MoveEvaluation.classify].
  error,
}

/// Grade plus a localized sentence for one move.
class MoveEvaluationResult {
  /// [message] is already localized by the caller-supplied catalog.
  const MoveEvaluationResult({required this.grade, required this.message});

  /// Bucket from [MoveGrade].
  final MoveGrade grade;

  /// Sentence shown next to the grade. May include the best-move text.
  final String message;
}

/// One classified ply kept for the quality summary.
class MoveEvalHistoryEntry {
  /// [evalWhitePawns] and [lossPawns] are null when the engine had no score.
  const MoveEvalHistoryEntry({
    required this.moveIndex1Based,
    this.evalWhitePawns,
    required this.grade,
    this.lossPawns,
  });

  /// 1-based ply. Odd indexes are White.
  final int moveIndex1Based;

  /// Position eval after the move, in pawns, from White's side.
  final double? evalWhitePawns;

  /// Grade assigned to this ply.
  final MoveGrade grade;

  /// Pawns the mover lost relative to the previous eval. Never negative when
  /// produced by [MoveEvaluation.classify], because that path clamps at zero.
  final double? lossPawns;
}

/// Stockfish centipawn helpers and the move-grade thresholds.
class MoveEvaluation {
  /// Engine score in pawns from White's point of view.
  ///
  /// Negates [evalRaw] when [fen] contains the substring ` b ` (black to
  /// move, with spaces on both sides). Any other string, including a FEN
  /// that ends in ` b` with no trailing space, is returned unchanged.
  static double evalToWhitePerspective(String fen, double evalRaw) {
    if (fen.contains(' b ')) return -evalRaw;
    return evalRaw;
  }

  /// Lowercased `from` + `to` with surrounding whitespace removed.
  ///
  /// Does not check that the squares are legal, and does not append a
  /// promotion letter. Used only to compare two moves.
  static String normalizeUci(String from, String to) {
    final a = from.trim().toLowerCase();
    final b = to.trim().toLowerCase();
    return '$a$b';
  }

  /// Grades the played move against the engine move.
  ///
  /// An exact UCI match (case-insensitive, trimmed) is [MoveGrade.best].
  /// Missing [evalBeforeWhite] or [evalAfterWhite] is [MoveGrade.inaccuracy].
  /// Otherwise the pawn loss from the mover's side is clamped at zero and
  /// cut at 0.20 / 0.50 / 1.00. [moveIndex1Based] odd means White just moved
  /// only when it is 1, 3, 5, … — the test is `(index - 1)` even. Messages
  /// come from [l10n]. Synchronous and does not throw.
  static MoveEvaluationResult classify({
    required String playedFrom,
    required String playedTo,
    required String bestFrom,
    required String bestTo,
    required double? evalBeforeWhite,
    required double? evalAfterWhite,
    required int moveIndex1Based,
    required String bestMoveFormatted,
    required AppLocalizations l10n,
  }) {
    final played = normalizeUci(playedFrom, playedTo);
    final best = normalizeUci(bestFrom, bestTo);
    if (played == best) {
      return MoveEvaluationResult(
        grade: MoveGrade.best,
        message: l10n.moveEvalExcellentEngine,
      );
    }
    if (evalBeforeWhite == null || evalAfterWhite == null) {
      return MoveEvaluationResult(
        grade: MoveGrade.inaccuracy,
        message: l10n.moveEvalWeakerNoScore(bestMoveFormatted),
      );
    }
    final whiteJustMoved = (moveIndex1Based - 1) % 2 == 0;
    var scoreDrop = whiteJustMoved ? (evalBeforeWhite - evalAfterWhite) : (evalAfterWhite - evalBeforeWhite);
    if (scoreDrop < 0) scoreDrop = 0;
    final cpLost = (scoreDrop * 100).round();
    if (scoreDrop <= 0.20) {
      return MoveEvaluationResult(
        grade: MoveGrade.good,
        message: l10n.moveEvalGoodLoss(cpLost),
      );
    }
    if (scoreDrop <= 0.50) {
      return MoveEvaluationResult(
        grade: MoveGrade.inaccuracy,
        message: l10n.moveEvalInaccuracy(cpLost, bestMoveFormatted),
      );
    }
    if (scoreDrop <= 1.00) {
      return MoveEvaluationResult(
        grade: MoveGrade.mistake,
        message: l10n.moveEvalMistake(cpLost, bestMoveFormatted),
      );
    }
    return MoveEvaluationResult(
      grade: MoveGrade.blunder,
      message: l10n.moveEvalBlunder(cpLost, bestMoveFormatted),
    );
  }
}
