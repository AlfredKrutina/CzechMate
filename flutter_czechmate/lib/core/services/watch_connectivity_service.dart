import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Apple Watch connectivity, with room left for a Wear OS data layer.
///
/// Inbound commands are wired by `ensureWatchInboundBinding` in
/// `watch_command_binding.dart`. See `context/WATCH_AND_LIVE_ACTIVITIES_PLAN.md`.
/// Every method catches platform-channel failures and returns a negative
/// result instead of throwing. Calls are not serialized.
class WatchConnectivityService {
  /// Creates a client for the `czechmate/watch` method channel.
  WatchConnectivityService();

  static const _channel = MethodChannel('czechmate/watch');

  /// True when the host platform implements the watch channel.
  ///
  /// Always false on web. A missing plugin or a thrown channel error is
  /// false. A null native result is false.
  Future<bool> get isWatchCompanionSupported async {
    if (kIsWeb) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isSupported');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  /// True when the native side reports a paired watch that is reachable now.
  ///
  /// False on channel errors and null results. Does not check
  /// [isWatchCompanionSupported] first.
  Future<bool> get isPairedReachable async {
    try {
      final v = await _channel.invokeMethod<bool>('isReachable');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Pushes [payload] to the watch as `mirrorGameState`.
  ///
  /// Channel errors are swallowed. There is no acknowledgement, and a second
  /// call can overlap the first. The map must be method-channel encodable.
  Future<void> sendGameMirror(Map<String, dynamic> payload) async {
    try {
      await _channel.invokeMethod<void>('mirrorGameState', payload);
    } catch (_) {}
  }
}
