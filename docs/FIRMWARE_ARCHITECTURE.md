# Firmware architecture

ESP-IDF application `esp32_chess_v24`, version **1.8.0**, target **ESP32-C6**. Live sensing is Hall over I2C. The reed matrix is not initialised. Numbers below are the macros in `components/freertos_chess/include/freertos_chess.h` and the `xTaskCreate` calls in `main/main.c` (`create_system_tasks`).

## Tasks

| Task | Priority | Stack | Created | Role |
|------|----------|-------|---------|------|
| `led_task` | 7 | 8 KiB | always | WS2812/SK6812 timing, animations, button LEDs |
| `squares_task` | 6 | 4 KiB | always | Hall I2C scan. STM32 boot flash, when enabled, waits here before Wi-Fi |
| `button_task` | 5 | 3 KiB | always | Gesture / button edges |
| `game_task` | 4 | 6 KiB | always | Rules, timer, JSON export, LED guide frames. Loop about 100 ms. Subscribes to TWDT |
| `uart_task` | 3 | 5 KiB | always | Console. Self-registers with TWDT |
| `web_server_task` | 3 | 20 KiB | always | Wi-Fi, HTTP, `/ws`. The file header comment that says priority 2 is stale; the macro is 3 |
| `ha_light_task` | 3 | 8 KiB | always | MQTT Home Assistant lamp |
| `test_task` | 1 | 4 KiB | menuconfig | Debug commands |
| NimBLE host | IDF | 8192 (`CONFIG_BT_NIMBLE_HOST_TASK_STACK_SIZE`) | `ble_task_init` when `CONFIG_BT_ENABLED` | GATT. Must not block on `game_task` |
| `httpd` | IDF | 8192 (`config.stack_size` in `web_server_task.c`) | with the server | HTTP. Large JSON is kept off this stack |
| `wifi_survey` / `wifi_ble_prov` / `wifi_ap_set` | 5 | 8192 | on demand | BLE Wi-Fi helpers |
| `fac_rst` | 10 | 4096 | on factory reset | Erases the NVS partition and restarts |

Not created: `animation_task`, `screen_saver` task, Matter, reset-button task, promotion-button task. Their stack macros remain in the header. Animations run in `led_task` / `unified_animation_manager`.

`esp-mqtt` falls back to a 6144-byte task stack when `task.stack_size` is 0. The URI is `mqtt://`, so mbedtls content buffers are not taken. MQTT must leave `CHESS_WIFI_HEAP_FLOOR_BYTES` (20 KiB) and a largest free block of `CHESS_WIFI_LARGEST_FLOOR_BYTES` (4 KiB).

## Queues

| Handle | Depth | Item |
|--------|------:|------|
| `squares_command_queue` | 8 | Scan / reset / test |
| `button_event_queue` | 5 | Press, release, long press |
| `button_command_queue` | — | Button commands |
| `uart_command_queue` | 10 | Commands (`game_response_t`, 64-byte text) |
| `uart_response_queue` | 10 | Replies to the console |
| `game_command_queue` | 24 | `game_cmd_t` from web, BLE, UART, matrix |
| `game_event_queue` | — | Session events for `led_task` |
| `web_server_command_queue` | 10 | HTTP-side commands |
| `web_server_status_queue` | 10 | Status |
| `test_command_queue` | 16 | `uint8` test opcodes |
| UART output queue | 20 | `uart_message_t` |

LED command queues were removed. Game code paints LEDs by direct calls and `game_event_queue`. Do not block a queue send with `portMAX_DELAY` on a task that is on the TWDT.

## Mutexes

| Handle | Protects |
|--------|----------|
| `led_mutex` | LED state. Timeout macro `LED_MUTEX_TIMEOUT_MS` (200 ms) |
| `squares_mutex` | Matrix / Hall state |
| `button_mutex` | Button state |
| `game_mutex` | Chess session. `game_task` owns the session globals; any other task must take this mutex |
| `system_mutex` | Cross-system sections |
| UART mutex | Console output |

`s_pair_mux` is a `portMUX` for the BLE pairing window (host task and `esp_timer`). `s_guide_mux` covers the LED guide snapshot copied into JSON.

## Memory

- `game_task` stack is 6 KiB. Several error paths in `game_physical.c` still place `char error_msg[1024]` on that stack. See the audit.
- NimBLE host stack is 8 KiB. The GATT write callback still allocates `uint8_t tmp[768]` on that stack. A static `s_ble_cmd_copy[768]` exists beside it.
- Snapshot FEN uses `char fen[128]` because `position_to_fen` rejects a smaller buffer.
- Heartbeat JSON cap is 256 bytes. `cmd_ack` is built in a 320-byte stack buffer. Network JSON uses a 768-byte buffer.
- Wi-Fi heap floor: 20 KiB free, 4 KiB largest block. MQTT and the web task must not spend that reserve.
- `chess_core` keeps two static `position_t` buffers (`s_core_trial`, `s_core_apply`). They are not reentrant. Call them only from `game_task`, and do not nest `position_from_fen` / `position_legal` / repetition replay.

