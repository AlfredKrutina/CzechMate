# Flutter architecture

Package `czechmate` **1.8.0+7** in `flutter_czechmate/`. SDK constraint `>=3.4.0 <4.0.0`. State is Riverpod 2.5 (`flutter_riverpod`). The app talks to the board over BLE (`flutter_blue_plus`), HTTP (`http`), and WebSocket (`web_socket_channel`).

There is no type named `ChessEngineOrchestrator`. Engine calls go through `localChessEngineProvider`. Transport ownership is `ConnectionOrchestrator` plus `BoardSessionNotifier`.

## Riverpod graph

`lib/app_providers.dart` is the root. Feature notifiers sit next to their screens.

```
sharedPreferencesProvider
        │
        ▼
prefsRepositoryProvider ──────────────► connectionModeUiRefreshProvider
        │
        ├─► boardApiClientProvider  (HTTP; do not cache the client)
        ├─► stockfishApiClientProvider
        │         │
        │         ▼
        │   localChessEngineProvider  → CloudHybridChessEngine
        │
        └─► BoardSessionNotifier(prefs, ref)
                  │
                  ├─ connectionOrchestratorProvider
                  ├─ BleCzechmateClient
                  └─ SnapshotWebSocketClient

coachManagerProvider ── CoachManager
coach chat notifier ─── CoachChatNotifier
aiCoachModeOverrideProvider / engine-hint StateProvider
game UI notifier ────── GameUiNotifier
moveEvalNotifierProvider
boardMaintenanceServiceProvider
endgameProgressRepository
firmware update availability notifier
mainNavTabIndexProvider / progressSegmentProvider
```

`BoardSessionNotifier` is a `StateNotifier<BoardSessionState>`. It reads `connectionOrchestratorProvider` once in the constructor. HTTP always goes through `_ref.read(boardApiClientProvider)` so an invalidated client is not reused.

## `BoardUiState`

`lib/features/board_ui/board_ui_state.dart` is the picture a 2D (and a future 2.5D/3D) view is supposed to read. It does not own sockets or the rules engine.

`BoardState` is the eight firmware strings, mapped as:

`idle`, `setupRequired`, `playing`, `tutorial`, `errorRecovery`, `promotionPending`, `paused`, `finished`.

Anything else becomes `idle`.

`BoardUiState` fields: `fen`, `boardState`, `liftedSquare`, `lastMove`, `guideOverlay`, `errorOverlay`, `setupDiff` (`missing` / `extra`), `flipped`, `orientation` (`BoardOrientation.white` or `.black`), `evaluation`, `whiteTimeMs`, `blackTimeMs`, captured lists, `promotionSquare`.

`GameStatus` (`lib/core/models/game_status_models.dart`) parses the wire. It prefers `board_state`. A missing field falls back to a legacy map from `game_state`. `paused_by_error_recovery` is accepted on the root, on `error_state`, or on the timer object. `setup_diff` uses `SetupDiffJson.tryParse`.

## `ConnectionOrchestrator`

`lib/features/connection/connection_orchestrator.dart`.

Planes: `disconnected`, `bleConnecting`, `bleRealtime`, `lanProbing`, `wifiData`, `wifiSilent`, `bleFallback`.

| API | Meaning |
|-----|---------|
| `commandsUseWebSocket` | Phase is `wifiData` |
| `httpPollSuppressed` | Phase is `wifiData` |
| `heartbeatGap` | 3 s |
| `missedHeartbeatLimit` | 2 (drop `/ws` after ≥ 6 s of silence) |
| `stopHeartbeat` / `stopBackgroundReconnect` | Called from `BoardSessionNotifier.dispose` |

`SnapshotLane` is `ble`, `webSocket`, or `http`. The orchestrator does not hold the sockets. `BoardSessionNotifier` does: `BleCzechmateClient`, `SnapshotWebSocketClient`, and the HTTP client.

Coexistence rules implemented in the notifier:

- A fresh BLE connection sets a cooldown. `connectWifi` during that window is refused because it drops GATT.
- `effectiveConnectionMode == 'ble_only'` skips Wi-Fi provision and STA/AP joins. See the audit: that getter currently ignores the saved mode and returns `auto` unless a one-shot override is set.
- LAN addresses whose third IPv4 octet is in `wifiBlockedThirdOctets` are skipped. See the audit: the getter currently returns an empty set.
- Commands on BLE and `/ws` throw unless `cmd_ack` has `ok: true`.
- `wifi_survey` results return through `cmd_ack` on an encrypted link from the app’s point of view; the firmware no longer rejects an unencrypted survey with ATT `0x08`.

`dispose()` stops the orchestrator heartbeat and reconnect loop, cancels poll and handoff timers, stops Wi-Fi transport, and disconnects BLE. It does not clear `BleCzechmateClient.onAckTimeout`.

## Engine

`LocalChessEngine` (`lib/core/services/local_chess_engine.dart`) is the UCI-shaped surface:

