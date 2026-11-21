import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

/// Writes the home-screen widget snapshot on iOS and Android.
///
/// Uses the `home_widget` plugin. Native counterparts are
/// `ChessBoardHomeWidget` and `ChessBoardHomeWidgetProvider`. Web and
/// desktop calls return without writing. Identical payloads are dropped for
/// 1200 ms, and that window starts before the plugin write finishes.
class BoardHomeWidgetSync {
  /// Creates a syncer. Call [ensureInitialized] before the first write, or
  /// let [syncPayload] do it.
  BoardHomeWidgetSync();

  /// iOS App Group id. Must match the Runner and widget-extension entitlements.
  static const appGroupId = 'group.com.example.flutterCzechmate.widget';

  static const _androidProvider =
      'com.example.flutter_czechmate.ChessBoardHomeWidgetProvider';

  static const _iosKind = 'ChessBoardHomeWidget';

  bool _initialized = false;
  DateTime? _lastPush;
  String? _lastSig;

  /// Sets the iOS App Group once. No-op on web, desktop, and after success.
  ///
  /// A failed `setAppGroupId` leaves the service uninitialized so a later
  /// call can retry. Two overlapping calls can both pass the guard.
  Future<void> ensureInitialized() async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    if (_initialized) return;
    if (Platform.isIOS) {
      await HomeWidget.setAppGroupId(appGroupId);
    }
    _initialized = true;
  }

  /// Writes [payload] into the widget and asks the OS to redraw it.
  ///
  /// The map matches `LiveActivityService.extensionPayload`. `phase` selects
  /// which keys are stored: `clock` writes times and flags, `no_timer` clears
  /// the clocks but keeps move count and pause, and any other phase clears
  /// the clock keys. Null values are left unset because the plugin would
  /// forward them as `NSNull` and UserDefaults can abort. A numeric field
  /// that is not a [num] throws, and keys already written in that call stay
  /// written. The 1200 ms duplicate filter is recorded before the awaits, so
  /// a failed write still suppresses an immediate retry of the same map.
  Future<void> syncPayload(Map<String, dynamic> payload) async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return;
    await ensureInitialized();

    final sig = _signature(payload);
    final now = DateTime.now();
    if (_lastSig == sig &&
        _lastPush != null &&
        now.difference(_lastPush!) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastSig = sig;
    _lastPush = now;

    final phase = payload['phase']?.toString() ?? 'no_game';

    await HomeWidget.saveWidgetData<String>('cz_phase', phase);
    await HomeWidget.saveWidgetData<String>(
      'cz_transport',
      payload['transport']?.toString() ?? '',
    );

    Future<void> saveOptInt(String key, dynamic v) async {
      // home_widget forwards null as NSNull. UserDefaults then throws and
      // aborts the process, so a missing value is left unset.
      if (v == null) return;
      final n = v is int ? v : (v as num).toInt();
      await HomeWidget.saveWidgetData<int>(key, n);
    }

    Future<void> saveOptBool(String key, dynamic v) async {
      if (v == null) return;
      await HomeWidget.saveWidgetData<bool>(key, v == true);
    }

    if (phase == 'clock') {
      await saveOptInt('cz_white_ms', payload['whiteTimeMs']);
      await saveOptInt('cz_black_ms', payload['blackTimeMs']);
      await saveOptBool('cz_white_turn', payload['isWhiteTurn']);
      await saveOptBool('cz_timer_running', payload['timerRunning']);
      await saveOptBool('cz_game_paused', payload['gamePaused']);
      await saveOptInt('cz_total_moves', payload['totalMoves']);
      await HomeWidget.saveWidgetData<String>(
        'cz_tc_label',
        payload['timeControlLabel']?.toString() ?? '',
      );
      await saveOptBool('cz_game_finished', payload['gameFinished']);
    } else if (phase == 'no_timer') {
      await saveOptInt('cz_white_ms', null);
      await saveOptInt('cz_black_ms', null);
      await saveOptBool('cz_white_turn', null);
      await saveOptBool('cz_timer_running', null);
      await saveOptBool('cz_game_paused', payload['gamePaused']);
      await saveOptInt('cz_total_moves', payload['totalMoves']);
      await HomeWidget.saveWidgetData<String>('cz_tc_label', '');
      await saveOptBool('cz_game_finished', payload['gameFinished']);
    } else {
      await saveOptInt('cz_white_ms', null);
      await saveOptInt('cz_black_ms', null);
      await saveOptBool('cz_white_turn', null);
      await saveOptBool('cz_timer_running', null);
      await saveOptBool('cz_game_paused', null);
      await saveOptInt('cz_total_moves', null);
      await HomeWidget.saveWidgetData<String>('cz_tc_label', '');
      await saveOptBool('cz_game_finished', null);
    }

    await HomeWidget.updateWidget(
      qualifiedAndroidName: _androidProvider,
      iOSName: _iosKind,
    );
  }

  String _signature(Map<String, dynamic> m) =>
      m.entries.map((e) => '${e.key}=${e.value}').join('|');
}
