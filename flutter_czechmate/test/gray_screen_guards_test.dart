import 'package:czechmate/app_providers.dart';
import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/models/game_status_models.dart';
import 'package:czechmate/core/services/prefs_repository.dart';
import 'package:czechmate/core/utils/fen_from_board.dart';
import 'package:czechmate/features/board_ui/board_ui_mapper.dart';
import 'package:czechmate/features/connection/board_session_notifier.dart';
import 'package:czechmate/features/connection/board_session_state.dart';
import 'package:czechmate/features/game/board/board_coordinates.dart';
import 'package:czechmate/features/game/board/board_view.dart';
import 'package:czechmate/features/game/game_screen.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _startFen =
    'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

GameSnapshot _snap({
  required List<List<String>> board,
  String? fen,
}) {
  return GameSnapshot(
    board: board,
    timestamp: 0,
    status: GameStatus(
      gameState: 'idle',
      currentPlayer: 'w',
      moveCount: 0,
      inCheck: false,
      fen: fen,
    ),
    history: const GameMoveHistory(moves: []),
    captured: const CapturedPieces(whiteCaptured: [], blackCaptured: []),
  );
}

void main() {
  test('fenFromSnapshot returns empty string for a short matrix', () {
    expect(fenFromSnapshot(_snap(board: const [])), '');
    expect(fenFromSnapshot(_snap(board: const [<String>[]])), '');
    expect(
      fenFromSnapshot(
        _snap(board: List.generate(8, (r) => List.filled(r == 3 ? 7 : 8, ''))),
      ),
      '',
    );
    expect(
      fenFromSnapshot(_snap(board: const [], fen: _startFen)),
      _startFen,
    );
  });

  test('BoardUiMapper drops a missing board when fen is absent', () {
    final ui = BoardUiMapper.fromSnapshot(_snap(board: const []));
    expect(ui.fen, '');
  });

  test('BoardGeometry.forSide clamps non-positive sides', () {
    for (final side in [0.0, -12.0, double.nan]) {
      final g = BoardGeometry.forSide(side);
      expect(g.gutter, 0);
      expect(g.boardSide, 0);
      expect(g.side, isNonNegative);
    }
  });

  testWidgets('GameScreen shows the empty state when no board is connected',
      (tester) async {
    await _pumpGame(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('empty')), findsOneWidget);
    expect(find.byType(BoardView), findsNothing);
    expect(find.text('Připoj desku'), findsOneWidget);
    expect(find.text('Najít desku'), findsOneWidget);
    expect(find.text('Nová hra'), findsOneWidget);
    expect(find.text('Bílý'), findsNothing);
    expect(find.text('Černý'), findsNothing);
  });

  testWidgets('GameScreen stays safe when the snapshot matrix is broken',
      (tester) async {
    final damaged = _snap(board: const []);
    await _pumpGame(
      tester,
      extra: [
        boardSessionNotifierProvider.overrideWith((ref) {
          return _SeededSession(
            ref.read(prefsRepositoryProvider),
            ref,
            BoardSessionState(
              transport: BoardTransport.wifi,
              wifiChannelActive: true,
              snapshot: damaged,
            ),
          );
        }),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('empty')), findsOneWidget);
    expect(find.byType(BoardView), findsNothing);
    expect(find.text('Najít desku'), findsOneWidget);
  });

  testWidgets('GameScreen keeps a board when a broken matrix still has FEN',
      (tester) async {
    final damaged = _snap(board: const [], fen: _startFen);
    await _pumpGame(
      tester,
      extra: [
        boardSessionNotifierProvider.overrideWith((ref) {
          return _SeededSession(
            ref.read(prefsRepositoryProvider),
            ref,
            BoardSessionState(
              transport: BoardTransport.wifi,
              wifiChannelActive: true,
              snapshot: damaged,
            ),
          );
        }),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(BoardView), findsOneWidget);
    expect(find.byKey(const ValueKey('empty')), findsNothing);
  });
}

class _SeededSession extends BoardSessionNotifier {
  // Parent parameters are private (`_prefs`, `_ref`), so `super.` is not visible here.
  // ignore: use_super_parameters
  _SeededSession(PrefsRepository prefs, Ref ref, BoardSessionState seed)
      : super(prefs, ref) {
    state = seed;
  }
}

Future<void> _pumpGame(
  WidgetTester tester, {
  List<Override> extra = const [],
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({'czechmate.onboardingSeen': true});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        ...extra,
      ],
      child: const MaterialApp(
        locale: Locale('cs'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: GameScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
}
