import 'package:czechmate/features/connection/board_session_state.dart';
import 'package:czechmate/features/game/game_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BoardSessionState wifi({
    bool polling = false,
    bool webSocket = false,
    bool channel = false,
    bool busy = false,
    DateTime? seen,
    DateTime? started,
  }) {
    return BoardSessionState(
      transport: BoardTransport.wifi,
      pollingActive: polling,
      webSocketActive: webSocket,
      wifiChannelActive: channel,
      busy: busy,
      snapshotReceivedAt: seen,
      transportStartedAt: started,
      wifiBaseUrl: 'http://10.0.0.5',
    );
  }

  test('open /ws is live without HTTP polling', () {
    expect(
      connectionTierOf(wifi(webSocket: true, seen: DateTime.now())),
      ConnectionTier.live,
    );
    expect(
      connectionTierOf(wifi(channel: true, seen: DateTime.now())),
      ConnectionTier.live,
    );
  });

  test('a fresh /ws socket stays live through a short flag gap', () {
    final recent = DateTime.now().subtract(const Duration(seconds: 2));
    expect(
      connectionTierOf(wifi(seen: recent)),
      ConnectionTier.live,
    );
    final stale = DateTime.now().subtract(const Duration(seconds: 30));
    expect(
      connectionTierOf(wifi(seen: stale)),
      ConnectionTier.offline,
    );
  });

  test('busy handoff with the socket already up stays live', () {
    expect(
      connectionTierOf(wifi(webSocket: true, busy: true, seen: DateTime.now())),
      ConnectionTier.live,
    );
    expect(
      connectionTierOf(wifi(busy: true)),
      ConnectionTier.connecting,
    );
  });

  test('no transport is offline unless a channel is still up', () {
    expect(
      connectionTierOf(const BoardSessionState()),
      ConnectionTier.offline,
    );
    expect(
      connectionTierOf(const BoardSessionState(
        webSocketActive: true,
        snapshotReceivedAt: null,
      )),
      ConnectionTier.live,
    );
  });

  test('BLE with stale or missing snapshot is offline even when GATT flag is up',
      () {
    expect(
      connectionTierOf(BoardSessionState(
        transport: BoardTransport.ble,
        bleGattConnected: true,
        snapshotReceivedAt: DateTime.now(),
      )),
      ConnectionTier.live,
    );
    expect(
      connectionTierOf(BoardSessionState(
        transport: BoardTransport.ble,
        bleGattConnected: true,
        snapshotReceivedAt: DateTime.now().subtract(const Duration(seconds: 301)),
      )),
      ConnectionTier.offline,
    );
    expect(
      connectionTierOf(BoardSessionState(
        transport: BoardTransport.ble,
        bleGattConnected: true,
        snapshotReceivedAt: null,
        transportStartedAt: DateTime.now().subtract(const Duration(seconds: 60)),
      )),
      ConnectionTier.offline,
    );
  });
}
