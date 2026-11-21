import 'package:network_info_plus/network_info_plus.dart';

/// Cleans an SSID returned by the Android or iOS Wi-Fi API.
///
/// Trims whitespace, strips one pair of surrounding double quotes, and
/// maps null, empty, and sentinel values (`<unknown ssid>`, `null`, `ssid`,
/// `[SSID]`) to null. Any other non-empty string is returned as-is.
String? normalizeWifiSsidRaw(String? raw) {
  if (raw == null) return null;
  var s = raw.trim();
  if (s.isEmpty) return null;
  final lower = s.toLowerCase();
  if (lower == '<unknown ssid>' ||
      lower == 'null' ||
      lower == 'ssid' ||
      s == '[SSID]') {
    return null;
  }
  if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
    s = s.substring(1, s.length - 1).trim();
  }
  return s.isEmpty ? null : s;
}

/// The current SSID of this device's Wi‑Fi interface (can be null on iOS without permission / off Wi‑Fi).
class PhoneWifiInfo {
  PhoneWifiInfo._();

  /// SSID of the Wi-Fi interface this device is associated with.
  ///
  /// Returns null when the platform plugin throws, permission is missing,
  /// Wi-Fi is off, or the OS reports a sentinel name. Completes on the
  /// caller’s zone; it does not cache the result.
  static Future<String?> tryCurrentWifiSsid() async {
    try {
      final name = await NetworkInfo().getWifiName();
      return normalizeWifiSsidRaw(name);
    } catch (_) {
      return null;
    }
  }
}
