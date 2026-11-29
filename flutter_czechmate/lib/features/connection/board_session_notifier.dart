import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app_providers.dart';
import '../../core/constants/app_environment.dart';
import '../../core/debug/connection_debug_log.dart';
import '../../core/platform/flutter_blue_plus_host_supported.dart';
import '../../core/localization/locale_bridge.dart';
import '../../core/models/board_timer_state.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/models/game_status_models.dart';
import '../../core/models/board_firmware_models.dart';
import '../../core/models/status_models.dart' hide TimerConfigPart;
import 'connection_orchestrator.dart';
import '../../core/services/ble_czechmate_client.dart';
import '../../core/services/ble_link_exception.dart';
import '../../core/services/board_api_client.dart';
import '../../core/services/board_api_exception.dart';
import '../../core/services/mock_board_simulator.dart';
import '../../core/services/prefs_repository.dart';
import '../../core/services/web_socket_manager.dart';
import '../../core/protocol/board_command_ack.dart';
import '../../core/protocol/board_command_payload.dart';
import '../../core/protocol/board_command_port.dart';
import '../../core/protocol/mock_board_command_port.dart';
import '../../core/protocol/saved_board_reconnect.dart';
import '../../core/utils/board_http_base_url.dart';
import '../../core/utils/wifi_ip_third_octet_blocklist.dart';
import '../../core/utils/game_snapshot_codec.dart';
import '../../l10n/app_localizations.dart';
import 'board_session_state.dart';

/// Provides the live board session.
///
/// A `StateNotifierProvider` of `BoardSessionNotifier` and `BoardSessionState`. The
/// notifier is built with the preferences repository and the provider `Ref`.
/// Disposing the container stops polling and disconnects BLE.
final boardSessionNotifierProvider =
    StateNotifierProvider<BoardSessionNotifier, BoardSessionState>((ref) {
  return BoardSessionNotifier(
    ref.read(prefsRepositoryProvider),
    ref,
  );
});

/// Riverpod notifier for the live board connection.
///
/// Owns the demo, Wi-Fi, and BLE transports plus the latest game snapshot. BLE
/// connects run through a serial queue so GATT writes cannot overlap. A snapshot is
/// applied only when the orchestrator accepts that lane and the firmware state
/// version is not older than the one already shown. `dispose` stops background work
/// and starts a BLE disconnect. State writes after an `await` are safe only while
/// this notifier is still mounted.
class BoardSessionNotifier extends StateNotifier<BoardSessionState> {
  /// Creates a `BoardSessionNotifier`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes
  /// [BoardSessionState].
  BoardSessionNotifier(this._prefs, this._ref)
      : super(const BoardSessionState()) {
    _orch = _ref.read(connectionOrchestratorProvider);
    _ble.onAckTimeout = () {
      unawaited(refreshNow());
    };
    _ble.onStaleSession = _renewAfterStaleAck;
    _ws.onStaleSession = _renewAfterStaleAck;
  }

  final PrefsRepository _prefs;
  final Ref _ref;

  /// Always the live client. Do not cache it: invalidating `boardApiClientProvider`
  /// closes the previous HTTP client.
  BoardApiClient get _boardHttp => _ref.read(boardApiClientProvider);

  /// Serial queue so overlapping `connectBle` calls cannot interleave GATT writes.
  Future<void> _bleConnectSerial = Future<void>.value();

  AppLocalizations get _strings => appStringsForPrefs(_prefs);

  Timer? _pollTimer;
  Timer? _mockClockTimer;
  DateTime? _mockLastTickAt;
  Timer? _bleHandoffTimer;
  bool _bleHandoffPollInFlight = false;
  int _bleHandoffPollCount = 0;
  Timer? _bleWatchdogTimer;
  Future<void>? _bleRecoveryFuture;
  DateTime? _lastBleLivenessOkAt;
  static const Duration _bleStaleThreshold = Duration(seconds: 25);

  /// `sta_ip` already probed and unreachable. Do not enter LanProbing again.
  String? _lanMissIp;

  /// Do not switch to Wi‑Fi after a fresh BLE connection. `connectWifi` would drop GATT.
  DateTime? _bleAutoHandoffNotBefore;
  final SnapshotWebSocketClient _ws = SnapshotWebSocketClient();
  final BleCzechmateClient _ble = BleCzechmateClient();

  Future<void>? _resumeInFlight;

  /// After passing to the end of the game, we send `timer_pause` once so that the time on the board does not stop "running".
  bool _pauseTimerSentForFinishedGame = false;

  Future<void> _setupTutorialMutexTail = Future<void>.value();
  DateTime? _lastPostHintDestBleAt;
  String? _lastPostHintDestBleSquare;

  bool _suppressAutoReconnect = false;
  bool _wsDownInFlight = false;
  bool _wsPromoteInFlight = false;
  GameSnapshot? _wsPromoteLatest;
  bool _heartbeatSnapshotInFlight = false;
  bool _wsPlaneReady = false;
  bool _wantPeriodicHttpPoll = false;

  late final ConnectionOrchestrator _orch;

  TransportPlane get transportPlane => _orch.phase;

  bool _linkRecoveryInFlight = false;
  DateTime? _linkRecoveryNotBefore;
  int _consecutivePollFails = 0;

  /// After `load`, keep asking the board to start once the matrix matches.
  bool _puzzleAlignWatch = false;
  int _puzzleAlignStarts = 0;
  bool _puzzleStartBusy = false;

  late final MockBoardCommandPort _mockCommands = MockBoardCommandPort(
    readSnapshot: () => state.snapshot,
    readTimer: () => state.timer,
    apply: (snap, timer) {
      state = state.copyWith(
        snapshot: snap,
        timer: timer,
        snapshotReceivedAt: DateTime.now(),
        clearError: true,
        lastIfNoneMatch: snap.etagTag,
      );
    },
    plainNewGame: connectMock,
    resetWithTime: _mockResetGame,
    onGameFinished: () {
      if (_pauseTimerSentForFinishedGame) return;
      _pauseTimerSentForFinishedGame = true;
      unawaited(_pauseTimerAfterGameEnd());
    },
    onTimerResumed: () {
      _mockLastTickAt = DateTime.now();
    },
    refuse: _refuseMessage,
  );

  /// Releases timers and connections when this notifier is disposed.
  ///
  /// Synchronous.
  @override
  void dispose() {
    _suppressAutoReconnect = true;
    _orch.stopBackgroundReconnect();
    _orch.stopHeartbeat();
    _clearBleHandoffCooldown();
    _stopMockClock();
    _stopBleHandoffTimer();
    _stopBleWatchdogTimer();
    _stopWifiTransport();
    unawaited(_ble.disconnect());
    super.dispose();
  }

  void _stopBleWatchdogTimer() {
    _bleWatchdogTimer?.cancel();
    _bleWatchdogTimer = null;
  }

