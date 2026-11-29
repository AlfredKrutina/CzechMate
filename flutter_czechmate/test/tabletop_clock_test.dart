import 'package:czechmate/core/models/board_timer_state.dart';
import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/models/game_status_models.dart';
import 'package:czechmate/core/theme/app_theme.dart';
import 'package:czechmate/features/clock/tabletop_clock_screen.dart';
import 'package:czechmate/features/connection/board_session_state.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingWakelock extends TabletopWakelock {
  int enables = 0;
  int disables = 0;

  @override
  Future<void> enable() async {
    enables += 1;
  }

  @override
  Future<void> disable() async {
    disables += 1;
  }
}

Widget _host(Widget child) {
  return MaterialApp(
    theme: AppTheme.dark(),
    locale: const Locale('cs'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: child,
  );
}

GameStatus _status({
  required String player,
  required int moves,
  int whiteSeconds = 300,
  int blackSeconds = 280,
  String gameState = 'active',
}) {
  return GameStatus.fromJson({
    'game_state': gameState,
    'current_player': player,
    'move_count': moves,
    'in_check': false,
    'white_time': whiteSeconds,
    'black_time': blackSeconds,
  });
}

void main() {
  group('interpolateTabletopMs', () {
    test('counts down from the sample and freezes when paused', () {
      expect(
        tabletopElapsed(
          frameNow: const Duration(milliseconds: 1300),
          anchorFrame: const Duration(milliseconds: 1000),
          sampleLag: const Duration(milliseconds: 50),
        ),
        const Duration(milliseconds: 350),
      );
      expect(
        interpolateTabletopMs(
          sampleMs: 14800,
          elapsed: const Duration(milliseconds: 350),
          counting: true,
        ),
        14450,
      );
      expect(
        interpolateTabletopMs(
          sampleMs: 14800,
          elapsed: const Duration(seconds: 3),
          counting: false,
        ),
        14800,
      );
    });
  });

  group('formatTabletopMs', () {
    test('tenths below 20 seconds', () {
      expect(formatTabletopMs(14800), '0:14.8');
      expect(formatTabletopMs(900), '0:00.9');
      expect(formatTabletopMs(0), '0:00.0');
      expect(formatTabletopMs(19999), '0:19.9');
      expect(formatTabletopMs(20000), '0:20');
      expect(formatTabletopMs(65000), '1:05');
      expect(formatTabletopMs(300000), '5:00');
      expect(formatTabletopMs(-5), '0:00.0');
    });
  });

  group('tabletopPressureForMs', () {
    test('amber under 30s and crimson under 10s', () {
      expect(tabletopPressureForMs(30000), TabletopPressure.calm);
      expect(tabletopPressureForMs(29999), TabletopPressure.amber);
      expect(tabletopPressureForMs(10000), TabletopPressure.amber);
      expect(tabletopPressureForMs(9999), TabletopPressure.crimson);
      expect(tabletopPressureForMs(0), TabletopPressure.crimson);
    });
  });

  test('status and session feeds follow the side to move', () {
    final fromStatus = tabletopFeedFromStatus(
      status: _status(player: 'Black', moves: 7, whiteSeconds: 15),
      connected: true,
    )!;
    expect(fromStatus.whiteToMove, isFalse);
    expect(fromStatus.whiteMs, 0);
    expect(fromStatus.blackMs, 0);
    expect(fromStatus.timeControlEnabled, isFalse);
    expect(fromStatus.moveCount, 7);
    expect(fromStatus.ticking, isTrue);
    expect(fromStatus.connected, isTrue);

    const timer = BoardTimerState(
      whiteTimeMs: 14000,
      blackTimeMs: 20000,
      timerRunning: true,
      isWhiteTurn: false,
      gamePaused: false,
      timeExpired: false,
      config: TimerConfigPart(
        type: 1,
        name: '1+0',
        description: '',
        initialTimeMs: 60000,
        incrementMs: 0,
        isFast: true,
      ),
      totalMoves: 12,
      avgMoveTimeMs: 0,
    );
    final sampledEarly = tabletopFeedFromStatus(
      status: _status(player: 'White', moves: 3),
      timer: timer,
      connected: true,
      sampledAt: DateTime.utc(2026, 1, 1),
    )!;
    final sampledLate = tabletopFeedFromStatus(
      status: _status(player: 'White', moves: 3),
      timer: timer,
      connected: true,
      sampledAt: DateTime.utc(2026, 1, 2),
    )!;
    expect(sampledEarly, sampledLate);
    expect(sampledEarly.hashCode, sampledLate.hashCode);

    final session = BoardSessionState(
      transport: BoardTransport.wifi,
      timer: timer,
      snapshot: GameSnapshot.fromJson({
        'status': {
          'game_state': 'active',
          'current_player': 'Black',
          'move_count': 12,
          'in_check': false,
        },
      }),
    );
    final fromSession = tabletopFeedFromSession(session)!;
    expect(fromSession.connected, isTrue);
    expect(fromSession.whiteToMove, isFalse);
    expect(fromSession.whiteMs, 14000);
    expect(fromSession.moveCount, 12);
    expect(fromSession.ticking, isTrue);
  });

  testWidgets('tenths advance every 100ms between board samples', (tester) async {
    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initialWhite: Duration(milliseconds: 14800),
      initialBlack: Duration(minutes: 5),
    )));
    expect(find.text('0:14.8'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('0:14.5'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shows tenths under 20s with tabular figures', (tester) async {
    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
      initialWhite: Duration(milliseconds: 14800),
      initialBlack: Duration(minutes: 5),
    )));

    expect(find.text('0:14.8'), findsOneWidget);
    final text = tester.widget<Text>(find.text('0:14.8'));
    expect(
      text.style?.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(find.byKey(const Key('tabletop-active-white')), findsOneWidget);
    expect(find.byKey(const Key('tabletop-dim-black')), findsOneWidget);
    expect(find.byKey(const Key('tabletop-dim-white')), findsNothing);
    expect(
      find.byKey(const ValueKey('tabletop-pressure-white-amber')),
      findsOneWidget,
    );
  });

  testWidgets('tap on the running half switches the side', (tester) async {
    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
    )));
    expect(find.byKey(const Key('tabletop-active-white')), findsOneWidget);

    await tester.tap(find.byKey(const Key('tabletop-white')));
    await tester.pump();

    expect(find.byKey(const Key('tabletop-active-black')), findsOneWidget);
    expect(find.byKey(const Key('tabletop-active-white')), findsNothing);
    expect(find.byKey(const Key('tabletop-dim-white')), findsOneWidget);
  });

  testWidgets('pause freezes the running clock', (tester) async {
    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
      initialWhite: Duration(seconds: 25),
      initialBlack: Duration(minutes: 3),
    )));
    expect(find.text('0:25'), findsOneWidget);
    expect(find.byTooltip('Pokračovat'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tabletop-pause')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('0:23'), findsOneWidget);
    expect(find.byTooltip('Pauza'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tabletop-pause')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('0:23'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byTooltip('Pokračovat'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('time pressure is amber under 30s and crimson under 10s',
      (tester) async {
    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
      initialWhite: Duration(seconds: 25),
      initialBlack: Duration(minutes: 5),
    )));
    expect(
      find.byKey(const ValueKey('tabletop-pressure-white-amber')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('tabletop-pressure-black-calm')),
      findsOneWidget,
    );

    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initialWhite: Duration(seconds: 8),
      initialBlack: Duration(minutes: 2),
    )));
    expect(
      find.byKey(const ValueKey('tabletop-pressure-white-crimson')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('tabletop-pressure-white-crimson')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a board move switches the clock and the move count',
      (tester) async {
    BoardTimerState clock({required bool white}) {
      return BoardTimerState(
        whiteTimeMs: 300000,
        blackTimeMs: 280000,
        timerRunning: false,
        isWhiteTurn: white,
        gamePaused: true,
        timeExpired: false,
        config: const TimerConfigPart(
          type: 1,
          name: '5+0',
          description: '',
          initialTimeMs: 300000,
          incrementMs: 0,
          isFast: true,
        ),
        totalMoves: white ? 8 : 9,
        avgMoveTimeMs: 0,
      );
    }

    await tester.pumpWidget(_host(TabletopClockScreen(
      status: _status(player: 'White', moves: 8, gameState: 'paused'),
      timer: clock(white: true),
      boardConnected: true,
    )));
    expect(find.byKey(const Key('tabletop-active-white')), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.byIcon(Icons.link_rounded), findsOneWidget);
    expect(find.text('5:00'), findsOneWidget);

    await tester.pumpWidget(_host(TabletopClockScreen(
      status: _status(player: 'Black', moves: 9, gameState: 'paused'),
      timer: clock(white: false),
      boardConnected: true,
    )));
    expect(find.byKey(const Key('tabletop-active-black')), findsOneWidget);
    expect(find.byKey(const Key('tabletop-active-white')), findsNothing);
    expect(find.text('9'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('portrait is a column and landscape is a row', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
    )));
    expect(find.byKey(const Key('tabletop-split-column')), findsOneWidget);
    expect(find.byKey(const Key('tabletop-split-row')), findsNothing);

    tester.view.physicalSize = const Size(900, 400);
    await tester.pump();
    expect(find.byKey(const Key('tabletop-split-row')), findsOneWidget);
    expect(find.byKey(const Key('tabletop-split-column')), findsNothing);
    expect(find.byIcon(Icons.link_off_rounded), findsOneWidget);
  });

  testWidgets('wakelock turns on when opened and off when closed',
      (tester) async {
    final gate = _RecordingWakelock();
    await tester.pumpWidget(_host(TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
      wakelock: gate,
    )));
    await tester.pump();
    expect(gate.enables, 1);
    expect(gate.disables, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(gate.disables, 1);
  });

  testWidgets('default wakelock does not throw without a plugin',
      (tester) async {
    await tester.pumpWidget(_host(const TabletopClockScreen(
      offline: true,
      initiallyRunning: false,
    )));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('heartbeats within 250ms do not rewind a running clock',
      (tester) async {
    BoardTimerState sample(int whiteMs) {
      return BoardTimerState(
        whiteTimeMs: whiteMs,
        blackTimeMs: 300000,
        timerRunning: true,
        isWhiteTurn: true,
        gamePaused: false,
        timeExpired: false,
        config: const TimerConfigPart(
          type: 1,
          name: '5+0',
          description: '',
          initialTimeMs: 300000,
          incrementMs: 0,
          isFast: true,
        ),
        totalMoves: 4,
        avgMoveTimeMs: 0,
      );
    }

    Widget clock(int whiteMs) {
      return _host(TabletopClockScreen(
        status: _status(player: 'White', moves: 4),
        timer: sample(whiteMs),
        boardConnected: true,
      ));
    }

    await tester.pumpWidget(clock(14800));
    expect(find.text('0:14.8'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('0:14.4'), findsOneWidget);

    await tester.pumpWidget(clock(14300));
    await tester.pump();
    expect(find.text('0:14.4'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('0:14.2'), findsOneWidget);

    await tester.pumpWidget(clock(10000));
    await tester.pump();
    expect(find.text('0:10.0'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('0:09.7'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('eval slot stays the same size when the reading changes', (tester) async {
    Future<Size> box(String? label) async {
      await tester.pumpWidget(_host(TabletopClockScreen(
        offline: true,
        initiallyRunning: false,
        evalLabelOverride: label,
      )));
      return tester.getSize(find.byKey(const Key('tabletop-eval-slot')));
    }

    final empty = await box(null);
    expect(
      find.descendant(
        of: find.byKey(const Key('tabletop-eval-slot')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    final filled = await box('+0.8 · ★ Výborný');
    expect(filled, empty);
    expect(filled.height, 28);
    expect(find.text('+0.8 · ★ Výborný'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
