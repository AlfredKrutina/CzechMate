# CzechMate wire protocol

Firmware **1.8.0**. The same JSON snapshot is built for BLE and for Wi-Fi. BLE wraps it. WebSocket sends it as a text frame and adds a small heartbeat.

## BLE GATT

128-bit UUIDs are stored little-endian in `BLE_UUID128_INIT` (`components/ble_task/ble_nimble_impl.c`). The strings below are the RFC 4122 form the phone scans.

| Role | UUID | Properties |
|------|------|------------|
| Service | `A0B40001-9267-4AB6-BDCC-E8336F8A8D9E` | Primary |
| Snapshot | `A0B40002-9267-4AB6-BDCC-E8336F8A8D9E` | Read, Notify |
| Command | `A0B40003-9267-4AB6-BDCC-E8336F8A8D9E` | Write |
| Network | `A0B40004-9267-4AB6-BDCC-E8336F8A8D9E` | Read, Notify |
| Command ack | `A0B40005-9267-4AB6-BDCC-E8336F8A8D9E` | Notify |

One central. Pairing window is 60 s (`PAIR_WINDOW_US`), toggled by a second triple-click. `ble_task_conn_is_encrypted()` is the SMP gate.

Read the snapshot characteristic before enabling notify. Otherwise the first `CM` chunks hit an empty assembler.

## `CM` snapshot notify

One GATT notify is one ATT value, at most MTU − 3 bytes.

```
offset  size  field
0       2     magic 0x43 0x4D ("CM")
2       1     part, 1-based
3       1     total
4       N     UTF-8 JSON slice
```

`N = min(remaining, mtu - 7)`, clamped to 8…508 (`SNAPSHOT_NOTIFY_CHUNK_CAP`). `total` is `uint8`, so a snapshot that still needs more than 255 chunks is dropped and `ble_drops` increments. There is no CRC on `CM` chunks.

`ble_task_push_snapshot_json` runs only when the link is up, snapshot notify is subscribed, BLE snapshots are not muted, and `ota_update_ble_is_rx_active()` is false.

## `OB` OTA write

Command writes that start with `O` `B` are raw firmware, not JSON (`ble_nimble_impl.c` GATT write path, `ota_update.h`).

```
offset  size  field
0       2     magic "OB"
2       2     chunk_idx, uint16 LE
4       2     chunk_total, uint16 LE
6       N     payload
6+N     4     CRC32 LE, only when ota_ble_begin set "crc": true
```

CRC is `esp_crc32_le(0, payload)` over the payload only. The app (`crc32Le` in `ble_czechmate_client.dart`) uses the same IEEE polynomial `0xEDB88320`.

Begin with JSON `{"cmd":"ota_ble_begin","size":<bytes>,"crc":true}` on the command characteristic. Chunks follow as `OB` writes. The last byte of `size` calls `esp_ota_end` and restarts. Flash erase/write runs on the OTA worker, not on the NimBLE host. `ESP_ERR_TIMEOUT` means the ATT write must be retried; the chunk is not committed. A repeat of `chunk_idx == next-1` returns OK only after that chunk was fully written. A successful chunk does not emit `cmd_ack` (iOS notify queue). A failed chunk notifies `{"cmd":"ota_ble_chunk","ok":false}`.

`OB` writes require an encrypted link. Otherwise the stack returns `BLE_ATT_ERR_INSUFFICIENT_AUTHOR`. GAP disconnect calls `ota_update_ble_on_disconnect()` so a later `ota_ble_begin` is not stuck busy.

URL OTA is `{"cmd":"ota_start","url":"https://…"}` or HTTP `POST /api/system/ota`. HTTPS needs STA. Plain HTTP is limited to a private LAN. `ota_start`, `ota_ble_begin`, `ota_ble_abort`, `ota_ble_status`, and `factory_reset` are SMP-gated when `ble_smp_gate` is on. `wifi_survey` is not: an unencrypted reject used to surface as ATT `0x08` (iOS apple-code 8).

## Command JSON and `cmd_ack`

BLE commands are one JSON object written to `A0B40003-…`, for example `{"cmd":"move","from":"e2","to":"e4","req":1}`.

The app stamps `req` from `BoardCommandPayload.allocateId()` and a session `epoch` from `beginEpoch()`. Puzzle catalog `id` is left alone.

