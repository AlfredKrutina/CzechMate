import 'dart:convert';

import 'package:czechmate/core/services/ble_czechmate_client.dart';
import 'package:czechmate/core/services/ble_link_exception.dart';
import 'package:czechmate/core/services/web_socket_manager.dart';
import 'package:czechmate/core/utils/user_facing_error_message.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cs = lookupAppLocalizations(const Locale('cs'));

  test('truncated network JSON still yields sta_ip', () {
    const full =
        '{"sta_connected":true,"sta_ip":"192.168.1.50","sta_ssid":"Home",'
        '"ap_ip":"192.168.4.1","ap_ssid":"CZECHMATE","ap_active":true,'
        '"online":true,"mdns_host":"czechmate-aabbcc","sta_rssi":-40,'
        '"free_heap":200000,"ble_interval_ms":7.50,"ble_drops":0}';
    final cut = utf8.encode(full.substring(0, 96));
    final info = BleCzechmateClient.tryParseNetworkJson(cut);
    expect(info, isNotNull);
    expect(info!.staIp, '192.168.1.50');
    expect(info.staConnected, isTrue);
    expect(info.online, isTrue);
  });

  test('Not connected is not a usable sta_ip', () {
    final raw = utf8.encode(
      '{"sta_connected":false,"sta_ip":"Not connected","online":false,'
      '"ap_ip":"192.168.4.1","ap_active":true}',
    );
    final info = BleCzechmateClient.tryParseNetworkJson(raw);
    expect(info!.staIp, isNull);
    expect(info.online, isFalse);
    expect(info.apIp, '192.168.4.1');
  });

  test('apple-code 8 never reaches the Czech summary', () {
    final raw = FlutterBluePlusException(
      ErrorPlatform.apple,
      'writeCharacteristic',
      8,
      'Authorization is insufficient',
    );
    final text = userFacingErrorSummary(cs, raw);
    expect(text, cs.userFacingErrBlePairingRequired);
    expect(text.contains('apple-code'), isFalse);
    expect(text.contains('FlutterBluePlus'), isFalse);

    final wrapped = userFacingErrorSummary(cs, StateError(raw.toString()));
    expect(wrapped.contains('apple-code'), isFalse);
    expect(wrapped.contains('writeCharacteristic'), isFalse);
  });

  test('open-command failure is not a pairing prompt', () {
    const rejected = BleLinkException(BleLinkFailure.writeRejected);
    final text = bleUserFacingError(cs, rejected);
    expect(text, cs.userFacingErrBleCommandRejected);
    expect(text.contains('párov'), isFalse);
  });

  test('websocket URI keeps the token optional', () {
    final open = SnapshotWebSocketClient.websocketUriFromBase(
      'http://192.168.1.50',
    );
    expect(open.toString(), 'ws://192.168.1.50/ws');
    expect(open.queryParameters, isEmpty);

    final authed = SnapshotWebSocketClient.websocketUriFromBase(
      'http://192.168.1.50',
      commandToken: 'ab' * 32,
    );
    expect(authed.path, '/ws');
    expect(authed.queryParameters['token'], 'ab' * 32);
  });
}
