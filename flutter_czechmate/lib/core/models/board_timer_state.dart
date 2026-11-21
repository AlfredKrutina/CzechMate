/// `GET /api/timer` / nested `clock` in snapshot — `BoardTimerHTTPState` (Swift).
class BoardTimerState {
  const BoardTimerState({
    required this.whiteTimeMs,
    required this.blackTimeMs,
    required this.timerRunning,
    required this.isWhiteTurn,
    required this.gamePaused,
    required this.timeExpired,
    required this.config,
    required this.totalMoves,
    required this.avgMoveTimeMs,
  });

  final int whiteTimeMs;
  final int blackTimeMs;
  final bool timerRunning;
  final bool isWhiteTurn;
  final bool gamePaused;
  final bool timeExpired;
  final TimerConfigPart config;
  final int totalMoves;
  final int avgMoveTimeMs;

  bool get isTimeControlEnabled => config.type != 0;

  BoardTimerState copyWith({
    int? whiteTimeMs,
    int? blackTimeMs,
    bool? timerRunning,
    bool? isWhiteTurn,
    bool? gamePaused,
    bool? timeExpired,
    TimerConfigPart? config,
    int? totalMoves,
    int? avgMoveTimeMs,
  }) {
    return BoardTimerState(
      whiteTimeMs: whiteTimeMs ?? this.whiteTimeMs,
      blackTimeMs: blackTimeMs ?? this.blackTimeMs,
      timerRunning: timerRunning ?? this.timerRunning,
      isWhiteTurn: isWhiteTurn ?? this.isWhiteTurn,
      gamePaused: gamePaused ?? this.gamePaused,
      timeExpired: timeExpired ?? this.timeExpired,
      config: config ?? this.config,
      totalMoves: totalMoves ?? this.totalMoves,
      avgMoveTimeMs: avgMoveTimeMs ?? this.avgMoveTimeMs,
    );
  }