Ack (notify on `A0B40005-…`, and the same shape on `/ws`):

```json
{
  "channel": "cmd_ack",
  "ok": true,
  "code": "ok",
  "cmd": "move",
  "message": "...",
  "esp": 0,
  "id": 1
}
```

`ok: true` means the board queued the command. It does not mean the move was legal. `code` `stale` (`ESP_ERR_INVALID_VERSION`) means the session epoch does not match the board owner. `id` is the correlation id parsed from the request (`cmd_wire_correlation_id`), not a new server id.

The Flutter client treats a map as an ack when `channel` is `cmd_ack`, or when it has `ok` and `cmd` and has neither `board` nor `status`.

## Snapshot JSON

Built in `components/game_task/game_json_export.c`. Clients must prefer `board_state`. `game_state` stays `idle` for error recovery and for waiting-for-setup; those modes are named only on `board_state`.

`board_state` precedence (first match wins):

| Order | Value | When |
|------:|-------|------|
| 1 | `finished` | `GAME_STATE_FINISHED` |
| 2 | `promotion_pending` | promotion pending, or `GAME_STATE_PROMOTION` |
| 3 | `error_recovery` | waiting for move correction, `GAME_STATE_ERROR_RECOVERY`, or `GAME_STATE_WAITING_FOR_RETURN` |
| 4 | `paused` | `GAME_STATE_PAUSED` |
| 5 | `setup_required` | waiting for board setup, puzzle setup, or opening-trainer setup |
| 6 | `tutorial` | board-setup tutorial or opening trainer active |
| 7 | `playing` | `GAME_STATE_ACTIVE` or `GAME_STATE_PLAYING` |
| 8 | `idle` | otherwise |

`setup_required` is tested before `tutorial`, so a placement session is not labelled as a tutorial.

Status object (fields always present unless noted):

| Field | Type | Notes |
|-------|------|-------|
| `game_state` | string | `idle`, `active`, `playing`, plus the legacy names the exporter still emits |
| `board_state` | string | Eight values above |
| `fen` | string | `position_to_fen` into a **128-byte** buffer. Rejects `out_cap < 128`; failure exports `""` |
| `current_player` | string | `White` or `Black` |
| `move_count` | number | |
| `white_time`, `black_time` | number | Totals from the session snapshot |
| `in_check`, `checkmate`, `stalemate` | bool | |
| `piece_lifted` | object | Present when a piece is up: `lifted`, `row`, `col`, piece character |
| `error_state` | object | Always appended. See below |
| `gameplay_profile` | string | |
| `restore_state` | object | Boot snapshot flags |
| `setup_diff` | object | Only while `board_state` is `setup_required` |
| `guide` | object | When a guide, error, tutorial, or Hall restore guide is active |
| `paused_by_error_recovery` | bool | Also inside `error_state` and the timer object |

`error_state` when active:

```json
{
  "active": true,
  "invalid_pos": "e5",
  "original_pos": "e4",
  "piece": "P",
  "error_count": 1,
  "paused_by_error_recovery": true
}
```

When inactive: `{"active":false,"piece":"","paused_by_error_recovery":false}`. The object is closed. `restore_state` is a sibling, not nested inside `error_state`.

`setup_diff` (algebraic squares, rank from the firmware row):

```json
{"missing":["e2"],"extra":["e4"]}
```

Empty arrays are sent when the diff cannot be filled. Squares are `a`+file and `1`+rank from the 0…63 index (`file = sq % 8`, `rank = sq / 8`).

`guide`:

```json
{
  "kind": "castle",
  "from": "e1",
  "to": "g1",
  "zone": ["f1"],
  "message_key": "guide.castle"
}
```

`kind` / `message_key` seen in the exporter and LED guide: `error` / `guide.error`, guide info (`castle`, `en_passant`, `capture`, `hint`) / `guide.castle`, `guide.en_passant`, `guide.capture`, `guide.hint`, `tutorial` / `guide.tutorial`, `restore` / `guide.restore` (Hall). `from` and `to` may be empty strings. `zone` holds up to 8 squares.

## Heartbeat

WebSocket only. Built by `web_build_heartbeat_json` (cap 256 bytes). Not a full snapshot.

