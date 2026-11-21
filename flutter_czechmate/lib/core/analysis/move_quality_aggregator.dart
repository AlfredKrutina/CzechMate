import 'move_evaluation.dart';

/// Averages over one window of classified plies.
///
/// Mirrors iOS `MoveQualitySummary`. Empty windows keep null averages.
class MoveQualityWindowStats {
  /// [count] is the number of plies in the window, including plies with no
  /// centipawn loss. Averages are null when they cannot be computed.
  const MoveQualityWindowStats({
    required this.count,
    this.averageQualityPercent,
    this.averageCpLoss,
  });

  /// Plies included in this window.
  final int count;

  /// Mean of [MoveQualityAggregator.qualityPercent], or null when [count] is 0.
  final double? averageQualityPercent;

  /// Mean centipawn loss over plies that have [MoveEvalHistoryEntry.lossPawns].
  ///
  /// Null when the window is empty or every loss is null. Plies without a
  /// loss are omitted from this average but still counted in [count].
  final double? averageCpLoss;
}

/// Last-3, last-10, and full-game windows for one player.
class PlayerMoveQualityTriplet {
  /// All three windows are required. Empty play yields zero-count stats.
  const PlayerMoveQualityTriplet({
    required this.last3,
    required this.last10,
    required this.fullGame,
  });

  /// The player's three most recent classified plies, or fewer.
  final MoveQualityWindowStats last3;

  /// The player's ten most recent classified plies, or fewer.
  final MoveQualityWindowStats last10;

  /// Every classified ply for this player.
  final MoveQualityWindowStats fullGame;
}

/// White and black quality windows for one game.
class MoveQualityBoardSummary {
  /// Both sides are always present, even when one side has no moves.
  const MoveQualityBoardSummary({required this.white, required this.black});

  /// Windows built from odd 1-based ply indexes.
  final PlayerMoveQualityTriplet white;

  /// Windows built from even 1-based ply indexes.
  final PlayerMoveQualityTriplet black;
}

/// Splits a move-eval history into per-player quality windows.
class MoveQualityAggregator {
  /// True when [moveIndex1Based] is odd (White's 1st, 3rd, … ply).
  ///
  /// Zero and negative indexes are treated as Black. The value is not
  /// checked against the history length.
  static bool isWhiteMove(int moveIndex1Based) => moveIndex1Based % 2 == 1;

  /// Fixed quality score for [grade], from 100 (best) down to 12 (blunder).
  ///
  /// [MoveGrade.error] maps to 45. The scale is not a centipawn conversion.
  static double qualityPercent(MoveGrade grade) {
    switch (grade) {
      case MoveGrade.best:
        return 100;
      case MoveGrade.good:
        return 88;
      case MoveGrade.inaccuracy:
        return 62;
      case MoveGrade.mistake:
        return 35;
      case MoveGrade.blunder:
        return 12;
      case MoveGrade.error:
        return 45;
    }
  }

  /// Mean quality and mean centipawn loss for [entries].
  ///
  /// An empty list returns count 0 and null averages. Centipawn loss uses
  /// `lossPawns * 100` and skips null losses. Does not sort or copy the list
  /// beyond the mapped averages. Synchronous.
  static MoveQualityWindowStats windowStats(List<MoveEvalHistoryEntry> entries) {
    if (entries.isEmpty) {
      return const MoveQualityWindowStats(count: 0, averageQualityPercent: null, averageCpLoss: null);
    }
    final percents = entries.map((e) => qualityPercent(e.grade)).toList();
    final avgP = percents.reduce((a, b) => a + b) / percents.length;
    final cps = entries.where((e) => e.lossPawns != null).map((e) => e.lossPawns! * 100).toList();
    final avgCp = cps.isEmpty ? null : cps.reduce((a, b) => a + b) / cps.length;
    return MoveQualityWindowStats(count: entries.length, averageQualityPercent: avgP, averageCpLoss: avgCp);
  }

  static List<T> _suffix<T>(List<T> list, int n) {
    if (list.length <= n) return list;
    return list.sublist(list.length - n);
  }

  /// Per-side last-3, last-10, and full-game windows.
  ///
  /// Copies [history] and sorts by [MoveEvalHistoryEntry.moveIndex1Based]
  /// ascending before splitting. Last-N windows are the suffix of each
  /// player's own plies, not the last N plies of the game. Does not throw.
  static MoveQualityBoardSummary boardSummary(List<MoveEvalHistoryEntry> history) {
    final sorted = [...history]..sort((a, b) => a.moveIndex1Based.compareTo(b.moveIndex1Based));
    final whiteAll = sorted.where((e) => isWhiteMove(e.moveIndex1Based)).toList();
    final blackAll = sorted.where((e) => !isWhiteMove(e.moveIndex1Based)).toList();

    return MoveQualityBoardSummary(
      white: PlayerMoveQualityTriplet(
        last3: windowStats(_suffix(whiteAll, 3)),
        last10: windowStats(_suffix(whiteAll, 10)),
        fullGame: windowStats(whiteAll),
      ),
      black: PlayerMoveQualityTriplet(
        last3: windowStats(_suffix(blackAll, 3)),
        last10: windowStats(_suffix(blackAll, 10)),
        fullGame: windowStats(blackAll),
      ),
    );
  }
}
