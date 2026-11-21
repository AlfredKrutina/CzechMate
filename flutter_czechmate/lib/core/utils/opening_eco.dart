/// Offline opening title looked up from a few FEN prefixes.
///
/// Mirrors the iOS `OpeningECO` helper. The constructor is private; call
/// [OpeningEco.titleForFen].
class OpeningEco {
  OpeningEco._();

  /// English opening title for [fen], or null when no pattern matches.
  ///
  /// Only the piece-placement field is inspected. The string is lowercased
  /// first, so white and black pieces are not distinguished. A standard
  /// `1. e4` position therefore matches the Englund pattern. Empty input and
  /// unrecognized placements return null. Does not throw.
  static String? titleForFen(String fen) {
    final t = fen.trim().toLowerCase();
    final parts = t.split(RegExp(r'\s+'));
    if (parts.isEmpty) return null;
    final board = parts.first;

    if (board == 'rnbqkbnr/pppppppp/8/8/8/8/pppppppp/rnbqkbnr') {
      return 'Starting position';
    }
    if (board.startsWith('rnbqkbnr/pppppppp/8/8/4p3/8/pppp1ppp/rnbqkbnr')) {
      return 'Englund Defence (unusual)';
    }
    if (board.startsWith('rnbqkbnr/pppppppp/8/8/3p4/8/ppp2ppp/rnbqkbnr')) {
      return 'Scandinavian Defence';
    }
    if (board.startsWith('rnbqkbnr/pppp1ppp/8/4p3/4p3/8/pppp1ppp/rnbqkbnr')) {
      return 'Open game';
    }
    return null;
  }
}