```json
{
  "type": "heartbeat",
  "state_version": 12,
  "board_state": "playing",
  "white_ms": 300000,
  "black_ms": 300000,
  "active_player": "white"
}
```

`active_player` is `none` while `board_state` is `idle`, otherwise `white` or `black` from `game_get_current_player()`. `board_state` uses the same precedence as the full snapshot. The Flutter plane treats two missed 3 s heartbeats (silence ≥ 6 s) as a dead `/ws`.

## Network telemetry

JSON on the network characteristic (read and notify) and the same fields from the web server status builder:

| Field | Meaning |
|-------|---------|
| `sta_connected`, `sta_ip`, `sta_ssid`, `sta_rssi` | STA association |
| `ap_active`, `ap_ip`, `ap_ssid` | AP. IP literal `192.168.4.1` when the AP is up |
| `online` | Same boolean as `sta_connected` in the BLE builder |
| `mdns_host` | Advertised hostname |
| `free_heap`, `min_free_heap` | `esp_get_free_heap_size` / minimum |
| `ble_rssi` | Connection RSSI, 0 when unknown |
| `ble_interval_ms` | Connection interval in milliseconds with two decimal digits (`hundredths/100` + fraction) |
| `ble_drops` | Notify/mbuf failures and oversized snapshots (`s_ble_drops`) |
| `ws_drops` | `web_ws_drop_count()` |

## BLE vs `/ws`

| | BLE | `/ws` |
|--|-----|-------|
| Snapshot | `CM` chunk notify, or a single read of the snapshot characteristic | One text frame, shared slab (`web_ws.c`) |
| Heartbeat | None. Freshness is the next snapshot | `type: heartbeat` on the timer tick |
| Commands | GATT write, JSON or `OB` | Text frame, JSON only |
| Ack | Notify `A0B40005-…` | Text frame with `channel: cmd_ack` |
| Network | Dedicated characteristic | Fields also appear on the HTTP/system status path |
| OTA bytes | `OB` on the command characteristic | Not on the socket. URL OTA is HTTP |
| Backpressure | `ble_drops`, MTU, 255-chunk cap | `ws_drops`, httpd client list |
| Mute | `cmd_wire_ble_snapshots_muted()`, OTA RX active | Plane owner in the app |

Both paths call the same game command dispatcher. `ok: true` on either ack means queued, not applied.

## ConnectionOrchestrator and coexistence

`ConnectionOrchestrator` (`flutter_czechmate/lib/features/connection/connection_orchestrator.dart`) is the single data plane. Widgets must not apply BLE, HTTP, and `/ws` snapshots at once.

Planes: `disconnected`, `bleConnecting`, `bleRealtime`, `lanProbing`, `wifiData`, `wifiSilent`, `bleFallback`.

| Rule | Effect |
|------|--------|
| `commandsUseWebSocket` | True only in `wifiData` |
| `httpPollSuppressed` | True in `wifiData`. The 2 s HTTP poll does not run while `/ws` owns the plane |
| Heartbeat | Every 3 s. `missedHeartbeatLimit` is 2 |
| Firmware BLE vs OTA | Snapshot notify stops while BLE OTA RX is active |
| Firmware BLE vs Wi-Fi | On connect the controller is asked for `PREFER_BT` so ATT/GATT keeps airtime |
| App handoff | `BoardSessionNotifier` will not call `connectWifi` during the post-connect BLE cooldown. `connectWifi` drops GATT |

`SnapshotLane` is `ble`, `webSocket`, or `http`. Sockets stay inside `BoardSessionNotifier`. The orchestrator only decides who may write the UI and when a plane is dead.

## OTA rules (summary)

1. Encrypt the BLE link before `ota_start`, `ota_ble_begin`, abort/status, and every `OB` chunk.
2. Send `ota_ble_begin` with the exact image size. Set `crc: true` when each chunk carries the 4-byte trailer.
3. One GATT write is one chunk. Header is 6 bytes; the ATT value must fit MTU − 3. iOS inserts a 55 ms gap between chunks; other platforms do not.
4. On `ESP_ERR_TIMEOUT`, repeat the same chunk index. Do not advance.
5. Disconnect aborts the RX state and releases the semaphore.
6. Snapshot and secondary load are suppressed for the duration of BLE RX.
7. HTTP URL OTA still needs STA (HTTPS) or a private-LAN HTTP URL. It does not use `OB`.
