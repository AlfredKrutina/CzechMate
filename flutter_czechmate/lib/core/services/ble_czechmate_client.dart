import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../constants/app_environment.dart';
import '../debug/connection_debug_log.dart';
import '../models/board_firmware_models.dart';
import '../models/game_snapshot.dart';
import '../protocol/board_command_ack.dart';
import '../protocol/board_command_payload.dart';
import '../protocol/board_pairing.dart';
import '../utils/game_snapshot_codec.dart';
import 'ble_link_exception.dart';

/// GATT UUID z `CZECHMATEBLEUUIDs.swift` / `ble_task.c`.
final Guid czechmateServiceGuid = Guid('A0B40001-9267-4AB6-BDCC-E8336F8A8D9E');
final Guid snapshotCharacteristicGuid =
    Guid('A0B40002-9267-4AB6-BDCC-E8336F8A8D9E');
final Guid commandCharacteristicGuid =
    Guid('A0B40003-9267-4AB6-BDCC-E8336F8A8D9E');
final Guid networkCharacteristicGuid =
    Guid('A0B40004-9267-4AB6-BDCC-E8336F8A8D9E');
final Guid commandAckCharacteristicGuid =
    Guid('A0B40005-9267-4AB6-BDCC-E8336F8A8D9E');

bool _uuidMatch(Guid a, Guid b) =>
    a.toString().toLowerCase() == b.toString().toLowerCase();

bool _isBleTransportDropped(Object e) {
  if (e is BleLinkException) return e.kind == BleLinkFailure.disconnected;
  final msg = '$e'.toLowerCase();
  if (e is FlutterBluePlusException && e.code == 6) return true;
  return msg.contains('disconnect') ||
      msg.contains('not connected') ||
      msg.contains('gone');
}

bool _isRetryableGattWrite(Object e) {
  if (e is FlutterBluePlusException) {
    // iOS CoreBluetooth CBATTError (raw values reported by FlutterBluePlus):
    // 5 insufficientAuthentication, 8 insufficientAuthorization (OTA before SMP),
    // — also often "prepare queue" for long entries;
    // 15 insufficientEncryption
    // 14: Linux ATT retry
    if (e.code == 5 ||
        e.code == 8 ||
        e.code == 14 ||
        e.code == 15) {
      return true;
    }
    final d = e.description?.toUpperCase() ?? '';
    return d.contains('UNLIKELY') ||
        d.contains('BUSY') ||
        d.contains('PREPARE QUEUE') ||
        d.contains('INSUFFICIENT ENCRYPTION') ||
        d.contains('ENCRYPTION IS INSUFFICIENT') ||
        d.contains('INSUFFICIENT AUTHENTICATION') ||
        d.contains('AUTHORIZATION IS INSUFFICIENT') ||
        d.contains('INSUFFICIENT AUTHORIZATION');
  }
  return false;
}

/// BLE OTA diagnostics (iOS code 8 often insufficientAuthorization / prepare queue).
void _logBleOtaChunkWriteFailure(
  Object e, {
  required int chunkIndex,
  required int attempt,
  required bool willRethrow,
}) {
  if (!AppEnvironment.staging && !(kDebugMode && willRethrow)) {
    return;
  }
  final sb = StringBuffer(
    'BLE OTA GATT write chunk=$chunkIndex attempt=${attempt + 1}'
    '${willRethrow ? ' (giving up)' : ''}: ',
  );
  if (e is FlutterBluePlusException) {
    sb.write('FBP code=${e.code} description=${e.description}; ');
  }
  sb.write('$e');
  sb.write(
    ' | ESP: look in UART for "OTA BLE chunk rejected: link not encrypted" → bonding/encryption.',
  );
  debugPrint(sb.toString());
}

