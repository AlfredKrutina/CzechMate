import 'package:czechmate/core/models/board_timer_state.dart';
import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/models/game_status_models.dart';
import 'package:czechmate/features/board_ui/board_ui_mapper.dart';
import 'package:czechmate/features/board_ui/board_ui_state.dart';
import 'package:czechmate/features/game/board/board_view.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _startFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

void main() {
  test('mapper copies fen, lift, guide, error and setup', () {
    const clock = BoardTimerState(
      whiteTimeMs: 123000,
      blackTimeMs: 456000,
      timerRunning: true,
      isWhiteTurn: true,
      gamePaused: false,
      timeExpired: false,
      config: TimerConfigPart(
        type: 1,
        name: 'blitz',
        description: '',
        initialTimeMs: 180000,
        incrementMs: 0,
        isFast: true,
      ),
      totalMoves: 1,
      avgMoveTimeMs: 0,
    );
    final snapshot = GameSnapshot(
      board: List.generate(8, (_) => List.filled(8, '')),
      timestamp: 1,
      status: const GameStatus(
        gameState: 'playing',
        currentPlayer: 'White',
        moveCount: 1,
        whiteTime: 10,
        blackTime: 20,
        inCheck: false,
        fen: _startFen,
        boardState: 'playing',
        pieceLifted: PieceLifted(
          lifted: true,
          row: 6,
          col: 4,
          piece: 'P',
          notation: 'E2',
        ),
        errorState: ErrorStateJson(
          active: true,
          invalidPos: 'e5',
          originalPos: 'e2',
          errorCount: 3,
          piece: 'p',
        ),
        setupDiff: SetupDiffJson(missing: ['A2'], extra: ['h7']),
        guide: BoardGuideJson(
          kind: 'hint',
          from: 'd2',
          to: 'd4',
          zone: ['c3', 'c4'],
          messageKey: 'hint.develop',
        ),
      ),
      history: const GameMoveHistory(
        moves: [GameHistoryMove(from: 'e2', to: 'e4', piece: 'P')],
      ),
      captured: const CapturedPieces(
        whiteCaptured: ['p'],
        blackCaptured: ['N'],
      ),
      clock: clock,
    );

    final ui = BoardUiMapper.fromSnapshot(
      snapshot,
      flipped: true,
      evaluation: 0.42,
    );

    expect(ui.fen, _startFen);
    expect(ui.boardState, BoardState.playing);
    expect(ui.liftedSquare, 'e2');
    expect(ui.lastMove?.from, 'e2');
    expect(ui.lastMove?.to, 'e4');
    expect(ui.guideOverlay?.kind, 'hint');
    expect(ui.guideOverlay?.from, 'd2');
    expect(ui.guideOverlay?.to, 'd4');
    expect(ui.guideOverlay?.zone, ['c3', 'c4']);
    expect(ui.guideOverlay?.messageKey, 'hint.develop');
    expect(ui.errorOverlay.active, isTrue);
    expect(ui.errorOverlay.invalidPos, 'e5');
    expect(ui.errorOverlay.originalPos, 'e2');
    expect(ui.errorOverlay.piece, 'p');
    expect(ui.errorOverlay.errorCount, 3);
    expect(ui.setupDiff.missing, ['a2']);
    expect(ui.setupDiff.extra, ['h7']);
    expect(ui.flipped, isTrue);
    expect(ui.orientation, BoardOrientation.black);
    expect(ui.evaluation, 0.42);
    expect(ui.whiteTimeMs, 123000);
    expect(ui.blackTimeMs, 456000);
    expect(ui.capturedWhite, ['p']);
    expect(ui.capturedBlack, ['N']);
    expect(ui.promotionSquare, isNull);

    final fromRow = BoardUiMapper.fromStatus(
      const GameStatus(
        gameState: 'playing',
        currentPlayer: 'White',
        moveCount: 0,
        inCheck: false,
        boardState: 'playing',
        pieceLifted: PieceLifted(
          lifted: true,
          row: 6,
          col: 4,
          piece: 'P',
          notation: '',
        ),
      ),
    );
    expect(fromRow.liftedSquare, 'e2');

    final promotion = BoardUiMapper.fromStatus(
      const GameStatus(
        gameState: 'promotion',
        currentPlayer: 'White',
        moveCount: 12,
        inCheck: false,
        fen: '4P3/8/8/8/8/8/8/4k3 b - - 0 1',
        boardState: 'promotion_pending',
      ),
    );
    expect(promotion.boardState, BoardState.promotionPending);
    expect(promotion.promotionSquare, 'e8');
  });

  testWidgets('playing draws the lifted square and the guide', (tester) async {
    String? virtualFrom;
    String? virtualTo;
    await _pump(
      tester,
      const BoardUiState(
        fen: _startFen,
        boardState: BoardState.playing,
        liftedSquare: 'e2',
        lastMove: BoardLastMove(from: 'e2', to: 'e4'),
        guideOverlay: GuideOverlay(
          kind: 'hint',
          from: 'd2',
          to: 'd4',
          zone: ['c3'],
          messageKey: 'hint.develop',
        ),
      ),
      onVirtualMove: (from, to) {
        virtualFrom = from;
        virtualTo = to;
      },
    );

    expect(find.byKey(const ValueKey('highlight-lifted')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlight-guide-from')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlight-guide-to')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlight-guide-zone-c3')), findsOneWidget);
    expect(find.byKey(const ValueKey('promotion-picker')), findsNothing);
    expect(find.byKey(const ValueKey('error-arrow')), findsNothing);
    expect(find.byKey(const ValueKey('setup-overlay')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('board-square-e2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('board-square-e4')));
    await tester.pump();
    expect(virtualFrom, 'e2');
    expect(virtualTo, 'e4');
  });

  testWidgets('error recovery pulses, points back and names the piece',
      (tester) async {
    await _pump(
      tester,
      const BoardUiState(
        fen: _startFen,
        boardState: BoardState.errorRecovery,
        errorOverlay: ErrorOverlay(
          active: true,
          invalidPos: 'e5',
          originalPos: 'e2',
          piece: 'p',
          errorCount: 2,
        ),
      ),
    );

    expect(find.text('Vrať pěšce z E5 na E2'), findsOneWidget);
    expect(find.byKey(const ValueKey('error-arrow')), findsOneWidget);
    final before = _errorFill(tester);
    await tester.pump(const Duration(milliseconds: 350));
    expect(_errorFill(tester), isNot(before));
  });

  testWidgets('setup required paints missing, extra and the overlay',
      (tester) async {
    await _pump(
      tester,
      const BoardUiState(
        fen: _startFen,
        boardState: BoardState.setupRequired,
        setupDiff: SetupDiff(missing: ['e2'], extra: ['a7']),
      ),
    );

    expect(find.byKey(const ValueKey('highlight-missing-e2')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlight-extra-a7')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-overlay')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-missing-e2')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-extra-a7')), findsOneWidget);
    expect(find.text('Rozestavení figurek'), findsOneWidget);
  });

  testWidgets('promotion pending selects a piece', (tester) async {
    String? choice;
    await _pump(
      tester,
      const BoardUiState(
        fen: '4P3/8/8/8/8/8/8/4k3 b - - 0 1',
        boardState: BoardState.promotionPending,
        promotionSquare: 'e8',
      ),
      onPromotionSelect: (piece) => choice = piece,
    );

    expect(find.byKey(const ValueKey('promotion-picker')), findsOneWidget);
    expect(find.text('Dáma'), findsOneWidget);
    expect(find.text('Věž'), findsOneWidget);
    expect(find.text('Střelec'), findsOneWidget);
    expect(find.text('Jezdec'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('promotion-q')));
    await tester.pump();
    expect(choice, 'q');
  });
}

Future<void> _pump(
  WidgetTester tester,
  BoardUiState state, {
  void Function(String from, String to)? onVirtualMove,
  ValueChanged<String>? onPromotionSelect,
}) {
  return tester.pumpWidget(
    MaterialApp(
      locale: const Locale('cs'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: BoardView(
          state: state,
          onSquareTap: (_) {},
          onPromotionSelect: onPromotionSelect,
          onVirtualMove: onVirtualMove,
        ),
      ),
    ),
  );
}

Color _errorFill(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.byKey(const ValueKey('highlight-error')),
  );
  return (box.decoration as BoxDecoration).color!;
}
