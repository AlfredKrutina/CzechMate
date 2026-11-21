import '../utils/game_end_report_timing.dart';
import 'game_snapshot.dart';

/// Winner shown on the end-of-game report.
enum GameResultState {
  /// `gameEnd.winner` is `white`, case-insensitive.
  whiteWon,

  /// `gameEnd.winner` is `black`, case-insensitive.
  blackWon,

  /// The game ended and the winner is neither `white` nor `black`.
  draw,

  /// No ended [GameEndStatus], including a finished game that only set a reason.
  unknown
}

/// Numbers and labels for the end-of-game report screen.
class GameEndReportModel {
  /// Stores already-computed report fields. Does not recompute them.
  GameEndReportModel({
    required this.result,
    required this.reason,
    required this.durationSec,
    required this.whiteAvgMoveSec,
    required this.blackAvgMoveSec,
    required this.totalMoves,
    required this.capturedValueWhite,
    required this.capturedValueBlack,
  });

  /// Winner bucket. See [GameResultState].
  final GameResultState result;

  /// English reason such as `Checkmate`, `Stalemate`, or the firmware string.
  ///
  /// Not localized. Falls back to `Unknown result`, `Game over`, or `Finished`.
  final String reason;

  /// Seconds from the first move timestamp to the last, rounded.
  ///
  /// Zero when fewer than two moves have usable timestamps. Timestamps are
  /// milliseconds since boot (`esp_timer_get_time() / 1000`).
  final int durationSec;

  /// Mean seconds charged to White between consecutive move timestamps.
  final double whiteAvgMoveSec;

  /// Mean seconds charged to Black between consecutive move timestamps.
  final double blackAvgMoveSec;

  /// `history.moves.length`, including moves that had no timestamp.
  final int totalMoves;

  /// Material White captured, pawn = 1, knight/bishop = 3, rook = 5, queen = 9.
  final int capturedValueWhite;

  /// Material Black captured, same scale as [capturedValueWhite].
  final int capturedValueBlack;

  /// Builds a report from [snap] without mutating it.
  ///
  /// Result comes only from `status.gameEnd` when `ended` is true. A finished
  /// game without that object keeps [GameResultState.unknown] and sets
  /// [reason] from the checkmate or stalemate flags. Think-time averages use
  /// the gap before each move from index 1 onward; odd indexes are added to
  /// White and even indexes to Black. A non-positive duration falls back to
  /// the sum of plausible ply deltas from [GameEndReportTiming]. Kings are
  /// ignored in the capture totals. Synchronous and does not throw.
  static GameEndReportModel fromSnapshot(GameSnapshot snap) {
    GameResultState res = GameResultState.unknown;
    String rsn = 'Unknown result';

    final ge = snap.status.gameEnd;
    if (ge != null && ge.ended) {
      if (ge.winner?.toLowerCase() == 'white') {
        res = GameResultState.whiteWon;
      } else if (ge.winner?.toLowerCase() == 'black') {
        res = GameResultState.blackWon;
      } else {
        res = GameResultState.draw;
      }
      rsn = ge.reason ?? 'Game over';
    } else if (snap.status.gameState.toLowerCase() == 'finished') {
      if (snap.status.checkmate == true) {
        rsn = 'Checkmate';
      } else if (snap.status.stalemate == true) {
        rsn = 'Stalemate';
      } else {
        rsn = 'Finished';
      }
    }

    // Traction timestamps from firmware: esp_timer_get_time()/1000 → milliseconds from boot.
    int tDuration = 0;
    double wAvg = 0.0;
    double bAvg = 0.0;

    final moves = snap.history.moves;
    if (moves.length >= 2) {
      final first = moves.first.timestamp ?? 0;
      final last = moves.last.timestamp ?? 0;
      if (last >= first && first > 0) {
        tDuration = ((last - first) / 1000).round();
      }

      int wTotalMs = 0;
      int wCount = 0;
      int bTotalMs = 0;
      int bCount = 0;

      for (int i = 1; i < moves.length; i++) {
        final t1 = moves[i - 1].timestamp ?? 0;
        final t2 = moves[i].timestamp ?? 0;
        if (t2 >= t1 && t1 > 0) {
          final diffMs = t2 - t1;
          // i=1 → Black's move (response to White i=0)
          if (i % 2 != 0) {
            wTotalMs += diffMs;
            wCount++;
          } else {
            bTotalMs += diffMs;
            bCount++;
          }
        }
      }

      if (wCount > 0) wAvg = wTotalMs / (wCount * 1000.0);
      if (bCount > 0) bAvg = bTotalMs / (bCount * 1000.0);

      if (tDuration <= 0) {
        final think = GameEndReportTiming.thinkPlyPoints(moves);
        var sumSec = 0.0;
        for (final p in think) {
          final d = p.secondsFromPrevious;
          if (d != null) sumSec += d;
        }
        if (sumSec > 0.5) {
          tDuration = sumSec.round();
        }
      }
    }

    // Capture values
    final capW = _calculateCaptureValue(snap.captured.whiteCaptured);
    final capB = _calculateCaptureValue(snap.captured.blackCaptured);

    return GameEndReportModel(
      result: res,
      reason: rsn,
      durationSec: tDuration,
      whiteAvgMoveSec: wAvg,
      blackAvgMoveSec: bAvg,
      totalMoves: moves.length,
      capturedValueWhite: capW,
      capturedValueBlack: capB,
    );
  }

  static int _calculateCaptureValue(List<String> pieces) {
    int v = 0;
    for (final p in pieces) {
      final cp = p.toLowerCase();
      if (cp == 'p') {
        v += 1;
      } else if (cp == 'n' || cp == 'b') {
        v += 3;
      } else if (cp == 'r') {
        v += 5;
      } else if (cp == 'q') {
        v += 9;
      }
    }
    return v;
  }
}
