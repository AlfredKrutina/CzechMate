import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app_providers.dart';

class EndgameProgressRepository {
  EndgameProgressRepository(this._prefs);

  static const storageKey = 'endgame_progress_v1';

  final SharedPreferences _prefs;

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

  Future<void> markCompleted(String id) async {
    final next = completedIds()..add(id);
    await _prefs.setString(storageKey, jsonEncode(next.toList()..sort()));
  }
}

final endgameProgressRepositoryProvider =
    Provider<EndgameProgressRepository>((ref) {
  return EndgameProgressRepository(ref.watch(sharedPreferencesProvider));
});

/// Bumps when a lesson is saved so open catalogs rebuild.
final endgameProgressTickProvider = StateProvider<int>((ref) => 0);