  factory BoardTimerState.fromJson(Map<String, dynamic> json) {
    return BoardTimerState(
      whiteTimeMs: (json['white_time_ms'] as num?)?.toInt() ?? 0,
      blackTimeMs: (json['black_time_ms'] as num?)?.toInt() ?? 0,
      timerRunning: json['timer_running'] as bool? ?? false,
      isWhiteTurn: json['is_white_turn'] as bool? ?? true,
      gamePaused: json['game_paused'] as bool? ?? false,
      timeExpired: json['time_expired'] as bool? ?? false,
      config: TimerConfigPart.fromJson(
        Map<String, dynamic>.from(json['config'] as Map? ?? const {}),
      ),
      totalMoves: (json['total_moves'] as num?)?.toInt() ?? 0,
      avgMoveTimeMs: (json['avg_move_time_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class TimerConfigPart {
  const TimerConfigPart({
    required this.type,
    required this.name,
    required this.description,
    required this.initialTimeMs,
    required this.incrementMs,
    required this.isFast,
  });

  final int type;
  final String name;
  final String description;
  final int initialTimeMs;
  final int incrementMs;
  final bool isFast;

  factory TimerConfigPart.fromJson(Map<String, dynamic> json) {
    return TimerConfigPart(
      type: (json['type'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      initialTimeMs: (json['initial_time_ms'] as num?)?.toInt() ?? 0,
      incrementMs: (json['increment_ms'] as num?)?.toInt() ?? 0,
      isFast: json['is_fast'] as bool? ?? false,
    );
  }
}

/// `GET /api/wifi/status` — simplified parity with `ESPWiFiStatusJSON`.
class EspWifiStatus {
  const EspWifiStatus({
    required this.apSsid,
    required this.apIp,
    required this.apClients,
    required this.apActive,
    required this.staSsid,
    required this.staIp,
    required this.staConnected,
    required this.online,
    required this.locked,
    this.staBlkOct = '',
    this.mdnsHost = '',
    this.staRssi,
    this.freeHeap,
    this.minFreeHeap,
    this.uptimeSec,
    this.cpuMhz,
    this.tasksCount,
    this.bleRssi,
    this.bleIntervalMs,
    this.bleDrops,
    this.wsDrops,
  });

  final String apSsid;
  final String apIp;
  final int apClients;
  /// Firmware adds `ap_active`; older boards → consider hotspot enabled if `ap_ip` is non-empty.
  final bool apActive;
  final String staSsid;
  final String staIp;
  final bool staConnected;
  final bool online;
  final bool locked;
  /// CSV of blocked 3rd octets on the board (`sta_blk_oct`), set via BLE from the app.
  final String staBlkOct;

  /// `czechmate-aabbcc` when firmware adds `mdns_host`. Empty on older images.
  final String mdnsHost;
  final int? staRssi;
  final int? freeHeap;
  final int? minFreeHeap;
  final int? uptimeSec;
  final int? cpuMhz;
  final int? tasksCount;

  /// Optional link quality. Firmware may omit these until it can measure them.
  final int? bleRssi;
  final int? bleIntervalMs;
  final int? bleDrops;
  final int? wsDrops;

  BoardNetworkInfo get network => BoardNetworkInfo(
        staRssi: staRssi,
        freeHeap: freeHeap,
        bleRssi: bleRssi,
        bleIntervalMs: bleIntervalMs,
        bleDrops: bleDrops,
        wsDrops: wsDrops,
      );

  factory EspWifiStatus.fromJson(Map<String, dynamic> json) {
    final apIp = json['ap_ip'] as String? ?? '';
    final apActiveRaw = json['ap_active'];
    final bool apActive;
    if (apActiveRaw is bool) {
      apActive = apActiveRaw;
    } else {
      apActive = apIp.trim().isNotEmpty;
    }
    return EspWifiStatus(
      apSsid: json['ap_ssid'] as String? ?? '',
      apIp: apIp,
      apClients: (json['ap_clients'] as num?)?.toInt() ?? 0,
      apActive: apActive,
      staSsid: json['sta_ssid'] as String? ?? '',
      staIp: json['sta_ip'] as String? ?? '',
      staConnected: json['sta_connected'] as bool? ?? false,
      online: json['online'] as bool? ?? false,
      locked: json['locked'] as bool? ?? false,
      staBlkOct: json['sta_blk_oct'] as String? ?? '',
      mdnsHost: json['mdns_host'] as String? ?? '',
      staRssi: _wifiInt(json, 'sta_rssi', 'staRssi'),
      freeHeap: _wifiInt(json, 'free_heap', 'freeHeap'),
      minFreeHeap: _wifiInt(json, 'min_free_heap', 'minFreeHeap'),
      uptimeSec: (json['uptime_sec'] as num?)?.toInt(),
      cpuMhz: (json['cpu_mhz'] as num?)?.toInt(),
      tasksCount: (json['tasks_count'] as num?)?.toInt(),
      bleRssi: _wifiInt(json, 'ble_rssi', 'bleRssi'),
      bleIntervalMs: _wifiInt(json, 'ble_interval_ms', 'bleIntervalMs'),
      bleDrops: _wifiInt(json, 'ble_drops', 'bleDrops'),
      wsDrops: _wifiInt(json, 'ws_drops', 'wsDrops'),
    );
  }
}

/// Link quality carried by `GET /api/wifi/status` and the BLE network JSON.
class BoardNetworkInfo {
  const BoardNetworkInfo({
    this.staRssi,
    this.freeHeap,
    this.bleRssi,
    this.bleIntervalMs,
    this.bleDrops,
    this.wsDrops,
  });

  final int? staRssi;
  final int? freeHeap;
  final int? bleRssi;
  final int? bleIntervalMs;
  final int? bleDrops;
  final int? wsDrops;

  factory BoardNetworkInfo.fromJson(Map<String, dynamic> json) {
    return BoardNetworkInfo(
      staRssi: _wifiInt(json, 'sta_rssi', 'staRssi'),
      freeHeap: _wifiInt(json, 'free_heap', 'freeHeap'),
      bleRssi: _wifiInt(json, 'ble_rssi', 'bleRssi'),
      bleIntervalMs: _wifiInt(json, 'ble_interval_ms', 'bleIntervalMs'),
      bleDrops: _wifiInt(json, 'ble_drops', 'bleDrops'),
      wsDrops: _wifiInt(json, 'ws_drops', 'wsDrops'),
    );
  }
}

int? _wifiInt(Map<String, dynamic> json, String snake, String camel) {
  final raw = json[snake] ?? json[camel];
  return (raw as num?)?.toInt();
}
