import 'package:chess/chess.dart' as ch;
import 'package:flutter_test/flutter_test.dart';
import 'package:czechmate/features/endgame/endgame_catalog.dart';
import 'package:czechmate/features/endgame/endgame_signals.dart';
import 'package:czechmate/features/endgame/endgame_trainer_session.dart';

void main() {
  test('catalog covers mates, pawns, rooks and minor pieces', () {
    expect(EndgameCatalog.positions, hasLength(19));
    expect(EndgameCatalog.all, EndgameCatalog.positions);
    expect(EndgameCatalog.nextId('mate_queen'), 'mate_rook');
    expect(
      EndgameCatalog.nextId(EndgameCatalog.positions.last.id),
      EndgameCatalog.positions.first.id,
    );
    expect(EndgameCatalog.nextId('missing'), isNull);
    expect(EndgameCatalog.byTheme(EndgameTheme.basicMate).map((e) => e.id), [
      'mate_queen',
      'mate_rook',
      'mate_two_bishops',
      'mate_bishops_corner',
      'queen_vs_rook_pawn',
    ]);
    expect(EndgameCatalog.byTheme(EndgameTheme.pawn).map((e) => e.id), [
      'pawn_opposition',
      'pawn_square',
      'pawn_key_squares',
      'pawn_two_vs_one',
    ]);
    expect(EndgameCatalog.byTheme(EndgameTheme.rook).map((e) => e.id), [
      'rook_lucena',
      'rook_philidor',
      'rook_lucena_bridge',
      'rook_philidor_sixth',
      'rook_distant_passer',
    ]);
    expect(EndgameCatalog.byTheme(EndgameTheme.minor).map((e) => e.id), [
      'minor_bishop_knight',
      'minor_bad_bishop',
      'minor_good_knight',
      'minor_opposite_bishops',
      'minor_same_bishops',
    ]);

    for (final position in EndgameCatalog.positions) {
      final chess = ch.Chess();
      expect(chess.load(position.startFen), isTrue, reason: position.id);
      expect(position.keySquares, isNotEmpty);
      expect(position.keySquares.length, lessThanOrEqualTo(8));
      expect(position.stockfishElo, inInclusiveRange(400, 2800));
      expect(position.cardCs, isNotEmpty);
      expect(position.cardEn, isNotEmpty);
    }

    expect(EndgameCatalog.byId('rook_philidor')!.playerColor, EndgameColor.black);
    expect(EndgameCatalog.byId('rook_philidor')!.goal, EndgameGoal.draw);
    expect(EndgameCatalog.byId('mate_queen')!.goal, EndgameGoal.win);
  });

  test('new_game_fen stays in setup until occupancy matches', () {
    final session = EndgameTrainerSession(EndgameCatalog.byId('mate_queen')!);
    session.begin();
    expect(session.phase, EndgamePhase.setupRequired);
    expect(session.commands.single['cmd'], 'new_game_fen');
    expect(session.commands.single['fen'], session.position.startFen);

    session.onSetupDiff(missing: const ['e8'], extra: const ['d8']);
    expect(session.phase, EndgamePhase.setupRequired);
    expect(session.revealKeySquares(), isNull);
    expect(session.phase, EndgamePhase.setupRequired);

    session.beginSharpPlay();
    expect(session.phase, EndgamePhase.setupRequired);
  });

  test('empty setupDiff enters strategy, then sharp play', () {
    final session = EndgameTrainerSession(EndgameCatalog.byId('pawn_opposition')!);
    session.begin();

    // Hall sensors cannot tell color or queen from king. Empty occupancy is enough.
    session.onSetupDiff(missing: const [], extra: const []);
    expect(session.phase, EndgamePhase.strategy);

    final zone = session.revealKeySquares();
    expect(zone, isNotNull);
    expect(zone!['cmd'], 'tutorial_step');
    expect(zone['zone'], session.position.keySquares);
    expect(zone['message_key'], 'e.op.zone');
    expect(session.phase, EndgamePhase.strategy);

    session.beginSharpPlay();
    expect(session.phase, EndgamePhase.playing);

    final hint = session.playingHint(from: 'e5', to: 'd6');
    expect(hint!['cmd'], 'tutorial_step');
    expect(hint['from'], 'e5');
    expect(hint['to'], 'd6');
    expect(hint['message_key'], 'e.op.hint');

    expect(
      session.applyOutcome(mate: false, promotion: false, draw: true),
      isFalse,
    );
    expect(session.phase, EndgamePhase.playing);
    expect(
      session.applyOutcome(mate: false, promotion: true, draw: false),
      isTrue,
    );
    expect(session.phase, EndgamePhase.finished);
  });

  test('draw goal finishes only on a draw', () {
    final session = EndgameTrainerSession(EndgameCatalog.byId('rook_philidor')!);
    session.begin();
    session.onSetupDiff(missing: const [], extra: const []);
    session.beginSharpPlay();
    expect(
      session.applyOutcome(mate: true, promotion: false, draw: false),
      isFalse,
    );
    expect(
      session.applyOutcome(mate: false, promotion: false, draw: true),
      isTrue,
    );
    expect(session.phase, EndgamePhase.finished);
  });

  test('promotion signal counts a new queen, not a color swap', () {
    const start = '8/4P3/4K3/8/8/8/4k3/8 w - - 0 1';
    const promoted = '4Q3/8/4K3/8/8/8/4k3/8 w - - 0 1';
    final signals = EndgameSignals.evaluate(
      startFen: start,
      fen: promoted,
      playerWhite: true,
    );
    expect(signals.promotion, isTrue);
    expect(signals.mate, isFalse);
  });

  test('queen versus king is not a draw when the board clock is stale', () {
    const start = '4k3/8/8/8/8/8/8/3QK3 w - - 0 1';
    const stale = '4k3/8/8/8/8/8/8/3QK3 w - - 120 40';
    final signals = EndgameSignals.evaluate(
      startFen: start,
      fen: stale,
      playerWhite: true,
    );
    expect(signals.mate, isFalse);
    expect(signals.draw, isFalse);
    expect(signals.promotion, isFalse);

    const mate = 'k7/1Q6/1K6/8/8/8/8/8 b - - 0 1';
    final mateSignals = EndgameSignals.evaluate(
      startFen: start,
      fen: mate,
      playerWhite: true,
    );
    expect(mateSignals.mate, isTrue);
    expect(mateSignals.draw, isFalse);

    const stalemate = '7k/5Q2/6K1/8/8/8/8/8 b - - 0 1';
    final staleMate = EndgameSignals.evaluate(
      startFen: start,
      fen: stalemate,
      playerWhite: true,
    );
    expect(staleMate.mate, isFalse);
    expect(staleMate.draw, isTrue);

    const kings = '4k3/8/8/8/8/8/8/4K3 w - - 0 1';
    final bare = EndgameSignals.evaluate(
      startFen: start,
      fen: kings,
      playerWhite: true,
    );
    expect(bare.draw, isTrue);

    final session = EndgameTrainerSession(EndgameCatalog.byId('mate_queen')!);
    session.begin();
    session.onSetupDiff(missing: const [], extra: const []);
    session.beginSharpPlay();
    expect(
      session.applyOutcome(
        mate: signals.mate,
        promotion: signals.promotion,
        draw: signals.draw,
      ),
      isFalse,
    );
    expect(session.phase, EndgamePhase.playing);
    expect(
      session.commands.where((command) => command['cmd'] == 'new_game_fen'),
      hasLength(1),
    );
  });

  test('a standard new game is not the next endgame ply', () {
    const start = '4k3/8/8/8/8/8/8/3QK3 w - - 0 1';
    const after = '4k3/8/8/8/Q7/8/8/4K3 b - - 1 1';
    const standard =
        'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    expect(
      endgameContinuationFen(
        startFen: start,
        localFen: after,
        boardFen: standard,
      ),
      isNull,
    );
    final continued = endgameContinuationFen(
      startFen: start,
      localFen: start,
      boardFen: after,
    );
    expect(continued, isNotNull);
    expect(continued!.split(' ').first, after.split(' ').first);

    final samePieces = endgameContinuationFen(
      startFen: start,
      localFen: after,
      boardFen: '4k3/8/8/8/Q7/8/8/4K3 b - - 80 9',
    );
    expect(samePieces, after);
  });

  test('every catalog position is a legal unfinished start', () {
    const files = 'abcdefgh';
    final squares = <String>{
      for (final file in files.split(''))
        for (var rank = 1; rank <= 8; rank++) '$file$rank',
    };

    for (final p in EndgameCatalog.positions) {
      final chess = ch.Chess();
      expect(chess.load(p.startFen), isTrue, reason: p.id);
      expect(chess.in_checkmate, isFalse, reason: p.id);
      expect(chess.in_stalemate, isFalse, reason: p.id);

      final side = p.startFen.trim().split(RegExp(r'\s+'))[1];
      expect(side, p.playerWhite ? 'w' : 'b', reason: p.id);

      final signals = EndgameSignals.evaluate(
        startFen: p.startFen,
        fen: p.startFen,
        playerWhite: p.playerWhite,
      );
      expect(signals.mate, isFalse, reason: p.id);
      expect(signals.draw, isFalse, reason: p.id);

      for (final square in p.keySquares) {
        expect(squares.contains(square), isTrue, reason: '${p.id} $square');
      }
      expect(p.nameCs.trim(), isNotEmpty, reason: p.id);
      expect(p.nameEn.trim(), isNotEmpty, reason: p.id);
      expect(p.cardCs.trim(), isNotEmpty, reason: p.id);
      expect(p.cardEn.trim(), isNotEmpty, reason: p.id);
    }
  });
}
