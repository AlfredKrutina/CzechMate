# Code audit — open defects

Checked against the tree on 2026-11-20. Only the live `components/`, `main/`, and `flutter_czechmate/lib/` paths are in scope. Archived copies under `kos/` are ignored even when they repeat the same lines.

Counts below are **open** findings. Resolved items are listed first and are not included in the counts.

## Rechecked earlier reports

| Report | Status | Evidence |
|--------|--------|----------|
| `wifi_survey` rejected without SMP, iOS apple-code 8 | **Fixed** on the firmware path | `components/web_server_task/web_server_task.c:2319-2337`. Survey is dispatched with no `ble_task_conn_is_encrypted()` gate. The comment records that the old reject was ATT `0x08`. Credential commands (`wifi_sta_config`, `factory_reset`, OTA) stay gated. The Flutter mapper still treats `FlutterBluePlusException.code == 8` as pairing (`ble_czechmate_client.dart:685-696`), which is correct for a real authorization error. |
| `status.fen` buffer shorter than `position_to_fen` requires | **Fixed** | `components/game_task/game_json_export.c:276-305`. `char fen[128]`. The comment states `position_to_fen()` rejects `out_cap < 128`. Failure still exports an empty string. |
| `tutorial` exported ahead of `setup_required` | **Fixed** | `game_json_export.c:286-291` and `web_server_task.c:2822-2826`. Setup is tested first, with an explicit comment that placement wins over an overlapping tutorial flag. |
| `BoardSessionNotifier.dispose` left timers running | **Partly fixed** | `board_session_notifier.dart:154-163` stops the orchestrator, poll, handoff, mock clock, and Wi-Fi, then disconnects BLE. **Still open:** `onAckTimeout` assigned at lines 67-68 is not cleared, so a late BLE timeout can call `refreshNow()` after dispose. Filed as LOW-3. |

## Open counts

| Severity | Count |
|----------|------:|
| CRITICAL | 1 |
| HIGH | 6 |
| MEDIUM | 6 |
| LOW | 3 |
| **Open total** | **16** |

---

## CRITICAL

### C-1 — `factory_reset` confirm is a substring search

- **Where:** `components/web_server_task/web_handlers_system.c:744-754`, used by the HTTP handler and by BLE dispatch (`web_server_task.c:2312`).
- **Cause:** `json_body_has_factory_confirm` returns true when the raw body contains the characters `"confirm"` anywhere and the characters `erase_all_nvs` anywhere. It does not parse JSON. A body such as `{"note":"erase_all_nvs","confirm_hint":1}` matches. So does a confirm value nested in another string.
- **Effect:** The worker erases the whole default NVS partition and restarts (`factory_reset_worker`, priority 10).
- **Fix:** Parse with cJSON. Require a string field `confirm` whose value is exactly `erase_all_nvs`. Reject every other type.

---

## HIGH

### H-1 — 768-byte buffer on the NimBLE host stack

- **Where:** `components/ble_task/ble_nimble_impl.c:416` (`uint8_t tmp[768]` inside `czechmate_gatt_access`, write path). Host stack is 8192 bytes (file header, line 4). A static `s_ble_cmd_copy[768]` already exists at line 142 for the opposite reason (“saves stack compared to local tmp[768]”).
- **Cause:** The GATT callback still copies the ATT payload onto the host stack, then may call `ota_update_ble_feed_chunk` or the JSON command dispatcher before returning.
- **Effect:** A full 768-byte write plus the NimBLE frame and the dispatcher can overflow the 8 KiB host task. Overflow here takes down the controller host, not only the command.
- **Fix:** Copy into `s_ble_cmd_copy` (or one static/heap buffer guarded by the existing “one GATT write” rule). Keep only a pointer and a length on the host stack.

### H-2 — `char error_msg[1024]` on the 6 KiB `game_task` stack

