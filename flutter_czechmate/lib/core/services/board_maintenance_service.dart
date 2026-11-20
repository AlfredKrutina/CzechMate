import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../features/connection/board_session_notifier.dart';
import '../models/board_firmware_models.dart';
import '../models/board_timer_state.dart';
import '../models/game_snapshot.dart';
import '../models/status_models.dart';
import 'board_api_client.dart';

/// Settings and discovery HTTP that must not construct its own [BoardApiClient].
///
/// Calls go through the shared client (same API and command tokens as the
/// session). An empty URL uses the active session Wi-Fi base. An explicit URL
/// is kept so pairing, a typed manual address, and the board AP gateway are
/// not rewritten to a stale session host.
class BoardMaintenanceService {
  BoardMaintenanceService(this._ref);

  final Ref _ref;

  BoardApiClient get _api => _ref.read(boardApiClientProvider);

  String? get sessionHttpBase {
    final live = _ref.read(boardSessionNotifierProvider).wifiBaseUrl?.trim();
    if (live == null || live.isEmpty) return null;
    return live;
  }

  String _base(String requested) {
    final trimmed = requested.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final live = sessionHttpBase;
    if (live != null) return live;
    throw StateError('NO_BOARD_HTTP');
  }

  Future<EspWifiStatus> fetchWiFiStatus(String baseUrl) =>
      _api.fetchWiFiStatus(_base(baseUrl));

  Future<GameSnapshot?> fetchSnapshotIfChanged(
    String baseUrl, {
    String? ifNoneMatch,
  }) =>
      _api.fetchSnapshotIfChanged(_base(baseUrl), ifNoneMatch: ifNoneMatch);

  Future<void> postWiFiConfig(
    String baseUrl, {
    required String ssid,
    required String password,
  }) =>
      _api.postWiFiConfig(_base(baseUrl), ssid: ssid, password: password);

  Future<void> postWiFiDisconnect(String baseUrl) =>
      _api.postWiFiDisconnect(_base(baseUrl));

  Future<void> postWiFiClear(String baseUrl) =>
      _api.postWiFiClear(_base(baseUrl));

  Future<ESPMQTTStatusJSON> fetchMQTTStatus(String baseUrl) =>
      _api.fetchMQTTStatus(_base(baseUrl));

  Future<void> postMQTTConfig(
    String baseUrl,
    String host,
    int port, {
    String? username,
    String? password,
  }) =>
      _api.postMQTTConfig(
        _base(baseUrl),
        host,
        port,
        username: username,
        password: password,
      );

  Future<String> postPair(String baseUrl) => _api.postPair(_base(baseUrl));

  Future<BoardUISettingsEnvelope> fetchBoardUISettings(String baseUrl) =>
      _api.fetchBoardUISettings(_base(baseUrl));

  Future<void> postBoardUISettings(
    String baseUrl,
    BoardUISettingsEnvelope payload,
  ) =>
      _api.postBoardUISettings(_base(baseUrl), payload);

  Future<ESPDemoStatusJSON> fetchDemoStatus(String baseUrl) =>
      _api.fetchDemoStatus(_base(baseUrl));

  Future<void> postDemoConfig(
    String baseUrl, {
    required bool enabled,
    int? speedMs,
  }) =>
      _api.postDemoConfig(_base(baseUrl), enabled: enabled, speedMs: speedMs);

  Future<void> postDemoStart(String baseUrl) =>
      _api.postDemoStart(_base(baseUrl));

  Future<void> postLedGuidanceLevel(String baseUrl, int level) =>
      _api.postLedGuidanceLevel(_base(baseUrl), level);

  Future<void> postGuidedCaptureHints(String baseUrl, bool enabled) =>
      _api.postGuidedCaptureHints(_base(baseUrl), enabled);

  Future<void> postFactoryReset(String baseUrl) =>
      _api.postFactoryReset(_base(baseUrl));

  Future<FirmwareManifest> fetchFirmwareManifest(String manifestUrl) =>
      _api.fetchFirmwareManifest(manifestUrl);

  Future<BoardFirmwareInfo> fetchBoardFirmwareInfo(String baseUrl) =>
      _api.fetchBoardFirmwareInfo(_base(baseUrl));

  Future<BoardOtaStatus> fetchBoardOtaStatus(String baseUrl) =>
      _api.fetchBoardOtaStatus(_base(baseUrl));
}

final boardMaintenanceServiceProvider = Provider<BoardMaintenanceService>(
  BoardMaintenanceService.new,
);
