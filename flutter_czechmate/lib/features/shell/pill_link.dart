import '../connection/connection_orchestrator.dart';

/// Pill link cases.
///
/// Values: `wifi`, `ble`, `connecting`, `offline`.
enum PillLink { wifi, ble, connecting, offline }

/// Builds a pill for link for.
///
/// Takes [plane]. Returns `PillLink`.
PillLink pillLinkFor(TransportPlane plane) {
  switch (plane) {
    case TransportPlane.wifiData:
      return PillLink.wifi;
    case TransportPlane.bleRealtime:
    case TransportPlane.bleFallback:
      return PillLink.ble;
    case TransportPlane.bleConnecting:
    case TransportPlane.lanProbing:
    case TransportPlane.wifiSilent:
      return PillLink.connecting;
    case TransportPlane.disconnected:
      return PillLink.offline;
  }
}
