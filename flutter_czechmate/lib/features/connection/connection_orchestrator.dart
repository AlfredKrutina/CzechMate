import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/debug/connection_debug_log.dart';

/// Single active data plane. Widgets must not apply BLE, HTTP and `/ws`
/// snapshots at the same time.
enum TransportPlane {
  disconnected,
  bleConnecting,
  bleRealtime,
  lanProbing,
  wifiData,
  wifiSilent,
  bleFallback,
}

enum SnapshotLane { ble, webSocket, http }

/// Transport state machine. Sockets stay in [BoardSessionNotifier]; this type
/// only decides who may write the UI and when a plane is dead.
class ConnectionOrchestrator {
  ConnectionOrchestrator({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  TransportPlane phase = TransportPlane.disconnected;

  Timer? _heartbeat;
  int _missedHeartbeats = 0;
  DateTime _lastWsTraffic = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _reconnectLoop;
  bool _reconnectStop = false;

  static const Duration heartbeatGap = Duration(seconds: 3);

  /// Two missed 3s heartbeats (silence ≥ 6s) drop `/ws`.
  static const int missedHeartbeatLimit = 2;

  bool get commandsUseWebSocket => phase == TransportPlane.wifiData;

  /// 2s HTTP poll must not run while `/ws` owns the data plane.
  bool get httpPollSuppressed => phase == TransportPlane.wifiData;

  bool get holdsLastSnapshot =>
      phase == TransportPlane.wifiSilent || phase == TransportPlane.wifiData;

  /// Silence and BLE fallback keep the last frame. `new_game` is refused.
  bool get blocksNewGame =>
      phase == TransportPlane.wifiSilent || phase == TransportPlane.bleFallback;

  /// Older `state_version` must not replace the frame already on screen.
  static bool isStaleStateVersion(int? incoming, int? held) {
    if (incoming == null || held == null) return false;
    return incoming < held;
  }

  /// Failed `/ws` session_claim: stay on BLE when GATT is up, otherwise hold.
  TransportPlane sessionClaimFailurePlane({required bool bleGattConnected}) {
    if (bleGattConnected) return TransportPlane.bleRealtime;
    return TransportPlane.wifiSilent;
  }

  bool acceptSnapshot(SnapshotLane lane) {
    switch (phase) {
      case TransportPlane.disconnected:
      case TransportPlane.bleConnecting:
      case TransportPlane.wifiSilent:
        return false;
      case TransportPlane.bleRealtime:
      case TransportPlane.bleFallback:
        return lane == SnapshotLane.ble;
      case TransportPlane.lanProbing:
        return lane == SnapshotLane.ble;
      case TransportPlane.wifiData:
        return lane == SnapshotLane.webSocket;
    }
  }

  void transition(TransportPlane next, {String? reason}) {
    if (phase == next) return;
    final prev = phase;
    phase = next;
    connDebugLog(
      'transport',
      '$prev → $next${reason == null ? '' : ' ($reason)'}',
    );
    if (next != TransportPlane.wifiData) {
      stopHeartbeat();
    }
  }

  void noteWsTraffic() {
    _lastWsTraffic = _now();
    _missedHeartbeats = 0;
  }

  void armHeartbeat(void Function() onLost) {
    stopHeartbeat();
    _missedHeartbeats = 0;
    _lastWsTraffic = _now();
    _heartbeat = Timer.periodic(heartbeatGap, (_) {
      if (phase != TransportPlane.wifiData) return;
      final silentFor = _now().difference(_lastWsTraffic);
      if (silentFor < heartbeatGap) {
        _missedHeartbeats = 0;
        return;
      }
      _missedHeartbeats++;
      connDebugLog(
        'ws heartbeat',
        'missed $_missedHeartbeats (silent ${silentFor.inSeconds}s)',
      );
      if (_missedHeartbeats >= missedHeartbeatLimit) {
        stopHeartbeat();
        onLost();
      }
    });
  }

  void stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _missedHeartbeats = 0;
  }

  /// Cold start in either order: app first, or board already powered.
  /// [attempt] returns true when a live plane is up. Backoff caps at 15s.
  void startBackgroundReconnect(Future<bool> Function() attempt) {
    if (_reconnectLoop != null) return;
    _reconnectStop = false;
    _reconnectLoop = _runReconnect(attempt);
  }

  Future<void> _runReconnect(Future<bool> Function() attempt) async {
    var delayMs = 1000;
    try {
      while (!_reconnectStop) {
        if (phase != TransportPlane.disconnected &&
            phase != TransportPlane.bleConnecting) {
          return;
        }
        var ok = false;
        try {
          ok = await attempt();
        } catch (e) {
          connDebugLog('auto reconnect', 'attempt failed: $e');
        }
        if (ok || _reconnectStop) return;
        if (phase != TransportPlane.disconnected &&
            phase != TransportPlane.bleConnecting) {
          return;
        }
        await Future<void>.delayed(Duration(milliseconds: delayMs));
        if (delayMs < 15000) {
          delayMs = delayMs * 2;
          if (delayMs > 15000) delayMs = 15000;
        }
      }
    } finally {
      _reconnectLoop = null;
    }
  }

  void stopBackgroundReconnect() {
    _reconnectStop = true;
  }

  void dispose() {
    stopHeartbeat();
    stopBackgroundReconnect();
  }
}

final connectionOrchestratorProvider = Provider<ConnectionOrchestrator>((ref) {
  final orch = ConnectionOrchestrator();
  ref.onDispose(orch.dispose);
  return orch;
});
