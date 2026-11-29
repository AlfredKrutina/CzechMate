import 'dart:async';

import 'package:czechmate/app_providers.dart';
import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/models/game_status_models.dart';
import 'package:czechmate/core/services/prefs_repository.dart';
import 'package:czechmate/features/connection/board_session_notifier.dart';
import 'package:czechmate/features/connection/board_session_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestBleSession extends BoardSessionNotifier {
  // ignore: use_super_parameters
  _TestBleSession(PrefsRepository prefs, Ref ref, BoardSessionState seed)
      : super(prefs, ref) {
    state = seed;
  }

  void setSnapshotForTest(GameSnapshot snap) {
    state = state.copyWith(snapshot: snap);
  }
}

GameSnapshot _makeSnap(int stateVersion) {
  final emptyRow = List<String>.filled(8, '');
  return GameSnapshot(
    stateVersion: stateVersion,
    board: List<List<String>>.generate(8, (_) => List<String>.from(emptyRow)),
    timestamp: stateVersion,
    status: const GameStatus(
      gameState: 'playing',
      currentPlayer: 'white',
      moveCount: 0,
      inCheck: false,
      whiteTime: 300,
      blackTime: 300,
    ),
    history: const GameMoveHistory(moves: []),
    captured: const CapturedPieces(whiteCaptured: [], blackCaptured: []),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(_TestBleSession, ProviderContainer)> createSession({
    required GameSnapshot initialSnap,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late _TestBleSession notifier;
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        boardSessionNotifierProvider.overrideWith((ref) {
          notifier = _TestBleSession(
            ref.read(prefsRepositoryProvider),
            ref,
            BoardSessionState(
              transport: BoardTransport.ble,
              bleGattConnected: true,
              snapshot: initialSnap,
            ),
          );
          return notifier;
        }),
      ],
    );
    container.read(boardSessionNotifierProvider);
    return (notifier, container);
  }

  test('returns immediately when stateVersion is already bumped', () async {
    final (notifier, container) = await createSession(
      initialSnap: _makeSnap(11),
    );
    addTearDown(container.dispose);

    final sw = Stopwatch()..start();
    await notifier.waitForBleSnapshotUpdateForTest(
      priorStateVersion: 10,
      timeout: const Duration(seconds: 2),
    );
    sw.stop();

    expect(sw.elapsedMilliseconds, lessThan(100));
  });

  test('resolves promptly when bumped stateVersion arrives asynchronously',
      () async {
    final (notifier, container) = await createSession(
      initialSnap: _makeSnap(10),
    );
    addTearDown(container.dispose);

    Timer(const Duration(milliseconds: 40), () {
      notifier.setSnapshotForTest(_makeSnap(11));
    });

    final sw = Stopwatch()..start();
    await notifier.waitForBleSnapshotUpdateForTest(
      priorStateVersion: 10,
      timeout: const Duration(seconds: 2),
    );
    sw.stop();

    expect(sw.elapsedMilliseconds, lessThan(300));
    expect(notifier.state.snapshot?.stateVersion, 11);
  });

  test('completes cleanly on timeout when no new snapshot arrives', () async {
    final (notifier, container) = await createSession(
      initialSnap: _makeSnap(10),
    );
    addTearDown(container.dispose);

    await notifier.waitForBleSnapshotUpdateForTest(
      priorStateVersion: 10,
      timeout: const Duration(milliseconds: 80),
    );

    expect(notifier.state.snapshot?.stateVersion, 10);
  });

  test('waitForBlePairingOrSmp returns true promptly when token arrives',
      () async {
    final (notifier, container) = await createSession(
      initialSnap: _makeSnap(1),
    );
    addTearDown(container.dispose);

    var tokenArrived = false;
    Timer(const Duration(milliseconds: 35), () {
      tokenArrived = true;
    });

    final sw = Stopwatch()..start();
    final ok = await notifier.waitForBlePairingOrSmpForTest(
      hasTokenArrived: () => tokenArrived,
      isConnected: () => true,
      maxWait: const Duration(seconds: 2),
      smpFallbackWait: const Duration(seconds: 1),
      step: const Duration(milliseconds: 15),
    );
    sw.stop();

    expect(ok, isTrue);
    expect(sw.elapsedMilliseconds, lessThan(250));
  });

  test('waitForBlePairingOrSmp returns false if BLE disconnects', () async {
    final (notifier, container) = await createSession(
      initialSnap: _makeSnap(1),
    );
    addTearDown(container.dispose);

    var connected = true;
    Timer(const Duration(milliseconds: 30), () {
      connected = false;
    });

    final ok = await notifier.waitForBlePairingOrSmpForTest(
      hasTokenArrived: () => false,
      isConnected: () => connected,
      maxWait: const Duration(seconds: 2),
      smpFallbackWait: const Duration(seconds: 1),
      step: const Duration(milliseconds: 15),
    );

    expect(ok, isFalse);
  });

  test('waitForBlePairingOrSmp returns true after smpFallbackWait if connected',
      () async {
    final (notifier, container) = await createSession(
      initialSnap: _makeSnap(1),
    );
    addTearDown(container.dispose);

    final ok = await notifier.waitForBlePairingOrSmpForTest(
      hasTokenArrived: () => false,
      isConnected: () => true,
      maxWait: const Duration(milliseconds: 300),
      smpFallbackWait: const Duration(milliseconds: 45),
      step: const Duration(milliseconds: 15),
    );

    expect(ok, isTrue);
  });
}