  void _startBleWatchdog() {
    _stopBleWatchdogTimer();
    _bleWatchdogTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(_bleWatchdogTick());
    });
  }

  DateTime? _latestBleActivityAt() {
    DateTime? latest = state.snapshotReceivedAt;
    final liveness = _lastBleLivenessOkAt;
    if (liveness != null && (latest == null || liveness.isAfter(latest))) {
      latest = liveness;
    }
    final started = state.transportStartedAt;
    if (started != null && (latest == null || started.isAfter(latest))) {
      latest = started;
    }
    return latest;
  }

  Future<void> _bleWatchdogTick() async {
    if (state.transport != BoardTransport.ble ||
        !state.bleGattConnected ||
        state.busy) {
      return;
    }
    if (_orch.phase == TransportPlane.wifiData ||
        _orch.phase == TransportPlane.lanProbing) {
      return;
    }
    final last = _latestBleActivityAt();
    if (last != null && DateTime.now().difference(last) > _bleStaleThreshold) {
      await _verifyBleLivenessOrReconnect(reason: 'watchdog stale');
    }
  }

  bool _isPairingOrTokenRejection(Object e) {
    if (e is BleLinkException && e.kind == BleLinkFailure.pairingRequired) {
      return true;
    }
    if (e is BoardApiException && e.isNotInPairingMode) {
      return true;
    }
    if (e is BoardCommandRejected) {
      final code = e.code.toLowerCase();
      return code == 'not_pairing' ||
          code == 'unauthorized' ||
          code == 'token' ||
          code == 'pairing_required';
    }
    return false;
  }

  void _clearStaleTokenIfRejected(Object e) {
    if (_isPairingOrTokenRejection(e)) {
      connDebugLog('pairing', 'clearing stale command token after rejection');
      unawaited(_prefs.setBoardCommandToken(null));
    }
  }

  Future<void> _verifyBleLivenessOrReconnect({required String reason}) {
    final existing = _bleRecoveryFuture;
    if (existing != null) return existing;
    if (state.transport != BoardTransport.ble ||
        !state.bleGattConnected ||
        state.busy) {
      return Future<void>.value();
    }
    late final Future<void> run;
    run = _verifyBleLivenessOrReconnectBody(reason: reason).whenComplete(() {
      if (identical(_bleRecoveryFuture, run)) {
        _bleRecoveryFuture = null;
      }
    });
    _bleRecoveryFuture = run;
    return run;
  }

  Future<void> _verifyBleLivenessOrReconnectBody({
    required String reason,
  }) async {
    try {
      await _ble.ensureGattReadyForCommands();
      await _claimWriteSession('ble');
      _lastBleLivenessOkAt = DateTime.now();
      state = state.copyWith(clearError: true);
      connDebugLog('ble liveness', '$reason verified OK');
    } catch (e) {
      connDebugLog('ble liveness', '$reason failed: $e');
      _clearStaleTokenIfRejected(e);
      _stopBleWatchdogTimer();
      _lastBleLivenessOkAt = null;
      state = state.copyWith(bleGattConnected: false, lastError: e);
      _orch.transition(TransportPlane.disconnected, reason: 'ble liveness failed');
      await reconnectSavedBle(preserveGameOnFailure: true);
    }
  }

  void _stopBleHandoffTimer() {
    _bleHandoffTimer?.cancel();
    _bleHandoffTimer = null;
    _bleHandoffPollInFlight = false;
    _bleHandoffPollCount = 0;
  }

  void _clearBleHandoffCooldown() {
    _bleAutoHandoffNotBefore = null;
  }

  Future<void> _delayedSyncWifiStaIpBlockToBoard() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      return;
    }
    await syncWifiStaIpBlockToBoardIfBle();
  }

  /// This device has IPv4 on the subnet of the AP board (typically `192.168.4.x` at the hotspot).
  Future<bool> _phoneIpv4OnBoardApSubnet() async {
    try {
      for (final iface in await NetworkInterface.list()) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 &&
              addr.address.startsWith('192.168.4.')) {
            return true;
          }
        }
      }
    } catch (_) {}
    return false;
  }

  void _clearNextConnectionTransportOnce() {
    if (_prefs.nextConnectionTransportOnce == null) return;
    unawaited(_prefs.setNextConnectionTransportOnce(null).then((_) {
      _ref.read(connectionModeUiRefreshProvider.notifier).state++;
    }));
  }

  void _startBleHandoffRetry() {
    _stopBleHandoffTimer();
    if (_prefs.effectiveConnectionMode == 'ble_only') {
      return;
    }
    _bleHandoffPollCount = 0;
    _bleHandoffTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      unawaited(_bleHandoffPollTick());
    });
  }

  Future<void> _bleHandoffPollTick() async {
    if (_bleHandoffPollInFlight) return;
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      _stopBleHandoffTimer();
      return;
    }
    _bleHandoffPollCount++;
    if (_bleHandoffPollCount > 40) {
      _stopBleHandoffTimer();
      return;
    }
    _bleHandoffPollInFlight = true;
    try {
      await _syncBleNetworkMetadata();
    } finally {
      _bleHandoffPollInFlight = false;
    }
    if (state.transport == BoardTransport.wifi) {
      _stopBleHandoffTimer();
    }
  }

  /// Attempts to resume from prefs.
  ///
  /// Returns `Future<void>`. Asynchronous. Some failures are caught inside the
  /// method; others propagate to the caller. Returns immediately when `current !=
  /// null`.
  Future<void> tryResumeFromPrefs() {
    final current = _resumeInFlight;
    if (current != null) return current;
    final run = _tryResumeFromPrefsBody();
    late final Future<void> tracked;
    tracked = run.whenComplete(() {
      if (identical(_resumeInFlight, tracked)) {
        _resumeInFlight = null;
      }
    });
    _resumeInFlight = tracked;
    return tracked;
  }

  Future<void> _tryResumeFromPrefsBody() async {
    if (_prefs.useMockBoard) {
      await connectMock();
      return;
    }
    if (state.transport == BoardTransport.ble &&
        state.bleGattConnected &&
        !_resumeHasWorkingTransport()) {
      await _verifyBleLivenessOrReconnect(reason: 'resume stale');
      if (_resumeHasWorkingTransport()) return;
    }
    await _runResumeTransportAttemptsOnce(preserveGame: true);
    if (_prefs.useMockBoard) return;
    if (state.busy || _resumeHasWorkingTransport()) return;

    final savedBle = _prefs.lastBleRemoteId;
    final hasSavedBle = savedBle != null && savedBle.isNotEmpty;
    final url = _prefs.lastBoardBaseUrl?.trim();
    final hasWifiUrl = url != null && url.isNotEmpty;
    if (!hasSavedBle && !hasWifiUrl) return;

    if (AppEnvironment.staging || kDebugMode) {
      debugPrint(
        '[staging] resume: second attempt after delay (BT/Wi‑Fi stack after wake)',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 750));
    if (state.busy || _resumeHasWorkingTransport()) return;
    await _runResumeTransportAttemptsOnce(preserveGame: true);
    if (!_resumeHasWorkingTransport()) {
      _startAutoReconnect();
    }
  }

  /// Wifi active polling or BLE GATT with a fresh snapshot — no "dead" branch after resume.
  bool _resumeHasWorkingTransport() {
    if (state.transport == BoardTransport.mock) return true;
    if (state.busy) return false;
    if (state.transport == BoardTransport.wifi) {
      return state.webSocketActive || state.pollingActive;
    }
    if (state.transport == BoardTransport.ble) {
      if (!state.bleGattConnected) return false;
      final snapAt = state.snapshotReceivedAt;
      final livenessAt = _lastBleLivenessOkAt;
      final last = (snapAt != null && livenessAt != null)
          ? (snapAt.isAfter(livenessAt) ? snapAt : livenessAt)
          : (snapAt ?? livenessAt);
      if (last == null) return false;
      return DateTime.now().difference(last) <= _bleStaleThreshold;
    }
    return false;
  }

  Future<void> _runResumeTransportAttemptsOnce({
    bool preserveGame = false,
  }) async {
    final lan = await _lanPathAvailableForResume();
    final plan = planSavedBoardReconnect(
      bleHostSupported: isFlutterBluePlusHostSupported,
      lanPathAvailable: lan,
      mode: _prefs.effectiveConnectionMode,
      identity: SavedBoardIdentity(
        bleRemoteId: _prefs.lastBleRemoteId,
        httpBaseUrl: _prefs.lastBoardBaseUrl,
        mdnsHost: _prefs.lastMdnsHost,
        lastLinkKind: _prefs.lastBoardLinkKind,
      ),
      urlLooksLikePrivateLan: _savedBoardUrlLooksLikePrivateLan,
    );
    connDebugLog(
      'reconnect plan',
      plan.isEmpty
          ? 'empty'
          : plan.steps
              .map((s) => s.kind == SavedReconnectKind.ble
                  ? 'ble'
                  : 'wifi ${s.url}')
              .join(' -> '),
    );
    for (final step in plan.steps) {
      if (_resumeHasWorkingTransport()) return;
      switch (step.kind) {
        case SavedReconnectKind.ble:
          await reconnectSavedBle(preserveGameOnFailure: preserveGame);
          if (state.transport == BoardTransport.ble &&
              state.bleGattConnected &&
              !state.busy) {
            return;
          }
          break;
        case SavedReconnectKind.wifi:
          final url = step.url;
          if (url == null || url.isEmpty) break;
          await connectWifi(
            url,
            webSocket: _prefs.useWebSocket,
            allowTransportFallback: false,
            preserveGameOnFailure: preserveGame,
          );
          if (state.transport == BoardTransport.wifi && !state.busy) return;
          if (state.transport == BoardTransport.ble &&
              state.bleGattConnected &&
              !state.busy) {
            return;
          }
          break;
      }
    }
  }

  /// Desktop has no BLE, so the saved URL is always worth trying.
  /// Phones: Wi‑Fi or Ethernet. Cellular alone is not a LAN path.
  Future<bool> _lanPathAvailableForResume() async {
    if (!isFlutterBluePlusHostSupported) return true;
    try {
      final types = await Connectivity().checkConnectivity();
      return types.contains(ConnectivityResult.wifi) ||
          types.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  Future<void> _rememberMdnsHost(String? raw) async {
    final host = normalizeMdnsHost(raw);
    if (host == null) return;
    if (_prefs.lastMdnsHost == host) return;
    await _prefs.setLastMdnsHost(host);
    connDebugLog('saved mdns host', host);
  }

  Future<void> _persistMdnsHostFromWifiStatus(String base) async {
    try {
      final status = await _boardHttp.fetchWiFiStatus(base);
      await _rememberMdnsHost(status.mdnsHost);
    } catch (e) {
      if (AppEnvironment.staging || kDebugMode) {
        debugPrint('[staging] mdns host read skipped: $e');
      }
    }
  }

  String _refuseMessage(BoardCommandRefuse kind) {
    return switch (kind) {
      BoardCommandRefuse.connectBeforeMoves => _strings.errConnectBeforeMoves,
      BoardCommandRefuse.demoNoSnapshot => _strings.errDemoNoSnapshot,
      BoardCommandRefuse.setupNeedsConnection =>
        _strings.errSetupNeedsConnection,
      BoardCommandRefuse.hintsNeedConnection => _strings.errHintsNeedConnection,
      BoardCommandRefuse.noActiveSession => _strings.errNoActiveSession,
      BoardCommandRefuse.brightnessNeedsBoard =>
        _strings.errBrightnessNeedsBoard,
      BoardCommandRefuse.lampNeedsBoard => _strings.errLampNeedsBoard,
      BoardCommandRefuse.gameLampNeedsBoard => _strings.errGameLampNeedsBoard,
      BoardCommandRefuse.autoLampNeedsBoard => _strings.errAutoLampNeedsBoard,
      BoardCommandRefuse.otaMock => _strings.errOtaMock,
    };
  }

  BoardCommandPort? _commandPortOrNull() {
    if (_orch.phase == TransportPlane.wifiSilent ||
        _orch.phase == TransportPlane.bleFallback ||
        _orch.phase == TransportPlane.bleConnecting) {
      return null;
    }
    if (_orch.commandsUseWebSocket && _ws.isConnected) {
      return WsBoardCommandPort(_ws);
    }
    switch (state.transport) {
      case BoardTransport.wifi:
        final base = state.wifiBaseUrl;
        if (base == null || base.isEmpty) return null;
        if (_orch.phase == TransportPlane.wifiData) return null;
        return HttpBoardCommandPort(_boardHttp, base);
      case BoardTransport.ble:
        return BleBoardCommandPort(_ble);
      case BoardTransport.mock:
        return _mockCommands;
      case BoardTransport.none:
        return null;
    }
  }

  /// During Wi-Fi silence the command waits until BLE fallback owns the link.
  Future<BoardCommandPort?> _awaitCommandPort() async {
    final immediate = _commandPortOrNull();
    if (immediate != null) return immediate;
    if (_orch.phase != TransportPlane.wifiSilent &&
        _orch.phase != TransportPlane.bleFallback) {
      return null;
    }
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final port = _commandPortOrNull();
      if (port != null) return port;
      if (_orch.phase == TransportPlane.disconnected) return null;
    }
    return _commandPortOrNull();
  }

  Future<void> _renewAfterStaleAck() async {
    connDebugLog('cmd_ack', 'stale → session_claim');
    state = state.copyWith(lastError: BoardCommandRejected('stale'));
    if (_ws.isConnected) {
      await _claimWriteSession('ws');
      return;
    }
    if (state.bleGattConnected) {
      await _claimWriteSession('ble');
      return;
    }
    final base = state.wifiBaseUrl;
    if (base != null && base.isNotEmpty) {
      await _claimWriteSession('wifi');
    }
  }

  Future<void> _claimWriteSession(String transport) async {
    final epoch = BoardCommandPayload.beginEpoch();
    if (transport == 'ble') {
      await _ble.postSessionClaim(epoch: epoch, transport: 'ble');
      return;
    }
    if (transport == 'ws') {
      if (!_ws.isConnected) {
        throw StateError('WebSocket is not connected');
      }
      await _ws.sendCommand(<String, dynamic>{
        'cmd': 'session_claim',
        'epoch': epoch,
        'transport': 'ws',
      });
      return;
    }
    final base = state.wifiBaseUrl;
    if (base == null || base.isEmpty) {
      throw StateError('Board HTTP URL is missing');
    }
    await _boardHttp.postSessionClaim(
      base,
      epoch: epoch,
      transport: transport,
    );
  }

  void _startAutoReconnect() {
    if (_suppressAutoReconnect || _prefs.useMockBoard) return;
    final savedBle = _prefs.lastBleRemoteId;
    final hasBle = savedBle != null && savedBle.isNotEmpty;
    final url = _prefs.lastBoardBaseUrl?.trim();
    final hasWifi = url != null && url.isNotEmpty;
    if (!hasBle && !hasWifi) return;
    _orch.startBackgroundReconnect(
      () async {
        if (_suppressAutoReconnect || _prefs.useMockBoard) return true;
        if (_resumeHasWorkingTransport() &&
            _orch.phase != TransportPlane.disconnected &&
            _orch.phase != TransportPlane.bleConnecting) {
          return true;
        }
        await _runResumeTransportAttemptsOnce(preserveGame: true);
        return _resumeHasWorkingTransport();
      },
      isBleStale: () =>
          state.transport == BoardTransport.ble && !_resumeHasWorkingTransport(),
    );
  }

  Future<void> _releaseWriteSession() async {
    final epoch = BoardCommandPayload.epoch;
    if (epoch == null) return;
    if (_ws.isConnected) {
      await _ws.sendCommand(<String, dynamic>{
        'cmd': 'session_release',
        'epoch': epoch,
      });
      return;
    }
    if (state.bleGattConnected) {
      await _ble.postSessionRelease(epoch: epoch);
    }
  }

  Future<void> _refreshAfterWifiCommand() async {
    if (_orch.phase == TransportPlane.wifiData) return;
    if (state.transport != BoardTransport.wifi) return;
    final base = state.wifiBaseUrl;
    if (base == null || base.isEmpty) return;
    await _pollOnce(base, force: true);
  }

  bool get _isBleCommandActive =>
      _orch.phase == TransportPlane.bleRealtime ||
      (state.transport == BoardTransport.ble && state.bleGattConnected);

  bool _hasFreshSnapshotSince(int? priorStateVersion) {
    final snap = state.snapshot;
    if (snap == null) return false;
    if (priorStateVersion == null) return true;
    final current = snap.stateVersion;
    return current != null && current != priorStateVersion;
  }

  Future<void> _waitForBleSnapshotUpdate({
    int? priorStateVersion,
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    if (!mounted) return;
    if (_hasFreshSnapshotSince(priorStateVersion)) return;

    final completer = Completer<void>();
    void Function()? removeListener;
    Timer? timeoutTimer;
    Timer? fallbackReadTimer;

    void finish() {
      if (completer.isCompleted) return;
      timeoutTimer?.cancel();
      fallbackReadTimer?.cancel();
      final unsub = removeListener;
      removeListener = null;
      if (unsub != null) {
        scheduleMicrotask(unsub);
      }
      completer.complete();
    }

    removeListener = addListener((_) {
      if (!mounted || _hasFreshSnapshotSince(priorStateVersion)) {
        finish();
      }
    }, fireImmediately: false);

    if (!mounted || _hasFreshSnapshotSince(priorStateVersion)) {
      finish();
      return;
    }

    timeoutTimer = Timer(timeout, finish);

    if (defaultTargetPlatform != TargetPlatform.iOS &&
        state.bleGattConnected) {
      fallbackReadTimer = Timer(const Duration(milliseconds: 450), () async {
        if (!mounted || completer.isCompleted) return;
        try {
          final snap = await _ble.readSnapshot();
          if (!mounted || completer.isCompleted) return;
          _applySnapshot(snap, '', lane: SnapshotLane.ble, force: true);
        } catch (_) {
          // Notification or timeout will complete the wait.
        }
      });
    }

    await completer.future;
  }

  @visibleForTesting
  Future<void> waitForBleSnapshotUpdateForTest({
    int? priorStateVersion,
    Duration timeout = const Duration(milliseconds: 1800),
  }) =>
      _waitForBleSnapshotUpdate(
        priorStateVersion: priorStateVersion,
        timeout: timeout,
      );

  void _scheduleWsDown(String reason) {
    unawaited(_handleWsDown(reason));
  }

  Future<void> _promoteToWifiData(GameSnapshot snap, String base) async {
    _orch.noteWsTraffic();
    if (_wsPlaneReady) {
      _applySnapshot(snap, base, lane: SnapshotLane.webSocket);
      return;
    }
    _wsPromoteLatest = snap;
    if (_wsPromoteInFlight) return;
    _wsPromoteInFlight = true;
    try {
      await _claimWriteSession('ws');
      _wsPlaneReady = true;
      _wantPeriodicHttpPoll = false;
      _pollTimer?.cancel();
      _pollTimer = null;
      _orch.transition(TransportPlane.wifiData, reason: 'session_claim ws');
      _orch.armHeartbeat(() => _scheduleWsDown('missed heartbeats'));
      _orch.stopBackgroundReconnect();
      state = state.copyWith(
        transport: BoardTransport.wifi,
        pollingActive: false,
        webSocketActive: true,
        wifiChannelActive: true,
        busy: false,
        clearError: true,
      );
      final latest = _wsPromoteLatest ?? snap;
      _wsPromoteLatest = null;
      _applySnapshot(latest, base, lane: SnapshotLane.webSocket);
    } catch (e) {
      connDebugLog('session_claim', 'ws failed: $e');
      _wsPlaneReady = false;
      _wsPromoteLatest = null;
      state = state.copyWith(lastError: e, webSocketActive: false);
      _ws.disconnect();
      final afterClaim = _orch.sessionClaimFailurePlane(
        bleGattConnected: state.bleGattConnected,
      );
      if (afterClaim == TransportPlane.bleRealtime) {
        _orch.transition(afterClaim, reason: 'ws claim failed');
        state = state.copyWith(transport: BoardTransport.ble);
      } else {
        await _handleWsDown('session_claim failed');
      }
    } finally {
      _wsPromoteInFlight = false;
      final queued = _wsPromoteLatest;
      if (queued != null && _wsPlaneReady) {
        _wsPromoteLatest = null;
        _applySnapshot(queued, base, lane: SnapshotLane.webSocket);
      }
    }
  }

  Future<void> _handleWsDown(String reason) async {
    if (_wsDownInFlight) return;
    if (_orch.phase != TransportPlane.wifiData &&
        _orch.phase != TransportPlane.lanProbing) {
      if (state.webSocketActive || state.wifiChannelActive) {
        state = state.copyWith(
          webSocketActive: false,
          wifiChannelActive: false,
        );
      }
      return;
    }
    _wsDownInFlight = true;
    try {
      connDebugLog('ws down', reason);
      _orch.stopHeartbeat();
      _wsPlaneReady = false;
      _ws.disconnect();
      if (_orch.phase == TransportPlane.lanProbing && state.bleGattConnected) {
        _orch.transition(TransportPlane.bleRealtime, reason: reason);
        state = state.copyWith(
          webSocketActive: false,
          wifiChannelActive: false,
          transport: BoardTransport.ble,
          pollingActive: false,
        );
        return;
      }
      // Hold the last frame through the BLE fallback. Do not send new_game.
      _orch.transition(TransportPlane.wifiSilent, reason: reason);
      state = state.copyWith(
        webSocketActive: false,
        wifiChannelActive: false,
        pollingActive: false,
        busy: state.snapshot != null,
        lastError: StateError(reason),
      );
      await _enterBleFallback();
    } catch (e) {
      connDebugLog('ws down', 'handler failed: $e');
      _orch.transition(TransportPlane.disconnected, reason: 'handler failed');
      state = state.copyWith(
        busy: false,
        webSocketActive: false,
        wifiChannelActive: false,
      );
      _startAutoReconnect();
    } finally {
      _wsDownInFlight = false;
    }
  }

  Future<void> _enterBleFallback() async {
    _orch.transition(TransportPlane.bleFallback, reason: 'ws lost');
    _wantPeriodicHttpPoll = false;
    if (!isFlutterBluePlusHostSupported) {
      _orch.transition(TransportPlane.disconnected, reason: 'no ble host');
      if (state.busy) state = state.copyWith(busy: false);
      _startAutoReconnect();
      return;
    }
    final id = _prefs.lastBleRemoteId;
    if (id == null || id.isEmpty) {
      connDebugLog('ble fallback', 'no saved remote id');
      _orch.transition(TransportPlane.disconnected, reason: 'no saved ble');
      if (state.busy) state = state.copyWith(busy: false);
      _startAutoReconnect();
      return;
    }
    try {
      if (!state.bleGattConnected) {
        await reconnectSavedBle(preserveGameOnFailure: true);
        if (!state.bleGattConnected) {
          throw StateError('BLE fallback did not attach GATT');
        }
      } else {
        await _ble.ensureGattReadyForCommands();
        await _claimWriteSession('ble');
        _orch.transition(TransportPlane.bleRealtime, reason: 'fallback claim');
        _orch.stopBackgroundReconnect();
        state = state.copyWith(
          transport: BoardTransport.ble,
          bleGattConnected: true,
          webSocketActive: false,
          pollingActive: false,
          busy: false,
        );
      }
    } catch (e) {
      connDebugLog('ble fallback', '$e');
      state = state.copyWith(
        lastError: e,
        bleGattConnected: false,
        busy: false,
      );
      _orch.transition(TransportPlane.disconnected, reason: 'fallback failed');
      _startAutoReconnect();
    }
  }

  /// Drop mid-game: reconnect the saved board and read its snapshot.
  /// Does not start a new game.
  Future<void> _recoverLiveLink(String reason) async {
    if (_linkRecoveryInFlight || _resumeInFlight != null) return;
    if (state.transport == BoardTransport.mock) return;
    if (state.busy) return;
    final hold = _linkRecoveryNotBefore;
    if (hold != null && DateTime.now().isBefore(hold)) return;
    _linkRecoveryInFlight = true;
    try {
      connDebugLog('link recovery', reason);
      await _failoverToWifiIfAvailable();
      if (_resumeHasWorkingTransport()) {
        await refreshNow();
        connDebugLog('link recovery', 'resynced on existing wifi path');
        return;
      }
      for (var attempt = 1; attempt <= 2; attempt++) {
        if (_resumeHasWorkingTransport()) break;
        connDebugLog('link recovery', 'quiet attempt $attempt');
        await _runResumeTransportAttemptsOnce(preserveGame: true);
        if (_resumeHasWorkingTransport()) {
          await refreshNow();
          connDebugLog(
            'link recovery',
            'resynced current position; no new game',
          );
          return;
        }
        await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
      }
      connDebugLog('link recovery', 'gave up ($reason)');
      _linkRecoveryNotBefore = DateTime.now().add(const Duration(seconds: 20));
    } finally {
      _linkRecoveryInFlight = false;
    }
  }

  /// GET the snapshot before `connectWifi` from the BLE handoff.
  /// `PREFER_BT` can make HTTP to `sta_ip` slower than 5s, so the budget is 12s.
  /// A later `/ws` failure must not be reported as this probe failing.
  Future<bool> _probeBoardHttpBeforeBleHandoff(String normalized) async {
    try {
      await _boardHttp
          .fetchSnapshotIfChanged(normalized, ifNoneMatch: null)
          .timeout(const Duration(seconds: 12));
      return true;
    } on TimeoutException {
      connDebugLog('ble handoff', 'http probe timed out (12s): $normalized');
      return false;
    } catch (e) {
      connDebugLog('ble handoff', 'http probe failed: $e');
      return false;
    }
  }

  bool _looksLikeIPv4(String ip) {
    final p = ip.trim().split('.');
    if (p.length != 4) return false;
    for (final x in p) {
      final v = int.tryParse(x);
      if (v == null || v < 0 || v > 255) return false;
    }
    return true;
  }

  bool _hostLooksLikePrivateLanIpv4(String host) {
    if (!_looksLikeIPv4(host)) return false;
    final p = host.trim().split('.');
    final a = int.parse(p[0]);
    final b = int.parse(p[1]);
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    if (a == 192 && b == 168) return true;
    return false;
  }

  bool _savedBoardUrlLooksLikePrivateLan(String rawUrl) {
    final norm = normalizeBoardHttpBaseUrl(rawUrl.trim());
    if (norm == null) return false;
    final host = Uri.tryParse(norm)?.host ?? '';
    return _hostLooksLikePrivateLanIpv4(host);
  }

  /// Saves `http://<sta_ip>` when the STA is online, or `http://<ap_ip>` only when the client is on the AP subnet
  /// (otherwise the home Wi‑Fi would store 192.168.4.1 and HTTP would timeout).
  Future<void> _persistBoardHttpUrlFromBle(BleNetworkInfo? info) async {
    if (info == null) return;
    await _rememberMdnsHost(info.mdnsHost);

    String? raw;
    if (info.online == true) {
      final sta = info.staIp;
      if (sta != null &&
          _looksLikeIPv4(sta) &&
          !wifiIpv4ThirdOctetIsBlocked(sta, _prefs.wifiBlockedThirdOctets)) {
        raw = 'http://$sta';
      }
    }
    if (raw == null) {
      final ap = info.apIp?.trim();
      if (ap != null &&
          _looksLikeIPv4(ap) &&
          !wifiIpv4ThirdOctetIsBlocked(ap, _prefs.wifiBlockedThirdOctets) &&
          await _phoneIpv4OnBoardApSubnet()) {
        raw = 'http://$ap';
      }
    }
    if (raw == null) return;

    final url = normalizeBoardHttpBaseUrl(raw);
    if (url == null) return;
    final prev = _prefs.lastBoardBaseUrl?.trim();
    if (prev == url) return;
    await _prefs.setLastBoardBaseUrl(url);
    if (AppEnvironment.staging) {
      debugPrint('[staging] Cached board HTTP URL from BLE: $url');
    }
  }

  Future<void> _tryBleToWifiHandoff(BleNetworkInfo? info) async {
    if (_prefs.effectiveConnectionMode == 'ble_only') {
      return;
    }
    final handoffEarliest = _bleAutoHandoffNotBefore;
    if (handoffEarliest != null && DateTime.now().isBefore(handoffEarliest)) {
      if (AppEnvironment.staging) {
        debugPrint(
          '[staging] BLE→Wi‑Fi handoff skipped (cooldown after new BLE)',
        );
      }
      return;
    }
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      return;
    }
    if (state.busy) return;
    if (info == null) return;

    String? rawUrl;
    String? staIpTried;
    final staIp = info.staIp;
    final staSsid = info.staSsid?.trim() ?? '';
    if (info.staConnected &&
        staIp != null &&
        _looksLikeIPv4(staIp) &&
        staSsid.isNotEmpty &&
        !wifiIpv4ThirdOctetIsBlocked(staIp, _prefs.wifiBlockedThirdOctets)) {
      if (_lanMissIp == staIp) {
        connDebugLog('ble handoff', 'LAN miss already recorded for $staIp');
        return;
      }
      // Direct sta_ip even when mDNS `.local` failed or a VPN hides Wi‑Fi.
      staIpTried = staIp;
      rawUrl = 'http://$staIp';
    } else if (info.online == true) {
      if (staIp != null &&
          _looksLikeIPv4(staIp) &&
          !wifiIpv4ThirdOctetIsBlocked(staIp, _prefs.wifiBlockedThirdOctets)) {
        staIpTried = staIp;
        rawUrl = 'http://$staIp';
      }
    }
    if (rawUrl == null) {
      final ap = info.apIp?.trim();
      if (ap != null &&
          _looksLikeIPv4(ap) &&
          !wifiIpv4ThirdOctetIsBlocked(ap, _prefs.wifiBlockedThirdOctets) &&
          await _phoneIpv4OnBoardApSubnet()) {
        rawUrl = 'http://$ap';
      }
    }
    if (rawUrl == null) return;

    final normalized = normalizeBoardHttpBaseUrl(rawUrl);
    if (normalized == null) return;
    if (state.wifiBaseUrl == normalized && state.wifiChannelActive) {
      return;
    }

    if (!await _probeBoardHttpBeforeBleHandoff(normalized)) {
      connDebugLog('ble handoff', 'snapshot unreachable, stay BLE $normalized');
      if (staIpTried != null) {
        _lanMissIp = staIpTried;
        _stopBleHandoffTimer();
      }
      if (state.bleGattConnected) {
        _orch.stayOnBleAfterLanMiss();
        state = state.copyWith(
          transport: BoardTransport.ble,
          busy: false,
          clearError: true,
          webSocketActive: false,
          wifiChannelActive: false,
        );
      }
      return;
    }

    if (AppEnvironment.staging) {
      debugPrint('[staging] BLE→Wi‑Fi background channel open: $normalized');
    }
    await connectWifi(
      normalized,
      webSocket: true,
      disconnectBle: false,
      allowTransportFallback: false,
      quietBleStay: true,
    );
    final stayedOnLan = state.transport == BoardTransport.wifi ||
        state.webSocketActive ||
        state.wifiChannelActive;
    if (stayedOnLan) {
      _lanMissIp = null;
    } else if (staIpTried != null) {
      _lanMissIp = staIpTried;
      _stopBleHandoffTimer();
    }
  }

  void _applyBleNetworkToState(BleNetworkInfo? info) {
    if (info == null) {
      return;
    }
    state = state.copyWith(
      bleStaIp: info.staIp,
      bleStaSsid: info.staSsid,
      bleStaConnected: info.staConnected,
      bleApBroadcasting: info.apActive,
      bleApSsid: info.apSsid,
    );
  }

  Future<void> _syncBleNetworkMetadata() async {
    final info = await _ble.fetchNetworkInfo();
    _applyBleNetworkToState(info);
    await _persistBoardHttpUrlFromBle(info);
    await _tryBleToWifiHandoff(info);
  }

  Future<void> _onBleNetworkPayload(List<int> raw) async {
    final info = BleCzechmateClient.tryParseNetworkJson(raw);
    _applyBleNetworkToState(info);
    await _persistBoardHttpUrlFromBle(info);
    await _tryBleToWifiHandoff(info);
  }

  /// Connects mock.
  ///
  /// Returns `Future<void>`. Asynchronous. Some failures are caught inside the
  /// method; others propagate to the caller. Publishes a new state value to
  /// listeners.
  Future<void> connectMock() async {
    _orch.stopBackgroundReconnect();
    _orch.transition(TransportPlane.disconnected, reason: 'mock');
    _clearBleHandoffCooldown();
    _stopBleHandoffTimer();
    _stopWifiTransport();
    await _ble.disconnect();
    state = state.copyWith(busy: true, transport: BoardTransport.mock);
    try {
      final raw = await rootBundle.loadString('assets/snapshot_golden.json');
      final snap = GameSnapshotCodec.decodeRepairingAndNormalizing(raw);
      await _prefs.setUseMockBoard(true);
      await _prefs.setLastBoardLinkKind('mock');
      final timer = _demoTimerFromSnapshot(snap);
      _pauseTimerSentForFinishedGame = false;
      state = state.copyWith(
        snapshot: snap,
        snapshotReceivedAt: DateTime.now(),
        transportStartedAt: DateTime.now(),
        timer: timer,
        busy: false,
        bleGattConnected: false,
        clearBleNetwork: true,
        clearError: true,
        lastIfNoneMatch: snap.etagTag,
      );
      _startMockClock();
    } catch (e) {
      state = state.copyWith(busy: false, lastError: e);
    } finally {
      _clearNextConnectionTransportOnce();
    }
  }

  /// Connects Wi-Fi.
  ///
  /// Takes [baseUrl], [webSocket], [disconnectBle], [allowTransportFallback],
  /// [preserveGameOnFailure]. Returns `Future<void>`. Asynchronous. Some failures
  /// are caught inside the method; others propagate to the caller. Publishes a new
  /// state value to listeners. Throws when the operation cannot finish. Returns
  /// immediately when `_wsPromoteInFlight`.
  Future<void> connectWifi(String baseUrl,
      {bool? webSocket,
      bool disconnectBle = true,
      bool allowTransportFallback = true,
      bool preserveGameOnFailure = false,
      bool quietBleStay = false}) async {
    final useWs = webSocket ?? _prefs.useWebSocket;
    connDebugLog('BoardSession.connectWifi',
        'raw="$baseUrl" ws=$useWs disconnectBle=$disconnectBle');
    try {
      final normalized = normalizeBoardHttpBaseUrl(baseUrl);
      if (normalized == null) {
        connDebugLog('BoardSession.connectWifi', 'rejected: invalid URL');
        state = state.copyWith(
          busy: false,
          lastError: StateError(_strings.errInvalidBoardUrl),
        );
        return;
      }
      final host = Uri.tryParse(normalized)?.host ?? '';
      if (wifiIpv4ThirdOctetIsBlocked(host, _prefs.wifiBlockedThirdOctets)) {
        connDebugLog(
          'BoardSession.connectWifi',
          'rejected: blocked 3rd octet host=$host',
        );
        state = state.copyWith(
          busy: false,
          lastError: StateError(_strings.errWifiIpThirdOctetBlocked(host)),
        );
        return;
      }
      _clearBleHandoffCooldown();
      _stopBleHandoffTimer();
      if (state.snapshot != null) {
        state = state.copyWith(busy: true);
      }
      _stopWifiTransport();
      if (disconnectBle) {
        await _ble.disconnect();
      }
      await _prefs.setLastBoardBaseUrl(normalized);
      await _prefs.setUseMockBoard(false);
      final keepBleAsRealtime =
          !disconnectBle && state.transport == BoardTransport.ble;
      state = state.copyWith(
        transport: keepBleAsRealtime ? BoardTransport.ble : BoardTransport.wifi,
        wifiBaseUrl: normalized,
        wifiChannelActive: true,
        transportStartedAt: DateTime.now(),
        busy: true,
        bleGattConnected: keepBleAsRealtime ? state.bleGattConnected : false,
        clearBleNetwork: disconnectBle,
        clearError: true,
      );
      var httpProbeOk = false;
      var attemptedWs = false;
      try {
        await _prefs.setLastBoardLinkKind('wifi');
        _orch.transition(
          TransportPlane.lanProbing,
          reason: keepBleAsRealtime ? 'ble watchdog' : 'wifi probe',
        );
        final pollsOkBefore = state.pollSuccessCount;
        await _pollOnce(normalized, force: true);
        httpProbeOk = state.pollSuccessCount > pollsOkBefore;
        if (!httpProbeOk) {
          connDebugLog(
            'BoardSession.connectWifi',
            'first poll failed → exception (pollSuccessCount)',
          );
          // BLE handoff already probed HTTP. A slow second GET must not
          // block `/ws`, and a socket error must not reuse this reason.
          if (!(keepBleAsRealtime && useWs)) {
            throw state.lastError ??
                StateError(_strings.errBoardSnapshotUnreachable);
          }
          connDebugLog(
            'ble handoff',
            'http poll slow; opening /ws anyway $normalized',
          );
        }
        unawaited(_persistMdnsHostFromWifiStatus(normalized));
        if (useWs) {
          _wantPeriodicHttpPoll = false;
          _wsPlaneReady = false;
          attemptedWs = true;
          await _ws.connect(
            normalized,
            commandToken: _prefs.boardCommandToken,
            onSnapshot: (s) => unawaited(_promoteToWifiData(s, normalized)),
            onError: (e) {
              connDebugLog('ws error', '$e');
              state = state.copyWith(lastError: e);
            },
            onDisconnect: () {
              if (_wsPromoteInFlight) return;
              _scheduleWsDown('socket closed');
            },
            onMessageReceived: () {
              _orch.noteWsTraffic();
              state = state.copyWith(wsMessageCount: state.wsMessageCount + 1);
            },
            onHeartbeat: (beat) => _onWsHeartbeat(beat, normalized),
          );
          final held = state.snapshot;
          if (keepBleAsRealtime && held != null && !_wsPlaneReady) {
            unawaited(_promoteToWifiData(held, normalized));
          }
          state = state.copyWith(
            pollingActive: false,
            webSocketActive: true,
            busy: false,
            clearError: true,
          );
          connDebugLog('BoardSession.connectWifi', 'ws open $normalized');
        } else {
          _wantPeriodicHttpPoll = true;
          _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
            unawaited(_pollOnce(normalized));
          });
          state = state.copyWith(pollingActive: true, busy: false);
          if (!keepBleAsRealtime) {
            try {
              await _claimWriteSession('wifi');
            } catch (e) {
              connDebugLog('session_claim', 'wifi http failed: $e');
              state = state.copyWith(lastError: e);
            }
          }
          _orch.stopBackgroundReconnect();
        }
      } catch (e) {
        connDebugLog(
          'BoardSession.connectWifi FAIL',
          '${e.runtimeType}: $e',
        );
        if (disconnectBle) {
          _orch.transition(
            TransportPlane.disconnected,
            reason: 'wifi connect failed',
          );
          state = state.copyWith(
            busy: false,
            lastError: e,
            transport: BoardTransport.none,
            bleGattConnected: false,
            wifiChannelActive: false,
            clearBleNetwork: true,
            clearSnapshot: !preserveGameOnFailure,
            clearSnapshotReceivedAt: !preserveGameOnFailure,
            clearTransportStartedAt: !preserveGameOnFailure,
            clearTimer: !preserveGameOnFailure,
          );
          if (allowTransportFallback) {
            await _bleFallbackAfterWifiFailure();
          }
          if (!_resumeHasWorkingTransport()) {
            _startAutoReconnect();
          }
        } else if (quietBleStay && state.bleGattConnected) {
          connDebugLog('ble handoff', 'LAN unavailable, staying on BLE');
          _orch.stayOnBleAfterLanMiss();
          state = state.copyWith(
            busy: false,
            clearError: true,
            webSocketActive: false,
            wifiChannelActive: false,
            pollingActive: false,
            transport: BoardTransport.ble,
          );
        } else {
          final socketFailed = attemptedWs;
          final next = socketFailed
              ? _orch.bleHandoffSocketFailure(
                  bleGattConnected: state.bleGattConnected,
                )
              : TransportPlane.bleRealtime;
          if (state.bleGattConnected || socketFailed) {
            _orch.transition(
              next,
              reason: socketFailed ? 'ws connect failed' : 'lan probe failed',
            );
          }
          state = state.copyWith(
            busy: false,
            lastError: e,
            webSocketActive: false,
            wifiChannelActive: false,
            transport: next == TransportPlane.bleRealtime
                ? BoardTransport.ble
                : state.transport,
          );
        }
      }
    } finally {
      _clearNextConnectionTransportOnce();
    }
  }

  /// Hysteretic failover: only switch the realtime path to Wi‑Fi when BLE is
  /// actually down and a reachable Wi‑Fi channel was already open in the
  /// background. Avoids bouncing on a single slow packet.
  Future<void> _failoverToWifiIfAvailable() async {
    final base = state.wifiBaseUrl;
    if (base == null ||
        base.isEmpty ||
        !state.wifiChannelActive ||
        state.transport != BoardTransport.ble) {
      return;
    }
    connDebugLog(
      'BoardSession BLE→Wi‑Fi failover',
      'realtime path switching after BLE loss',
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (state.bleGattConnected || state.transport != BoardTransport.ble) {
      // BLE recovered in the meantime — keep it.
      return;
    }
    await connectWifi(base, webSocket: _prefs.useWebSocket);
  }

  /// After HTTP polling fails, it will try stored BLE (same board according to `lastBleRemoteId`).
  Future<void> _bleFallbackAfterWifiFailure() async {
    if (!isFlutterBluePlusHostSupported) return;
    final id = _prefs.lastBleRemoteId;
    if (id == null || id.isEmpty) return;
    connDebugLog(
      'BoardSession Wi‑Fi→BLE fallback',
      'trying saved BLE remoteId=$id',
    );
    await Future<void>.delayed(const Duration(milliseconds: 350));
    await reconnectSavedBle();
  }

  /// Connects BLE.
  ///
  /// Takes [device], [label], [preserveGameOnFailure], [requestPairToken]. Returns
  /// `Future<void>`. Asynchronous. Some failures are caught inside the method;
  /// others propagate to the caller. Publishes a new state value to listeners.
  Future<void> connectBle(BluetoothDevice device,
      {String? label,
      bool preserveGameOnFailure = false,
      bool requestPairToken = false}) async {
    final prev = _bleConnectSerial;
    final gate = Completer<void>();
    _bleConnectSerial = gate.future;
    await prev;
    try {
      if (!isFlutterBluePlusHostSupported) {
        state = state.copyWith(lastError: StateError(_strings.errBleHostUnsupported));
        return;
      }
      await _connectBleBody(
        device,
        label: label,
        preserveGameOnFailure: preserveGameOnFailure,
        requestPairToken: requestPairToken,
      );
    } finally {
      if (!gate.isCompleted) gate.complete();
    }
  }

  Future<bool> _waitForBlePairingOrSmp({
    required bool Function() hasTokenArrived,
    required bool Function() isConnected,
    Duration maxWait = const Duration(milliseconds: 4500),
    Duration smpFallbackWait = const Duration(milliseconds: 4200),
    Duration step = const Duration(milliseconds: 150),
  }) async {
    var elapsed = Duration.zero;
    while (mounted && isConnected() && elapsed < maxWait) {
      if (hasTokenArrived()) return true;
      if (elapsed >= smpFallbackWait) return true;
      await Future<void>.delayed(step);
      elapsed += step;
    }
    return mounted && isConnected();
  }

  @visibleForTesting
  Future<bool> waitForBlePairingOrSmpForTest({
    required bool Function() hasTokenArrived,
    required bool Function() isConnected,
    Duration maxWait = const Duration(milliseconds: 4500),
    Duration smpFallbackWait = const Duration(milliseconds: 4200),
    Duration step = const Duration(milliseconds: 150),
  }) =>
      _waitForBlePairingOrSmp(
        hasTokenArrived: hasTokenArrived,
        isConnected: isConnected,
        maxWait: maxWait,
        smpFallbackWait: smpFallbackWait,
        step: step,
      );

  Future<void> _connectBleBody(BluetoothDevice device,
      {String? label,
      bool preserveGameOnFailure = false,
      bool requestPairToken = false}) async {
    connDebugLog(
      'BoardSession.connectBle start',
      'remoteId=${device.remoteId.str} label="${label ?? device.platformName}"',
    );
    _orch.transition(TransportPlane.bleConnecting, reason: 'connectBle');
    _wantPeriodicHttpPoll = false;
    _wsPlaneReady = false;
    _stopBleHandoffTimer();
    if (state.snapshot != null) {
      state = state.copyWith(busy: true);
    }
    _stopWifiTransport();
    await _ble.disconnect();
    _lastBleLivenessOkAt = null;
    state = state.copyWith(
      transport: BoardTransport.ble,
      transportStartedAt: DateTime.now(),
      busy: true,
      bleGattConnected: false,
      bleLabel: label ?? device.platformName,
      wifiChannelActive: false,
      clearError: true,
    );
    var pairTokenArrived = false;
    try {
      await _ble.connect(
        device,
        onSnapshot: (s) => _applySnapshot(s, '', lane: SnapshotLane.ble),
        onError: (e) {
          connDebugLog(
            'BoardSession BLE stream/error',
            connBleErrorDetail(e),
          );
          if (_orch.phase == TransportPlane.wifiData ||
              _orch.phase == TransportPlane.lanProbing) {
            state = state.copyWith(lastError: e, bleGattConnected: false);
            return;
          }
          final wasBle = state.transport == BoardTransport.ble;
          state = state.copyWith(
            busy: false,
            lastError: e,
            bleGattConnected: false,
            clearBleNetwork: true,
          );
          if (wasBle &&
              !_linkRecoveryInFlight &&
              _resumeInFlight == null) {
            unawaited(_recoverLiveLink('ble stream'));
          } else if (wasBle) {
            unawaited(_failoverToWifiIfAvailable());
          }
        },
        onNetworkNotify: (raw) => unawaited(_onBleNetworkPayload(raw)),
        requestPairToken: requestPairToken,
        onCommandToken: (token) {
          pairTokenArrived = true;
          connDebugLog('pairing token saved', 'next to ${device.remoteId.str}');
          unawaited(_prefs.setBoardCommandToken(token));
        },
      );
      await _prefs.setLastBleRemoteId(device.remoteId.str);
      await _prefs.setLastBleDisplayName(label ?? device.platformName);
      await _prefs.setUseMockBoard(false);
      await _prefs.setLastBoardLinkKind('bluetooth');
      if (requestPairToken && !pairTokenArrived && _ble.isConnected) {
        connDebugLog(
          'pairing',
          'waiting for deferred SMP / pairing token before session_claim',
        );
        await _waitForBlePairingOrSmp(
          hasTokenArrived: () => pairTokenArrived,
          isConnected: () => _ble.isConnected,
        );
        if (!_ble.isConnected) {
          throw const BleLinkException(BleLinkFailure.disconnected);
        }
      }
      var claimed = false;
      try {
        await _claimWriteSession('ble');
        claimed = true;
        _lastBleLivenessOkAt = DateTime.now();
        _orch.transition(TransportPlane.bleRealtime, reason: 'session_claim ble');
        state = state.copyWith(busy: false, bleGattConnected: true);
      } catch (e) {
        connDebugLog('session_claim', 'ble failed: $e');
        final pairingOrAuth = _isPairingOrTokenRejection(e) ||
            (e is BleLinkException && e.kind == BleLinkFailure.pairingRequired);
        if ((requestPairToken || pairingOrAuth) && _ble.isConnected) {
          connDebugLog(
            'session_claim',
            'waiting for deferred SMP / pairing token to retry session_claim',
          );
          final canRetry = await _waitForBlePairingOrSmp(
            hasTokenArrived: () => pairTokenArrived,
            isConnected: () => _ble.isConnected,
          );
          if (canRetry && _ble.isConnected) {
            try {
              await _claimWriteSession('ble');
              claimed = true;
              _lastBleLivenessOkAt = DateTime.now();
              _orch.transition(
                TransportPlane.bleRealtime,
                reason: 'session_claim ble after pairing wait',
              );
              state = state.copyWith(busy: false, bleGattConnected: true);
            } catch (retryErr) {
              connDebugLog('session_claim', 'ble retry failed: $retryErr');
              _clearStaleTokenIfRejected(retryErr);
              rethrow;
            }
          }
        }
        if (!claimed) {
          _clearStaleTokenIfRejected(e);
          if (_isPairingOrTokenRejection(e) ||
              defaultTargetPlatform == TargetPlatform.iOS) {
            rethrow;
          }
          try {
            final snap = await _ble.readSnapshot();
            _lastBleLivenessOkAt = DateTime.now();
            _orch.transition(
              TransportPlane.bleRealtime,
              reason: 'gatt read verified after claim error',
            );
            _applySnapshot(snap, '', lane: SnapshotLane.ble, force: true);
            state = state.copyWith(
              busy: false,
              bleGattConnected: true,
              lastError: e,
            );
          } catch (_) {
            rethrow;
          }
        }
      }
      _startBleWatchdog();
      _orch.stopBackgroundReconnect();
      if (state.snapshot == null && _ble.isConnected) {
        connDebugLog(
          'BoardSession.connectBle',
          'snapshot missing after claim → requesting snapshot_now',
        );
        try {
          await _ble.requestSnapshotNow();
          var waited = Duration.zero;
          const maxWait = Duration(milliseconds: 2500);
          const step = Duration(milliseconds: 100);
          while (mounted &&
              _ble.isConnected &&
              state.snapshot == null &&
              waited < maxWait) {
            await Future<void>.delayed(step);
            waited += step;
          }
        } catch (e) {
          connDebugLog('snapshot_now after connect', '$e');
        }
      }
      connDebugLog(
        'BoardSession.connectBle OK',
        'GATT attached → sync network metadata',
      );
      _bleAutoHandoffNotBefore =
          DateTime.now().add(const Duration(seconds: 3));
      await _syncBleNetworkMetadata();
      unawaited(_delayedSyncWifiStaIpBlockToBoard());
      if (state.transport == BoardTransport.ble &&
          _lanMissIp != state.bleStaIp) {
        _startBleHandoffRetry();
      }
    } catch (e) {
      connDebugLog(
        'BoardSession.connectBle FAIL',
        connBleErrorDetail(e),
      );
      _clearBleHandoffCooldown();
      _stopBleHandoffTimer();
      _stopBleWatchdogTimer();
      _orch.transition(TransportPlane.disconnected, reason: 'ble connect failed');
      state = state.copyWith(
        busy: false,
        lastError: e,
        transport: BoardTransport.none,
        bleGattConnected: false,
        clearBleNetwork: true,
        clearSnapshot: !preserveGameOnFailure,
        clearSnapshotReceivedAt: !preserveGameOnFailure,
        clearTransportStartedAt: !preserveGameOnFailure,
        clearTimer: !preserveGameOnFailure,
      );
      _startAutoReconnect();
    } finally {
      _clearNextConnectionTransportOnce();
    }
  }

  /// Reconnect according to `czechmate.lastBleRemoteId` (without scan).
  /// Sends a DHCP filter (`wifi_sta_ip_block`) to the NVS board according to the settings in the application.
  Future<void> syncWifiStaIpBlockToBoardIfBle() async {
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      return;
    }
    try {
      await _ble.prepareEncryptedBleLink();
      await _ble.postWifiStaIpBlock(_prefs.wifiStaIpBlockCsvForBle());
    } catch (e) {
      if (AppEnvironment.staging || kDebugMode) {
        debugPrint('[staging] wifi_sta_ip_block sync: $e');
      }
    }
  }

  /// Reconnects saved BLE.
  ///
  /// Takes [false]. Returns `Future<void>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller. Publishes a
  /// new state value to listeners.
  Future<void> reconnectSavedBle({bool preserveGameOnFailure = false}) async {
    if (!isFlutterBluePlusHostSupported) {
      connDebugLog('reconnectSavedBle', 'host without flutter_blue_plus');
      state = state.copyWith(lastError: StateError(_strings.errBleHostUnsupported));
      return;
    }
    final id = _prefs.lastBleRemoteId;
    if (id == null || id.isEmpty) {
      connDebugLog('reconnectSavedBle', 'error: no saved remoteId');
      state = state.copyWith(lastError: StateError(_strings.errNoSavedBle));
      return;
    }
    connDebugLog(
      'reconnectSavedBle',
      'remoteId=$id name="${_prefs.lastBleDisplayName ?? ''}"',
    );
    final dev = BluetoothDevice(remoteId: DeviceIdentifier(id));
    await connectBle(
      dev,
      label: _prefs.lastBleDisplayName,
      preserveGameOnFailure: preserveGameOnFailure,
    );
  }

  /// Disconnects.
  ///
  /// Synchronous. Publishes a new state value to listeners.
  void disconnect() {
    _clearBleHandoffCooldown();
    _stopMockClock();
    _stopBleHandoffTimer();
    _stopBleWatchdogTimer();
    _lastBleLivenessOkAt = null;
    _orch.transition(TransportPlane.disconnected, reason: 'disconnect');
    _stopWifiTransport();
    unawaited(_ble.disconnect());
    _pauseTimerSentForFinishedGame = false;
    _setupTutorialMutexTail = Future<void>.value();
    _lastPostHintDestBleAt = null;
    _lastPostHintDestBleSquare = null;
    state = const BoardSessionState();
    _startAutoReconnect();
  }

  /// Like [disconnect], but will wait for BLE to end — convenient before reconnecting from a scan.
  Future<void> disconnectAwaitBle() async {
    _clearBleHandoffCooldown();
    _stopMockClock();
    _stopBleHandoffTimer();
    _stopBleWatchdogTimer();
    _lastBleLivenessOkAt = null;
    _orch.transition(TransportPlane.disconnected, reason: 'disconnect');
    _stopWifiTransport();
    await _ble.disconnect();
    _pauseTimerSentForFinishedGame = false;
    _setupTutorialMutexTail = Future<void>.value();
    _lastPostHintDestBleAt = null;
    _lastPostHintDestBleSquare = null;
    state = const BoardSessionState();
    _startAutoReconnect();
  }

  void _stopMockClock() {
    _mockClockTimer?.cancel();
    _mockClockTimer = null;
    _mockLastTickAt = null;
  }

  BoardTimerState? _demoTimerFromSnapshot(GameSnapshot snap) {
    final c = snap.clock;
    if (c != null && c.isTimeControlEnabled) return c;
    final wt = snap.status.whiteTime ?? 300;
    final bt = snap.status.blackTime ?? 300;
    const cfg = TimerConfigPart(
      type: 6,
      name: 'Demo',
      description: 'Simulated',
      initialTimeMs: 300000,
      incrementMs: 0,
      isFast: true,
    );
    return BoardTimerState(
      whiteTimeMs: wt * 1000,
      blackTimeMs: bt * 1000,
      timerRunning: snap.status.isTimerRunning && !snap.status.isGameFinished,
      isWhiteTurn: snap.status.currentPlayer.toLowerCase().startsWith('w'),
      gamePaused: false,
      timeExpired: false,
      config: cfg,
      totalMoves: snap.history.moves.length,
      avgMoveTimeMs: 0,
    );
  }

  void _startMockClock() {
    _stopMockClock();
    if (state.transport != BoardTransport.mock) return;
    final t = state.timer;
    if (t == null || !t.isTimeControlEnabled) return;
    if (state.snapshot?.status.isGameFinished == true) return;
    _mockLastTickAt = DateTime.now();
    _mockClockTimer = Timer.periodic(
        const Duration(milliseconds: 300), (_) => _mockClockTick());
  }

  void _mockClockTick() {
    if (state.transport != BoardTransport.mock) return;
    final t = state.timer;
    if (t == null || !t.isTimeControlEnabled) return;
    if (!t.timerRunning || t.gamePaused || t.timeExpired) return;
    final snap = state.snapshot;
    if (snap == null || snap.status.isGameFinished) return;

    final now = DateTime.now();
    final prev = _mockLastTickAt ?? now;
    final dt = now.difference(prev).inMilliseconds;
    _mockLastTickAt = now;
    if (dt <= 0 || dt > 5000) return;

    var w = t.whiteTimeMs;
    var b = t.blackTimeMs;
    if (t.isWhiteTurn) {
      w -= dt;
      if (w <= 0) {
        _mockApplyTimeout(loserIsWhite: true);
        return;
      }
    } else {
      b -= dt;
      if (b <= 0) {
        _mockApplyTimeout(loserIsWhite: false);
        return;
      }
    }

    state = state.copyWith(
      timer: BoardTimerState(
        whiteTimeMs: w,
        blackTimeMs: b,
        timerRunning: t.timerRunning,
        isWhiteTurn: t.isWhiteTurn,
        gamePaused: t.gamePaused,
        timeExpired: t.timeExpired,
        config: t.config,
        totalMoves: t.totalMoves,
        avgMoveTimeMs: t.avgMoveTimeMs,
      ),
      snapshotReceivedAt: DateTime.now(),
    );
  }

  void _mockApplyTimeout({required bool loserIsWhite}) {
    final snap = state.snapshot;
    final t = state.timer;
    if (snap == null || t == null) return;

    final winner = loserIsWhite ? 'Black' : 'White';
    final loser = loserIsWhite ? 'White' : 'Black';
    final end = GameEndStatus(
      ended: true,
      reason: 'timeout',
      winner: winner,
      loser: loser,
    );

    final newStatus = GameStatus(
      gameState: 'finished',
      currentPlayer: snap.status.currentPlayer,
      moveCount: snap.status.moveCount,
      whiteTime: loserIsWhite ? 0 : (t.whiteTimeMs ~/ 1000),
      blackTime: loserIsWhite ? (t.blackTimeMs ~/ 1000) : 0,
      inCheck: snap.status.inCheck,
      checkmate: snap.status.checkmate,
      stalemate: snap.status.stalemate,
      webLocked: snap.status.webLocked,
      internetConnected: snap.status.internetConnected,
      brightness: snap.status.brightness,
      castlingInProgress: snap.status.castlingInProgress,
      gameEnd: end,
      pieceLifted: snap.status.pieceLifted,
      errorState: snap.status.errorState,
      restoreState: snap.status.restoreState,
      boardSetupTutorial: snap.status.boardSetupTutorial,
      puzzle: snap.status.puzzle,
      guidedCaptureHintsEnabled: snap.status.guidedCaptureHintsEnabled,
      ledGuidanceLevel: snap.status.ledGuidanceLevel,
      boardNewGameMode: snap.status.boardNewGameMode,
      boardNewGameTc: snap.status.boardNewGameTc,
      matrixGuardActive: snap.status.matrixGuardActive,
      matrixGuardConflicts: snap.status.matrixGuardConflicts,
      matrixGuardLiftedLow: snap.status.matrixGuardLiftedLow,
      matrixGuardLiftedHigh: snap.status.matrixGuardLiftedHigh,
      matrixGuardDroppedLow: snap.status.matrixGuardDroppedLow,
      matrixGuardDroppedHigh: snap.status.matrixGuardDroppedHigh,
      lightMode: snap.status.lightMode,
      lightState: snap.status.lightState,
      lightR: snap.status.lightR,
      lightG: snap.status.lightG,
      lightB: snap.status.lightB,
      autoLampTimeoutSec: snap.status.autoLampTimeoutSec,
      chessHintLimit: snap.status.chessHintLimit,
      matrixOccupied: snap.status.matrixOccupied,
    );

    final newSnap = GameSnapshot(
      stateVersion: (snap.stateVersion ?? 0) + 1,
      board: snap.board,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      status: newStatus,
      history: snap.history,
      captured: snap.captured,
      clock: snap.clock,
      gameId: snap.gameId,
    );

    state = state.copyWith(
      snapshot: newSnap,
      timer: BoardTimerState(
        whiteTimeMs: loserIsWhite ? 0 : t.whiteTimeMs,
        blackTimeMs: loserIsWhite ? t.blackTimeMs : 0,
        timerRunning: false,
        isWhiteTurn: t.isWhiteTurn,
        gamePaused: true,
        timeExpired: true,
        config: t.config,
        totalMoves: t.totalMoves,
        avgMoveTimeMs: t.avgMoveTimeMs,
      ),
      lastIfNoneMatch: newSnap.etagTag,
      snapshotReceivedAt: DateTime.now(),
    );

    if (!_pauseTimerSentForFinishedGame) {
      _pauseTimerSentForFinishedGame = true;
      unawaited(_pauseTimerAfterGameEnd());
    }
  }

  void _stopWifiTransport() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _wantPeriodicHttpPoll = false;
    _wsPlaneReady = false;
    _orch.stopHeartbeat();
    if (_orch.phase == TransportPlane.wifiData ||
        _orch.phase == TransportPlane.lanProbing) {
      _orch.transition(TransportPlane.disconnected, reason: 'stop wifi');
    }
    _ws.disconnect();
    if (state.webSocketActive) {
      state = state.copyWith(
          webSocketActive: false, pollingActive: false, wifiChannelActive: false);
    } else {
      state =
          state.copyWith(pollingActive: false, wifiChannelActive: false);
    }
  }

  Future<void> _pollOnce(String base, {bool force = false}) async {
    if (_orch.httpPollSuppressed) return;
    if (!force && !_wantPeriodicHttpPoll) return;
    try {
      final tag = state.lastIfNoneMatch;
      final s = await _boardHttp.fetchSnapshotIfChanged(base, ifNoneMatch: tag);
      if (s != null) {
        _applySnapshot(s, base, lane: SnapshotLane.http, force: force);
      }
      _consecutivePollFails = 0;
      state = state.copyWith(
        pollSuccessCount: state.pollSuccessCount + 1,
        lastSuccessfulPoll: DateTime.now(),
      );
    } catch (e) {
      _consecutivePollFails++;
      state = state.copyWith(
        lastError: e,
        pollFailureCount: state.pollFailureCount + 1,
      );
      if (_consecutivePollFails >= 3 &&
          state.transport == BoardTransport.wifi &&
          !_linkRecoveryInFlight &&
          _resumeInFlight == null) {
        _consecutivePollFails = 0;
        unawaited(_recoverLiveLink('http poll failed'));
      }
    }
  }

  void _onWsHeartbeat(WsClockHeartbeat beat, String base) {
    _orch.noteWsTraffic();
    final result = applyHeartbeatClock(
      timer: state.timer ?? state.snapshot?.clock,
      knownVersion: state.snapshot?.stateVersion,
      beat: beat,
    );
    if (result.disposition == HeartbeatDisposition.requestSnapshot) {
      unawaited(_fetchSnapshotForHeartbeat(base));
      return;
    }
    if (result.disposition != HeartbeatDisposition.updateClocks) return;
    final next = result.timer;
    if (next == null || identical(next, state.timer)) return;
    state = state.copyWith(
      timer: next,
      snapshotReceivedAt: DateTime.now(),
    );
  }

  Future<void> _fetchSnapshotForHeartbeat(String base) async {
    if (_heartbeatSnapshotInFlight) return;
    if (base.isEmpty) return;
    _heartbeatSnapshotInFlight = true;
    try {
      final snap = await _boardHttp.fetchSnapshot(base);
      _applySnapshot(snap, base, lane: SnapshotLane.webSocket, force: true);
    } catch (e) {
      connDebugLog('heartbeat snapshot', '$e');
    } finally {
      _heartbeatSnapshotInFlight = false;
    }
  }

  bool _snapshotHasPosition(GameSnapshot s) {
    final boardOk =
        s.board.length == 8 && s.board.every((row) => row.length == 8);
    return boardOk || s.status.fen?.trim().isNotEmpty == true;
  }

  void _applySnapshot(
    GameSnapshot s,
    String baseForTimer, {
    required SnapshotLane lane,
    bool force = false,
  }) {
    if (!_snapshotHasPosition(s)) return;
    if (!force && !_orch.acceptSnapshot(lane)) return;
    if (lane == SnapshotLane.http &&
        !_wantPeriodicHttpPoll &&
        !force) {
      return;
    }
    final prev = state.snapshot;
    final incoming = s.stateVersion;
    final held = prev?.stateVersion;
    if (ConnectionOrchestrator.isStaleStateVersion(incoming, held)) {
      return;
    }
    final canCompare = incoming != null && held != null;
    var merged = s;
    if (prev != null && (!canCompare || incoming == held)) {
      merged = merged.replacingStatus(
        s.status.coalescingTransientLampOff(prev.status),
      );
    }
    final nowFinished = merged.status.isGameFinished;
    final wasFinished = prev?.status.isGameFinished ?? false;
    if (!nowFinished) {
      _pauseTimerSentForFinishedGame = false;
    } else if (!wasFinished && !_pauseTimerSentForFinishedGame) {
      _pauseTimerSentForFinishedGame = true;
      unawaited(_pauseTimerAfterGameEnd());
    }

    state = state.copyWith(
      snapshot: merged,
      snapshotReceivedAt: DateTime.now(),
      lastIfNoneMatch: merged.etagTag ?? state.lastIfNoneMatch,
      clearError: true,
    );
    unawaited(_prefs.setStatsPeakMoveCountIfHigher(merged.status.moveCount));
    unawaited(_refreshTimer(baseForTimer, merged));
    unawaited(_maybeContinuePuzzleSetup());
  }

  Future<void> _pauseTimerAfterGameEnd() async {
    try {
      await postTimerPause();
    } catch (_) {
      // The board can stop time by itself; ignore network/GATT error.
    }
  }

  Future<void> _refreshTimer(String base, GameSnapshot snap) async {
    if (snap.clock != null) {
      state = state.copyWith(
        timer: snap.clock,
        snapshotReceivedAt: DateTime.now(),
      );
      return;
    }
    if (base.isEmpty) return;
    try {
      final t = await _boardHttp.fetchTimerState(base);
      state = state.copyWith(
        timer: t,
        snapshotReceivedAt: DateTime.now(),
      );
    } catch (_) {}
  }

  /// Refreshes now.
  ///
  /// Returns `Future<void>`. Asynchronous. Some failures are caught inside the
  /// method; others propagate to the caller. Publishes a new state value to
  /// listeners. Returns immediately when `_orch.phase == TransportPlane.wifiData`.
  /// Returns immediately when `defaultTargetPlatform == TargetPlatform.iOS`.
  Future<void> refreshNow() async {
    if (state.transport == BoardTransport.mock) {
      if (AppEnvironment.staging) {
        debugPrint('[staging] mock refreshNow: skipped (game state preserved)');
      }
      return;
    }
    if (_orch.phase == TransportPlane.wifiData) return;
    final b = state.wifiBaseUrl?.trim();
    if (state.transport == BoardTransport.wifi && b != null && b.isNotEmpty) {
      await _pollOnce(b, force: _wantPeriodicHttpPoll);
      return;
    }
    if (state.transport == BoardTransport.ble && state.bleGattConnected) {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _verifyBleLivenessOrReconnect(reason: 'refreshNow iOS');
        return;
      }
      try {
        final s = await _ble.readSnapshot();
        _applySnapshot(s, '', lane: SnapshotLane.ble, force: true);
        if (AppEnvironment.staging) {
          debugPrint('[staging] BLE snapshot refresh (GATT read)');
        }
      } catch (e) {
        state = state.copyWith(lastError: e);
        await _verifyBleLivenessOrReconnect(reason: 'refreshNow failed');
      }
    }
  }

  /// Posts remote move.
  ///
  /// Takes [from], [to], [promotion]. Returns `Future<void>`. Asynchronous. The
  /// future completes when the work finishes, and uncaught errors propagate to the
  /// caller. Throws when the operation cannot finish.
  Future<void> postRemoteMove(
    String from,
    String to, {
    String? promotion,
    bool deferred = false,
  }) async {
    final f = from.trim().toLowerCase();
    final t = to.trim().toLowerCase();
    if (f.isEmpty || t.isEmpty || f == t) {
      if (AppEnvironment.staging) {
        debugPrint('[staging] postRemoteMove ignored (empty or same square)');
      }
      return;
    }
    if (state.transport == BoardTransport.mock) {
      final port = await _awaitCommandPort();
      if (port == null) {
        throw StateError(_strings.errDemoNoSnapshot);
      }
      if (AppEnvironment.staging) {
        debugPrint(
          '[staging] mock postRemoteMove $from→$to promotion=$promotion',
        );
      }
      await port.postMove(
        from: f,
        to: t,
        promotion: promotion,
        deferred: deferred,
      );
      return;
    }
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errConnectBeforeMoves);
    }
    await port.postMove(
      from: f,
      to: t,
      promotion: promotion,
      deferred: deferred,
    );
    await _refreshAfterWifiCommand();
  }

  /// Posts new game.
  ///
  /// Takes [fen]. Returns `Future<void>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller. Throws when
  /// the operation cannot finish. Returns immediately when `port == null`.
  Future<void> postNewGame({String? fen}) async {
    if (_orch.blocksNewGame) {
      throw StateError(_strings.errNoActiveSession);
    }
    final port = await _awaitCommandPort();
    if (port == null) return;
    final priorStateVersion = state.snapshot?.stateVersion;
    final waitBle = _isBleCommandActive;
    await port.postNewGame(fen: fen);
    if (waitBle) {
      await _waitForBleSnapshotUpdate(priorStateVersion: priorStateVersion);
    } else {
      await _refreshAfterWifiCommand();
    }
  }

  /// Stage a puzzle on the board. Does not start a blind `new_game`.
  ///
  /// [solution] is solver-first. An empty line only places the position once
  /// the matrix matches, then leaves a normal game.
  Future<void> sendPuzzleToBoard({
    required String fen,
    List<String> solution = const [],
    String title = '',
  }) async {
    final f = fen.trim();
    if (f.isEmpty) return;
    if (state.transport != BoardTransport.wifi &&
        state.transport != BoardTransport.ble) {
      return;
    }
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errConnectBeforeMoves);
    }
    if (AppEnvironment.staging) {
      debugPrint(
        '[staging] puzzle load plies=${solution.length} transport=${state.transport}',
      );
    }
    // BLE and `/ws` ports throw unless `cmd_ack` has `ok: true`.
    await port.postPuzzle(BoardCommandPayload.puzzle(
      action: 'load',
      fen: f,
      title: title,
      solution: solution,
    ));
    await _waitUntilPuzzleApplied(f, title);
    _puzzleAlignWatch = true;
    _puzzleAlignStarts = 0;
  }

  String _fenPlacement(String fen) {
    final head = fen.trim().split(RegExp(r'\s+'));
    return head.isEmpty ? '' : head.first.toLowerCase();
  }

  bool _puzzleAppliedOnBoard(String fen, String title) {
    final puzzle = state.snapshot?.status.puzzle;
    if (puzzle == null) return false;
    final live = puzzle.setupActive == true || puzzle.active == true;
    if (!live) return false;
    final got = puzzle.fen?.trim() ?? '';
    if (got.isNotEmpty) {
      return _fenPlacement(got) == _fenPlacement(fen);
    }
    final want = title.trim();
    final have = puzzle.title?.trim() ?? '';
    if (want.isNotEmpty && have.isNotEmpty) return want == have;
    return true;
  }

  /// Snapshot must show the loaded position. Ack alone is not enough.
  Future<void> _waitUntilPuzzleApplied(String fen, String title) async {
    final deadline = DateTime.now().add(const Duration(seconds: 6));
    while (true) {
      if (_puzzleAppliedOnBoard(fen, title)) return;
      if (!DateTime.now().isBefore(deadline)) {
        throw TimeoutException('puzzle position');
      }
      if (_orch.phase != TransportPlane.wifiData) {
        await refreshNow();
      }
      if (_puzzleAppliedOnBoard(fen, title)) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// Kept for callers that only have a FEN. Still goes through puzzle setup.
  Future<void> sendPuzzleFenToBoard(String fen) =>
      sendPuzzleToBoard(fen: fen);

  /// Starts puzzle play.
  ///
  /// Returns `Future<void>`. Asynchronous. Some failures are caught inside the
  /// method; others propagate to the caller. Returns immediately when
  /// `_puzzleStartBusy`. Returns immediately when `port == null`.
  Future<void> startPuzzlePlay() async {
    if (_puzzleStartBusy) return;
    final port = await _awaitCommandPort();
    if (port == null) return;
    _puzzleStartBusy = true;
    try {
      if (AppEnvironment.staging) {
        debugPrint('[staging] puzzle start');
      }
      await port.postPuzzle(BoardCommandPayload.puzzle(action: 'start'));
      await Future<void>.delayed(const Duration(milliseconds: 220));
      await refreshNow();
    } catch (e) {
      if (AppEnvironment.staging) {
        debugPrint('[staging] puzzle start refused: $e');
      }
      rethrow;
    } finally {
      _puzzleStartBusy = false;
    }
  }

  /// Cancels puzzle.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Returns immediately
  /// when `port == null`.
  Future<void> cancelPuzzle() async {
    _puzzleAlignWatch = false;
    _puzzleAlignStarts = 0;
    final port = await _awaitCommandPort();
    if (port == null) return;
    if (AppEnvironment.staging) {
      debugPrint('[staging] puzzle cancel');
    }
    await port.postPuzzle(BoardCommandPayload.puzzle(action: 'cancel'));
    await Future<void>.delayed(const Duration(milliseconds: 160));
    await refreshNow();
  }

  Future<void> _maybeContinuePuzzleSetup() async {
    if (!_puzzleAlignWatch || _puzzleStartBusy) return;
    final puzzle = state.snapshot?.status.puzzle;
    if (puzzle == null) return;
    if (puzzle.active == true) {
      _puzzleAlignWatch = false;
      if (AppEnvironment.staging) {
        debugPrint('[staging] puzzle play active session=${puzzle.session}');
      }
      return;
    }
    if (puzzle.physicalMatch != true) {
      _puzzleAlignStarts = 0;
      return;
    }
    if (puzzle.setupActive == true && _puzzleAlignStarts < 8) {
      _puzzleAlignStarts++;
      try {
        await startPuzzlePlay();
      } catch (_) {
        // 409 while the matrix is still settling; the next snapshot retries.
      }
    }
  }

  /// Posts timer pause.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Returns immediately
  /// when `port == null`.
  Future<void> postTimerPause() async {
    final port = await _awaitCommandPort();
    if (port == null) return;
    await port.postTimerPause();
    if (state.transport == BoardTransport.wifi && state.wifiBaseUrl != null) {
      await _refreshTimerHttp(state.wifiBaseUrl!);
    }
  }

  /// Posts timer resume.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Returns immediately
  /// when `port == null`.
  Future<void> postTimerResume() async {
    final port = await _awaitCommandPort();
    if (port == null) return;
    await port.postTimerResume();
    if (state.transport == BoardTransport.wifi && state.wifiBaseUrl != null) {
      await _refreshTimerHttp(state.wifiBaseUrl!);
    }
  }

  /// Resign [side] (`white` / `black`) — the board ends the game the same way
  /// as a 10 s king lift (result, clock, snapshot). Throws when refused.
  Future<void> postResign(String side) async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errConnectBeforeMoves);
    }
    if (AppEnvironment.staging) {
      debugPrint('[staging] postResign side=$side via ${state.transport.name}');
    }
    await port.postResign(side: side);
    await _refreshAfterWifiCommand();
  }

  /// Agrees a draw for the side on move. Wi-Fi uses `POST /api/game/draw`.
  Future<void> postDraw() async {
    final snap = state.snapshot;
    switch (state.transport) {
      case BoardTransport.none:
        throw StateError(_strings.errConnectBeforeMoves);
      case BoardTransport.mock:
        if (snap == null) throw StateError(_strings.errDemoNoSnapshot);
        _applyMockResult(mockApplyDraw(
          snap: snap,
          timer: state.timer ?? snap.clock,
        ));
        return;
      case BoardTransport.wifi:
        final base = state.wifiBaseUrl?.trim();
        if (base == null || base.isEmpty) {
          throw StateError(_strings.errConnectBeforeMoves);
        }
        await _boardHttp.postDraw(base);
        await _refreshAfterWifiCommand();
        return;
      case BoardTransport.ble:
        await _ble.postDraw();
        await refreshNow();
        return;
    }
  }

  /// Rewinds one ply. Wi-Fi has no undo route; the screen explains that.
  Future<void> postUndo() async {
    final snap = state.snapshot;
    switch (state.transport) {
      case BoardTransport.none:
        throw StateError(_strings.errConnectBeforeMoves);
      case BoardTransport.wifi:
        throw StateError('undo_wifi');
      case BoardTransport.mock:
        if (snap == null) throw StateError(_strings.errDemoNoSnapshot);
        _applyMockResult(mockUndoLastMove(
          snap: snap,
          timer: state.timer ?? snap.clock,
        ));
        return;
      case BoardTransport.ble:
        await _ble.postUndo();
        await refreshNow();
        return;
    }
  }

  /// Promotion choice while the board waits in `promotion_pending`.
  Future<void> postPromotionChoice(String choice, {String? square}) async {
    final letter = BoardCommandPayload.promotionLetter(choice) ?? 'q';
    switch (state.transport) {
      case BoardTransport.none:
        throw StateError(_strings.errConnectBeforeMoves);
      case BoardTransport.mock:
        throw StateError(_strings.errConnectBeforeMoves);
      case BoardTransport.wifi:
        final base = state.wifiBaseUrl?.trim();
        if (base == null || base.isEmpty) {
          throw StateError(_strings.errConnectBeforeMoves);
        }
        await _boardHttp.postVirtualAction(
          base,
          action: 'promote',
          choice: letter,
          square: square,
        );
        await _refreshAfterWifiCommand();
        return;
      case BoardTransport.ble:
        await _ble.postPromotion(letter);
        await refreshNow();
        return;
    }
  }

  void _applyMockResult(MockRemoteMoveResult result) {
    state = state.copyWith(
      snapshot: result.snapshot,
      timer: result.timer,
      snapshotReceivedAt: DateTime.now(),
      clearError: true,
    );
  }

  Future<void> _refreshTimerHttp(String base) async {
    try {
      final t = await _boardHttp.fetchTimerState(base);
      state = state.copyWith(
        timer: t,
        snapshotReceivedAt: DateTime.now(),
      );
    } catch (_) {}
  }

  /// `POST /api/game/setup_tutorial` or BLE `setup_tutorial` — `start` | `cancel` | `finish`.
  Future<void> postSetupTutorialAction(String action) async {
    final prev = _setupTutorialMutexTail;
    final done = Completer<void>();
    _setupTutorialMutexTail = done.future;
    await prev.catchError((_) {});
    try {
      final a = action.trim().toLowerCase();
      final port = await _awaitCommandPort();
      if (port == null) {
        throw StateError(_strings.errSetupNeedsConnection);
      }
      await port.postSetupTutorial(a);
      if (a != 'start') await refreshNow();
    } finally {
      if (!done.isCompleted) done.complete();
    }
  }

  /// `POST /api/game/opening` — start | cancel | hint | checkpoint_ack (+ line payload on start).
  Future<void> postOpeningAction(Map<String, dynamic> body) async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errSetupNeedsConnection);
    }
    await port.postOpening(body);
    if (state.transport == BoardTransport.wifi) {
      await refreshNow();
    }
  }

  /// Posts opening raw.
  ///
  /// Takes [body]. Returns `Future<void>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller.
  Future<void> postOpeningRaw(Map<String, dynamic> body) => postOpeningAction(body);

  /// It stores the SSID/password in the NVS on the board and starts the STA connection (the result will come via network notify).
  Future<void> provisionStaWifiOverBle({
    required String ssid,
    required String password,
  }) async {
    final s = ssid.trim();
    if (s.isEmpty) {
      throw StateError(_strings.errWifiSsidEmpty);
    }
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      throw StateError(_strings.errWifiProvNeedsBle);
    }
    await _ble.postWifiStaConfig(s, password);
  }

  /// Scan the surroundings on the board (`wifi_survey`, encrypted link) — result via cmd_ack.
  Future<BleWifiSurveyResult> fetchWifiSurveyOverBle() async {
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      throw StateError(_strings.errWifiProvNeedsBle);
    }
    await _ble.ensureGattReadyForCommands();
    return _ble.fetchWifiSurvey();
  }

  /// Enable/disable board hotspot via BLE (`wifi_ap_set`). Requires an encrypted connection.
  Future<void> setBoardHotspotEnabled(bool enabled) async {
    if (state.transport != BoardTransport.ble || !state.bleGattConnected) {
      throw StateError(_strings.errBoardApNeedsBle);
    }
    await _ble.postWifiApSet(enabled);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await _syncBleNetworkMetadata();
  }

  /// Stream `.bin` over BLE (no hotspot / STA). The application on this device must have the file downloaded.
  ///
  /// Returns the board OTA state after the reboot into the new image: `success` only once
  /// the new firmware confirmed a stable start; `rolled_back` / `aborted` / `error` otherwise.
  /// `null` when the board answered without OTA guard fields or never answered in time.
  /// [onBleOtaPhase] also receives `verifying` while waiting for that confirmation.
  Future<BoardOtaStatus?> uploadFirmwareOtaBle(
    File binFile, {
    void Function(int pct)? onProgress,
    void Function(String phase)? onBleOtaPhase,
  }) async {
    if (state.transport != BoardTransport.ble) {
      throw StateError(_strings.errOtaBleTransport);
    }
    if (!state.bleGattConnected) {
      throw StateError(_strings.errOtaBleGatt);
    }
    await WakelockPlus.enable();
    try {
      await _ble.uploadFirmwareBle(
        binFile,
        onProgress: onProgress,
        onPhase: onBleOtaPhase,
      );
      onBleOtaPhase?.call('verifying');
      return await _awaitBleOtaOutcome();
    } catch (e) {
      final msg = '$e';
      final lostLink = (e is FlutterBluePlusException && e.code == 6) ||
          msg.contains('device is not connected');
      if (lostLink) {
        state = state.copyWith(bleGattConnected: false);
      }
      rethrow;
    } finally {
      await WakelockPlus.disable();
    }
  }

  static bool _isFinalOtaState(String s) =>
      s == BoardOtaState.success ||
      s == BoardOtaState.rolledBack ||
      s == BoardOtaState.aborted ||
      s == BoardOtaState.error ||
      s == BoardOtaState.idle;

  /// Reads `ota_ble_status` over BLE, reconnecting the saved board when the link is down
  /// (e.g. right after the OTA reboot). Never takes over an active Wi‑Fi session.
  Future<OtaBleStatus?> probeOtaStatusViaBle() async {
    if (!isFlutterBluePlusHostSupported) return null;
    final id = _prefs.lastBleRemoteId;
    if (id == null || id.isEmpty) return null;
    if (!state.bleGattConnected) {
      if (state.transport == BoardTransport.wifi ||
          _linkRecoveryInFlight ||
          _resumeInFlight != null ||
          state.busy) {
        return null;
      }
      await reconnectSavedBle(preserveGameOnFailure: true);
      if (!state.bleGattConnected) return null;
    }
    return _ble.fetchOtaBleStatus();
  }

  /// After the last chunk the board verifies the image, switches the boot slot and restarts.
  /// The new image reports `verifying` until it confirms itself (stable uptime with an OTA
  /// transport up), then `success`; a failed start makes the bootloader return to the
  /// previous slot, which reports `rolled_back`.
  Future<BoardOtaStatus?> _awaitBleOtaOutcome() async {
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    await Future<void>.delayed(const Duration(seconds: 6));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final st = await probeOtaStatusViaBle();
        if (st != null) {
          final ota = st.ota;
          if (AppEnvironment.staging || kDebugMode) {
            debugPrint(
              '[staging] OTA outcome probe: state=${ota?.state ?? 'legacy'} '
              'reason=${ota?.reason ?? ''} awaiting=${ota?.awaitingConfirm}',
            );
          }
          if (ota == null) return null;
          if (_isFinalOtaState(ota.state)) return ota;
        }
      } catch (e) {
        if (AppEnvironment.staging || kDebugMode) {
          debugPrint('[staging] OTA outcome probe failed: $e');
        }
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    return null;
  }

  /// OTA: HTTPS URL (STA on the internet) or `http://…` on LAN (client on the board hotspot).
  ///
  /// [httpBoardBaseUrl] — must be the base URL of the board (`http://192.168.4.1`), same as
  /// for `fetchBoardFirmwareInfo`; overrides `wifiBaseUrl` session if passed.
  ///
  /// [preferHttpOtaStart] — `true` when hosted OTA: start via HTTP on board even in BLE mode
  /// (the client is on the same network as the HTTP API board, e.g. hotspot `192.168.4.x`).
  Future<void> requestFirmwareOta(String firmwareUrl,
      {String? httpBoardBaseUrl, bool preferHttpOtaStart = false}) async {
    final u = firmwareUrl.trim();
    if (!u.startsWith('https://') && !u.startsWith('http://')) {
      throw StateError(_strings.errOtaHttps);
    }
    if (state.transport == BoardTransport.mock) {
      throw StateError(_strings.errOtaMock);
    }
    if (preferHttpOtaStart) {
      final boardBase = normalizeBoardHttpBaseUrl(httpBoardBaseUrl);
      if (boardBase == null || boardBase.isEmpty) {
        throw StateError(_strings.errOtaBoardHttpMissingDetail);
      }
      await HttpBoardCommandPort(_boardHttp, boardBase).postOtaStart(u);
      return;
    }
    // V2: use the background Wi‑Fi channel for bulk OTA whenever it is open,
    // even if the realtime path is still BLE.
    final boardBase = normalizeBoardHttpBaseUrl(
        httpBoardBaseUrl ?? (state.wifiChannelActive ? state.wifiBaseUrl : null));
    if (boardBase != null && boardBase.isNotEmpty) {
      await HttpBoardCommandPort(_boardHttp, boardBase).postOtaStart(u);
      return;
    }
    if (state.transport == BoardTransport.ble) {
      await BleBoardCommandPort(_ble).postOtaStart(u);
      return;
    }
    throw StateError(_strings.errOtaConnectFirst);
  }

  /// LED only on target field (`hint_highlight` with `to`).
  Future<void> postHintDestination(String square) async {
    final sq = square.trim().toLowerCase();
    if (state.transport == BoardTransport.ble) {
      final now = DateTime.now();
      if (_lastPostHintDestBleSquare == sq &&
          _lastPostHintDestBleAt != null &&
          now.difference(_lastPostHintDestBleAt!) <
              const Duration(milliseconds: 450)) {
        return;
      }
      _lastPostHintDestBleSquare = sq;
      _lastPostHintDestBleAt = now;
    }
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errHintsNeedConnection);
    }
    await port.postHintDestination(sq);
  }

  /// Source and destination, same colors as a lifted-piece suggestion.
  Future<void> postHintMove({required String from, required String to}) async {
    final f = from.trim().toLowerCase();
    final t = to.trim().toLowerCase();
    final key = '$f$t';
    if (state.transport == BoardTransport.ble) {
      final now = DateTime.now();
      if (_lastPostHintDestBleSquare == key &&
          _lastPostHintDestBleAt != null &&
          now.difference(_lastPostHintDestBleAt!) <
              const Duration(milliseconds: 450)) {
        return;
      }
      _lastPostHintDestBleSquare = key;
      _lastPostHintDestBleAt = now;
    }
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errHintsNeedConnection);
    }
    await port.postHintMove(from: f, to: t);
  }

  /// Posts hint clear board.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Returns immediately
  /// when `port == null`.
  Future<void> postHintClearBoard() async {
    final port = await _awaitCommandPort();
    if (port == null) return;
    await port.postHintClear();
  }

  /// Emergency cancel matrix guard (board must be physically aligned).
  Future<void> postGuardClear() async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errHintsNeedConnection);
    }
    await port.postGuardClear();
  }

  /// Reed matrix: Wi‑Fi `GET /api/status`, BLE last `snapshot.status.matrix_occupied`.
  Future<List<int>?> fetchMatrixOccupiedForWizard() async {
    if (state.transport == BoardTransport.wifi && state.wifiBaseUrl != null) {
      try {
        return await _boardHttp.fetchMatrixOccupied(state.wifiBaseUrl!);
      } catch (_) {
        return null;
      }
    }
    return state.snapshot?.status.matrixOccupied;
  }

  /// Parity iOS `startNewGameWithTimeControl` — `timer_config` pak `new_game`.
  Future<void> startNewGameWithTimeControl({
    required int type,
    int? customMinutes,
    int? customIncrement,
  }) async {
    if (AppEnvironment.staging) {
      debugPrint(
        '[staging] startNewGameWithTimeControl type=$type min=$customMinutes inc=$customIncrement ${state.transport}',
      );
    }
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errNoActiveSession);
    }
    final priorStateVersion = state.snapshot?.stateVersion;
    final waitBle = _isBleCommandActive;
    await port.postTimerConfig(
      type: type,
      customMinutes: customMinutes,
      customIncrement: customIncrement,
    );
    await port.postNewGame();
    if (waitBle) {
      await _waitForBleSnapshotUpdate(priorStateVersion: priorStateVersion);
    } else {
      await _refreshAfterWifiCommand();
    }
  }

  Future<void> _mockResetGame(TimerConfigPart cfg) async {
    _stopMockClock();
    final raw = await rootBundle.loadString('assets/snapshot_golden.json');
    final base = GameSnapshotCodec.decodeRepairingAndNormalizing(raw);
    final wSec = cfg.type == 0
        ? (base.status.whiteTime ?? 300)
        : cfg.initialTimeMs ~/ 1000;
    final bSec = cfg.type == 0
        ? (base.status.blackTime ?? 300)
        : cfg.initialTimeMs ~/ 1000;
    final snap = GameSnapshot(
      stateVersion: 1,
      board: base.board,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      status: mockStatusForNewGame(base.status, whiteSec: wSec, blackSec: bSec),
      history: const GameMoveHistory(moves: []),
      captured: const CapturedPieces(whiteCaptured: [], blackCaptured: []),
      clock: null,
      gameId: base.gameId,
    );
    final timer = cfg.type == 0
        ? null
        : BoardTimerState(
            whiteTimeMs: cfg.initialTimeMs,
            blackTimeMs: cfg.initialTimeMs,
            timerRunning: true,
            isWhiteTurn: true,
            gamePaused: false,
            timeExpired: false,
            config: cfg,
            totalMoves: 0,
            avgMoveTimeMs: 0,
          );
    _pauseTimerSentForFinishedGame = false;
    state = state.copyWith(
      snapshot: snap,
      snapshotReceivedAt: DateTime.now(),
      timer: timer,
      lastIfNoneMatch: snap.etagTag,
      clearError: true,
    );
    _startMockClock();
  }

  /// Posts board brightness.
  ///
  /// Takes [percent]. Returns `Future<void>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller. Throws
  /// when the operation cannot finish.
  Future<void> postBoardBrightness(int percent) async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errBrightnessNeedsBoard);
    }
    await port.postBrightness(percent);
    await _refreshAfterWifiCommand();
  }

  /// Posts hall rest.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Throws when the
  /// operation cannot finish.
  Future<void> postHallRest() async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errBrightnessNeedsBoard);
    }
    await port.postHallRest();
  }

  /// Posts board light command.
  ///
  /// Takes [lampState], [r], [g], [b]. Returns `Future<void>`. Asynchronous. The
  /// future completes when the work finishes, and uncaught errors propagate to the
  /// caller. Throws when the operation cannot finish.
  Future<void> postBoardLightCommand({
    required bool lampState,
    required int r,
    required int g,
    required int b,
  }) async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errLampNeedsBoard);
    }
    await port.postLightCommand(lampState: lampState, r: r, g: g, b: b);
    await _refreshAfterWifiCommand();
  }

  /// Posts board light pattern.
  ///
  /// Takes [on], [pen], [ar], [ag], [ab], [br], and 3 more arguments. Returns
  /// `Future<void>`. Asynchronous. The future completes when the work finishes, and
  /// uncaught errors propagate to the caller. Throws when the operation cannot
  /// finish.
  Future<void> postBoardLightPattern({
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
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errLampNeedsBoard);
    }
    await port.postLightPattern(
      on: on,
      pen: pen,
      ar: ar,
      ag: ag,
      ab: ab,
      br: br,
      bg: bg,
      bb: bb,
      clear: clear,
    );
    await _refreshAfterWifiCommand();
  }

  /// Posts board light game mode.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Throws when the
  /// operation cannot finish.
  Future<void> postBoardLightGameMode() async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errGameLampNeedsBoard);
    }
    await port.postLightGameMode();
    await _refreshAfterWifiCommand();
  }

  /// Posts board auto lamp timeout.
  ///
  /// Takes [seconds]. Returns `Future<void>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller. Throws
  /// when the operation cannot finish.
  Future<void> postBoardAutoLampTimeout(int seconds) async {
    final port = await _awaitCommandPort();
    if (port == null) {
      throw StateError(_strings.errAutoLampNeedsBoard);
    }
    await port.postAutoLampTimeout(seconds);
    await _refreshAfterWifiCommand();
  }

  String? _boardHttpBase() {
    final live = state.wifiBaseUrl?.trim();
    if (live != null && live.isNotEmpty) return live;
    return normalizeBoardHttpBaseUrl(_prefs.lastBoardBaseUrl);
  }

  Future<void> _sendBoardCommand(
    Map<String, dynamic> cmd,
    Future<void> Function(String base) http,
  ) async {
    if (_orch.commandsUseWebSocket && _ws.isConnected) {
      await _ws.sendCommand(cmd);
      return;
    }
    if (state.bleGattConnected &&
        (state.transport == BoardTransport.ble ||
            _orch.phase == TransportPlane.bleRealtime ||
            _orch.phase == TransportPlane.bleFallback)) {
      await _ble.postJson(cmd);
      return;
    }
    final base = _boardHttpBase();
    if (base == null) {
      throw StateError(_strings.errNoActiveSession);
    }
    await http(base);
  }

  /// Ends the link, releases the write session and clears saved board prefs.
  Future<void> forgetBoard() async {
    _suppressAutoReconnect = true;
    _orch.stopBackgroundReconnect();
    try {
      await _releaseWriteSession();
    } catch (e) {
      connDebugLog('session_release', '$e');
    }
    await disconnectAwaitBle();
    await _prefs.setLastBleRemoteId(null);
    await _prefs.setLastBleDisplayName(null);
    await _prefs.setBoardCommandToken(null);
    await _prefs.setBoardApiToken(null);
    await _prefs.setLastMdnsHost(null);
    await _prefs.setLastBoardBaseUrl(null);
    await _prefs.setLastBoardLinkKind('none');
    _suppressAutoReconnect = false;
  }

  /// Configures board Wi-Fi.
  ///
  /// Takes [ssid], [password]. Returns `Future<void>`. Asynchronous. The future
  /// completes when the work finishes, and uncaught errors propagate to the caller.
  /// Throws when the operation cannot finish.
  Future<void> configureBoardWifi({
    required String ssid,
    required String password,
  }) {
    final name = ssid.trim();
    if (name.isEmpty) throw StateError(_strings.errWifiSsidEmpty);
    return _sendBoardCommand(
      <String, dynamic>{
        'cmd': 'wifi_sta_config',
        'ssid': name,
        'password': password,
      },
      (base) => _boardHttp.postWiFiConfig(base, ssid: name, password: password),
    );
  }

  /// Disconnects board Wi-Fi.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Throws when the
  /// operation cannot finish.
  Future<void> disconnectBoardWifi() async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    await _boardHttp.postWiFiDisconnect(base);
  }

  /// Clears board Wi-Fi config.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller. Throws when the
  /// operation cannot finish.
  Future<void> clearBoardWifiConfig() async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    await _boardHttp.postWiFiClear(base);
  }

  /// Fetches board Wi-Fi status.
  ///
  /// Returns `Future<EspWifiStatus>`. Asynchronous. The future completes when the
  /// work finishes, and uncaught errors propagate to the caller. Throws when the
  /// operation cannot finish.
  Future<EspWifiStatus> fetchBoardWifiStatus() async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    return _boardHttp.fetchWiFiStatus(base);
  }

  /// Configures board MQTT.
  ///
  /// Takes [host], [port], [username], [password]. Returns `Future<void>`.
  /// Asynchronous. The future completes when the work finishes, and uncaught errors
  /// propagate to the caller.
  Future<void> configureBoardMqtt({
    required String host,
    required int port,
    String? username,
    String? password,
  }) {
    return _sendBoardCommand(
      <String, dynamic>{
        'cmd': 'mqtt_config',
        'host': host,
        'port': port,
        if (username != null && username.isNotEmpty) 'username': username,
        if (password != null && password.isNotEmpty) 'password': password,
      },
      (base) => _boardHttp.postMQTTConfig(
        base,
        host,
        port,
        username: username,
        password: password,
      ),
    );
  }

  /// Fetches board MQTT status.
  ///
  /// Returns `Future<ESPMQTTStatusJSON>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller. Throws when
  /// the operation cannot finish.
  Future<ESPMQTTStatusJSON> fetchBoardMqttStatus() async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    return _boardHttp.fetchMQTTStatus(base);
  }

  /// Fetches board UI settings.
  ///
  /// Returns `Future<BoardUISettingsEnvelope>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller. Throws
  /// when the operation cannot finish.
  Future<BoardUISettingsEnvelope> fetchBoardUiSettings() async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    return _boardHttp.fetchBoardUISettings(base);
  }

  /// Saves board UI settings.
  ///
  /// Takes [payload]. Returns `Future<void>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller. Throws
  /// when the operation cannot finish.
  Future<void> saveBoardUiSettings(BoardUISettingsEnvelope payload) async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    await _boardHttp.postBoardUISettings(base, payload);
  }

  /// Fetches board demo status.
  ///
  /// Returns `Future<ESPDemoStatusJSON>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller. Throws when
  /// the operation cannot finish.
  Future<ESPDemoStatusJSON> fetchBoardDemoStatus() async {
    final base = _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    return _boardHttp.fetchDemoStatus(base);
  }

  /// Configures board demo.
  ///
  /// Takes [enabled], [speedMs]. Returns `Future<void>`. Asynchronous. The future
  /// completes when the work finishes, and uncaught errors propagate to the caller.
  Future<void> configureBoardDemo({required bool enabled, int? speedMs}) {
    return _sendBoardCommand(
      <String, dynamic>{
        'cmd': 'demo_config',
        'enabled': enabled,
        if (speedMs != null) 'speed_ms': speedMs,
      },
      (base) => _boardHttp.postDemoConfig(
        base,
        enabled: enabled,
        speedMs: speedMs,
      ),
    );
  }

  /// Starts board demo.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller.
  Future<void> startBoardDemo() {
    return _sendBoardCommand(
      const <String, dynamic>{'cmd': 'demo_start'},
      _boardHttp.postDemoStart,
    );
  }

  /// What the physical board button starts: mode 0/1/2 and a tempo type.
  ///
  /// Wi-Fi posts `/api/settings/board_new_game` even when the command socket
  /// is up. BLE writes `board_new_game_config`. On success the live snapshot
  /// echoes both fields.
  Future<void> setBoardNewGameConfig({
    required int mode,
    required int timeControlType,
  }) async {
    if (state.transport == BoardTransport.ble) {
      await _ble.postJson(
        BoardCommandPayload.bleBoardNewGameConfig(
          mode: mode,
          timeControlType: timeControlType,
        ),
      );
    } else if (state.transport != BoardTransport.mock) {
      final base = _boardHttpBase();
      if (base == null) throw StateError(_strings.errNoActiveSession);
      await _boardHttp.postBoardNewGameConfig(
        base,
        mode: mode,
        timeControlType: timeControlType,
      );
    }
    final snap = state.snapshot;
    if (snap == null) return;
    if (snap.status.boardNewGameMode == mode &&
        snap.status.boardNewGameTc == timeControlType) {
      return;
    }
    state = state.copyWith(
      snapshot: snap.replacingStatus(
        snap.status.withBoardNewGameConfig(
          mode: mode,
          timeControlType: timeControlType,
        ),
      ),
    );
  }

  /// Sets board LED guidance.
  ///
  /// Takes [level]. Returns `Future<void>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller.
  Future<void> setBoardLedGuidance(int level) async {
    final clamped = level.clamp(1, 5);
    await _sendBoardCommand(
      BoardCommandPayload.bleLedGuidanceLevel(clamped),
      (base) => _boardHttp.postLedGuidanceLevel(base, clamped),
    );
    final snap = state.snapshot;
    if (snap == null || snap.status.ledGuidanceLevel == clamped) return;
    state = state.copyWith(
      snapshot: snap.replacingStatus(
        snap.status.withLedGuidanceLevel(clamped),
      ),
    );
  }

  /// Sets board guided hints.
  ///
  /// Takes [enabled]. Returns `Future<void>`. Asynchronous. The future completes
  /// when the work finishes, and uncaught errors propagate to the caller.
  Future<void> setBoardGuidedHints(bool enabled) {
    return _sendBoardCommand(
      BoardCommandPayload.bleGuidedCaptureHints(enabled),
      (base) => _boardHttp.postGuidedCaptureHints(base, enabled),
    );
  }

  /// Factories reset board.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller.
  Future<void> factoryResetBoard() {
    return _sendBoardCommand(
      const <String, dynamic>{
        'cmd': 'factory_reset',
        'confirm': 'erase_all_nvs',
      },
      _boardHttp.postFactoryReset,
    );
  }

  /// `tutorial_step` or `new_game_fen` on the live command port.
  ///
  /// WebSocket and BLE send the command name as-is. HTTP has no
  /// `tutorial_step` route; `new_game_fen` falls back to `POST /api/game/new`
  /// with a FEN, which the firmware queues as `GCMD_NEW_GAME_FEN`.
  Future<void> postTrainingCommand(Map<String, dynamic> body) async {
    final cmd = Map<String, dynamic>.from(body);
    final name = cmd['cmd']?.toString() ?? '';
    if (name != 'tutorial_step' && name != 'new_game_fen') {
      throw ArgumentError.value(name, 'cmd', 'unsupported training command');
    }
    if (state.transport == BoardTransport.mock) return;
    await _sendBoardCommand(cmd, (base) async {
      if (name == 'new_game_fen') {
        await _boardHttp.postNewGame(base, fen: cmd['fen']?.toString());
        return;
      }
      throw StateError(_strings.errHintsNeedConnection);
    });
  }

  /// One-shot pairing window. Stores the returned API token.
  Future<String> pairBoard({String? baseUrl}) async {
    final base = normalizeBoardHttpBaseUrl(baseUrl) ?? _boardHttpBase();
    if (base == null) throw StateError(_strings.errNoActiveSession);
    final token = await _boardHttp.postPair(base);
    await _prefs.setBoardApiToken(token);
    return token;
  }
}
