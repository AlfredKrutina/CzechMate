import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_navigation.dart';
import 'core/services/board_api_client.dart';
import 'core/services/board_home_widget_sync.dart';
import 'core/services/live_activity_service.dart';
import 'core/services/prefs_repository.dart';
import 'core/services/local_chess_engine.dart';
import 'core/services/stockfish_api_client.dart';
import 'core/services/watch_connectivity_service.dart';
import 'features/opening/opening_progress_repository.dart';

/// Bottom navigation (`_MainShell`) — see [AppMainTab] in `app_navigation.dart` for indexes.
/// Starts on the last used tab; the shell switches to Play when the board reports a running game.
final mainNavTabIndexProvider = StateProvider<int>((ref) {
  final last = ref.read(prefsRepositoryProvider).lastMainTab;
  return (last >= 0 && last < AppMainTab.count) ? last : 0;
});

/// After changing the connection mode (`setConnectionMode` / `setNextConnectionTransportOnce`) —
/// invalidates dependent widgets (IndexedStack without own Prefs listen).
final connectionModeUiRefreshProvider = StateProvider<int>((ref) => 0);

/// Progress Tab: 0 = Tutorial, 1 = Statistics (like `ProgressTabView` on iOS).
final progressSegmentProvider = StateProvider<int>((ref) => 0);

/// Override in `main()` via `ProviderScope(overrides: [...])`.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw StateError('SharedPreferences — nastav override v main()');
});

/// Must not `watch(prefs)` — any prefs invalidation would close `http.Client` and the old
/// reference in [BoardSessionNotifier] would then report "Client is already closed".
final boardApiClientProvider = Provider<BoardApiClient>((ref) {
  final c = BoardApiClient(
    resolveBoardApiBearerToken: () =>
        ref.read(prefsRepositoryProvider).boardApiToken,
    resolveBoardCommandToken: () =>
        ref.read(prefsRepositoryProvider).boardCommandToken,
  );
  ref.onDispose(c.close);
  return c;
});

/// Provides the shared preferences repository.
///
/// Rebuilds when `sharedPreferencesProvider` changes. Callers should read settings
/// through this repository rather than touching `SharedPreferences` themselves.
final prefsRepositoryProvider = Provider<PrefsRepository>((ref) {
  return PrefsRepository(ref.watch(sharedPreferencesProvider));
});

/// Provides opening-trainer progress storage.
///
/// Uses the app `SharedPreferences` instance. The repository is recreated if that
/// instance changes.
final openingProgressRepositoryProvider =
    Provider<OpeningProgressRepository>((ref) {
  return OpeningProgressRepository(ref.watch(sharedPreferencesProvider));
});

/// Provides the Live Activity bridge.
///
/// Holds one `LiveActivityService` for the container. The provider does not start
/// an activity by itself.
final liveActivityServiceProvider = Provider<LiveActivityService>((ref) {
  return LiveActivityService();
});

/// Provides home-screen widget synchronization.
///
/// Holds one `BoardHomeWidgetSync`. Callers push the current board snapshot to the
/// platform widget through it.
final boardHomeWidgetSyncProvider = Provider<BoardHomeWidgetSync>((ref) {
  return BoardHomeWidgetSync();
});

/// Provides the watch connectivity service.
///
/// Holds one `WatchConnectivityService` used to deliver clock and game commands to
/// a paired watch.
final watchConnectivityServiceProvider = Provider<WatchConnectivityService>((ref) {
  return WatchConnectivityService();
});

/// Provides the remote Stockfish HTTP client.
///
/// Reads the base URL from preferences when the provider is first created. The
/// dispose callback closes the client. Do not keep the instance across an
/// invalidation.
final stockfishApiClientProvider = Provider<StockfishApiClient>((ref) {
  final base = ref.read(prefsRepositoryProvider).stockfishApiBaseUrl;
  final c = StockfishApiClient(baseUrl: base);
  ref.onDispose(c.close);
  return c;
});

/// Cloud cascade behind [LocalChessEngine]. Replace this provider with an
/// on-device MIT/Apache engine without touching callers.
final localChessEngineProvider = Provider<LocalChessEngine>((ref) {
  final engine = CloudHybridChessEngine(ref.watch(stockfishApiClientProvider));
  ref.onDispose(engine.dispose);
  return engine;
});

/// Parity `NWPathMonitor` — connection status for Stockfish / Wi‑Fi alerts vs. data.
final networkConnectivityProvider = StreamProvider<List<ConnectivityResult>>((ref) async* {
  final c = Connectivity();
  try {
    yield await c.checkConnectivity();
  } catch (_) {
    yield <ConnectivityResult>[ConnectivityResult.none];
  }
  await for (final list in c.onConnectivityChanged) {
    yield list;
  }
});
