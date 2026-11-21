import 'package:flutter/widgets.dart';

import '../../core/analysis/move_evaluation.dart';
import '../../core/models/game_end_report_model.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/utils/fen_from_board.dart';
import '../../l10n/app_localizations.dart';
import '../game/widgets/launcher_copy.dart';
import 'game_share_metrics.dart';
import 'share_opening.dart';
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
  final czech = Localizations.localeOf(context).languageCode == 'cs';
  final model = GameEndReportModel.fromSnapshot(snap);
  final result = switch (model.result) {
    GameResultState.whiteWon => l10n.resultWhiteWins,
    GameResultState.blackWon => l10n.resultBlackWins,
    GameResultState.draw => l10n.resultDraw,
    GameResultState.unknown => localizeEndReason(l10n, model.reason),
  };
  final opening = detectOpeningFromSans(shareSanMoves(snap));
  final last = snap.history.moves.isEmpty ? null : snap.history.moves.last;
  return ShareStudioSheet.open(
    context,
    metrics: shareMetricsFromSnapshot(snap, evals: evals),
    game: ShareGameSummary(
      whiteName: copy.white,
      blackName: copy.black,
      result: result,
      eco: opening?.eco ?? '—',
      openingName: opening?.name(czech: czech) ?? l10n.shareStudioOpeningUnknown,
      timeControl: shareTimeControlLabel(snap),
      length: Duration(seconds: model.durationSec),
      finalFen: shareFinalFen(snap),
      dateLabel: shareDateLabel(snap.timestamp),
      pgnDate: sharePgnDate(snap.timestamp),
      reasonLabel: localizeEndReason(l10n, model.reason),
      resultCode: shareResultCode(snap),
      sans: shareSanMoves(snap),
      whiteClock: shareClockLabel(snap.clock?.whiteTimeMs),
      blackClock: shareClockLabel(snap.clock?.blackTimeMs),
      whiteCaptured: shareCapturedGlyphs(
        snap.captured.whiteCaptured,
        whitePieces: false,
      ),
      blackCaptured: shareCapturedGlyphs(
        snap.captured.blackCaptured,
        whitePieces: true,
      ),
      lastFrom: last?.from,
      lastTo: last?.to,
    ),
  );
}

/// ECO and opening title for an export header. Empty when nothing was played.
String shareOpeningLine(
  GameSnapshot snap, {
  required bool czech,
  required String unknown,
}) {
  final opening = detectOpeningFromSans(shareSanMoves(snap));
  if (opening == null) {
    return snap.history.moves.isEmpty ? '' : unknown;
  }
  return '${opening.eco}  ${opening.name(czech: czech)}';
}

/// Shares metrics from snapshot.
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

/// SAN when the firmware stored it, otherwise UCI `e2e4`.
List<String> shareSanMoves(GameSnapshot snap) {
  final out = <String>[];
  for (final move in snap.history.moves) {
    final san = move.san?.trim();
    if (san != null && san.isNotEmpty) {
      out.add(san);
      continue;
    }
    final from = move.from?.trim();
    final to = move.to?.trim();
    if (from != null && from.isNotEmpty && to != null && to.isNotEmpty) {
      out.add('$from$to');
    }
  }
  return out;
}

/// Shares final FEN.
String shareFinalFen(GameSnapshot snap) {
  final real = snap.status.fen?.trim();
  if (real != null && real.isNotEmpty) return real;
  return fenFromSnapshot(snap);
}

/// Shares time control label.
String shareTimeControlLabel(GameSnapshot snap) {
  final timer = snap.clock;
  if (timer == null || !timer.isTimeControlEnabled) return '—';
  final minutes = timer.config.initialTimeMs ~/ 60000;
  final increment = timer.config.incrementMs ~/ 1000;
  if (minutes <= 0 && increment <= 0) return '—';
  return '$minutes+$increment';
}

