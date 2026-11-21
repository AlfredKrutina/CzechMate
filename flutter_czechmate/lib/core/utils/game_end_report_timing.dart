import '../models/game_snapshot.dart';

/// One ply on the end-of-game think-time chart.
///
/// Mirrors iOS `EndgameThinkPlyPoint`.
class GameEndThinkPlyPoint {
  /// [plyIndex] is 1-based. [secondsFromPrevious] is null for the first ply
  /// and for deltas that [GameEndReportTiming] rejects as implausible.
  const GameEndThinkPlyPoint({
    required this.plyIndex,
    required this.isWhite,
    this.secondsFromPrevious,
  });

  /// 1-based index into the move list.
  final int plyIndex;

  /// True when this ply was played by White (even zero-based indexes).
  final bool isWhite;

  /// Seconds since the previous move, or null when the clocks cannot be differenced.
  final double? secondsFromPrevious;
}

/// Running sum of plausible think times, in seconds.
class GameEndCumulativePoint {
  /// [plyIndex] matches [GameEndThinkPlyPoint.plyIndex]. [totalSeconds] includes
  /// this ply's delta.
  const GameEndCumulativePoint({required this.plyIndex, required this.totalSeconds});

  /// 1-based ply this point belongs to.
  final int plyIndex;

  /// Sum of sanitized deltas from the start of the game through this ply.
  final double totalSeconds;
}

/// Builds think-time series for the end-of-game report.
class GameEndReportTiming {
  /// Deltas above this many seconds are dropped (clock glitch or reboot).
  ///
  /// The chart then has a gap instead of a vertical spike. One hour.
  static const double maxPlausibleMoveSeconds = 3600;

  static double? _sanitizeMoveDeltaSec(double raw) {
    if (raw.isNaN || raw.isInfinite || raw < 0) return null;
    if (raw > maxPlausibleMoveSeconds) return null;
    return raw;
  }

  /// One point per move, in list order.
  ///
  /// The first ply has a null delta. Later plies use
  /// `(timestampMs difference) / 1000` when both timestamps are non-null and
  /// the newer one is greater or equal. Negative, NaN, infinite, and
  /// above-[maxPlausibleMoveSeconds] deltas become null. White plays even
  /// zero-based indexes. Does not throw.
  static List<GameEndThinkPlyPoint> thinkPlyPoints(List<GameHistoryMove> moves) {
    final out = <GameEndThinkPlyPoint>[];
    for (var i = 0; i < moves.length; i++) {
      final m = moves[i];
      double? prev;
      if (i == 0) {
        prev = null;
      } else {
        final a = moves[i - 1].timestamp;
        final b = m.timestamp;
        if (a != null && b != null && b >= a) {
          prev = _sanitizeMoveDeltaSec((b - a) / 1000.0);
        } else {
          prev = null;
        }
      }
      out.add(GameEndThinkPlyPoint(plyIndex: i + 1, isWhite: i % 2 == 0, secondsFromPrevious: prev));
    }
    return out;
  }

  /// Prefix sums of the non-null deltas in [think].
  ///
  /// Plies with a null [GameEndThinkPlyPoint.secondsFromPrevious] are omitted,
  /// so the result can be shorter than [think]. Order follows [think].
  static List<GameEndCumulativePoint> cumulativePoints(List<GameEndThinkPlyPoint> think) {
    var sum = 0.0;
    final out = <GameEndCumulativePoint>[];
    for (final p in think) {
      final d = p.secondsFromPrevious;
      if (d != null) {
        sum += d;
        out.add(GameEndCumulativePoint(plyIndex: p.plyIndex, totalSeconds: sum));
      }
    }
    return out;
  }
}
