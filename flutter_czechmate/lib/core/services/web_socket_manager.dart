import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../debug/connection_debug_log.dart';
import '../models/game_snapshot.dart';
import '../protocol/board_command_ack.dart';
import '../protocol/board_command_payload.dart';
import '../utils/game_snapshot_codec.dart';

/// `ws://host/ws` — snapshots and JSON commands with `cmd_ack` (`id` == `req`).
class SnapshotWebSocketClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  final Map<int, Completer<Map<String, dynamic>>> _waiters = {};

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

  bool get isConnected => _channel != null;

  Future<void> connect(
    String baseHttpUrl, {
    required void Function(GameSnapshot snap) onSnapshot,
    required void Function(Object error) onError,
    required void Function() onDisconnect,
    void Function()? onMessageReceived,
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
      onError(e);
      disconnect();
      throw StateError('WebSocket handshake failed: $e');
    }
    _sub = ch.stream.listen(
      (dynamic data) {
        onMessageReceived?.call();
        _onFrame(data, onSnapshot, onError);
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
    Object? parsed;
    try {
      parsed = jsonDecode(text);
    } catch (e) {
      onError(e);
      return;
    }
    if (parsed is Map) {
      final map = Map<String, dynamic>.from(parsed);
      if (_isCommandAck(map)) {
        final id = BoardCommandAck.idOf(map);
        final waiter = id == null ? null : _waiters.remove(id);
        if (waiter != null && !waiter.isCompleted) {
          waiter.complete(map);
        }
        return;
      }
    }
    try {
      onSnapshot(GameSnapshotCodec.decodeRepairingAndNormalizing(text));
    } catch (e) {
      onError(e);
    }
  }

  static bool _isCommandAck(Map<String, dynamic> map) {
    if (map['channel'] == 'cmd_ack') return true;
    return map.containsKey('ok') &&
        map.containsKey('cmd') &&
        !map.containsKey('board') &&
        !map.containsKey('status');
  }

  /// Sends one stamped JSON command and waits until `cmd_ack.id` equals `req`.
  /// `ok: true` means the board queued the command, not that the move is legal.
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
        throw BoardCommandRejected(ack['code']?.toString() ?? 'error');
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