- **Where:** `components/game_task/game_physical.c:2802`, `2897`, `2937`, `2956`, `3043`. Stack is `GAME_TASK_STACK_SIZE` (6 KiB). The file header at lines 1-6 already warns about this. `game_cmd_reply` copies only 63 bytes into `game_response_t.data`.
- **Cause:** Each error path allocates a 1 KiB array to format a message the queue cannot hold.
- **Effect:** One of these frames plus the physical-move call chain (LED guide, JSON, mutex) leaves little margin on a 6 KiB task that is on the TWDT. Nested error formatting overflows the task.
- **Fix:** Use a function-static or file-static buffer (game_task is the only caller), or format into the 64-byte reply directly.

### H-3 — `LED_CMD_DISABLE` and `LED_CMD_ANIM_CHECKMATE` are both 25

- **Where:** `components/freertos_chess/include/chess_types.h:291-301`.
- **Cause:** `LED_CMD_ANIM_CHECKMATE = 25` and `LED_CMD_DISABLE = 25`. `LED_CMD_ENABLE = 26` aliases `LED_CMD_RESERVED_SLOT_26`. The header warning says `led_task` has a case for checkmate, not for these names.
- **Effect:** A “disable the driver” command is the checkmate animation opcode. Enable is a reserved slot. Callers cannot turn the strip off through this enum.
- **Fix:** Give `LED_CMD_DISABLE` and `LED_CMD_ENABLE` values that are not used (after 30, or the reserved holes that `led_task` actually handles). Do not reuse 25 or 26.

### H-4 — UART “WDT recovery” starts on any `error_count > 0`

- **Where:** `components/uart_task/uart_task.c:2445-2461`.
- **Cause:** Entering recovery mode is gated on `error_count > 0`, not on a TWDT failure. The block sits on the USB-Serial-JTAG `getchar` path. Recovery lasts 10 s, then clears `error_count`.
- **Effect:** A normal command parse error forces the 1 ms delay and extra WDT resets for 10 seconds, and then wipes the error counter. A real watchdog stall and a typo share one latch.
- **Fix:** Set the latch only from the TWDT handler (or from `esp_task_wdt_reset` failure at the sites that already log it). Keep `error_count` as a command statistic.

### H-5 — `s_core_trial` is process-global and not reentrant

- **Where:** `components/chess_core/position.c:13-16` (`static position_t s_core_trial`). Documented on `components/chess_core/include/position.h`, `fen.c`, `movegen.c`, and `position_internal.h`.
- **Cause:** `position_from_fen`, legality trials, and repetition replay all write `s_core_trial`. `position_apply` uses a second static, `s_core_apply`. `position_has_legal_move` calls `position_legal` while scanning, so the position passed in must not itself be `s_core_trial`.
- **Effect:** A nested status or legality check during FEN parse corrupts the trial. History older than 200 plies is dropped, so undo and threefold repetition cannot see it. Safe only while every caller is `game_task` and does not nest.
- **Fix:** Pass a caller-owned `position_t` scratch into parse, legal, and repetition. Until that lands, do not call these functions from BLE, HTTP, or the LED task, and do not call `position_legal` from inside `position_from_fen`.

### H-6 — Board orientation flips whenever the white king’s row index is smaller

- **Where:** `flutter_czechmate/lib/core/models/game_snapshot.dart:64-104` (instance method) and `flutter_czechmate/lib/core/utils/game_snapshot_codec.dart:47-89` (extension plus `boardAppearsFirmwareWhiteNearRowZero`). The codec calls the instance method, which hides the extension.
- **Cause:** The heuristic is “white king row < black king row”, last `K` / `k` wins. That is true for a firmware export with white on rank 1 at row 0. It is also true in the app’s normal orientation (row 0 = rank 8) whenever the white king has crossed above the black king.
- **Effect:** A mid-game snapshot is mirrored. History, captures, and the clock are not remapped, so arrows and the clock no longer match the squares. The lifted-piece row is mirrored, which desynchronises it from an unflipped FEN.
- **Fix:** Orient from a fixed contract (FEN rank 8 is row 0, or an explicit `orientation` field). Do not infer orientation from king rows. Delete one of the two same-named methods so the codec cannot hide the other.

---

## MEDIUM

### M-1 — Promotion hints never report check