/// IEEE CRC-32 (same as `esp_crc32_le(0, payload)`).
int crc32Le(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final b in data) {
    crc ^= b & 0xff;
    for (var i = 0; i < 8; i++) {
      final mask = -(crc & 1);
      crc = (crc >> 1) ^ (0xEDB88320 & mask);
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// BLE snapshot notify + chunk adding (`appendChunk` in Swift).
class BleCzechmateClient {
  BluetoothDevice? _device;
  bool get isConnected => _device?.isConnected ?? false;
  BluetoothCharacteristic? _snapChar;
  BluetoothCharacteristic? _cmdChar;
  BluetoothCharacteristic? _ackChar;
  BluetoothCharacteristic? _networkChar;
  StreamSubscription<List<int>>? _valueSub;
  StreamSubscription<List<int>>? _ackSub;
  StreamSubscription<List<int>>? _netSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  /// Catching `disconnected` only after GATT setup is complete — otherwise iOS/SMP will often strip the UI before `discoverServices`.
  void Function(Object)? _onDisconnectError;
  final _assembler = _BleChunkAssembler();

  /// One GATT write queue — commands and OTA `OB` chunks share it.
  Future<void> _cmdWriteTail = Future<void>.value();
  int _queueDepth = 0;
  void Function(GameSnapshot snap)? _onSnapshot;
  void Function(Object error)? _onStreamError;
  void Function(List<int> raw)? _onNetworkNotify;
  void Function(String token)? _onCommandToken;
  bool _requestPairToken = false;
  bool _receivedTokenThisSession = false;

  /// Set after [prepareEncryptedBleLink] sees an encrypted link. Cleared on disconnect.
  bool _secureLinkReady = false;

  /// Game, puzzle, hint, and `wifi_survey` stay on an open ATT write.
  /// OTA, STA credentials, AP toggle, and factory reset need SMP.
  static const Set<String> _encryptedCommands = {
    'ota_start',
    'ota_ble_begin',
    'ota_ble_abort',
    'ota_ble_status',
    'wifi_sta_config',
    'wifi_sta_ip_block',
    'wifi_ap_set',
    'factory_reset',
  };

  final Map<int, Completer<Map<String, dynamic>>> _ackWaiters = {};

  /// Renews `session_claim` after `cmd_ack.code == stale`. One retry only.
  Future<void> Function()? onStaleSession;
  bool _staleRetry = false;

  /// Called when a command ack does not arrive. The caller should read a
  /// snapshot and must not send the same move again.
  void Function()? onAckTimeout;

  static const Duration _kMinGapBetweenBleCmdWrites =
      Duration(milliseconds: 100);

  BluetoothDevice? get device => _device;

  Future<void> disconnect() async {
    final prev = _device?.remoteId.str;
    connDebugLog('BLE stack disconnect()', prev ?? '(no device)');
    _onDisconnectError = null;
    for (final waiter in _ackWaiters.values) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('BLE disconnected'));
      }
    }
    _ackWaiters.clear();
    await _valueSub?.cancel();
    await _ackSub?.cancel();
    await _netSub?.cancel();
    await _connSub?.cancel();
    _valueSub = null;
    _ackSub = null;
    _netSub = null;
    _connSub = null;
    _snapChar = null;
    _cmdChar = null;
    _ackChar = null;
    _networkChar = null;
    if (_device != null && _device!.isConnected) {
      await _device!.disconnect();
    }
    _device = null;
    _onSnapshot = null;
    _onStreamError = null;
    _onNetworkNotify = null;
    _onCommandToken = null;
    _requestPairToken = false;
    _receivedTokenThisSession = false;
    _secureLinkReady = false;
    _assembler.reset();
    _queueDepth = 0;
    _cmdWriteTail = Future<void>.value();
  }

  void _attachDisconnectListener() {
    _connSub?.cancel();
    _connSub = null;
    final d = _device;
    final handler = _onDisconnectError;
    if (d == null || handler == null) {
      return;
    }
    _connSub = d.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected) {
        connDebugLog(
          'BLE connectionState → disconnected',
          'remoteId=${d.remoteId.str}',
        );
        handler(StateError('Bluetooth disconnected'));
      }
    });
  }

  Future<List<BluetoothService>> _discoverServicesRobust(
      BluetoothDevice device) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      connDebugLog('discoverServices', 'single attempt (non-iOS)');
      return device.discoverServices();
    }
    Object? lastErr;
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        if (!device.isConnected) {
          throw StateError('Bluetooth disconnected');
        }
        final list = await device.discoverServices();
        connDebugLog(
          'discoverServices OK',
          'iOS attempt=${attempt + 1} services=${list.length}',
        );
        return list;
      } catch (e) {
        lastErr = e;
        connDebugLog(
          'discoverServices error',
          'iOS attempt=${attempt + 1}/4 ${connBleErrorDetail(e)}',
        );
        if (attempt == 3) {
          rethrow;
        }
        await Future<void>.delayed(
          Duration(milliseconds: 320 + attempt * 220),
        );
      }
    }
    throw lastErr ?? StateError('discoverServices failed');
  }

  /// [onNetworkNotify] — firmware sends notifications to network char when STA/IP changes (`ble_task_push_network_info`).
  Future<void> connect(
    BluetoothDevice device, {
    required void Function(GameSnapshot snap) onSnapshot,
    required void Function(Object error) onError,
    void Function(List<int> raw)? onNetworkNotify,
    void Function(String token)? onCommandToken,
    bool requestPairToken = false,
  }) async {
    connDebugLog(
      'GATT session start',
      'remoteId=${device.remoteId.str} platformName="${device.platformName}"',
    );
    await disconnect();
    _device = device;
    _onDisconnectError = onError;
    _onSnapshot = onSnapshot;
    _onStreamError = onError;
    _onNetworkNotify = onNetworkNotify;
    _onCommandToken = onCommandToken;
    _requestPairToken = requestPairToken;
    try {
      connDebugLog('GAP device.connect()', 'timeout=15s');
      await device.connect(timeout: const Duration(seconds: 15));
      connDebugLog(
        'GAP device.connect done',
        'isConnected=${device.isConnected}',
      );
      /* iOS: short delay for link settle; SMP on the board is deferred (~1.8 s),
       * so GATT discovery can start earlier than the previous 1350 ms + SMP together. */
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        connDebugLog('iOS delay before discoverServices', '600ms');
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
      final services = await _discoverServicesRobust(device);
      try {
        await device.requestMtu(517);
        connDebugLog('requestMtu', '517');
      } catch (e) {
        connDebugLog('requestMtu skipped', connBleErrorDetail(e));
      }
      BluetoothCharacteristic? snapChar;
      BluetoothCharacteristic? ackChar;
      for (final svc in services) {
        if (!_uuidMatch(svc.uuid, czechmateServiceGuid)) continue;
        for (final c in svc.characteristics) {
          if (_uuidMatch(c.uuid, snapshotCharacteristicGuid)) snapChar = c;
          if (_uuidMatch(c.uuid, commandCharacteristicGuid)) _cmdChar = c;
          if (_uuidMatch(c.uuid, networkCharacteristicGuid)) _networkChar = c;
          if (_uuidMatch(c.uuid, commandAckCharacteristicGuid)) ackChar = c;
        }
      }
      _ackChar = ackChar;
      if (snapChar == null) {
        connDebugLog(
          'GATT session FAILED',
          'missing snapshot characteristic (service UUID not found?)',
        );
        await disconnect();
        throw StateError('Missing GATT snapshot characteristic');
      }
      _snapChar = snapChar;
      _assembler.reset();
      /* READ before enabling notify — otherwise CM chunks hit an empty assembler
       * in parallel with READ and can corrupt the sequence behind the scenes.
       * iOS often returns only a JSON slice from READ (~MTU) → FormatException; the first
       * valid state still arrives via notify. */
      if (defaultTargetPlatform != TargetPlatform.iOS) {
        try {
          final initialSnap = await readSnapshot();
          onSnapshot(initialSnap);
          connDebugLog('readSnapshot after connect', 'OK');
        } catch (e) {
          connDebugLog(
            'readSnapshot after connect failed → relying on notify',
            connBleErrorDetail(e),
          );
        }
      } else {
        connDebugLog(
          'readSnapshot after connect',
          'skipped on iOS (shortened READ → notify only)',
        );
      }
      await _listenDataPlane();
      _attachDisconnectListener();
      connDebugLog(
        'GATT session ready',
        'network notify=${_networkChar != null && onNetworkNotify != null}',
      );
    } catch (e, st) {
      connDebugLog('GATT session FAILED', connBleErrorDetail(e));
      if (kDebugMode || AppEnvironment.staging) {
        debugPrint('[czechmate][conn] stackTrace: $st');
      }
      await disconnect();
      rethrow;
    }
  }

  /// Parses a network GATT value. A value longer than the ATT payload is cut
  /// on iOS (`jsonDecode` then fails and the STA address is dropped). When the
  /// prefix still contains `"sta_ip"`, the fields are read without a full
  /// document. Non-IPv4 placeholders (`Not connected`) become null.
  static BleNetworkInfo? tryParseNetworkJson(List<int> raw) {
    if (raw.isEmpty) return null;
    final text = utf8.decode(raw, allowMalformed: true);
    Map<String, dynamic>? map;
    try {
      final parsed = jsonDecode(text);
      if (parsed is Map) {
        map = Map<String, dynamic>.from(parsed);
      }
    } catch (_) {
      map = _salvageNetworkMap(text);
    }
    if (map == null) return null;
    return _networkInfoFromMap(map);
  }

  static final RegExp _networkStringField = RegExp(
    r'"([A-Za-z0-9_]+)"\s*:\s*"((?:\\.|[^"\\])*)"',
  );
  static final RegExp _networkBoolField = RegExp(
    r'"([A-Za-z0-9_]+)"\s*:\s*(true|false)',
  );

  static const Set<String> _networkKeys = {
    'sta_ip',
    'sta_connected',
    'sta_ssid',
    'ap_ip',
    'ap_ssid',
    'ap_active',
    'online',
    'mdns_host',
  };

  static Map<String, dynamic>? _salvageNetworkMap(String text) {
    if (!text.contains('"sta_') &&
        !text.contains('"ap_') &&
        !text.contains('"online"')) {
      return null;
    }
    final out = <String, dynamic>{};
    for (final m in _networkStringField.allMatches(text)) {
      out[m.group(1)!] = m.group(2)!;
    }
    for (final m in _networkBoolField.allMatches(text)) {
      out.putIfAbsent(m.group(1)!, () => m.group(2) == 'true');
    }
    if (!out.keys.any(_networkKeys.contains)) return null;
    return out;
  }

  static bool _jsonBool(dynamic value) {
    if (value is bool) return value;
    if (value is String) return value.toLowerCase() == 'true';
    return false;
  }

  static String? _ipv4OrNull(String? raw) {
    if (raw == null) return null;
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.toLowerCase() == 'not connected') return null;
    final parts = s.split('.');
    if (parts.length != 4) return null;
    for (final part in parts) {
      final v = int.tryParse(part);
      if (v == null || v < 0 || v > 255) return null;
    }
    return s;
  }

  static BleNetworkInfo? _networkInfoFromMap(Map<String, dynamic> parsed) {
    if (!parsed.keys.any(_networkKeys.contains)) return null;
    final staIp = _ipv4OrNull(parsed['sta_ip']?.toString());
    final apIpRaw = _ipv4OrNull(parsed['ap_ip']?.toString()) ?? '';
    final staSsid = parsed['sta_ssid']?.toString().trim();
    final hasStaConnected = parsed.containsKey('sta_connected');
    final staConnected = hasStaConnected
        ? _jsonBool(parsed['sta_connected'])
        : staIp != null;
    final hasOnline = parsed.containsKey('online');
    final online = hasOnline
        ? _jsonBool(parsed['online'])
        : staConnected && staIp != null;
    final hasApActive = parsed.containsKey('ap_active');
    final bool apActive;
    if (hasApActive) {
      apActive = _jsonBool(parsed['ap_active']);
    } else {
      apActive = apIpRaw.isNotEmpty;
    }
    final apIp = apActive && apIpRaw.isNotEmpty
        ? apIpRaw
        : (apActive ? '192.168.4.1' : null);
    final apSsid = parsed['ap_ssid']?.toString().trim();
    final mdnsHost = parsed['mdns_host']?.toString().trim();
    return BleNetworkInfo(
      staIp: staIp,
      apIp: apIp,
      staSsid: (staSsid == null || staSsid.isEmpty) ? null : staSsid,
      staConnected: staConnected,
      online: online,
      apActive: apActive,
      apSsid: (apSsid == null || apSsid.isEmpty) ? null : apSsid,
      mdnsHost: (mdnsHost == null || mdnsHost.isEmpty) ? null : mdnsHost,
    );
  }

  /// Restores GATT after a line drop and on every BLE fallback.
  /// Re-subscribes snapshot (`…0002`), network (`…0004`) and cmd_ack (`…0005`).
  /// Never GATT-READs the snapshot (iOS returns a truncated JSON slice).
  Future<void> ensureGattReadyForCommands() async {
    final d = _device;
    if (d == null) {
      connDebugLog('ensureGattReady', 'error: device null');
      throw StateError('BLE device not set');
    }
    connDebugLog(
      'ensureGattReady start',
      'remoteId=${d.remoteId.str} isConnected=${d.isConnected}',
    );
    var iosDelayAfterLink = false;
    if (!d.isConnected) {
      connDebugLog('ensureGattReady', 'device.connect 20s');
      await d.connect(timeout: const Duration(seconds: 20));
      iosDelayAfterLink = defaultTargetPlatform == TargetPlatform.iOS;
    }
    if (iosDelayAfterLink) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    final services = await _discoverServicesRobust(d);
    try {
      await d.requestMtu(517);
    } catch (e) {
      connDebugLog('ensureGattReady requestMtu', connBleErrorDetail(e));
    }
    BluetoothCharacteristic? snapChar;
    BluetoothCharacteristic? cmdChar;
    BluetoothCharacteristic? netChar;
    BluetoothCharacteristic? ackChar;
    for (final svc in services) {
      if (!_uuidMatch(svc.uuid, czechmateServiceGuid)) continue;
      for (final c in svc.characteristics) {
        if (_uuidMatch(c.uuid, snapshotCharacteristicGuid)) snapChar = c;
        if (_uuidMatch(c.uuid, commandCharacteristicGuid)) cmdChar = c;
        if (_uuidMatch(c.uuid, networkCharacteristicGuid)) netChar = c;
        if (_uuidMatch(c.uuid, commandAckCharacteristicGuid)) ackChar = c;
      }
    }
    if (cmdChar == null || snapChar == null) {
      connDebugLog(
        'ensureGattReady FAIL',
        'cmd=${cmdChar != null} snapshot=${snapChar != null} ack=${ackChar != null}',
      );
      throw StateError('BLE command or snapshot characteristic not found');
    }
    _snapChar = snapChar;
    _cmdChar = cmdChar;
    _ackChar = ackChar;
    _networkChar = netChar;
    await _listenDataPlane();
    _attachDisconnectListener();
    connDebugLog(
      'ensureGattReady OK',
      'snapshot+cmd+ack+net resubscribed ack=${ackChar != null} net=${netChar != null}',
    );
  }

  Future<void> _listenDataPlane() async {
    final onSnapshot = _onSnapshot;
    final onError = _onStreamError;
    if (onSnapshot == null || onError == null) {
      throw StateError('BLE notify callbacks are not set');
    }
    await _valueSub?.cancel();
    await _ackSub?.cancel();
    await _netSub?.cancel();
    _valueSub = null;
    _ackSub = null;
    _netSub = null;

    final snapChar = _snapChar;
    if (snapChar == null) {
      throw StateError('BLE snapshot characteristic not found');
    }
    await snapChar.setNotifyValue(true);
    _valueSub = snapChar.onValueReceived.listen(
      (List<int> raw) {
        try {
          final complete = _assembler.push(Uint8List.fromList(raw));
          if (complete == null) return;
          onSnapshot(GameSnapshotCodec.decodeBytes(complete));
        } catch (e) {
          onError(e);
        }
      },
      onError: onError,
    );

    final ackChar = _ackChar;
    if (ackChar != null) {
      await ackChar.setNotifyValue(true);
      _ackSub = ackChar.onValueReceived.listen((raw) {
        final token = commandTokenFromAck(raw);
        if (token != null) {
          _receivedTokenThisSession = true;
          connDebugLog('pairing token', 'cmd_ack paired');
          _onCommandToken?.call(token);
          return;
        }
        final ack = BoardCommandAck.tryParse(raw);
        final ackId = ack == null ? null : BoardCommandAck.idOf(ack);
        if (ack != null && ackId != null) {
          final waiter = _ackWaiters.remove(ackId);
          if (waiter != null && !waiter.isCompleted) {
            waiter.complete(ack);
          }
        }
        if (AppEnvironment.staging) {
          final text = utf8.decode(raw, allowMalformed: true);
          if (text.contains('not_pairing') || text.contains('board_busy')) {
            connDebugLog('pairing ack', text);
          }
        }
      }, onError: onError);
      if (_requestPairToken) {
        unawaited(_pokePairToken());
      }
    } else {
      connDebugLog('gatt notify', 'cmd_ack characteristic missing');
    }

    final netChar = _networkChar;
    final onNetwork = _onNetworkNotify;
    if (netChar != null &&
        onNetwork != null &&
        (netChar.properties.notify || netChar.properties.indicate)) {
      await netChar.setNotifyValue(true);
      _netSub = netChar.onValueReceived.listen(onNetwork, onError: onError);
    } else if (netChar == null) {
      connDebugLog('gatt notify', 'network characteristic missing');
    }
  }

  /// Serializes every GATT write, including OTA chunks. Re-entrant so a
  /// transfer that already holds the queue can send `ota_ble_begin`.
  Future<T> _runOnWriteQueue<T>(Future<T> Function() action) async {
    if (_queueDepth > 0) {
      return action();
    }
    final prev = _cmdWriteTail;
    final done = Completer<void>();
    _cmdWriteTail = done.future;
    try {
      try {
        await prev;
      } catch (e) {
        connDebugLog('ble write queue', 'previous write failed: $e');
      }
      _queueDepth++;
      return await action();
    } finally {
      _queueDepth--;
      if (!done.isCompleted) done.complete();
    }
  }

  /// OTA, `wifi_sta_config`, and `factory_reset` need an encrypted link.
  /// iOS answers an early write with CBATTError 8. This waits for SMP instead
  /// of surfacing that code. Game commands must not call it.
  Future<void> prepareEncryptedBleLink() async {
    if (_secureLinkReady) return;
    await ensureGattReadyForCommands();
    final d = _device;
    if (d == null) {
      throw StateError('BLE device not set');
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await d.createBond(timeout: 75);
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 450));
      _secureLinkReady = true;
      return;
    }

    if (defaultTargetPlatform != TargetPlatform.iOS) {
      await Future<void>.delayed(const Duration(milliseconds: 280));
      _secureLinkReady = true;
      return;
    }

    for (var i = 0; i < 42; i++) {
      try {
        final st = await fetchOtaBleStatus(
          responseTimeout: const Duration(seconds: 4),
        );
        if (st != null) {
          _secureLinkReady = true;
          return;
        }
      } catch (e) {
        if (e is BleLinkException &&
            e.kind == BleLinkFailure.disconnected &&
            i > 2) {
          rethrow;
        }
        if (e is BleLinkException) {
          await Future<void>.delayed(Duration(milliseconds: 260 + i * 22));
          continue;
        }
        if (!_isRetryableGattWrite(e) &&
            !_isBleTransportDropped(e) &&
            i > 4) {
          throw const BleLinkException(BleLinkFailure.pairingRequired);
        }
      }
      await Future<void>.delayed(Duration(milliseconds: 260 + i * 22));
    }
    throw const BleLinkException(BleLinkFailure.pairingRequired);
  }

  static bool _commandNeedsEncryptedLink(String? cmd) =>
      cmd != null && _encryptedCommands.contains(cmd);

  Object _userBleError(Object e, {required bool sensitive}) {
    if (e is BleLinkException ||
        e is StateError ||
        e is BoardCommandRejected ||
        e is BoardCommandAckTimeout ||
        e is TimeoutException) {
      return e;
    }
    if (e is FlutterBluePlusException) {
      final desc = (e.description ?? '').toLowerCase();
      final auth = e.code == 5 ||
          e.code == 8 ||
          e.code == 15 ||
          desc.contains('author') ||
          desc.contains('encrypt');
      if (e.code == 6 || _isBleTransportDropped(e)) {
        return const BleLinkException(BleLinkFailure.disconnected);
      }
      if (auth && sensitive) {
        _secureLinkReady = false;
        return const BleLinkException(BleLinkFailure.pairingRequired);
      }
      return const BleLinkException(BleLinkFailure.writeRejected);
    }
    if (_isBleTransportDropped(e)) {
      return const BleLinkException(BleLinkFailure.disconnected);
    }
    return const BleLinkException(BleLinkFailure.writeRejected);
  }

  Future<void> _pokePairToken() async {
    await Future<void>.delayed(const Duration(seconds: 4));
    if (_receivedTokenThisSession || !isConnected) {
      connDebugLog(
        'pairing',
        'skipping pair_token (tokenAlreadyReceived=$_receivedTokenThisSession connected=$isConnected)',
      );
      return;
    }
    try {
      await _writeCmd(const {'cmd': 'pair_token'}, waitForAck: false);
      connDebugLog('pairing', 'requested pair_token');
    } catch (e) {
      connDebugLog('pairing', 'pair_token write failed: $e');
    }
  }

  Future<void> _writeCmd(
    Map<String, dynamic> cmd, {
    bool waitForAck = true,
    bool? secure,
  }) async {
    final needsSecure = secure ?? _commandNeedsEncryptedLink(cmd['cmd']?.toString());
    if (needsSecure) {
      await prepareEncryptedBleLink();
    }
    return _runOnWriteQueue(() async {
      if (_cmdChar == null) {
        throw StateError('Not connected or missing cmdChar');
      }
      final stamped = BoardCommandPayload.stamp(cmd);
      final id = (stamped['req'] as num?)?.toInt();
      final bytes = utf8.encode(jsonEncode(stamped));
      Completer<Map<String, dynamic>>? pending;
      if (waitForAck && id != null && id != 0) {
        pending = Completer<Map<String, dynamic>>();
        _ackWaiters[id] = pending;
      }
      try {
        await Future<void>.delayed(_kMinGapBetweenBleCmdWrites);
        await _writeCmdBytesWithRetries(bytes, sensitive: needsSecure);
        if (pending != null && id != null) {
          try {
            final ack = await pending.future.timeout(
              const Duration(milliseconds: 900),
            );
            if (ack['ok'] != true) {
              final code = ack['code']?.toString() ?? 'error';
              final cmdName = cmd['cmd']?.toString() ?? '';
              connDebugLog(
                'cmd_ack',
                'rejected code=$code cmd=$cmdName body=$ack',
              );
              if (code == 'stale' &&
                  cmdName != 'session_claim' &&
                  !_staleRetry &&
                  onStaleSession != null) {
                _staleRetry = true;
                try {
                  await onStaleSession!();
                  return await _writeCmd(
                    cmd,
                    waitForAck: waitForAck,
                    secure: secure,
                  );
                } on BoardCommandRejected {
                  rethrow;
                } catch (e) {
                  connDebugLog('cmd_ack', 'session_claim after stale failed: $e');
                  throw BoardCommandRejected('stale');
                } finally {
                  _staleRetry = false;
                }
              }
              throw BoardCommandRejected(code);
            }
          } on TimeoutException {
            _ackWaiters.remove(id);
            onAckTimeout?.call();
            throw BoardCommandAckTimeout(id);
          }
        }
      } finally {
        if (id != null) _ackWaiters.remove(id);
      }
    });
  }

  Future<void> postSessionClaim({
    required int epoch,
    required String transport,
  }) {
    return _writeCmd(<String, dynamic>{
      'cmd': 'session_claim',
      'epoch': epoch,
      'transport': transport,
    });
  }

  /// Requests an immediate snapshot push over BLE GATT notify (`snapshot_now`).
  Future<void> requestSnapshotNow() {
    return _writeCmd(const {'cmd': 'snapshot_now'}, waitForAck: false);
  }

  /// One ATT PDU. A Prepare Write on iOS is reported as apple-code 8
  /// ("Authorization is insufficient") even when the characteristic is open.
  Future<void> _waitForSinglePdu(int byteLength) async {
    final d = _device;
    if (d == null) return;
    final need = byteLength + 3;
    if (d.mtuNow >= need) return;
    try {
      await d.requestMtu(517);
    } catch (_) {}
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (d.mtuNow < need && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  Future<void> _writeCmdBytesWithRetries(
    List<int> bytes, {
    required bool sensitive,
  }) async {
    await _waitForSinglePdu(bytes.length);
    final mtu = _device?.mtuNow ?? 23;
    final needsLongWrite = bytes.length > mtu - 3;
    if (bytes.length > 700) {
      throw const BleLinkException(BleLinkFailure.writeRejected);
    }
    Object? lastError;
    final maxAttempts = defaultTargetPlatform == TargetPlatform.iOS ? 4 : 3;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        await _cmdChar!.write(
          bytes,
          withoutResponse: false,
          allowLongWrite: needsLongWrite,
          timeout: 15,
        );
        if (attempt > 0 && AppEnvironment.staging) {
          debugPrint('[staging] BLE cmd OK after retry (attempt ${attempt + 1})');
        }
        return;
      } catch (e) {
        lastError = e;
        final fbp = e is FlutterBluePlusException ? e : null;
        if (fbp?.code == 6 && attempt < maxAttempts - 1) {
          _secureLinkReady = false;
          try {
            await ensureGattReadyForCommands();
          } catch (_) {}
          await Future<void>.delayed(
            Duration(milliseconds: 260 + attempt * 130),
          );
          continue;
        }
        if (!_isRetryableGattWrite(e) || attempt == maxAttempts - 1) {
          throw _userBleError(e, sensitive: sensitive);
        }
        final baseMs =
            defaultTargetPlatform == TargetPlatform.iOS ? 180 : 60;
        await Future<void>.delayed(
          Duration(milliseconds: baseMs + attempt * 120),
        );
      }
    }
    throw _userBleError(
      lastError ?? StateError('BLE write failed'),
      sensitive: sensitive,
    );
  }

  Future<void> postMove(
    String from,
    String to, {
    String? promotion,
    bool deferred = false,
  }) async {
    await _writeCmd(BoardCommandPayload.bleMove(
      from: from,
      to: to,
      promotion: promotion,
      deferred: deferred,
    ));
  }

  Future<void> postNewGame({String? fen}) async {
    await _writeCmd(BoardCommandPayload.bleNewGame(fen: fen));
  }

  /// Firmware refuses with an ATT error when no game runs or [side] is not on move.
  Future<void> postResign({required String side}) async {
    await _writeCmd(BoardCommandPayload.bleResign(side: side));
  }

  Future<void> postUndo() async => await _writeCmd({'cmd': 'undo'});

  Future<void> postDraw() async => await _writeCmd({'cmd': 'draw'});

  Future<void> postPromotion(String choice) async {
    await _writeCmd(BoardCommandPayload.blePromotion(choice));
  }

  Future<void> postTimerConfig(int type,
      {int? customMinutes, int? customIncrement}) async {
    await _writeCmd(BoardCommandPayload.bleTimerConfig(
      type: type,
      customMinutes: customMinutes,
      customIncrement: customIncrement,
    ));
  }

  Future<void> postTimerPause() async =>
      await _writeCmd({'cmd': 'timer_pause'});
  Future<void> postTimerResume() async =>
      await _writeCmd({'cmd': 'timer_resume'});
  Future<void> postTimerReset() async =>
      await _writeCmd({'cmd': 'timer_reset'});

  Future<void> postHintHighlight(String from, String to) async {
    await _writeCmd(
      BoardCommandPayload.bleHintSquares(from: from, to: to),
    );
  }

  Future<void> postHintClear() async => await _writeCmd({'cmd': 'hint_clear'});

  Future<void> postGuardClear() async => await _writeCmd({'cmd': 'guard_clear'});

  /// Parity `BLEBoardTransport.postHintHighlightDestinationOnly`.
  Future<void> postHintHighlightDestinationOnly(String toSquare) async {
    await _writeCmd(BoardCommandPayload.bleHintDestination(toSquare));
  }

  /// Parity `BLEBoardTransport.postSetupTutorial`.
  Future<void> postSetupTutorial(String action) async {
    await _writeCmd(BoardCommandPayload.bleSetupTutorial(action));
  }

  /// Parity `POST /api/game/opening` — start | cancel | hint | checkpoint_ack.
  Future<void> postOpening(Map<String, dynamic> body) async {
    await _writeCmd(BoardCommandPayload.bleOpening(body));
  }

  /// Parity `POST /api/game/puzzle` — load | start | cancel | hint.
  Future<void> postPuzzle(Map<String, dynamic> body) async {
    await _writeCmd(BoardCommandPayload.blePuzzle(body));
  }

  Future<void> postBrightness(int percent) async {
    await _writeCmd(BoardCommandPayload.bleBrightness(percent));
  }

  Future<void> postHallRest() async {
    await _writeCmd({'cmd': 'hall_rest'});
  }

  /// Parity `BLEBoardTransport.postLightCommand` / `POST /api/light/command`.
  Future<void> postLightCommand({
    required bool state,
    required int r,
    required int g,
    required int b,
  }) async {
    await _writeCmd(BoardCommandPayload.bleLightCommand(
      state: state,
      r: r,
      g: g,
      b: b,
    ));
  }

  Future<void> postLightPattern({
    required bool on,
    required int pen,
    required int ar,
    required int ag,
    required int ab,
    required int br,
    required int bg,
    required int bb,
    bool clear = false,
  }) async {
    await _writeCmd(BoardCommandPayload.bleLightPattern(
      on: on,
      pen: pen,
      ar: ar,
      ag: ag,
      ab: ab,
      br: br,
      bg: bg,
      bb: bb,
      clear: clear,
    ));
  }

  /// Parity `POST /api/light/game_mode`.
  Future<void> postLightGameMode() async {
    await _writeCmd({'cmd': 'light_game_mode'});
  }

  /// BLE form of `POST /api/system/ota`. [httpsFirmwareUrl] must be an HTTPS `.bin`.
  ///
  /// Prepares the encrypted link, then writes `ota_start`. Rejects nothing
  /// locally beyond what `_writeCmd` throws. The board downloads the file
  /// itself; this call does not upload bytes.
  Future<void> postOtaStart(String httpsFirmwareUrl) async {
    await prepareEncryptedBleLink();
    await _writeCmd(BoardCommandPayload.bleOtaStart(httpsFirmwareUrl));
  }

  /// Begin OTA stream over BLE (`ota_ble_begin`); after her chunky with magic `OB`.
  /// `"crc": true` appends a 4-byte little-endian CRC32 trailer to each chunk.
  Future<void> postOtaBleBegin(int sizeBytes, {bool crc = false}) async {
    await _writeCmd(<String, dynamic>{
      'cmd': 'ota_ble_begin',
      'size': sizeBytes,
      if (crc) 'crc': true,
    });
  }

  Future<void> postSessionRelease({required int epoch}) {
    return _writeCmd(<String, dynamic>{
      'cmd': 'session_release',
      'epoch': epoch,
    });
  }

  Future<void> postJson(Map<String, dynamic> cmd) => _writeCmd(cmd);

  Future<void> postOtaBleAbort() async {
    await _writeCmd({'cmd': 'ota_ble_abort'});
  }

  Future<void> _waitUntilBleConnected(Duration timeout) async {
    final d = _device;
    if (d == null) {
      throw StateError('BLE device not set');
    }
    if (d.isConnected) return;
    await d.connectionState
        .where((s) => s == BluetoothConnectionState.connected)
        .first
        .timeout(timeout);
  }

  /// Status of suspended / active BLE stream OTA on the board (`ota_ble_status`).
  Future<OtaBleStatus?> fetchOtaBleStatus({
    Duration responseTimeout = const Duration(seconds: 8),
  }) async {
    await ensureGattReadyForCommands();
    final ack = _ackChar;
    if (ack == null) return null;
    await ack.setNotifyValue(true);
    final completer = Completer<OtaBleStatus?>();
    late final StreamSubscription<List<int>> sub;
    sub = ack.onValueReceived.listen(
      (raw) {
        try {
          final dynamic parsed = jsonDecode(utf8.decode(raw));
          if (parsed is! Map) return;
          final map = Map<String, dynamic>.from(parsed);
          if (map['cmd'] != 'ota_ble_status') return;
          if (map['code'] == 'needs_encryption') return;
          if (!completer.isCompleted) {
            completer.complete(OtaBleStatus.fromJson(map));
          }
        } catch (_) {}
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    try {
      await _writeCmd(
        {'cmd': 'ota_ble_status'},
        waitForAck: false,
        secure: false,
      );
      return await completer.future.timeout(
        responseTimeout,
        onTimeout: () => null,
      );
    } finally {
      await sub.cancel();
    }
  }

  /// Uploads the entire `.bin` via GATT CMD — without Wi‑Fi (`OB` chunks + firmware bytes).
  ///
  /// In the event of a Bluetooth failure, the board pauses the session (up to 24 h); after reconnecting
  /// continues from the same chunk index. [onPhase]: `paused_waiting_reconnect`, `resumed`.
  Future<void> uploadFirmwareBle(
    File bin, {
    void Function(int pct)? onProgress,
    void Function(String phase)? onPhase,
  }) async {
    final len = await bin.length();
    if (len < 32 * 1024) {
      throw StateError('Firmware file too small');
    }
    await prepareEncryptedBleLink();
    final d = _device;
    if (d == null || _cmdChar == null) {
      throw StateError('BLE cmd characteristic not ready');
    }
    try {
      await d.requestMtu(517);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
    final mtu = d.mtuNow;
    /*
     * OB packet = 6 B header + payload; one GATT write must fit in one ATT value
     * of length ≤ (mtu − 3). Otherwise iOS splits Prepare Write → queue (apple-code 8, “authorization”).
     * Requirement: 6 + payload ≤ mtu − 3  ⇒  payload ≤ mtu − 9; −1 B reserve ⇒ mtu − 10.
     */
    final int singlePduPayload = mtu >= 27
        ? (mtu - 10).clamp(12, 400).toInt()
        : (mtu - 9).clamp(8, 400).toInt();
    var payloadMax = defaultTargetPlatform == TargetPlatform.iOS
        ? singlePduPayload.clamp(12, 236).toInt()
        : singlePduPayload.clamp(12, 500).toInt();
    payloadMax -= 4;
    final chunkTotal = (len + payloadMax - 1) ~/ payloadMax;
    if (chunkTotal > 65535) {
      throw StateError('Firmware too large for BLE chunk protocol');
    }

    const resumeTimeout = Duration(hours: 24);
    var transferBegun = false;
    final chunkGapMs = defaultTargetPlatform == TargetPlatform.iOS ? 55 : 0;

    Future<void> negotiateMtuLight() async {
      try {
        await d.requestMtu(517);
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 40));
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }

    RandomAccessFile? raf;
    try {
      raf = await bin.open();
      var offset = 0;
      var idx = 0;

      while (offset < len) {
        try {
          await _runOnWriteQueue(() async {
          if (!transferBegun) {
            await postOtaBleBegin(len, crc: true);
            transferBegun = true;
            if (defaultTargetPlatform == TargetPlatform.iOS) {
              await Future<void>.delayed(const Duration(milliseconds: 140));
            }
          }

          while (offset < len) {
            final take =
                payloadMax < len - offset ? payloadMax : len - offset;
            final file = raf;
            if (file == null) {
              throw StateError('Firmware file is not open');
            }
            final chunk = await file.read(take);
            if (chunk.length != take) {
              throw StateError('Unexpected EOF reading firmware');
            }
            final pkt = Uint8List(6 + chunk.length + 4);
            pkt[0] = 0x4f;
            pkt[1] = 0x42;
            pkt[2] = idx & 0xff;
            pkt[3] = (idx >> 8) & 0xff;
            pkt[4] = chunkTotal & 0xff;
            pkt[5] = (chunkTotal >> 8) & 0xff;
            pkt.setRange(6, 6 + chunk.length, chunk);
            final crc = crc32Le(chunk);
            final o = 6 + chunk.length;
            pkt[o] = crc & 0xff;
            pkt[o + 1] = (crc >> 8) & 0xff;
            pkt[o + 2] = (crc >> 16) & 0xff;
            pkt[o + 3] = (crc >> 24) & 0xff;

            for (var attempt = 0; attempt < 12; attempt++) {
              final wc = _cmdChar;
              if (wc == null) {
                throw StateError('BLE cmd characteristic not ready');
              }
              try {
                await wc.write(
                  pkt,
                  withoutResponse: false,
                  /* Single-PDU writes — no long Prepare Write on iOS. */
                  allowLongWrite: false,
                  timeout: defaultTargetPlatform == TargetPlatform.iOS ? 45 : 15,
                );
                break;
              } catch (e) {
                final fbp = e is FlutterBluePlusException ? e : null;
                final willRethrow =
                    !_isRetryableGattWrite(e) || attempt == 11;
                _logBleOtaChunkWriteFailure(
                  e,
                  chunkIndex: idx,
                  attempt: attempt,
                  willRethrow: willRethrow,
                );
                if (fbp?.code == 6 && attempt < 11) {
                  try {
                    await ensureGattReadyForCommands();
                  } catch (_) {}
                  await Future<void>.delayed(
                    Duration(milliseconds: 200 + attempt * 80),
                  );
                  continue;
                }
                if (willRethrow) {
                  throw _userBleError(e, sensitive: true);
                }
                final ios = defaultTargetPlatform == TargetPlatform.iOS;
                final code = fbp?.code ?? -1;
                /* 8 ≈ prepareQueueFull — longer pause; 5/15 ≈ auth/encryption — SMP. */
                final int baseMs;
                final int stepMs;
                if (code == 8) {
                  baseMs = ios ? 480 : 140;
                  stepMs = ios ? 200 : 100;
                } else if (code == 15 || code == 5) {
                  baseMs = ios ? 360 : 120;
                  stepMs = ios ? 160 : 90;
                } else {
                  baseMs = ios ? 100 : 40;
                  stepMs = ios ? 110 : 90;
                }
                await Future<void>.delayed(
                  Duration(milliseconds: baseMs + attempt * stepMs),
                );
              }
            }

            offset += take;
            idx++;
            onProgress?.call((offset * 100 ~/ len).clamp(0, 99));
            if (chunkGapMs > 0) {
              await Future<void>.delayed(Duration(milliseconds: chunkGapMs));
            }
          }
          });
        } catch (e) {
          if (!transferBegun || !_isBleTransportDropped(e)) {
            try {
              await postOtaBleAbort();
            } catch (_) {}
            rethrow;
          }
          onPhase?.call('paused_waiting_reconnect');
          await _waitUntilBleConnected(resumeTimeout);
          await negotiateMtuLight();
          await ensureGattReadyForCommands();
          final st = await fetchOtaBleStatus();
          final guardState = st?.ota?.state;
          if (guardState == BoardOtaState.rebooting ||
              guardState == BoardOtaState.verifying ||
              guardState == BoardOtaState.success) {
            /* Last chunk was applied; only its write response got lost in the restart. */
            return;
          }
          if (st == null || !st.session || !st.paused) {
            try {
              await postOtaBleAbort();
            } catch (_) {}
            throw StateError(
              'BLE OTA: board did not pause session (24h expiry or abort).',
            );
          }
          offset = st.bytes;
          idx = st.nextChunk;
          await raf.setPosition(offset);
          onPhase?.call('resumed');
        }
      }
    } finally {
      await raf?.close();
    }
  }

  /// Firmware `settings_auto_lamp_timeout` (`seconds`, 5..7200).
  Future<void> postAutoLampTimeout(int seconds) async {
    await _writeCmd(BoardCommandPayload.bleAutoLampTimeout(seconds));
  }

  /// Saves STA SSID/password to NVS on board and connects Wi‑Fi (`wifi_ble_prov` task).
  Future<void> postWifiStaConfig(String ssid, String password) async {
    await _writeCmd({
      'cmd': 'wifi_sta_config',
      'ssid': ssid.trim(),
      'password': password,
    });
  }

  /// NVS on board + when DHCP reject IP with blocked 3rd octet (`wifi_sta_ip_block`, encrypted BLE).
  Future<void> postWifiStaIpBlock(String thirdOctetsCsv) async {
    await ensureGattReadyForCommands();
    await _writeCmd({
      'cmd': 'wifi_sta_ip_block',
      'third_octets': thirdOctetsCsv.trim(),
    });
  }

  /// Active scan (`wifi_survey`). Open ATT write — no encrypted link.
  /// The result arrives on `cmd_ack`. Hard stop at [timeout] (default 8s),
  /// including a hung GATT write.
  Future<BleWifiSurveyResult> fetchWifiSurvey({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      return await _fetchWifiSurveyBody(timeout).timeout(timeout);
    } on TimeoutException {
      connDebugLog('wifi_survey', 'timeout ${timeout.inSeconds}s');
      return const BleWifiSurveyResult(
        ok: false,
        networks: [],
        message: 'timeout',
      );
    } catch (e) {
      connDebugLog('wifi_survey', e);
      return BleWifiSurveyResult(
        ok: false,
        networks: const [],
        message: e.toString(),
      );
    }
  }

  Future<BleWifiSurveyResult> _fetchWifiSurveyBody(Duration timeout) async {
    await ensureGattReadyForCommands().timeout(timeout);
    final ack = _ackChar;
    if (ack == null) {
      throw StateError('BLE wifi_survey: missing cmd_ack characteristic');
    }
    final completer = Completer<BleWifiSurveyResult>();
    final acc = <int>[];
    late final StreamSubscription<List<int>> sub;
    late final Timer timer;

    void completeOnce(BleWifiSurveyResult r) {
      timer.cancel();
      if (!completer.isCompleted) completer.complete(r);
    }

    sub = ack.onValueReceived.listen(
      (raw) {
        final direct = BleWifiSurveyResult.tryParse(raw);
        if (direct != null) {
          unawaited(sub.cancel());
          completeOnce(direct);
          return;
        }
        acc.addAll(raw);
        final joined = BleWifiSurveyResult.tryParse(acc);
        if (joined != null) {
          unawaited(sub.cancel());
          completeOnce(joined);
        }
      },
      onError: (Object e) {
        unawaited(sub.cancel());
        if (!completer.isCompleted) completer.completeError(e);
      },
    );

    timer = Timer(timeout, () {
      unawaited(sub.cancel());
      if (!completer.isCompleted) {
        connDebugLog('wifi_survey', 'ack timeout');
        completer.complete(
          const BleWifiSurveyResult(
            ok: false,
            networks: [],
            message: 'timeout',
          ),
        );
      }
    });

    try {
      await _writeCmd({'cmd': 'wifi_survey'}, waitForAck: false).timeout(timeout);
      return await completer.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }

  /// Enable/disable Wi‑Fi hotspot on the board (`wifi_ap_set`, encrypted BLE).
  Future<void> postWifiApSet(bool enabled) async {
    await _writeCmd({
      'cmd': 'wifi_ap_set',
      'enabled': enabled,
    });
  }

  /// One-shot GATT read of the snapshot characteristic.
  ///
  /// Mirrors the iOS `fetchNetworkInfo` path for `sta_ip`, `ap_ip`, and
  /// `online`, and uses the firmware read op on the snapshot UUID. Throws
  /// [StateError] when the characteristic is missing or the device is not
  /// connected. Does not subscribe to notifications.
  Future<GameSnapshot> readSnapshot() async {
    final c = _snapChar;
    final d = _device;
    if (c == null || d == null || !d.isConnected) {
      throw StateError('BLE snapshot read: not connected');
    }
    final raw = await c.read().timeout(
          const Duration(seconds: 28),
          onTimeout: () => throw TimeoutException('BLE snapshot read'),
        );
    if (raw.isEmpty) {
      throw StateError('BLE snapshot read: empty response');
    }
    return GameSnapshotCodec.decodeBytes(raw);
  }

  /// GATT read of the network characteristic. Retries because iOS often
  /// returns a short slice until the MTU settles; [tryParseNetworkJson] still
  /// recovers `sta_ip` from that slice when the field is in the prefix.
  Future<BleNetworkInfo?> fetchNetworkInfo() async {
    final c = _networkChar;
    final d = _device;
    if (c == null || d == null || !d.isConnected) return null;
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final raw = await c.read().timeout(const Duration(seconds: 4));
        final info = tryParseNetworkJson(raw);
        if (info != null) return info;
      } catch (e) {
        lastError = e;
        connDebugLog('fetchNetworkInfo', connBleErrorDetail(e));
      }
      await Future<void>.delayed(Duration(milliseconds: 180 + attempt * 220));
    }
    if (lastError != null) {
      connDebugLog('fetchNetworkInfo gave up', connBleErrorDetail(lastError));
    }
    return null;
  }
}

