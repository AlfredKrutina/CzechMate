import 'package:chess/chess.dart' as ch;

import 'opening_catalog_repository.dart';

/// Plays an opening line on a logical board, including the opponent's replies.
class OpeningVirtualLine {
  OpeningVirtualLine(this.line) {
    chess = ch.Chess();
    final ok = chess.load(line.startFen);
    if (ok != true) {
      chess.load(
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      );
    }
  }

  final OpeningLine line;
  late final ch.Chess chess;
  int ply = 0;
  String feedback = 'none';

  bool get complete => feedback == 'complete';

  String? get expectedUci {
    if (ply < 0 || ply >= line.lineUci.length) return null;
    if (!line.playerPlyIndices.contains(ply)) return null;
    return line.lineUci[ply].trim().toLowerCase();
  }

  /// Applies [from]/[to] when it is the student's turn.
  ///
  /// A wrong but legal move is rejected and the position is restored.
  /// Opponent plies that follow a correct move are played immediately.
  void play(String from, String to) {
    if (complete) return;
    final expected = expectedUci;
    if (expected == null || expected.length < 4) return;
    final promo = expected.length >= 5 ? expected[4] : 'q';
    final played = '${from.trim().toLowerCase()}${to.trim().toLowerCase()}';
    final before = chess.fen;
    final moved = chess.move({
      'from': from,
      'to': to,
      'promotion': promo,
    });
    if (moved != true) {
      feedback = 'illegal';
      return;
    }
    final full = played.length == 4 ? '$played$promo' : played;
    final matches = expected == played || expected == full || expected.startsWith(played);
    if (!matches) {
      chess.load(before);
      feedback = 'wrong';
      return;
    }
    ply++;
    _playReplies();
    feedback = ply >= line.lineUci.length ? 'complete' : 'none';
  }

  void _playReplies() {
    while (ply < line.lineUci.length && !line.playerPlyIndices.contains(ply)) {
      final uci = line.lineUci[ply].trim().toLowerCase();
      if (uci.length < 4) break;
      final promo = uci.length >= 5 ? uci[4] : null;
      final moved = chess.move({
        'from': uci.substring(0, 2),
        'to': uci.substring(2, 4),
        if (promo != null) 'promotion': promo,
      });
      if (moved != true) break;
      ply++;
    }
  }
}
