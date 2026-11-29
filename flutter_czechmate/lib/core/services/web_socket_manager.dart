import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../debug/connection_debug_log.dart';
import '../models/board_timer_state.dart';
import '../models/game_snapshot.dart';
import '../protocol/board_command_ack.dart';
import '../protocol/board_command_payload.dart';
import '../utils/game_snapshot_codec.dart';

/// Lightweight `/ws` clock tick. The board stays put; only the clocks move.
class WsClockHeartbeat {
  /// All fields are optional. A tick can carry a version and no clocks.
  const WsClockHeartbeat({this.stateVersion, this.whiteMs, this.blackMs});

  /// Board `state_version`, or null when the frame omitted it.
  final int? stateVersion;

  /// White's remaining time in milliseconds, from the heartbeat.
  final int? whiteMs;

  /// Black's remaining time in milliseconds, from the heartbeat.
  final int? blackMs;

  /// True only when both clock fields are present. Zero is a present value.
  bool get hasClocks => whiteMs != null && blackMs != null;

  /// Reads `state_version`, `white_ms`, and `black_ms`. Non-numbers become null.
  factory WsClockHeartbeat.fromJson(Map<String, dynamic> json) {
    return WsClockHeartbeat(
      stateVersion: (json['state_version'] as num?)?.toInt(),
      whiteMs: (json['white_ms'] as num?)?.toInt(),
      blackMs: (json['black_ms'] as num?)?.toInt(),
    );
  }
}

/// Kind of one decoded WebSocket text frame.
enum WsInboundKind {
  /// `type` is `heartbeat`.
  heartbeat,

  /// Command acknowledgement, detected by [SnapshotWebSocketClient.isCommandAck].
  ack,

  /// Anything else, kept as raw text for the snapshot decoder.
  snapshot,
}

/// One parsed `/ws` frame.
class WsInbound {
  const WsInbound._(this.kind, {this.heartbeat, this.ack, this.snapshotText});

  /// Which payload fields are meaningful.
  final WsInboundKind kind;

  /// Set for [WsInboundKind.heartbeat].
  final WsClockHeartbeat? heartbeat;

  /// Set for [WsInboundKind.ack].
  final Map<String, dynamic>? ack;

  /// Original text for [WsInboundKind.snapshot]. Not re-parsed here.
  final String? snapshotText;

  /// Classifies [text].
  ///
  /// Throws [FormatException] when [text] is not JSON. A JSON object with
  /// `type: heartbeat` is a heartbeat. An object that
  /// [SnapshotWebSocketClient.isCommandAck] accepts is an ack. Every other
  /// JSON value, including arrays, is a snapshot whose text is [text].
  static WsInbound parse(String text) {
    final parsed = jsonDecode(text);
    if (parsed is Map) {
      final map = Map<String, dynamic>.from(parsed);
      if (map['type'] == 'heartbeat') {
        return WsInbound._(
          WsInboundKind.heartbeat,
          heartbeat: WsClockHeartbeat.fromJson(map),
        );
      }
      if (SnapshotWebSocketClient.isCommandAck(map)) {
        return WsInbound._(WsInboundKind.ack, ack: map);
      }
    }
    return WsInbound._(WsInboundKind.snapshot, snapshotText: text);
  }
}

/// What a heartbeat may do to the session without replacing the board.
enum HeartbeatDisposition {
  /// Patch the clocks and keep the current board.
  updateClocks,

  /// `state_version` moved forward, or arrived before any version was known.
  requestSnapshot,

  /// The tick is older than the session. Clocks are left as they were.
  ignoreStale,
}

/// Decision from [applyHeartbeatClock], plus the timer to store.
class HeartbeatApplyResult {
  /// [timer] is null when the caller should not touch the clock.
  const HeartbeatApplyResult(this.disposition, this.timer);

  /// What the session should do with this tick.
  final HeartbeatDisposition disposition;

  /// Clock to keep. For [HeartbeatDisposition.requestSnapshot] this is null.
  ///
  /// For [HeartbeatDisposition.ignoreStale] it is the timer that was passed in.
  final BoardTimerState? timer;
}