/// One network from BLE `wifi_survey`.
class BleWifiSurveyNetwork {
  const BleWifiSurveyNetwork({required this.ssid, required this.rssi});

  final String ssid;
  final int rssi;
}

/// The result of `wifi_survey` (cmd_ack JSON from the board, may arrive in multiple notifications).
class BleWifiSurveyResult {
  const BleWifiSurveyResult({
    required this.ok,
    required this.networks,
    this.message,
  });

  final bool ok;
  final List<BleWifiSurveyNetwork> networks;
  final String? message;

  static BleWifiSurveyResult? tryParse(List<int> raw) {
    if (raw.length < 8) {
      return null;
    }
    try {
      final s = utf8.decode(raw);
      final dynamic parsed = jsonDecode(s);
      if (parsed is! Map<String, dynamic>) {
        return null;
      }
      final cmd = parsed['cmd']?.toString();
      final channel = parsed['channel']?.toString();
      final isSurvey = cmd == 'wifi_survey' ||
          (channel == 'cmd_ack' && parsed.containsKey('networks'));
      if (!isSurvey) {
        return null;
      }
      final success = parsed['ok'] == true;
      if (!success) {
        return BleWifiSurveyResult(
          ok: false,
          networks: const [],
          message: parsed['message']?.toString(),
        );
      }
      final nets = <BleWifiSurveyNetwork>[];
      final arr = parsed['networks'];
      if (arr is List<dynamic>) {
        for (final x in arr) {
          if (x is Map<String, dynamic>) {
            final name = x['ssid']?.toString() ?? '';
            final r = (x['rssi'] as num?)?.toInt() ?? -100;
            if (name.isNotEmpty) {
              nets.add(BleWifiSurveyNetwork(ssid: name, rssi: r));
            }
          }
        }
      }
      return BleWifiSurveyResult(ok: true, networks: nets);
    } catch (_) {
      return null;
    }
  }

