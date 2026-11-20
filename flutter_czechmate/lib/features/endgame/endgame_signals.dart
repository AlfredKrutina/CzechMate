import 'package:chess/chess.dart' as ch;

/// Mate, draw and promotion read from two FENs. Promotion ignores piece color
/// swaps the Hall sensors cannot see; it only counts pawn conversion.
class EndgameSignals {
  const EndgameSignals({
    required this.mate,
    required this.promotion,
    required this.draw,
  });

  final bool mate;
  final bool promotion;
  final bool draw;

  static EndgameSignals evaluate({
    required String startFen,
    required String fen,
    required bool playerWhite,
  }) {
    final chess = ch.Chess();
    final loaded = chess.load(fen);
    final mate = loaded && chess.in_checkmate;
    final draw = loaded && !mate && (chess.in_draw || chess.in_stalemate);
    return EndgameSignals(
      mate: mate,
      promotion: _promoted(startFen, fen, playerWhite),
      draw: draw,
    );
  }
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
