import '../../core/models/board_timer_state.dart';
import '../../core/models/game_snapshot.dart';

/// Board transport cases.
///
/// Values: `none`, `wifi`, `ble`, `mock`.
enum BoardTransport { none, wifi, ble, mock }

/// State value for the board session state.
///
/// Public operations include `BoardSessionState`, `hasLiveBoard`, `copyWith`.
class BoardSessionState {
  /// Creates a `BoardSessionState`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [none],
  /// [wifiBaseUrl], [snapshot], [snapshotReceivedAt], [transportStartedAt],
  /// [timer], and 17 more arguments.
  const BoardSessionState({
    this.transport = BoardTransport.none,
    this.wifiBaseUrl,
    this.snapshot,
    this.snapshotReceivedAt,
    this.transportStartedAt,
    this.timer,
    this.lastIfNoneMatch,
    this.pollingActive = false,
    this.webSocketActive = false,
    this.wifiChannelActive = false,
    this.bleGattConnected = false,
    this.bleLabel,
    this.lastError,
    this.busy = false,
    this.pollSuccessCount = 0,
    this.pollFailureCount = 0,
    this.wsMessageCount = 0,
    this.lastSuccessfulPoll,
    this.bleStaIp,
    this.bleStaSsid,
    this.bleStaConnected = false,
    this.bleApBroadcasting = false,
    this.bleApSsid,
  });

  /// The transport.
  ///
  /// Final field. The value is fixed after initialization. Type `BoardTransport`.
  final BoardTransport transport;
  /// The Wi-Fi base URL.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? wifiBaseUrl;
  /// The snapshot.
  ///
  /// Final field. The value is fixed after initialization. Type `GameSnapshot?`.
  final GameSnapshot? snapshot;
  /// The snapshot received at.
  ///
  /// Final field. The value is fixed after initialization. Type `DateTime?`.
  final DateTime? snapshotReceivedAt;
  /// The transport started at.
  ///
  /// Final field. The value is fixed after initialization. Type `DateTime?`.
  final DateTime? transportStartedAt;
  /// The timer.
  ///
  /// Final field. The value is fixed after initialization. Type `BoardTimerState?`.
  final BoardTimerState? timer;
  /// The last if none match.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? lastIfNoneMatch;
  /// The polling active.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool pollingActive;
  /// The web socket active.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool webSocketActive;
  /// The Wi-Fi channel active.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool wifiChannelActive;
  /// The BLE GATT connected.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool bleGattConnected;
  /// The BLE label.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? bleLabel;
  /// The last error.
  ///
  /// Final field. The value is fixed after initialization. Type `Object?`.
  final Object? lastError;
  /// The busy.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool busy;

  /// Diagnostika REST poll (`AdvancedConnectionDiagnosticsView`).
  final int pollSuccessCount;
  /// The poll failure count.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int pollFailureCount;
  /// The ws message count.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int wsMessageCount;
  /// The last successful poll.
  ///
  /// Final field. The value is fixed after initialization. Type `DateTime?`.
  final DateTime? lastSuccessfulPoll;

  /// Last STA metadata from BLE network char (notify/read).
  final String? bleStaIp;
  /// The BLE STA SSID.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? bleStaSsid;
  /// The BLE STA connected.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool bleStaConnected;

  /// STA is up with a real SSID and IPv4. Do not reprovision or drop it.
  bool get staWifiReady {
    if (!bleStaConnected) return false;
    final ip = bleStaIp?.trim() ?? '';
    final ssid = bleStaSsid?.trim() ?? '';
    if (ip.isEmpty || ssid.isEmpty) return false;
    final lower = ip.toLowerCase();
    return lower != 'not connected' && lower != '0.0.0.0';
  }

  /// Hotspot boards (AP) according to the latest BLE network JSON (`ap_active`).
  final bool bleApBroadcasting;
  /// The BLE ap SSID.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? bleApSsid;

  /// The has live board.
  ///
  /// Returns `bool`.
  bool get hasLiveBoard => snapshot != null;

  /// Returns a copy with the given fields replaced.
  ///
  /// Takes [transport], [wifiBaseUrl], [snapshot], [snapshotReceivedAt],
  /// [transportStartedAt], [timer], and 25 more arguments. Returns
  /// `BoardSessionState`.
  BoardSessionState copyWith({
    BoardTransport? transport,
    String? wifiBaseUrl,
    GameSnapshot? snapshot,
    DateTime? snapshotReceivedAt,
    DateTime? transportStartedAt,
    BoardTimerState? timer,
    String? lastIfNoneMatch,
    bool clearIfNoneMatch = false,
    bool? pollingActive,
    bool? webSocketActive,
    bool? wifiChannelActive,
    bool? bleGattConnected,
    String? bleLabel,
    Object? lastError,
    bool clearError = false,
    bool? busy,
    bool clearSnapshot = false,
    bool clearSnapshotReceivedAt = false,
    bool clearTransportStartedAt = false,
    bool clearTimer = false,
    int? pollSuccessCount,
    int? pollFailureCount,
    int? wsMessageCount,
    DateTime? lastSuccessfulPoll,
    bool clearLastPoll = false,
    String? bleStaIp,
    String? bleStaSsid,
    bool? bleStaConnected,
    bool? bleApBroadcasting,
    String? bleApSsid,
    bool clearBleNetwork = false,
  }) {
    return BoardSessionState(
      transport: transport ?? this.transport,
      wifiBaseUrl: wifiBaseUrl ?? this.wifiBaseUrl,
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      snapshotReceivedAt: clearSnapshotReceivedAt
          ? null
          : (snapshotReceivedAt ?? this.snapshotReceivedAt),
      transportStartedAt: clearTransportStartedAt
          ? null
          : (transportStartedAt ?? this.transportStartedAt),
      timer: clearTimer ? null : (timer ?? this.timer),
      lastIfNoneMatch:
          clearIfNoneMatch ? null : (lastIfNoneMatch ?? this.lastIfNoneMatch),
      pollingActive: pollingActive ?? this.pollingActive,
      webSocketActive: webSocketActive ?? this.webSocketActive,
      wifiChannelActive: wifiChannelActive ?? this.wifiChannelActive,
      bleGattConnected: bleGattConnected ?? this.bleGattConnected,
      bleLabel: bleLabel ?? this.bleLabel,
      lastError: clearError ? null : (lastError ?? this.lastError),
      busy: busy ?? this.busy,
      pollSuccessCount: pollSuccessCount ?? this.pollSuccessCount,
      pollFailureCount: pollFailureCount ?? this.pollFailureCount,
      wsMessageCount: wsMessageCount ?? this.wsMessageCount,
      lastSuccessfulPoll: clearLastPoll
          ? null
          : (lastSuccessfulPoll ?? this.lastSuccessfulPoll),
      bleStaIp: clearBleNetwork ? null : (bleStaIp ?? this.bleStaIp),
      bleStaSsid: clearBleNetwork ? null : (bleStaSsid ?? this.bleStaSsid),
      bleStaConnected:
          clearBleNetwork ? false : (bleStaConnected ?? this.bleStaConnected),
      bleApBroadcasting: clearBleNetwork
          ? false
          : (bleApBroadcasting ?? this.bleApBroadcasting),
      bleApSsid: clearBleNetwork ? null : (bleApSsid ?? this.bleApSsid),
    );
  }
}
