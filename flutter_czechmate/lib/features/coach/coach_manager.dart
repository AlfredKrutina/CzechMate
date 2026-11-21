import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/services/prefs_repository.dart';

/// Custom model status cases.
///
/// Values: `notDownloaded`, `downloading`, `ready`, `error`.
enum CustomModelStatus {
  /// The not downloaded value.
  ///
  /// One case of `CustomModelStatus`.
  notDownloaded,
  /// The downloading value.
  ///
  /// One case of `CustomModelStatus`.
  downloading,
  /// The ready value.
  ///
  /// One case of `CustomModelStatus`.
  ready,
  /// The error value.
  ///
  /// One case of `CustomModelStatus`.
  error
}

/// Coach manager.
///
/// Extends `StateNotifier<CustomModelStatus>`. Public operations include
/// `CoachManager`, `requestHint`. Assigning `state` notifies listeners. The
/// notifier is disposed with its provider.
class CoachManager extends StateNotifier<CustomModelStatus> {
  /// Creates a `CoachManager`.
  ///
  /// Arguments declared with `this.` are stored on the new instance. Takes
  /// [notDownloaded].
  CoachManager(this._prefs) : super(CustomModelStatus.notDownloaded);

  final PrefsRepository _prefs;

  /// The last hint.
  ///
  /// Mutable field. Assigning it does not by itself rebuild a widget. Type
  /// `String?`.
  String? lastHint;

  /// Requests hint.
  ///
  /// Takes [fen]. Returns `Future<void>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller. Publishes a
  /// new state value to listeners.
  Future<void> requestHint(String fen) async {
    if (_prefs.coachTraceLogsEnabled) {
      debugPrint('[staging][coach] requestHint fen=$fen');
    }
    state = CustomModelStatus.downloading;
    
    // Placeholder local coach — cloud Gemma/OpenAI run from [CoachScreen] via prefs.
    await Future.delayed(const Duration(seconds: 2));
    
    lastHint =
        'Drž krále v bezpečí a zvaž rošádu — často zlepší tvoji pozici.';
    state = CustomModelStatus.ready;
  }
}

/// The coach manager provider.
///
/// Final field. The value is fixed after initialization. State notifier provider of
/// `CoachManager` exposing `CustomModelStatus`. Created once per container and
/// disposed with it. Dependencies are read when this body runs and are not
/// subscribed for rebuilds.
final coachManagerProvider = StateNotifierProvider<CoachManager, CustomModelStatus>((ref) {
  return CoachManager(ref.read(prefsRepositoryProvider));
});