/// Decides whether a heartbeat may patch clocks or must refresh the board.
///
/// A newer [WsClockHeartbeat.stateVersion] than [knownVersion], or a version
/// arriving while [knownVersion] is null, returns
/// [HeartbeatDisposition.requestSnapshot] and a null timer. An older version
/// returns [HeartbeatDisposition.ignoreStale] with the original [timer].
/// Equal versions, or a tick with no version, copy [beat]'s clock fields onto
/// [timer] when both clocks are present. A null [timer] or a tick without
/// both clocks returns [HeartbeatDisposition.updateClocks] and the original
/// timer, so the caller does not invent a clock. Synchronous.
HeartbeatApplyResult applyHeartbeatClock({
  required BoardTimerState? timer,
  required int? knownVersion,
  required WsClockHeartbeat beat,
}) {
  final incoming = beat.stateVersion;
  if (incoming != null && knownVersion != null && incoming > knownVersion) {
    return const HeartbeatApplyResult(HeartbeatDisposition.requestSnapshot, null);
  }
  if (incoming != null && knownVersion != null && incoming < knownVersion) {
    return HeartbeatApplyResult(HeartbeatDisposition.ignoreStale, timer);
  }
  if (incoming != null && knownVersion == null) {
    return const HeartbeatApplyResult(HeartbeatDisposition.requestSnapshot, null);
  }
  if (timer == null || !beat.hasClocks) {
    return HeartbeatApplyResult(HeartbeatDisposition.updateClocks, timer);
  }
  return HeartbeatApplyResult(
    HeartbeatDisposition.updateClocks,
    timer.copyWith(whiteTimeMs: beat.whiteMs, blackTimeMs: beat.blackMs),
  );
}