  bool hasSsid(String? ssid) {
    if (ssid == null || ssid.isEmpty) {
      return false;
    }
    for (final n in networks) {
      if (n.ssid == ssid) {
        return true;
      }
    }
    return false;
  }
}

/// Reply to `ota_ble_status` (cmd_ack JSON from board).
class OtaBleStatus {
  const OtaBleStatus({
    required this.session,
    required this.paused,
    required this.activeRx,
    required this.bytes,
    required this.total,
    required this.nextChunk,
    required this.percent,
    this.ota,
  });

  factory OtaBleStatus.fromJson(Map<String, dynamic> m) {
    return OtaBleStatus(
      session: m['session'] == true,
      paused: m['paused'] == true,
      activeRx: m['active_rx'] == true,
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
      total: (m['total'] as num?)?.toInt() ?? 0,
      nextChunk: (m['next_chunk'] as num?)?.toInt() ?? 0,
      percent: (m['percent'] as num?)?.toInt() ?? 0,
      ota: m['seq'] is num ? BoardOtaStatus.fromJson(m) : null,
    );
  }

  final bool session;
  final bool paused;
  final bool activeRx;
  final int bytes;
  final int total;
  final int nextChunk;
  final int percent;

  /// Guard state (`state`, `reason`, `confirmed`, …); `null` on legacy firmware.
  final BoardOtaStatus? ota;
}

