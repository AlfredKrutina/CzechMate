import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app_providers.dart';

/// Repository that stores endgame progress data.
///
/// Public operations include `EndgameProgressRepository`, `completedIds`,
/// `markCompleted`.
class EndgameProgressRepository {
  /// Creates a `EndgameProgressRepository`.
  ///
  /// Arguments declared with `this.` are stored on the new instance.
  EndgameProgressRepository(this._prefs);

  /// The storage key.
  ///
  /// Compile-time constant.
  static const storageKey = 'endgame_progress_v1';

  final SharedPreferences _prefs;

  /// Completeds ids.
  ///
  /// Returns `Set<String>`. Returns immediately when `raw == null || raw.isEmpty`.
  /// Returns immediately when `list is! List`.
  Set<String> completedIds() {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = jsonDecode(raw);
      if (list is! List) return {};
      return list.map((e) => e.toString()).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Marks completed.
  ///
  /// Takes [id]. Returns `Future<void>`. Asynchronous. The future completes when
  /// the work finishes, and uncaught errors propagate to the caller.
  Future<void> markCompleted(String id) async {
    final next = completedIds()..add(id);
    await _prefs.setString(storageKey, jsonEncode(next.toList()..sort()));
  }
}

/// The endgame progress repository provider.
///
/// Final field. The value is fixed after initialization. Cached provider of
/// `EndgameProgressRepository`. The instance lives until the container disposes or
/// overrides it. Watched providers rebuild this object when they change.
final endgameProgressRepositoryProvider =
    Provider<EndgameProgressRepository>((ref) {
  return EndgameProgressRepository(ref.watch(sharedPreferencesProvider));
});

/// Bumps when a lesson is saved so open catalogs rebuild.
final endgameProgressTickProvider = StateProvider<int>((ref) => 0);
