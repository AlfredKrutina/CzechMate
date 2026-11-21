import 'package:czechmate/core/models/board_timer_state.dart';
import 'package:czechmate/core/services/local_chess_engine.dart';
import 'package:czechmate/core/services/stockfish_api_client.dart';
import 'package:czechmate/core/services/web_socket_manager.dart';
import 'package:flutter_test/flutter_test.dart';

BoardTimerState _timer({int white = 20000, int black = 18000}) {
  return BoardTimerState(
    whiteTimeMs: white,
    blackTimeMs: black,
    timerRunning: true,
    isWhiteTurn: true,
    gamePaused: false,
    timeExpired: false,
    config: const TimerConfigPart(
      type: 1,
      name: '3+2',
      description: '',
      initialTimeMs: 180000,
      incrementMs: 2000,
      isFast: true,
    ),
    totalMoves: 8,
    avgMoveTimeMs: 0,
  );
}

void main() {
  group('heartbeat', () {
    test('same state_version updates clocks and is not a snapshot', () {
      const raw =
          '{"type":"heartbeat","state_version":4,"white_ms":12000,"black_ms":8000}';
      final inbound = WsInbound.parse(raw);
      expect(inbound.kind, WsInboundKind.heartbeat);
      expect(inbound.snapshotText, isNull);

      final applied = applyHeartbeatClock(
        timer: _timer(),
        knownVersion: 4,
        beat: inbound.heartbeat!,
      );
      expect(applied.disposition, HeartbeatDisposition.updateClocks);
      expect(applied.timer!.whiteTimeMs, 12000);
      expect(applied.timer!.blackTimeMs, 8000);
      expect(applied.timer!.isWhiteTurn, isTrue);
      expect(applied.timer!.totalMoves, 8);
    });

    test('a newer state_version asks for a snapshot', () {
      final applied = applyHeartbeatClock(
        timer: _timer(),
        knownVersion: 4,
        beat: const WsClockHeartbeat(stateVersion: 6, whiteMs: 1000, blackMs: 1000),
      );
      expect(applied.disposition, HeartbeatDisposition.requestSnapshot);
      expect(applied.timer, isNull);
    });

    test('an older state_version leaves the clocks alone', () {
      final timer = _timer();
      final applied = applyHeartbeatClock(
        timer: timer,
        knownVersion: 4,
        beat: const WsClockHeartbeat(stateVersion: 2, whiteMs: 1, blackMs: 1),
      );
      expect(applied.disposition, HeartbeatDisposition.ignoreStale);
      expect(identical(applied.timer, timer), isTrue);
    });
  });

  test('cloud engine line keeps a mate score', () {
    final line = CloudHybridChessEngine.lineFrom(
      StockfishBestMove(from: 'h6', to: 'g7', mate: -2, text: '-#2', evalPawns: -98),
    );
    expect(line.uci, 'h6g7');
    expect(line.score.isMate, isTrue);
    expect(line.score.text, '-#2');
    expect(line.score.pawns, lessThan(0));
  });
}