## `board_state`

Computed in `game_build` status export and, with the same order, in `web_heartbeat_board_state`. The eight wire strings are listed in `docs/PROTOCOL.md`. `GAME_STATE_ERROR_RECOVERY` and `GAME_STATE_WAITING_FOR_BOARD_SETUP` are not exported as `game_state` names; `game_state` stays `idle` and `board_state` carries `error_recovery` or `setup_required`.

`paused_by_error_recovery` is a timer flag (`game_timer.c`). While it is set, the clock does not count. The flag is cleared on resume and on timer reset. JSON repeats it on `error_state` and on the timer object.

## Hall sensors

`squares_task` drives `hall_i2c_squares.c` when `CONFIG_CHESS_MATRIX_INPUT_I2C_HALL` is set (the live Hall profiles). Each square is a Hall pair. The scan reports occupancy, piece type, and colour. A blob stored for the scan carries a CRC32 over the bytes after the first 8. Wiring and the STM32 companion are in `context/hardware/WIRING_ESP_STM4.md`. Recognition limits are in `context/firmware/rozpoznani-figur-2026-10-23.md`.

Hall chaos / restore can publish `guide.kind = restore`. That path is compiled only with the Hall input option.

## LED guide and wake

`game_led_guide_squares(kind, message_key, squares, count)` (`game_led_direct.c`) writes the open LED frame and stores a `game_led_guide_info_t`:

- `from_sq` — first `GAME_LED_GUIDE_SOURCE`
- `to_sq` — first `GAME_LED_GUIDE_TARGET`
- `zone[]` — up to 8 squares tagged zone, setup, or error
- `kind`, `message_key` — copied into fixed buffers and later into snapshot `guide`

Callers in `game_hall_position.c` pass `castle` / `guide.castle`, `en_passant` / `guide.en_passant`, and `capture` / `guide.capture`. The function no-ops when the LED frame is not open or the square list is empty. Squares `>= 64` are skipped.

`game_led_wake_output()` leaves lamp hold and forced blackout, stops the end-game animation, posts a lamp control event, and asks `ha_light` for `HA_MODE_GAME` when the lamp is off or still in HA mode. A lamp brightness of 0 is treated as a temporary blackout; game pixels then use global brightness 100 on the 0–100 scale. The actual strip update is deferred: `s_wake_pending` is set, and `game_led_wake_commit_pending()` posts `GAME_EVT_CTRL_FORCE_UPDATE`. Opening trainer, puzzle start, and game init call wake so a previous blackout does not hide the next position.

Square index to LED index is `components/freertos_chess/led_mapping.c`. The chain starts at **e1 = LED 0**. Invalid coordinates also return **0**, so a bad square is indistinguishable from e1. `a1` is LED 63 on the 270° quadrant, not LED 0.

`LED_CMD_DISABLE` and `LED_CMD_ANIM_CHECKMATE` are both numeric **25**. `LED_CMD_ENABLE` aliases reserved slot 26. `led_task` switches on the checkmate animation, not on the disable name. See the audit.

## Home Assistant MQTT

`ha_light_task` (`components/ha_light_task/ha_light_task.c`):

| Item | Value |
|------|-------|
| Default broker | `homeassistant.local` port 1883 |
| NVS namespace | `mqtt_config` (`mqtt_save_config_to_nvs` / `mqtt_get_config`) |
| Discovery prefix | `homeassistant` |
| Modes | `HA_MODE_GAME` (0, board pixels) and `HA_MODE_HA` (1, RGB lamp) |
| Task | priority 3, stack 8 KiB |

`game_led_wake_output` reads `ha_light_get_state` and forces game mode so a HA lamp session does not keep the playing surface dark. Turning the lamp off while staying in `HA_MODE_HA` is a separate API (`ha_light_task.h`) and is not the game wake path.

## Boot order

`create_system_tasks()` creates LED, then squares, then button, UART, game, optional test, web server, and HA. When STM32 auto-flash is enabled, a semaphore is prepared before `squares_task`, and main waits for the flash to finish before Wi-Fi so the web task does not contend for I2C. BLE starts from `ble_task_init()` (NimBLE port), not from `xTaskCreate` in `main`.

## Where to read next

Protocol fields and UUIDs: `docs/PROTOCOL.md`. Open defects (stack arrays, LED opcode alias, non-reentrant chess core): `docs/CODE_AUDIT_BUGS.md`.