- `init()`
- `evaluate(fen, {depth})` → `LocalEngineScore` (`pawns`, `mate`, `text`)
- `bestMove(fen, {depth})` → `LocalEngineLine` (`uci`, `from`, `to`, `score`)
- `dispose()`

The registered implementation is `CloudHybridChessEngine`, which calls `StockfishApiClient` (chess-api.com). Callers (`game_screen.dart` and the analysis path) depend on the abstract class so a later on-device engine can replace the provider. Default depth is 12. Disposed calls throw `StateError`.

Hints that need the physical board still go through `BoardSessionNotifier` (`hint` commands and `guide` on the snapshot). The engine does not talk BLE itself.

## AI coach

| Piece | File |
|-------|------|
| `CoachManager` | `lib/features/coach/coach_manager.dart` |
| `CoachChatNotifier` | `lib/features/coach/coach_chat_notifier.dart` |
| Mode override and engine hint | `lib/features/coach/ai_coach_context.dart` |
| Settings | `lib/features/settings/coach_ai_settings_screen.dart` |

Keys and endpoints live in `PrefsRepository`: OpenAI-compatible, Gemini, Gemma, Groq, xAI, Ollama, Azure. The chat notifier reads the session snapshot (FEN, side, last moves) and the selected provider. `aiCoachModeOverrideProvider` forces a mode for one screen. `AiCoachEngineHint` carries a line the coach can quote without starting another search.

## `TabletopClockScreen`

`lib/features/clock/tabletop_clock_screen.dart`.

Full-screen clock. It reads the session timer and `paused_by_error_recovery` / `error_recovery`: while the firmware holds the clock, the tabletop clock holds too. Local tickers (`_ticker`, `_pulse`) are disposed with the widget. Custom time controls use minute and increment fields that are disposed with the dialog. Pressure styling (`TabletopPressure.crimson` and the warm palette) is visual only and does not change the firmware clock.

## `ShareStudio`

`lib/features/share/share_studio_sheet.dart`, with `game_share_export_canvas.dart` and `export_board_preview.dart`.

Builds a still image of the board (light `0xFFE8D4B8`, dark `0xFFB58863` in the export canvas), the result, and the eval chart. Share uses `share_plus`. Block order and chart palette come from `PrefsRepository` (`keyExportShareBlockOrder`, `keyChartPalettePreset`, `keyChartPaletteCustom`). End-of-game numbers come from `GameEndReportModel`. The think-time split in that model assigns odd move indexes to White; the comment in the same function says index 1 is Black. See the audit.

Opening titles on the report call `OpeningEco.titleForFen`. That helper lowercases the FEN before matching, so white pieces collapse into black pieces. See the audit.

## Snapshot decode

`GameSnapshotCodec.decodeRepairingAndNormalizing` (`lib/core/utils/game_snapshot_codec.dart`):

1. `GameJsonRepair.repairStatusString`
2. `jsonDecode`
3. `GameSnapshot.fromJson`
4. `status.absorbingRootContract` so root-level `board_state`, `fen`, `setup_diff`, and `guide` fill the status
5. `normalizingBoardRowsFromFirmwareExportIfNeeded`

Step 5 flips the board vertically when the white king’s row index is lower than the black king’s. The same test exists as an instance method on `GameSnapshot` (`game_snapshot.dart`), and that method hides the extension of the same name. History, captures, and the clock are not remapped. A real game where the white king has crossed above the black king also matches, so a mid-game position can be mirrored. See the audit.

## Commands

`BoardCommandPayload` (`lib/core/protocol/board_command_payload.dart`) builds the JSON bodies (`move`, hints, timer, Wi-Fi, OTA). `stamp` adds `req` and the session epoch. `beginEpoch()` increments `epoch` and sets `_nextId` back to 1. Waiters in `SnapshotWebSocketClient` and `BleCzechmateClient` are keyed by that id. A new epoch that reuses id 1 while an old waiter is still in the map can complete the wrong command.

BLE ack wait timeout is 900 ms. WebSocket default is 2 s. On timeout the waiter is removed and `BoardCommandAckTimeout` is thrown. The `Completer` itself is not completed. A late ack after removal is ignored. See the audit.

## Layout

| Directory | Holds |
|-----------|--------|
| `lib/core/models` | Snapshot, status, end-game report |
| `lib/core/protocol` | Command bodies and ids |
| `lib/core/services` | BLE, WebSocket, HTTP, prefs, engine |
| `lib/core/utils` | FEN/ECO, snapshot codec |
| `lib/features/connection` | Session notifier, orchestrator, discovery |
| `lib/features/board_ui` | `BoardUiState` |
| `lib/features/game` | Play screen, board view, report |
| `lib/features/clock` | Tabletop clock |
| `lib/features/coach` | AI coach |
| `lib/features/share` | Share studio |
| `lib/features/analysis` | Eval chart, move eval |
| `lib/features/opening` | Opening lessons |
| `lib/features/endgame` | Endgame trainer |
| `lib/features/settings` | Connection, coach keys, lamp, firmware update |

User-visible strings go through `context.l10n` (`tool/generate_arb.py`), not hard-coded copy.
