# CzechMate

Smart physical chessboard. The live firmware is **Hall I2C** on **ESP32-C6** (project `esp32_chess_v24`, version **1.8.0**). The Flutter client lives in `flutter_czechmate/` (package `czechmate`, version **1.8.0+7**). The reed-matrix V1 prototype is archived under `kos/v1-reed` and is not linked into the live image.

Product page: [alfredkrutina.github.io/CzechMate/downloads.html](https://alfredkrutina.github.io/CzechMate/downloads.html). Release binaries: [GitHub Releases](https://github.com/AlfredKrutina/CzechMate/releases/latest).

## Repository map

| Path | Role |
|------|------|
| `main/` | ESP-IDF entry: task creation, boot, STM32 auto-flash hook |
| `components/` | Firmware components (game, BLE, web, LEDs, Hall, chess rules, HA) |
| `flutter_czechmate/` | Flutter app (BLE, HTTP, WebSocket) |
| `docs/` | Protocol, firmware architecture, Flutter architecture, code audit |
| `context/` | Hardware notes, wiring, sensing limits |
| `kos/` | Archived V1 reed tree. Not part of the live build |
| `sdkconfig.defaults*` | IDF profiles (`hall_v2`, `hall_pcb`, `ble_only`, gameplay) |

## Features

| Area | Behaviour in this tree |
|------|------------------------|
| Sensing | Hall pairs over I2C (`squares_task` / `hall_i2c_squares`). Occupancy, piece type, and colour. Limits: `context/firmware/rozpoznani-figur-2026-10-23.md`. |
| LEDs | SK6812/WS2812 chain. Square map starts at **e1 = LED 0**. Moves, check, mate, errors, teaching. `game_led_guide_squares` paints a guide frame; `game_led_wake_output` returns the strip to game mode. |
| Rules | `chess_core`: castling, en passant, promotion, check, mate, stalemate. History cap 200 plies. |
| Board state | Wire `board_state`: `idle`, `setup_required`, `playing`, `tutorial`, `error_recovery`, `promotion_pending`, `paused`, `finished`. `setup_required` wins over an overlapping tutorial flag. |
| Clients | Flutter (BLE on phone, Wi-Fi on desktop), HTTP `/api/`, WebSocket `/ws`, UART 115200. |
| Training | Opening trainer, puzzles, Stockfish-backed hints via `CloudHybridChessEngine`, AI coach chat. |
| Clock | Firmware timer JSON plus Flutter `TabletopClockScreen`. Error recovery can pause the clock (`paused_by_error_recovery`). |
| Share | `ShareStudio` exports the position, report, and chart. |
| Updates | HTTP(S) URL OTA and BLE `OB` chunks with optional CRC32. Encrypted BLE link required for OTA chunks and credential commands. |
| Home | MQTT RGB lamp (`ha_light_task`). Default broker `homeassistant.local:1883`, NVS namespace `mqtt_config`, discovery prefix `homeassistant`. |

Windows builds do not scan BLE. Connect with a Wi-Fi base URL. iOS and iPad BLE scan filters the advertised service UUID on the client.

## Toolchain

Verified command shape for **ESP-IDF 5.5.1** (NimBLE host API used in `ble_nimble_impl.c` matches IDF 5.5; `ble_hs_sched()` is not in that public API) and **Flutter 3.41+** (Dart SDK constraint in `pubspec.yaml` is `>=3.4.0 <4.0.0`).

Firmware:

```bash
. "$IDF_PATH/export.sh"          # ESP-IDF 5.5.1
idf.py set-target esp32c6
idf.py build
idf.py -p PORT flash
idf.py -p PORT monitor
```

Hall V2 defaults: start from `sdkconfig.defaults.hall_v2` (see `context/hardware/WIRING_ESP_STM4.md`). Optional: `idf.py menuconfig`.

`idf.py build` reports `IDF Version: $IDF_VERSION` from the top-level `CMakeLists.txt`. The flashed app version is `PROJECT_VERSION` **1.8.0** unless `-DCHESS_OTA_TEST_OLD_VER=ON` (bench image reports 1.1.1).

Flutter:

```bash
cd flutter_czechmate
flutter --version                # 3.41 or newer
flutter pub get
flutter run
flutter test
dart doc
```

Doxygen (C API, `main/` and `components/` only):

```bash
doxygen Doxyfile
# HTML: doxygen/html/index.html
# Warnings: doxygen/doxygen_warnings.log
```

## Runtime sketch

Priorities and stacks are the macros in `components/freertos_chess/include/freertos_chess.h`. `create_system_tasks()` in `main/main.c` creates the tasks. `animation_task` is not created; animations run inside `led_task`.

| Task | Priority | Stack |
|------|----------|-------|
| `led_task` | 7 | 8 KiB |
| `squares_task` | 6 | 4 KiB |
| `button_task` | 5 | 3 KiB |
| `game_task` | 4 | 6 KiB |
| `uart_task` | 3 | 5 KiB |
| `web_server_task` | 3 | 20 KiB |
| `ha_light_task` | 3 | 8 KiB |
| `test_task` (menuconfig) | 1 | 4 KiB |
| NimBLE host | ESP-IDF | `CONFIG_BT_NIMBLE_HOST_TASK_STACK_SIZE` (8192 in the current notes) |

Commands from UART, HTTP, and BLE land on `game_command_queue` (depth 24). Button edges use `button_event_queue`. UART replies use `uart_response_queue`. Session LED events use `game_event_queue`. `game_mutex` covers the chess session.

## Channels

| Channel | How |
|---------|-----|
| UART | 115200. `help`, `move e2e4`, `board`, `reset`. |
| Web | `http://<sta-ip>/` or AP `http://192.168.4.1/`. Live data: `GET /api/game/snapshot` and `WS /ws`. |
| BLE | Service `A0B40001-9267-4AB6-BDCC-E8336F8A8D9E`. Snapshot notifies are `CM` chunks. OTA payload writes are `OB` chunks. |
| Flutter | `cd flutter_czechmate && flutter pub get && flutter run`. |

Physical play: lift a piece (source square lights), place it (rules check). Green accepts, red is an error, blue is check.

## Documentation

| Document | Contents |
|----------|----------|
| [docs/PROTOCOL.md](docs/PROTOCOL.md) | GATT UUIDs, `CM`/`OB`, snapshot JSON, BLE vs `/ws`, coexistence, OTA |
| [docs/FIRMWARE_ARCHITECTURE.md](docs/FIRMWARE_ARCHITECTURE.md) | Tasks, queues, mutexes, heap, Hall, LED guide, MQTT |
| [docs/FLUTTER_ARCHITECTURE.md](docs/FLUTTER_ARCHITECTURE.md) | Riverpod, `BoardUiState`, connection plane, engine, coach, clock, share |
| [docs/CODE_AUDIT_BUGS.md](docs/CODE_AUDIT_BUGS.md) | Open defects checked against the current tree |
| [docs/README.md](docs/README.md) | Doc index |
| <a href="context/hardware/WIRING_ESP_STM4.md">context/hardware/WIRING_ESP_STM4.md</a> | Hall board wiring and STM32 boot |
| <a href="context/firmware/TROUBLESHOOTING.md">context/firmware/TROUBLESHOOTING.md</a> | Bring-up |

**README version:** 1.8.0 · firmware ESP-IDF 5.5.1 · Flutter 3.41+