class BleNetworkInfo {
  const BleNetworkInfo({
    required this.staIp,
    required this.apIp,
    required this.online,
    this.staSsid,
    this.staConnected = false,
    this.apActive = false,
    this.apSsid,
    this.mdnsHost,
  });

  final String? staIp;
  final String? apIp;
  /// SSID of the network to which the board is connected as a STA (from firmware JSON).
  final String? staSsid;
  final bool staConnected;
  final bool online;
  /// Hotspot plates (AP) are currently broadcasting.
  final bool apActive;
  /// Hotspot SSID from network notify (optional).
  final String? apSsid;

  /// Stable mDNS host (`czechmate-aabbcc`) when the firmware includes it.
  final String? mdnsHost;
}

class _BleChunkAssembler {
  Uint8List _buf = Uint8List(0);
  int _part = 0;
  int _total = 0;

  void reset() {
    _buf = Uint8List(0);
    _part = 0;
    _total = 0;
  }

  /// Returns complete JSON bytes or `null` (waiting for next chunk).
  List<int>? push(Uint8List data) {
    if (data.isEmpty) {
      return null;
    }
    /* READ char returns raw JSON (`{`…); notify uses CM header + chunks. */
    final bool cmChunk =
        data.length >= 4 && data[0] == 0x43 && data[1] == 0x4d;
    if (!cmChunk) {
      if (data[0] == 0x7b) {
        return data.toList();
      }
      if (AppEnvironment.staging || kDebugMode) {
        debugPrint(
          'BLE snapshot: unexpected frame without CM (len=${data.length}), ignoring',
        );
      }
      return null;
    }
    final part = data[2];
    final total = data[3];
    final payload = data.sublist(4);
    if (part < 1 || total < 1 || part > total) {
      if (AppEnvironment.staging || kDebugMode) {
        debugPrint(
          'BLE snapshot chunk: invalid part/total ($part/$total), reset',
        );
      }
      reset();
      return null;
    }
    if (part == 1) {
      _buf = Uint8List.fromList(payload);
      _part = 1;
      _total = total;
      if (total == 1) {
        final out = _buf.toList();
        reset();
        return out;
      }
      return null;
    }
    if (_total != total || _part != part - 1) {
      if (AppEnvironment.staging || kDebugMode) {
        debugPrint(
          'BLE snapshot chunk: discontinuous sequence (expected part ${_part + 1}, '
          'total=$_total; got part=$part total=$total), reset',
        );
      }
      reset();
      return null;
    }
    final merged = Uint8List(_buf.length + payload.length);
    merged.setAll(0, _buf);
    merged.setAll(_buf.length, payload);
    _buf = merged;
    _part = part;
    if (part == total) {
      final out = _buf.toList();
      reset();
      return out;
    }
    return null;
  }
}
