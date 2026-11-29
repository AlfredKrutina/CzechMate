import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/debug/connection_debug_log.dart';

/// Single active data plane. Widgets must not apply BLE, HTTP and `/ws`
/// snapshots at the same time.
enum TransportPlane {
  /// The disconnected value.
  ///
  /// One case of `TransportPlane`.
  disconnected,
  /// The BLE connecting value.
  ///
  /// One case of `TransportPlane`.
  bleConnecting,
  /// The BLE realtime value.
  ///
  /// One case of `TransportPlane`.
  bleRealtime,
  /// The LAN probing value.
  ///
  /// One case of `TransportPlane`.
  lanProbing,
  /// The Wi-Fi data value.
  ///
  /// One case of `TransportPlane`.
  wifiData,
  /// The Wi-Fi silent value.
  ///
  /// One case of `TransportPlane`.
  wifiSilent,
  /// The BLE fallback value.
  ///
  /// One case of `TransportPlane`.
  bleFallback,
}

/// Snapshot lane cases.
///
/// Values: `ble`, `webSocket`, `http`.
enum SnapshotLane { ble, webSocket, http }

/// Transport state machine. Sockets stay in [BoardSessionNotifier]; this type
/// only decides who may write the UI and when a plane is dead.
class ConnectionOrchestrator {
  /// Creates a `ConnectionOrchestrator`.
  ConnectionOrchestrator({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Calls the function for.
  final DateTime Function() _now;

  /// The phase.
  ///
  /// Mutable field. Assigning it does not by itself rebuild a widget. Type
  /// `TransportPlane`.
  TransportPlane phase = TransportPlane.disconnected;

  Timer? _heartbeat;
  int _missedHeartbeats = 0;
  DateTime _lastWsTraffic = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _reconnectLoop;
  bool _reconnectStop = false;

  /// The heartbeat gap.
  ///
  /// Compile-time constant. Type `Duration`.
  static const Duration heartbeatGap = Duration(seconds: 3);

  /// Two missed 3s heartbeats (silence ≥ 6s) drop `/ws`.
  static const int missedHeartbeatLimit = 2;

  /// The commands use web socket.
  ///
  /// Returns `bool`.
  bool get commandsUseWebSocket => phase == TransportPlane.wifiData;

  /// 2s HTTP poll must not run while `/ws` owns the data plane.
  bool get httpPollSuppressed => phase == TransportPlane.wifiData;

  /// The holds last snapshot.
  ///
  /// Returns `bool`.
  bool get holdsLastSnapshot =>
      phase == TransportPlane.wifiSilent || phase == TransportPlane.wifiData;

  /// Silence and BLE fallback keep the last frame. `new_game` is refused
  /// unless BLE GATT is connected on fallback.
  bool get blocksNewGame =>
      phase == TransportPlane.wifiSilent || phase == TransportPlane.bleFallback;

  bool blocksNewGameFor({required bool bleGattConnected}) =>
      phase == TransportPlane.wifiSilent ||
      (phase == TransportPlane.bleFallback && !bleGattConnected);

  /// Older `state_version` must not replace the frame already on screen.
  /// A payload with no version must not overwrite a game that already has one.
  static bool isStaleStateVersion(int? incoming, int? held) {
    if (incoming == null) return held != null;
    if (held == null) return false;
    return incoming < held;
  }

  /// Failed `/ws` session_claim: stay on BLE when GATT is up, otherwise hold.
  TransportPlane sessionClaimFailurePlane({required bool bleGattConnected}) {
    if (bleGattConnected) return TransportPlane.bleRealtime;
    return TransportPlane.wifiSilent;
  }

  /// Direct `sta_ip` probe failed (mDNS, VPN, or unreachable LAN).
  /// GATT up stays on [bleRealtime]. Callers must not schedule another probe
  /// of the same address.
  void stayOnBleAfterLanMiss() {
    transition(TransportPlane.bleRealtime, reason: 'lan unreachable');
  }

  /// `/ws` failed after the LAN probe. GATT still up stays on BLE.
  /// Callers must not report this as `lan probe failed`.
  TransportPlane bleHandoffSocketFailure({required bool bleGattConnected}) {
    if (bleGattConnected) return TransportPlane.bleRealtime;
    return TransportPlane.wifiSilent;
  }

  /// Accepts snapshot.
  ///
  /// Takes [lane]. Returns `bool`.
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

  /// Transitions.
  ///
  /// Takes [next], [reason]. Synchronous. Returns immediately when `phase == next`.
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

  /// Notes ws traffic.
  ///
  /// Synchronous.
  void noteWsTraffic() {
    _lastWsTraffic = _now();
    _missedHeartbeats = 0;
  }

  /// Arms heartbeat.
  ///
  /// Takes [onLost]. Synchronous. Returns immediately when `phase !=
  /// TransportPlane.wifiData`.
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

  /// Stops heartbeat.
  ///
  /// Synchronous.
  void stopHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _missedHeartbeats = 0;
  }

  /// Cold start in either order: app first, or board already powered.
  /// [attempt] returns true when a live plane is up. Backoff caps at 15s.
  /// When [isBleStale] is provided and returns true, recovery also runs while
  /// [phase] is [TransportPlane.bleRealtime].
  void startBackgroundReconnect(
    Future<bool> Function() attempt, {
    bool Function()? isBleStale,
  }) {
    if (_reconnectLoop != null) return;
    _reconnectStop = false;
    _reconnectLoop = _runReconnect(attempt, isBleStale: isBleStale);
  }

  bool _canRunBackgroundReconnect(bool Function()? isBleStale) {
    if (phase == TransportPlane.disconnected ||
        phase == TransportPlane.bleConnecting) {
      return true;
    }
    if (phase == TransportPlane.bleRealtime &&
        isBleStale != null &&
        isBleStale()) {
      return true;
    }
    return false;
  }

  Future<void> _runReconnect(
    Future<bool> Function() attempt, {
    bool Function()? isBleStale,
  }) async {
    var delayMs = 1000;
    try {
      while (!_reconnectStop) {
        if (!_canRunBackgroundReconnect(isBleStale)) {
          return;
        }
        var ok = false;
        try {
          ok = await attempt();
        } catch (e) {
          connDebugLog('auto reconnect', 'attempt failed: $e');
        }
        if (ok || _reconnectStop) return;
        if (!_canRunBackgroundReconnect(isBleStale)) {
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

  /// Stops background reconnect.
  ///
  /// Synchronous.
  void stopBackgroundReconnect() {
    _reconnectStop = true;
  }

  /// Releases controllers, timers, and subscriptions owned by this object.
  ///
  /// Synchronous.
  void dispose() {
    stopHeartbeat();
    stopBackgroundReconnect();
  }
}

/// The connection orchestrator provider.
///
/// Final field. The value is fixed after initialization. Cached provider of
/// `ConnectionOrchestrator`. The instance lives until the container disposes or
/// overrides it. The created object is released from the provider dispose callback.
final connectionOrchestratorProvider = Provider<ConnectionOrchestrator>((ref) {
  final orch = ConnectionOrchestrator();
  ref.onDispose(orch.dispose);
  return orch;
});
