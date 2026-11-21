import 'package:chess/chess.dart' as ch;

/// Mate, draw and promotion read from two FENs. Promotion ignores piece color
/// swaps the Hall sensors cannot see; it only counts pawn conversion.
class EndgameSignals {
  /// Creates a `EndgameSignals`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [mate],
  /// [promotion], [draw].
  const EndgameSignals({
    required this.mate,
    required this.promotion,
    required this.draw,
  });

  /// The mate.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool mate;
  /// The promotion.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool promotion;
  /// The draw.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool draw;

  /// Evaluates.
  ///
  /// Takes [startFen], [fen], [playerWhite]. Returns `EndgameSignals`.
  static EndgameSignals evaluate({
    required String startFen,
    required String fen,
    required bool playerWhite,
  }) {
    final chess = ch.Chess();
    final loaded = chess.load(fen);
    final mate = loaded && chess.in_checkmate;
    // `in_draw` also treats halfmove >= 100 and a queen-less king pair as a
    // draw. A board snapshot often still carries the previous game's clock,
    // so K+Q vs K was reported drawn. Threefold needs a move list this load
    // does not have.
    final stalemate = loaded && !mate && chess.in_stalemate;
    final insufficient =
        loaded && !mate && !stalemate && _insufficient(fen);
    final fifty = loaded && !mate && !stalemate && _earnedFifty(startFen, fen);
    return EndgameSignals(
      mate: mate,
      promotion: _promoted(startFen, fen, playerWhite),
      draw: stalemate || insufficient || fifty,
    );
  }
}

/// Standard starting placement. A firmware `new_game` publishes this even
/// while an endgame drill is in progress.
const _standardPlacement = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR';

/// Board FEN to keep, or null when it is a different game (standard start,
/// or a rollback). Same placement keeps [localFen] so a stale halfmove clock
/// is not copied in. One legal ply returns the clock from that move.
String? endgameContinuationFen({
  required String startFen,
  required String localFen,
  required String boardFen,
}) {
  final boardCore = _core(boardFen);
  final localCore = _core(localFen);
  if (boardCore.isEmpty || localCore.isEmpty) return null;
  final boardPlace = _place(boardFen);
  if (boardPlace == _standardPlacement && _place(startFen) != _standardPlacement) {
    return null;
  }
  if (boardCore == localCore) return localFen;
  final chess = ch.Chess();
  if (!chess.load(localFen)) return null;
  final verbose = chess.moves({'verbose': true});
  for (final raw in verbose) {
    if (raw is! Map) continue;
    final from = raw['from']?.toString();
    final to = raw['to']?.toString();
    if (from == null || to == null || from.isEmpty || to.isEmpty) continue;
    final flags = raw['flags']?.toString() ?? '';
    final next = ch.Chess();
    if (!next.load(localFen)) return null;
    final moved = next.move({
      'from': from,
      'to': to,
      if (flags.contains('p')) 'promotion': 'q',
    });
    if (moved != true) continue;
    if (_core(next.fen) == boardCore) return next.fen;
  }
  return null;
}

String _place(String fen) => fen.trim().split(RegExp(r'\s+')).first;

String _core(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '';
  if (parts.length < 2) return parts.first;
  return '${parts[0]} ${parts[1]}';
}

int _half(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length < 5) return 0;
  return int.tryParse(parts[4]) ?? 0;
}

bool _hasQueen(String fen) {
  final place = _place(fen);
  return place.contains('Q') || place.contains('q');
}

bool _insufficient(String fen) {
  if (_hasQueen(fen) || _place(fen).contains(RegExp('[RPrp]'))) return false;
  final chess = ch.Chess();
  if (!chess.load(fen)) return false;
  return chess.insufficient_material;
}

/// Fifty-move only after the exercise itself has played the quiet moves.
/// A queen ending that inherits a clock of 100+ from the live board is not
/// a draw.
bool _earnedFifty(String startFen, String fen) {
  if (_place(startFen) == _place(fen)) return false;
  final startHalf = _half(startFen);
  final half = _half(fen);
  if (half < 100) return false;
  if (_hasQueen(fen) && startHalf < 100) return false;
  return true;
}

bool _promoted(String startFen, String fen, bool playerWhite) {
  final start = _Material.parse(startFen);
  final now = _Material.parse(fen);
  if (playerWhite) {
    return now.whitePawns < start.whitePawns &&
        now.whitePromoted > start.whitePromoted;
  }
  return now.blackPawns < start.blackPawns &&
      now.blackPromoted > start.blackPromoted;
}

class _Material {
  const _Material({
    required this.whitePawns,
    required this.blackPawns,
    required this.whitePromoted,
    required this.blackPromoted,
  });

  final int whitePawns;
  final int blackPawns;
  final int whitePromoted;
  final int blackPromoted;

  static _Material parse(String fen) {
    final place = fen.trim().split(RegExp(r'\s+')).first;
    var whitePawns = 0;
    var blackPawns = 0;
    var whitePromoted = 0;
    var blackPromoted = 0;
    for (final glyph in place.split('')) {
      switch (glyph) {
        case 'P':
          whitePawns++;
        case 'p':
          blackPawns++;
        case 'N':
        case 'B':
        case 'R':
        case 'Q':
          whitePromoted++;
        case 'n':
        case 'b':
        case 'r':
        case 'q':
          blackPromoted++;
      }
    }
    return _Material(
      whitePawns: whitePawns,
      blackPawns: blackPawns,
      whitePromoted: whitePromoted,
      blackPromoted: blackPromoted,
    );
  }
}