/// `ws://host/ws` — snapshots and JSON commands with `cmd_ack` (`id` == `req`).
class SnapshotWebSocketClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  final Map<int, Completer<Map<String, dynamic>>> _waiters = {};

  /// Renews `session_claim` after `cmd_ack.code == stale`. One retry only.
  Future<void> Function()? onStaleSession;
  bool _staleRetry = false;

  /// `ws://` or `wss://` URI for `/ws` on the same host as [baseHttpUrl].
  ///
  /// `https` becomes `wss`; every other scheme becomes `ws`. The port is kept
  /// only when [baseHttpUrl] has an explicit port. A non-empty [commandToken]
  /// is placed in the `token` query parameter. Throws [FormatException] when
  /// [baseHttpUrl] is not a URI. The token is a secret and will be visible in
  /// the URI.
  static Uri websocketUriFromBase(String baseHttpUrl, {String? commandToken}) {
    final u = Uri.parse(baseHttpUrl.trim());
    final scheme = u.scheme.toLowerCase() == 'https' ? 'wss' : 'ws';
    final token = commandToken?.trim();
    return Uri(
      scheme: scheme,
      host: u.host,
      port: u.hasPort ? u.port : null,
      path: '/ws',
      queryParameters:
          (token != null && token.isNotEmpty) ? {'token': token} : null,
    );
  }

  /// True after [connect] assigns a channel, including during the handshake.
  ///
  /// False after [disconnect] or a failed handshake. It does not probe the socket.
  bool get isConnected => _channel != null;

  /// Opens `/ws`, then listens until the socket ends.
  ///
  /// Closes any previous socket first. The handshake waits up to 12 seconds.
  /// On timeout or socket error, [onError] runs, the socket is closed, and
  /// [StateError] is thrown. Later frames call [onMessageReceived], then
  /// [onSnapshot], [onHeartbeat], or [onError]. Stream failure fails pending
  /// [sendCommand] waiters and calls [onDisconnect]. A timed-out command's
  /// completer is removed from the waiter map and is not completed. Callbacks
  /// run on the socket's zone. Do not call [connect] concurrently on one client.
  Future<void> connect(
    String baseHttpUrl, {
    required void Function(GameSnapshot snap) onSnapshot,
    required void Function(Object error) onError,
    required void Function() onDisconnect,
    void Function()? onMessageReceived,
    void Function(WsClockHeartbeat beat)? onHeartbeat,
    String? commandToken,
  }) async {
    disconnect();
    final uri = websocketUriFromBase(baseHttpUrl, commandToken: commandToken);
    final ch = WebSocketChannel.connect(uri);
    _channel = ch;
    try {
      await ch.ready.timeout(const Duration(seconds: 12));
    } catch (e) {
      connDebugLog('ws handshake', '$e');
      disconnect();
      // Handshake does not require ?token=. A token is optional and only
      // authorizes later command frames. Keep the original error type so the
      // UI mapper can hide stack text (a StateError would show it verbatim).
      final Object surfaced =
          e is TimeoutException ? TimeoutException('WebSocket handshake') : e;
      onError(surfaced);
      throw surfaced;
    }
    _sub = ch.stream.listen(
      (dynamic data) {
        onMessageReceived?.call();
        _onFrame(data, onSnapshot, onError, onHeartbeat);
      },
      onError: (Object e, _) {
        connDebugLog('ws stream', '$e');
        onError(e);
        _failWaiters(e);
        onDisconnect();
      },
      onDone: () {
        _failWaiters(StateError('WebSocket closed'));
        onDisconnect();
      },
      cancelOnError: true,
    );
  }

  void _onFrame(
    dynamic data,
    void Function(GameSnapshot snap) onSnapshot,
    void Function(Object error) onError,
    void Function(WsClockHeartbeat beat)? onHeartbeat,
  ) {
    final String? text;
    if (data is String) {
      text = data;
    } else if (data is Uint8List) {
      text = utf8.decode(data, allowMalformed: true);
    } else if (data is List<int>) {
      text = utf8.decode(data, allowMalformed: true);
    } else {
      onError(StateError('Unexpected WS frame ${data.runtimeType}'));
      return;
    }
    try {
      final inbound = WsInbound.parse(text);
      switch (inbound.kind) {
        case WsInboundKind.heartbeat:
          final beat = inbound.heartbeat;
          if (beat != null) onHeartbeat?.call(beat);
          return;
        case WsInboundKind.ack:
          final map = inbound.ack;
          if (map == null) return;
          final id = BoardCommandAck.idOf(map);
          final waiter = id == null ? null : _waiters.remove(id);
          if (waiter != null && !waiter.isCompleted) {
            waiter.complete(map);
          }
          return;
        case WsInboundKind.snapshot:
          onSnapshot(GameSnapshotCodec.decodeRepairingAndNormalizing(text));
      }
    } catch (e) {
      onError(e);
    }
  }

  /// True for a `cmd_ack` object, or for a small ack-shaped map.
  ///
  /// A `channel` of `cmd_ack` matches. Otherwise the map must contain `ok`
  /// and `cmd` and must not contain `board` or `status`, so a snapshot is
  /// not treated as an ack.
  static bool isCommandAck(Map<String, dynamic> map) {
    if (map['channel'] == 'cmd_ack') return true;
    return map.containsKey('ok') &&
        map.containsKey('cmd') &&
        !map.containsKey('board') &&
        !map.containsKey('status');
  }

  /// Sends one stamped JSON command and waits until `cmd_ack.id` equals `req`.
  ///
  /// The body is forwarded as-is. A move may include `"deferred": true` so the
  /// board counts it only after the player makes the move physically.
  /// `ok: true` means the board queued the command, not that the move is legal.
  /// Throws [StateError] when the socket is down or the stamped body has no
  /// non-zero `req`. Throws [BoardCommandRejected] when `ok` is not true.
  /// Throws [BoardCommandAckTimeout] when [timeout] elapses. The waiter is
  /// removed in a `finally` and is not completed on timeout, so a late ack
  /// cannot complete it. [disconnect] completes outstanding waiters with
  /// [StateError]. Not safe to overlap with [disconnect] on the same id.
  Future<Map<String, dynamic>> sendCommand(
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final ch = _channel;
    if (ch == null) {
      throw StateError('WebSocket is not connected');
    }
    final stamped = BoardCommandPayload.stamp(body);
    final id = (stamped['req'] as num?)?.toInt();
    if (id == null || id == 0) {
      throw StateError('WS command missing req id');
    }
    final pending = Completer<Map<String, dynamic>>();
    _waiters[id] = pending;
    try {
      ch.sink.add(jsonEncode(stamped));
      final ack = await pending.future.timeout(timeout);
      if (ack['ok'] != true) {
        final code = ack['code']?.toString() ?? 'error';
        final cmdName = body['cmd']?.toString() ?? '';
        connDebugLog('cmd_ack', 'ws rejected code=$code cmd=$cmdName body=$ack');
        if (code == 'stale' &&
            cmdName != 'session_claim' &&
            !_staleRetry &&
            onStaleSession != null) {
          _staleRetry = true;
          try {
            await onStaleSession!();
            return await sendCommand(body, timeout: timeout);
          } on BoardCommandRejected {
            rethrow;
          } catch (e) {
            connDebugLog('cmd_ack', 'ws session_claim after stale failed: $e');
            throw BoardCommandRejected('stale');
          } finally {
            _staleRetry = false;
          }
        }
        throw BoardCommandRejected(code);
      }
      return ack;
    } on TimeoutException {
      throw BoardCommandAckTimeout(id);
    } finally {
      _waiters.remove(id);
    }
  }

  void _failWaiters(Object error) {
    for (final waiter in _waiters.values) {
      if (!waiter.isCompleted) {
        waiter.completeError(error);
      }
    }
    _waiters.clear();
  }

  /// Fails pending command waiters, cancels the listen subscription, and closes the sink.
  ///
  /// Safe to call when already disconnected. Close errors are logged and
  /// swallowed. Does not wait for the subscription cancel to finish.
  void disconnect() {
    _failWaiters(StateError('WebSocket disconnected'));
    _sub?.cancel();
    _sub = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        ch.sink.close();
      } catch (e) {
        connDebugLog('ws close', '$e');
      }
    }
  }
}
