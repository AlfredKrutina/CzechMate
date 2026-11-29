import 'package:czechmate/features/connection/connection_orchestrator.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectionOrchestrator _clocked(FakeAsync async) {
  return ConnectionOrchestrator(
    now: () =>
        DateTime.fromMillisecondsSinceEpoch(async.elapsed.inMilliseconds),
  );
}

void main() {
  late ConnectionOrchestrator orch;

  setUp(() {
    orch = ConnectionOrchestrator();
  });

  tearDown(() {
    orch.dispose();
  });

  test('walks Disconnected through BleFallback', () {
    expect(orch.phase, TransportPlane.disconnected);
    const path = <TransportPlane>[
      TransportPlane.bleConnecting,
      TransportPlane.bleRealtime,
      TransportPlane.lanProbing,
      TransportPlane.wifiData,
      TransportPlane.wifiSilent,
      TransportPlane.bleFallback,
    ];
    for (final next in path) {
      orch.transition(next);
      expect(orch.phase, next);
    }
  });

  test('same phase is a no-op and does not clear a live heartbeat', () {
    fakeAsync((async) {
      final timed = _clocked(async);
      timed.transition(TransportPlane.wifiData);
      var lost = 0;
      timed.armHeartbeat(() => lost++);
      timed.transition(TransportPlane.wifiData, reason: 'again');
      async.elapse(const Duration(seconds: 6));
      expect(lost, 1);
      expect(timed.phase, TransportPlane.wifiData);
      timed.dispose();
    });
  });

  test('each plane gates snapshots, the HTTP poll and new_game', () {
    const blePlanes = {
      TransportPlane.bleRealtime,
      TransportPlane.lanProbing,
      TransportPlane.bleFallback,
    };
    for (final phase in TransportPlane.values) {
      orch.transition(phase);
      expect(orch.phase, phase, reason: phase.name);
      expect(
        orch.commandsUseWebSocket,
        phase == TransportPlane.wifiData,
        reason: phase.name,
      );
      expect(
        orch.httpPollSuppressed,
        phase == TransportPlane.wifiData,
        reason: phase.name,
      );
      expect(
        orch.acceptSnapshot(SnapshotLane.webSocket),
        phase == TransportPlane.wifiData,
        reason: phase.name,
      );
      expect(
        orch.acceptSnapshot(SnapshotLane.http),
        isFalse,
        reason: phase.name,
      );
      expect(
        orch.acceptSnapshot(SnapshotLane.ble),
        blePlanes.contains(phase),
        reason: phase.name,
      );
      expect(
        orch.holdsLastSnapshot,
        phase == TransportPlane.wifiData || phase == TransportPlane.wifiSilent,
        reason: phase.name,
      );
      expect(
        orch.blocksNewGame,
        phase == TransportPlane.wifiSilent ||
            phase == TransportPlane.bleFallback,
        reason: phase.name,
      );
    }
  });

  test('WifiData turns the 2s HTTP poll off and takes commands on /ws', () {
    orch.transition(TransportPlane.lanProbing);
    expect(orch.httpPollSuppressed, isFalse);
    expect(orch.commandsUseWebSocket, isFalse);
    expect(orch.acceptSnapshot(SnapshotLane.http), isFalse);
    expect(orch.acceptSnapshot(SnapshotLane.webSocket), isFalse);

    orch.transition(TransportPlane.wifiData, reason: 'session_claim ws');
    expect(orch.httpPollSuppressed, isTrue);
    expect(orch.commandsUseWebSocket, isTrue);
    expect(orch.acceptSnapshot(SnapshotLane.webSocket), isTrue);
    expect(orch.acceptSnapshot(SnapshotLane.http), isFalse);
    expect(orch.acceptSnapshot(SnapshotLane.ble), isFalse);
    expect(orch.blocksNewGame, isFalse);
  });

  test('WifiSilent holds the last frame and refuses new_game', () {
    orch.transition(TransportPlane.wifiData);
    orch.transition(TransportPlane.wifiSilent, reason: 'session_claim failed');
    expect(orch.holdsLastSnapshot, isTrue);
    expect(orch.blocksNewGame, isTrue);
    expect(orch.commandsUseWebSocket, isFalse);
    expect(orch.httpPollSuppressed, isFalse);
    for (final lane in SnapshotLane.values) {
      expect(orch.acceptSnapshot(lane), isFalse, reason: lane.name);
    }
  });

  test('drops an older or missing state_version and keeps equals and newer', () {
    expect(ConnectionOrchestrator.isStaleStateVersion(4, 5), isTrue);
    expect(ConnectionOrchestrator.isStaleStateVersion(5, 5), isFalse);
    expect(ConnectionOrchestrator.isStaleStateVersion(6, 5), isFalse);
    expect(ConnectionOrchestrator.isStaleStateVersion(null, 5), isTrue);
    expect(ConnectionOrchestrator.isStaleStateVersion(null, null), isFalse);
    expect(ConnectionOrchestrator.isStaleStateVersion(6, null), isFalse);
    expect(ConnectionOrchestrator.isStaleStateVersion(0, 1), isTrue);
  });

  test('session_claim failure stays on BLE only while GATT is up', () {
    orch.transition(TransportPlane.lanProbing, reason: 'wifi probe');

    final withGatt = orch.sessionClaimFailurePlane(bleGattConnected: true);
    expect(withGatt, TransportPlane.bleRealtime);
    orch.transition(withGatt, reason: 'ws claim failed');
    expect(orch.phase, TransportPlane.bleRealtime);
    expect(orch.commandsUseWebSocket, isFalse);
    expect(orch.blocksNewGame, isFalse);
    expect(orch.acceptSnapshot(SnapshotLane.ble), isTrue);
    expect(orch.acceptSnapshot(SnapshotLane.webSocket), isFalse);

    final withoutGatt = orch.sessionClaimFailurePlane(bleGattConnected: false);
    expect(withoutGatt, TransportPlane.wifiSilent);
    orch.transition(withoutGatt, reason: 'session_claim failed');
    expect(orch.holdsLastSnapshot, isTrue);
    expect(orch.blocksNewGame, isTrue);
    for (final lane in SnapshotLane.values) {
      expect(orch.acceptSnapshot(lane), isFalse);
    }

    orch.transition(TransportPlane.bleFallback, reason: 'ws lost');
    expect(orch.blocksNewGame, isTrue);
    expect(orch.acceptSnapshot(SnapshotLane.ble), isTrue);
    expect(orch.acceptSnapshot(SnapshotLane.webSocket), isFalse);
    expect(orch.httpPollSuppressed, isFalse);
  });

  test('two missed 3s heartbeats drop /ws; traffic and plane changes do not', () {
    fakeAsync((async) {
      final timed = _clocked(async);
      timed.transition(TransportPlane.wifiData);
      var lost = 0;
      timed.armHeartbeat(() => lost++);

      async.elapse(const Duration(seconds: 3));
      expect(lost, 0);
      timed.noteWsTraffic();
      async.elapse(const Duration(seconds: 3));
      expect(lost, 0);

      async.elapse(const Duration(seconds: 3));
      expect(lost, 1);

      lost = 0;
      timed.armHeartbeat(() => lost++);
      async.elapse(const Duration(seconds: 3));
      timed.transition(TransportPlane.wifiSilent, reason: 'socket closed');
      async.elapse(const Duration(seconds: 9));
      expect(lost, 0);
      expect(timed.phase, TransportPlane.wifiSilent);
      timed.dispose();
    });
  });

  test('background reconnect backs off and stops once a live plane is up', () {
    fakeAsync((async) {
      var calls = 0;
      orch.startBackgroundReconnect(() async {
        calls++;
        return calls >= 2;
      });
      orch.startBackgroundReconnect(() async {
        fail('second loop must not start');
      });
      async.flushMicrotasks();
      expect(calls, 1);

      async.elapse(const Duration(milliseconds: 999));
      async.flushMicrotasks();
      expect(calls, 1);

      async.elapse(const Duration(milliseconds: 1));
      async.flushMicrotasks();
      expect(calls, 2);

      async.elapse(const Duration(seconds: 30));
      async.flushMicrotasks();
      expect(calls, 2);
    });
  });

  test('background reconnect stops when the phase leaves the cold start', () {
    fakeAsync((async) {
      var calls = 0;
      orch.startBackgroundReconnect(() async {
        calls++;
        return false;
      });
      async.flushMicrotasks();
      expect(calls, 1);
      orch.transition(TransportPlane.bleRealtime);
      async.elapse(const Duration(seconds: 16));
      async.flushMicrotasks();
      expect(calls, 1);
      expect(orch.phase, TransportPlane.bleRealtime);
    });
  });

  test('background reconnect runs in bleRealtime when BLE is stale', () {
    fakeAsync((async) {
      orch.transition(TransportPlane.bleRealtime);
      var stale = true;
      var calls = 0;
      orch.startBackgroundReconnect(
        () async {
          calls++;
          if (calls >= 2) {
            stale = false;
            return true;
          }
          return false;
        },
        isBleStale: () => stale,
      );
      async.flushMicrotasks();
      expect(calls, 1);

      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(calls, 2);

      async.elapse(const Duration(seconds: 10));
      async.flushMicrotasks();
      expect(calls, 2);
    });
  });
}