/// `m:ss` for a remaining clock, or empty when the clock is absent.
String shareClockLabel(int? ms) {
  if (ms == null || ms <= 0) return '';
  final total = ms ~/ 1000;
  final minutes = total ~/ 60;
  final seconds = (total % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// Unicode captured pieces, queens first.
///
/// [whitePieces] picks the white glyph set. White's capture list holds the
/// black pieces that left the board.
String shareCapturedGlyphs(List<String> pieces, {required bool whitePieces}) {
  const order = {'q': 0, 'r': 1, 'b': 2, 'n': 3, 'p': 4};
  final sorted = [...pieces]..sort((a, b) {
      final left = order[a.toLowerCase()] ?? 9;
      final right = order[b.toLowerCase()] ?? 9;
      return left.compareTo(right);
    });
  return sorted.map((piece) => _glyph(piece, whitePieces: whitePieces)).join();
}

String _glyph(String piece, {required bool whitePieces}) {
  switch (piece.toLowerCase()) {
    case 'q':
      return whitePieces ? '♕' : '♛';
    case 'r':
      return whitePieces ? '♖' : '♜';
    case 'b':
      return whitePieces ? '♗' : '♝';
    case 'n':
      return whitePieces ? '♘' : '♞';
    case 'p':
      return whitePieces ? '♙' : '♟';
    default:
      return '';
  }
}

/// Local calendar date, or empty when [timestamp] is not an epoch.
String shareDateLabel(int timestamp) {
  final date = _epoch(timestamp);
  if (date == null) return '';
  final local = date.toLocal();
  return '${local.day}. ${local.month}. ${local.year}';
}

/// PGN `YYYY.MM.DD`, or empty when [timestamp] is not an epoch.
String sharePgnDate(int timestamp) {
  final date = _epoch(timestamp)?.toUtc();
  if (date == null) return '';
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y.$m.$d';
}

DateTime? _epoch(int timestamp) {
  if (timestamp > 100000000000) {
    return DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true);
  }
  if (timestamp > 1000000000) {
    return DateTime.fromMillisecondsSinceEpoch(timestamp * 1000, isUtc: true);
  }
  return null;
}

/// PGN result tag.
String shareResultCode(GameSnapshot snap) {
  final end = snap.status.gameEnd;
  if (end?.ended == true) {
    final winner = end!.winner?.toLowerCase();
    if (winner == 'white') return '1-0';
    if (winner == 'black') return '0-1';
    return '1/2-1/2';
  }
  if (snap.status.gameState.toLowerCase() == 'finished') {
    if (snap.status.checkmate == true) {
      return snap.status.currentPlayer.toLowerCase().contains('white')
          ? '0-1'
          : '1-0';
    }
    return '1/2-1/2';
  }
  return '*';
}

/// Czech or English end reason. Unknown firmware text is kept as-is.
String localizeEndReason(AppLocalizations l10n, String reason) {
  switch (reason.trim().toLowerCase()) {
    case 'unknown result':
      return l10n.endReasonUnknown;
    case 'game over':
      return l10n.endReasonGameOver;
    case 'checkmate':
    case 'mate':
    case 'check mate':
      return l10n.endReasonCheckmate;
    case 'stalemate':
    case 'stale mate':
      return l10n.endReasonStalemate;
    case 'resignation':
    case 'resign':
    case 'forfeit':
      return l10n.endReasonResignation;
    case 'finished':
      return l10n.endReasonFinished;
    case 'timeout':
    case 'time':
    case 'out of time':
    case 'time forfeit':
    case 'flag':
      return l10n.endReasonTimeout;
    case 'agreement':
    case 'draw agreement':
    case 'mutual agreement':
      return l10n.endReasonAgreement;
    case 'repetition':
    case 'threefold':
    case 'threefold repetition':
      return l10n.endReasonRepetition;
    case 'fifty-move':
    case 'fifty move':
    case '50-move':
    case '50 move':
      return l10n.endReasonFiftyMove;
    case 'insufficient':
    case 'insufficient material':
      return l10n.endReasonInsufficient;
    default:
      final raw = reason.trim();
      return raw.isEmpty ? l10n.endReasonUnknown : raw;
  }
}
