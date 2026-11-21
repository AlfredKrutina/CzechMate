/// Parity of `GET /api/system/firmware`, `GET /api/system/ota/status` and hosted `version.json`.
class BoardFirmwareInfo {
  const BoardFirmwareInfo({
    required this.version,
    this.projectName,
    this.idfVersion,
    this.otaSupported,
    this.otaLastBootFailed,
    this.otaFailedFirmwareVersion,
    this.otaFailedSlot,
  });

  final String version;
  final String? projectName;
  final String? idfVersion;

  /// From `GET /api/system/firmware` (`ota_supported`). Null if absent (older firmware).
  final bool? otaSupported;

  /// `GET /api/system/firmware` — bootloader returned the previous slot after dropping the new image.
  final bool? otaLastBootFailed;

  /// Semver from the failed slot header (`ota_failed_firmware_version`).
  final String? otaFailedFirmwareVersion;

  /// E.g. `ota_0` / `ota_1` (`ota_failed_slot`).
  final String? otaFailedSlot;

  factory BoardFirmwareInfo.fromJson(Map<String, dynamic> json) {
    final rawOta = json['ota_supported'];
    final rawFail = json['ota_last_boot_failed'];
    return BoardFirmwareInfo(
      version: (json['version'] as String?)?.trim() ?? '',
      projectName: json['project_name'] as String?,
      idfVersion: json['idf'] as String?,
      otaSupported: rawOta is bool ? rawOta : null,
      otaLastBootFailed: rawFail is bool ? rawFail : null,
      otaFailedFirmwareVersion:
          (json['ota_failed_firmware_version'] as String?)?.trim(),
      otaFailedSlot: (json['ota_failed_slot'] as String?)?.trim(),
    );
  }
}

/// Board OTA state vocabulary (firmware `ota_guard`):
/// `idle | receiving | verifying | rebooting | success | aborted | rolled_back | error`.
/// Older firmware reports `idle | downloading | done | error` without [seq].
abstract final class BoardOtaState {
  static const idle = 'idle';
  static const receiving = 'receiving';
  static const verifying = 'verifying';
  static const rebooting = 'rebooting';
  static const success = 'success';
  static const aborted = 'aborted';
  static const rolledBack = 'rolled_back';
  static const error = 'error';
}

class BoardOtaStatus {
  const BoardOtaStatus({
    required this.state,
    required this.percent,
    required this.message,
    this.reason = '',
    this.seq,
    this.confirmed,
    this.awaitingConfirm = false,
    this.targetVersion,
    this.runningVersion,
  });

  final String state;
  final int percent;
  final String message;

  /// Stable reason code (`disconnected`, `confirm_timeout`, `image_invalid`, …).
  final String reason;

  /// Attempt counter; `null` on firmware without the OTA guard (legacy vocabulary).
  final int? seq;

  /// Running image is confirmed (no pending rollback).
  final bool? confirmed;

  /// The freshly flashed image runs but has not confirmed a stable start yet.
  final bool awaitingConfirm;
  final String? targetVersion;
  final String? runningVersion;

  bool get isGuardFirmware => seq != null;

  factory BoardOtaStatus.fromJson(Map<String, dynamic> json) {
    final rawConfirmed = json['confirmed'];
    return BoardOtaStatus(
      state: (json['state'] as String?)?.trim() ?? BoardOtaState.idle,
      percent: (json['percent'] as num?)?.toInt() ?? 0,
      message: (json['message'] as String?) ?? '',
      reason: (json['reason'] as String?)?.trim() ?? '',
      seq: (json['seq'] as num?)?.toInt(),
      confirmed: rawConfirmed is bool ? rawConfirmed : null,
      awaitingConfirm: json['awaiting_confirm'] == true,
      targetVersion: (json['target_version'] as String?)?.trim(),
      runningVersion: (json['running_version'] as String?)?.trim(),
    );
  }
}

class FirmwareManifest {
  const FirmwareManifest({
    required this.version,
    required this.url,
    this.changelog,
    this.sha256,
  });

  final String version;
  final String url;
  final String? changelog;

  /// Lower-case hex SHA-256 of the `.bin`. Null on manifests that predate Wave 1.
  final String? sha256;

  bool get hasSha256 => sha256 != null && sha256!.isNotEmpty;

  factory FirmwareManifest.fromJson(Map<String, dynamic> json) {
    return FirmwareManifest(
      version: (json['version'] as String?)?.trim() ?? '',
      url: (json['url'] as String?)?.trim() ?? '',
      changelog: json['changelog'] as String?,
      sha256: _manifestSha256(json['sha256']),
    );
  }
}

String? _manifestSha256(Object? raw) {
  if (raw is! String) return null;
  var t = raw.trim().toLowerCase();
  if (t.startsWith('0x')) t = t.substring(2);
  if (t.isEmpty) return null;
  return t;
}

/// Compares two loose version strings.
///
/// A leading `v` or `V` is stripped. The string is split on `.`, `-`, and
/// `+`, and the first three numeric fields are compared. Missing fields are
/// zero. A non-numeric field becomes zero, so `1.0.0-rc1` compares equal to
/// `1.0.0`. Returns negative when [a] is older, positive when [a] is newer,
/// and zero when the three fields match. Does not throw.
int compareSemverLoose(String a, String b) {
  String norm(String s) {
    var t = s.trim();
    if (t.startsWith('v') || t.startsWith('V')) {
      t = t.substring(1);
    }
    return t;
  }

  List<int> parts(String s) {
    final t = norm(s);
    final raw = t
        .split(RegExp(r'[.\-+]'))
        .where((e) => e.isNotEmpty)
        .map((e) => int.tryParse(e) ?? 0)
        .toList();
    final out = List<int>.from(raw);
    while (out.length < 3) {
      out.add(0);
    }
    return out;
  }

  final pa = parts(a);
  final pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final c = pa[i].compareTo(pb[i]);
    if (c != 0) {
      return c;
    }
  }
  return 0;
}
