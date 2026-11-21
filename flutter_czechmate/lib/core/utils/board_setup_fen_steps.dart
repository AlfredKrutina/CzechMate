/// Piece-by-piece setup order taken from the placement field of a FEN.
///
/// Mirrors iOS `BoardSetupFENSteps`. Squares are emitted rank 8 → 1, left to
/// right. The constructor is private.
class BoardSetupFenSteps {
  BoardSetupFenSteps._();

  /// Standard chess starting position, including side to move and castling.
  static const String standardStartFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  /// Occupied squares in [fen], in reading order.
  ///
  /// Only the first whitespace-delimited field is read. Digits skip empty
  /// squares and `/` starts the next lower rank. [BoardSetupPieceStep.label]
  /// is always empty. The walk does not clamp the file or rank, so a
  /// malformed placement can emit squares outside a1–h8. Does not throw.
  static List<BoardSetupPieceStep> build(String fen) {
    final trimmed = fen.trim();
    final first = trimmed.split(RegExp(r'\s+')).first;
    final out = <BoardSetupPieceStep>[];
    var row = 7;
    var col = 0;
    for (var i = 0; i < first.length; i++) {
      final ch = first[i];
      if (ch == '/') {
        row -= 1;
        col = 0;
        continue;
      }
      final skip = int.tryParse(ch);
      if (skip != null) {
        col += skip;
        continue;
      }
      final file = String.fromCharCode(97 + col);
      final rank = row + 1;
      final sq = '$file$rank';
      out.add(BoardSetupPieceStep(square: sq, pieceChar: ch, label: ''));
      col += 1;
    }
    return out;
  }

  /// Index to `matrix_occupied` (0…63), same as iOS `matrixIndex(forSquare:)`.
  static int? matrixIndexForSquare(String notation) {
    final t = notation.trim().toLowerCase();
    if (t.length < 2) return null;
    final file = t.codeUnitAt(0);
    final rank = int.tryParse(t.substring(1));
    if (rank == null || rank < 1 || rank > 8) return null;
    final c = file - 97;
    final r = rank - 1;
    if (c < 0 || c > 7 || r < 0 || r > 7) return null;
    return r * 8 + c;
  }

  /// `snapshot.board`: row 0 = rank 8 (`FirmwareSquareNotation` on iOS).
  static ({int row, int col})? boardIndices(String notation) {
    final t = notation.trim().toLowerCase();
    if (t.length < 2) return null;
    final file = t.codeUnitAt(0);
    final rank = int.tryParse(t.substring(1));
    if (rank == null || rank < 1 || rank > 8) return null;
    final col = file - 97;
    if (col < 0 || col > 7) return null;
    final row = 8 - rank;
    if (row < 0 || row > 7) return null;
    return (row: row, col: col);
  }

}

/// One occupied square produced by [BoardSetupFenSteps.build].
class BoardSetupPieceStep {
  /// Stores the square name, FEN piece letter, and a display [label].
  const BoardSetupPieceStep({
    required this.square,
    required this.pieceChar,
    required this.label,
  });

  /// Algebraic square, such as `e4`. Not validated.
  final String square;

  /// FEN piece letter. Uppercase is white, lowercase is black.
  final String pieceChar;

  /// Optional display text. [BoardSetupFenSteps.build] always passes `''`.
  final String label;
}