- **Where:** `components/game_task/game_task.c:1117-1143`, called at 1209, 1275, and 1314.
- **Cause:** `suggestion_gives_check` always sets `mv.promo = POS_PROMO_NONE`. `position_apply` then leaves a last-rank pawn as a pawn and does not switch side (`position.h`). `white` is computed and discarded (`(void)white`). `st.in_check` is therefore not “opponent is in check after a queen promotion”.
- **Effect:** Hint lists mark promoting moves as non-checks, including mate-in-one promotions.
- **Fix:** Apply the suggestion with the promotion the UI will offer (at least queen). Use the side-to-move after a successful apply, and test the opponent’s king.

### M-2 — `OpeningEco.titleForFen` lowercases the FEN

- **Where:** `flutter_czechmate/lib/core/utils/opening_eco.dart:14-31`. Callers: `analysis_screen.dart:427`, `game_end_report_screen.dart:699`.
- **Cause:** `fen.trim().toLowerCase()` runs before the prefix tests. White pawns (`P`) become `p`. The `1. e4` placement `…/4P3/…` becomes `…/4p3/…` and matches the Englund pattern. The Scandinavian and “open game” prefixes have the same collapse. The file comment already says this.
- **Effect:** A normal king-pawn opening is titled “Englund Defence (unusual)”. The starting position still matches because both sides are lowercase letters in the pattern.
- **Fix:** Match the piece-placement field without changing case. Keep separate prefixes for white and black pawn moves.

### M-3 — End-game think time assigns Black’s gaps to White

- **Where:** `flutter_czechmate/lib/core/models/game_end_report_model.dart:66-68` (contract comment) and `113-125` (loop).
- **Cause:** The comment says index 1 is Black’s reply to White’s move 0, and that odd indexes go to White and even indexes to Black. The loop then adds odd `i` to `wTotalMs` and even `i` to `bTotalMs`. The gap before move `i` is the time the player who played move `i` used. Move 1 is Black, but the milliseconds are stored as White.
- **Effect:** `whiteAvgMoveSec` and `blackAvgMoveSec` on the report and in Share Studio are swapped for every timed game that has two or more timestamps.
- **Fix:** Add odd indexes to Black and even indexes (the gap before White’s move 2, 4, …) to White. Align the comment with that assignment.

### M-4 — `effectiveConnectionMode` ignores the saved mode

- **Where:** `flutter_czechmate/lib/core/services/prefs_repository.dart:406-440`. Readers include `board_session_notifier.dart` (209, 307, 789) and `board_discovery_screen.dart:123`, `349`.
- **Cause:** `connectionMode` correctly returns `wifi_only`, `ble_only`, or `auto` (and the legacy bool). `effectiveConnectionMode` returns `nextConnectionTransportOnce ?? 'auto'` and never reads `connectionMode`. The comment on the getter says the one-shot override wins and otherwise the mode is always `auto`.
- **Effect:** A saved `ble_only` / `wifi_only` does not stick. Only the one-shot key changes behaviour. `preferBluetoothOnly` is also wrong because it compares `effectiveConnectionMode` to `ble_only`.
- **Fix:** `nextConnectionTransportOnce ?? connectionMode`.

### M-5 — `wifiBlockedThirdOctets` is hard-wired empty

- **Where:** `flutter_czechmate/lib/core/services/prefs_repository.dart:127-148`. The session still consults the getter (`board_session_notifier.dart` around 763, 771, 812, 821, 946). The editor reads `wifiBlockedThirdOctetsEditingText()` (`settings_ip_filter_page.dart:32`).
- **Cause:** The getter returns `const {}` and ignores `keyWifiBlockedThirdOctets`. The editor still shows `88` when the key is absent, and `setWifiBlockedThirdOctetsFromUi` still writes the key. `clearWifiBlockedThirdOctetsToDefault` removes the key so the editor shows `88` again.
- **Effect:** The LAN filter never blocks, including octet 88. The settings screen shows a filter the connector does not apply.
- **Fix:** Parse the stored CSV in the getter. Use the same default (`{88}` when the key is absent, empty when the stored string is empty) that the editor already documents.

