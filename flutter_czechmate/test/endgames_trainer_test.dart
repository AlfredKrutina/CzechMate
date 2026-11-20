import 'package:chess/chess.dart' as ch;
import 'package:flutter_test/flutter_test.dart';
import 'package:czechmate/features/endgame/endgame_catalog.dart';
import 'package:czechmate/features/endgame/endgame_signals.dart';
import 'package:czechmate/features/endgame/endgame_trainer_session.dart';

void main() {
  test('catalog covers mates, pawns, rooks and minor pieces', () {
    expect(EndgameCatalog.positions, hasLength(10));
    expect(EndgameCatalog.byTheme(EndgameTheme.basicMate).map((e) => e.id), [
      'mate_queen',
      'mate_rook',
      'mate_two_bishops',
    ]);
    expect(EndgameCatalog.byTheme(EndgameTheme.pawn).map((e) => e.id), [
      'pawn_opposition',
      'pawn_square',
      'pawn_key_squares',
    ]);
    expect(EndgameCatalog.byTheme(EndgameTheme.rook).map((e) => e.id), [
      'rook_lucena',
      'rook_philidor',
    ]);
    expect(EndgameCatalog.byTheme(EndgameTheme.minor).map((e) => e.id), [
      'minor_bishop_knight',
      'minor_bad_bishop',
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
}
