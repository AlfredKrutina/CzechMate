# Documentation — repository orientation

Entry point: `README.md` (hardware, build, task overview).

| Where | What |
|-------|------|
| `context/` | Descriptive Markdown — hardware notes, firmware architecture, app integration, media scripts, diagrams |
| `doxygen/` | Generated C API HTML (after `./scripts/docs/generate_docs.sh`; output is gitignored) |
| `dokumentace/` | Word documents you author (`.doc` / `.docx`) |
| `docs/PROTOCOL.md` | BLE GATT, `CM`/`OB`, snapshot JSON, `/ws` parity, OTA |
| `docs/FIRMWARE_ARCHITECTURE.md` | Tasks, queues, mutexes, Hall, LED guide, MQTT |
| `docs/FLUTTER_ARCHITECTURE.md` | Riverpod, board UI, connection plane, engine, coach |
| `docs/CODE_AUDIT_BUGS.md` | Open defects with file and line |
| `docs/flutter/README.md` | Flutter client overview |
| `docs/reference/README.md` | Index of prose moved under `context/` |

**Typical commands:** `./scripts/render_docs.sh` (Mermaid) · `./scripts/docs/generate_docs.sh` (Doxygen → `doxygen/html/index.html`)