### M-6 — `power_guard_on_boot` sets `s_noted` before NVS is usable

- **Where:** `components/led_task/power_guard.c:76-90`.
- **Cause:** `s_noted = true` runs before `nvs_flash_init()`. If init returns `ESP_ERR_NVS_NO_FREE_PAGES`, `ESP_ERR_NVS_NEW_VERSION_FOUND`, or any other error, the function returns and every later call is a no-op.
- **Effect:** A brownout boot that loses the NVS race never increments `s_streak` and never latches the 50 % LED cap. The next boot will not retry inside this process image either, because `s_noted` stays true. Full brightness after a brownout is how the streak is supposed to trip.
- **Fix:** Set `s_noted` only after a successful load (and a successful streak update). On `NVS_NO_FREE_PAGES` / `NEW_VERSION_FOUND`, erase or let the normal NVS init in `app_main` finish first, then call this function.

---

## LOW

### L-1 — Command `Completer`s are abandoned on timeout

- **Where:** `flutter_czechmate/lib/core/services/web_socket_manager.dart:315-328` and `flutter_czechmate/lib/core/services/ble_czechmate_client.dart:731-754`.
- **Cause:** The waiter is stored, then `pending.future.timeout(...)` is awaited. On `TimeoutException` the id is removed from the map and `BoardCommandAckTimeout` is thrown. Nothing calls `pending.complete` or `completeError`.
- **Effect:** The caller unblocks, because `timeout` fails the wrapper future. The original `Completer` stays incomplete. A late ack that arrives before `remove` can still complete it; a late ack after `remove` is dropped. Combined with L-2, a recycled id can be completed by the late ack of the previous command.
- **Fix:** On timeout, `completeError(BoardCommandAckTimeout)` if the completer is not yet completed, then remove it. Ignore acks whose completer is already completed.

### L-2 — `beginEpoch()` resets `_nextId` to 1

- **Where:** `flutter_czechmate/lib/core/protocol/board_command_payload.dart:307-322`. Called from `board_session_notifier.dart:449`.
- **Cause:** `_nextId` is process-global. `beginEpoch` sets it back to 1 while BLE or WebSocket waiters may still be keyed by 1…n from the previous session. `allocateId` wraps only at `0x7fffffff`.
- **Effect:** The next command reuses an id that a late `cmd_ack` still carries. The new waiter completes with the old ack (or the old timeout path deletes the new waiter).
- **Fix:** Do not reset `_nextId`. Put `epoch` on the ack and ignore acks whose epoch is not current. Or complete and clear every waiter before resetting.

### L-3 — `dispose` leaves the BLE ack callback installed

- **Where:** `flutter_czechmate/lib/features/connection/board_session_notifier.dart:67-68` and `154-163`.
- **Cause:** The constructor sets `_ble.onAckTimeout` to `refreshNow()`. `dispose` disconnects BLE asynchronously (`unawaited`) and does not set the callback to null.
- **Effect:** An ack timeout that fires while disconnect is in progress calls `refreshNow()` on a disposed `StateNotifier`.
- **Fix:** In `dispose`, set `_ble.onAckTimeout = null` (and any other client callbacks) before `disconnect()`.

---

## LED index note (not a separate finding)

Invalid square lookups in `components/freertos_chess/led_mapping.c:59`, `98`, and `106` `return 0`. LED 0 is e1 (`led_mapping.c:132`). `a1` is LED 63 (`:142`), not 0. The live bug is “error and e1 share LED 0”, not “a1 and e1 share LED 0”. Fix by returning a dedicated invalid index (`0xFF`) and teaching `led_task` to ignore it. Severity sits under the LED theme of H-3; it is called out here so the old “a1/e1” wording is not repeated as if both squares were index 0.

## Not reproduced

- A second `char fen[64]` (or any buffer under 128) on the status export path. The export buffer is 128.
- `wifi_survey` still requiring encryption. It does not.
- `board_state` still preferring `tutorial` over `setup_required`. It does not.
