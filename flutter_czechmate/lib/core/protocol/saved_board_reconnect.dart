/// Which saved path to try, in order, with no extra user input.
enum SavedReconnectKind {
  /// Open GATT to the saved remote id. [SavedReconnectStep.url] is null.
  ble,

  /// HTTP base URL, either the saved LAN address or the mDNS host.
  wifi,
}

/// One quiet reconnect attempt.
class SavedReconnectStep {
  /// BLE step. [url] is null.
  const SavedReconnectStep.ble()
      : kind = SavedReconnectKind.ble,
        url = null;

  /// Wi-Fi step. [url] is the HTTP base, including scheme.
  const SavedReconnectStep.wifi(this.url) : kind = SavedReconnectKind.wifi;

  /// Radio this step uses.
  final SavedReconnectKind kind;

  /// HTTP base for [SavedReconnectKind.wifi], otherwise null.
  final String? url;
}

/// Identity persisted after a successful pair. Nothing here is invented:
/// BLE remote id, last HTTP base URL, and optional mDNS host from firmware.
class SavedBoardIdentity {
  /// All fields optional. [lastLinkKind] defaults to `none`.
  const SavedBoardIdentity({
    this.bleRemoteId,
    this.httpBaseUrl,
    this.mdnsHost,
    this.lastLinkKind = 'none',
  });

  /// Platform BLE remote id from the last successful GATT session.
  final String? bleRemoteId;

  /// Last HTTP base URL, such as `http://192.168.4.1`. Not normalized here.
  final String? httpBaseUrl;

  /// `czechmate-aabbcc` without `.local`. Absent on firmware that does not send it.
  final String? mdnsHost;
  /// `bluetooth`, `wifi`, or `none`. Anything else is treated as not Bluetooth
  /// by [planSavedBoardReconnect], so Wi-Fi steps are tried first.
  final String lastLinkKind;

  /// True when [bleRemoteId] is non-null and not only whitespace.
  bool get hasBle {
    final id = bleRemoteId?.trim();
    return id != null && id.isNotEmpty;
  }
}

/// Ordered reconnect attempts. The caller runs them one at a time.
class SavedBoardReconnectPlan {
  /// [steps] may be empty when nothing saved is usable on this host.
  const SavedBoardReconnectPlan(this.steps);

  /// Attempts in the order [planSavedBoardReconnect] chose.
  final List<SavedReconnectStep> steps;

  /// True when there is nothing to try.
  bool get isEmpty => steps.isEmpty;
}

/// Firmware hostname `czechmate-` plus six lowercase hex MAC nibbles.
///
/// Trims, lowercases, and strips one trailing `.local` or a trailing dot.
/// Returns null for null input or any host that does not match
/// `czechmate-[0-9a-f]{6}`. Does not throw.
String? normalizeMdnsHost(String? raw) {
  if (raw == null) return null;
  var host = raw.trim().toLowerCase();
  if (host.endsWith('.local')) {
    host = host.substring(0, host.length - '.local'.length);
  }
  if (host.endsWith('.')) {
    host = host.substring(0, host.length - 1);
  }
  if (!RegExp(r'^czechmate-[0-9a-f]{6}$').hasMatch(host)) return null;
  return host;
}

/// `http://<host>.local` for a valid firmware hostname, otherwise null.
///
/// [rawHost] is passed through [normalizeMdnsHost]. No port is added.
/// Synchronous.
String? mdnsHttpBaseUrl(String? rawHost) {
  final host = normalizeMdnsHost(rawHost);
  if (host == null) return null;
  return 'http://$host.local';
}

String _canonUrl(String url) =>
    url.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');

/// Order of quiet reconnect attempts.
///
/// One path at a time. BLE is included only when [bleHostSupported] is true
/// and [SavedBoardIdentity.hasBle] is true. A saved HTTP URL that
/// [urlLooksLikePrivateLan] accepts is skipped when [lanPathAvailable] is
/// false, unless [mode] is `wifi_only` or this host has no BLE. mDNS is a
/// second Wi-Fi URL, deduped by a lowercased comparison that strips trailing
/// slashes, and is skipped on a BLE-capable host that is off the LAN unless
/// [mode] is `wifi_only`.
///
/// BLE is placed first when [mode] is `ble_only`, or when [mode] is not
/// `wifi_only` and [SavedBoardIdentity.lastLinkKind] is `bluetooth`.
/// Otherwise Wi-Fi steps come first. The returned plan can be empty.
/// Synchronous and does not throw.
SavedBoardReconnectPlan planSavedBoardReconnect({
  required bool bleHostSupported,
  required bool lanPathAvailable,
  required String mode,
  required SavedBoardIdentity identity,
  required bool Function(String url) urlLooksLikePrivateLan,
}) {
  final bleOk = bleHostSupported && identity.hasBle;
  final urls = <String>[];

  final http = identity.httpBaseUrl?.trim();
  if (http != null && http.isNotEmpty) {
    final allowPrivate = !urlLooksLikePrivateLan(http) ||
        lanPathAvailable ||
        mode == 'wifi_only' ||
        !bleHostSupported;
    if (allowPrivate) urls.add(http);
  }

  final mdns = mdnsHttpBaseUrl(identity.mdnsHost);
  if (mdns != null && !urls.any((u) => _canonUrl(u) == _canonUrl(mdns))) {
    final allowMdns =
        lanPathAvailable || !bleHostSupported || mode == 'wifi_only';
    if (allowMdns) urls.add(mdns);
  }

  final wifiSteps = urls.map(SavedReconnectStep.wifi).toList();
  final bleSteps =
      bleOk ? const <SavedReconnectStep>[SavedReconnectStep.ble()] : const <SavedReconnectStep>[];

  final preferBle = mode == 'ble_only' ||
      (mode != 'wifi_only' && identity.lastLinkKind == 'bluetooth');

  return SavedBoardReconnectPlan(<SavedReconnectStep>[
    if (preferBle) ...bleSteps,
    ...wifiSteps,
    if (!preferBle) ...bleSteps,
  ]);
}
