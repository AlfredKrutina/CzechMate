import '../../core/models/game_snapshot.dart';

/// Play surface the coach should assume. Labels match the product copy.
enum AiCoachMode {
  oneVsOne,
  stockfish,
  opening,
  endgame,
}

/// Position and engine facts inserted into the system prompt.
class AiCoachLiveContext {
  const AiCoachLiveContext({
    this.fen,
    this.pgn,
    this.lastMove,
    this.evaluation,
    this.bestLine,
    this.mode = AiCoachMode.oneVsOne,
  });

  final String? fen;
  final String? pgn;
  final String? lastMove;

  /// White-perspective eval, already formatted (for example `+0.32`).
  final String? evaluation;

  /// Engine principal variation, when one is already known.
  final String? bestLine;
  final AiCoachMode mode;
}

/// Optional engine snapshot pushed by analysis or the game screen.
class AiCoachEngineHint {
  const AiCoachEngineHint({
    this.evaluation,
    this.bestLine,
    this.lastMove,
  });

  final String? evaluation;
  final String? bestLine;
  final String? lastMove;
}

class AiCoachQuickChip {
  const AiCoachQuickChip({
    required this.id,
    required this.cs,
    required this.en,
  });

  final String id;
  final String cs;
  final String en;

  String label(String languageCode) => languageCode == 'cs' ? cs : en;
}

const List<AiCoachQuickChip> aiCoachQuickChips = [
  AiCoachQuickChip(
    id: 'explain-last',
    cs: 'Vysvětli můj poslední tah',
    en: 'Explain my last move',
  ),
  AiCoachQuickChip(
    id: 'plan',
    cs: 'Jaký mám teď strategický plán?',
    en: 'What is my strategic plan now?',
  ),
  AiCoachQuickChip(
    id: 'hint',
    cs: 'Dej mi jen slovní nápovědu bez prozrazení tahu',
    en: 'Give me only a verbal hint without revealing the move',
  ),
  AiCoachQuickChip(
    id: 'mistake',
    cs: 'Kde jsem v téhle partii udělal největší chybu?',
    en: 'Where did I make the biggest mistake in this game?',
  ),
];

String aiCoachModeLabel(AiCoachMode mode) => switch (mode) {
      AiCoachMode.oneVsOne => '1v1',
      AiCoachMode.stockfish => 'Stockfish',
      AiCoachMode.opening => 'Zahájení',
      AiCoachMode.endgame => 'Koncovka',
    };

AiCoachMode resolveAiCoachMode({
  AiCoachMode? override,
  bool openingActive = false,
  bool endgameActive = false,
  String? sessionKind,
}) {
  if (override != null) return override;
  final kind = (sessionKind ?? '').toLowerCase();
  if (endgameActive ||
      kind.contains('endgame') ||
      kind.contains('koncov')) {
    return AiCoachMode.endgame;
  }
  if (openingActive ||
      kind.contains('opening') ||
      kind.contains('zahaj')) {
    return AiCoachMode.opening;
  }
  if (kind.contains('stockfish') || kind.contains('engine')) {
    return AiCoachMode.stockfish;
  }
  return AiCoachMode.oneVsOne;
}

String? formatCoachEval(double? pawns) {
  if (pawns == null) return null;
  final digits = pawns.toStringAsFixed(2);
  if (pawns > 0) return '+$digits';
  return digits;
}

String formatCoachPgn(List<GameHistoryMove> moves) {
  final line = StringBuffer();
  for (var i = 0; i < moves.length; i++) {
    if (i.isEven) line.write('${i ~/ 2 + 1}. ');
    final move = moves[i];
    final san = move.san?.trim();
    if (san != null && san.isNotEmpty) {
      line.write('$san ');
    } else if (move.from != null && move.to != null) {
      line.write('${move.from}${move.to} ');
    }
  }
  return line.toString().trim();
}

AiCoachLiveContext assembleAiCoachLiveContext({
  String? fen,
  List<GameHistoryMove> moves = const [],
  double? evalWhitePawns,
  String? evaluation,
  String? bestLine,
  String? lastMove,
  bool openingActive = false,
  bool endgameActive = false,
  String? sessionKind,
  AiCoachMode? modeOverride,
}) {
  final trimmedFen = fen?.trim();
  final pgn = formatCoachPgn(moves);
  final last = moves.isEmpty ? null : moves.last;
  final san = last?.san?.trim();
  final inferredLast = _nonEmpty(lastMove) ??
      ((san != null && san.isNotEmpty)
          ? san
          : (last?.from != null && last?.to != null
              ? '${last!.from}${last.to}'
              : null));
  return AiCoachLiveContext(
    fen: (trimmedFen == null || trimmedFen.isEmpty) ? null : trimmedFen,
    pgn: pgn.isEmpty ? null : pgn,
    lastMove: inferredLast,
    evaluation: _nonEmpty(evaluation) ?? formatCoachEval(evalWhitePawns),
    bestLine: _nonEmpty(bestLine),
    mode: resolveAiCoachMode(
      override: modeOverride,
      openingActive: openingActive,
      endgameActive: endgameActive,
      sessionKind: sessionKind,
    ),
  );
}

String buildAiCoachSystemPrompt({
  required int level,
  required AiCoachLiveContext context,
}) {
  final buf = StringBuffer()
    ..writeln(_levelPrompt(level))
    ..writeln(
      'This is a continuing chat session: keep answers consistent with earlier turns. '
      'If a board position (FEN) appears in your instructions and differs from an older message, '
      'always treat the latest FEN as the current position.',
    )
    ..writeln('Reply in the same language as the user.')
    ..writeln(
      'If the user asks for a verbal hint, do not name the move or the destination square.',
    )
    ..writeln('Mode: ${aiCoachModeLabel(context.mode)}');
  final fen = _nonEmpty(context.fen);
  if (fen != null) buf.writeln('FEN: $fen');
  final pgn = _nonEmpty(context.pgn);
  if (pgn != null) buf.writeln('PGN: $pgn');
  final last = _nonEmpty(context.lastMove);
  if (last != null) buf.writeln('Last move: $last');
  final eval = _nonEmpty(context.evaluation);
  if (eval != null) buf.writeln('Stockfish evaluation: $eval');
  final line = _nonEmpty(context.bestLine);
  if (line != null) buf.writeln('Best line: $line');
  return buf.toString().trimRight();
}

String _levelPrompt(int level) => switch (level) {
      1 =>
        'You are a friendly chess coach for absolute beginners. Explain simply, avoid jargon.',
      3 =>
        'You are a chess coach for experienced players. Focus on strategy, structure, and planning.',
      4 =>
        'You are a chess coach at IM/GM level. Analyze deeply, mention concrete lines and tempo.',
      _ =>
        'You are a chess coach for intermediate players. Explain tactical ideas briefly and clearly.',
    };

String? _nonEmpty(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  return text;
}
