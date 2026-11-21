# CZECHMATE — FINÁLNÍ MASTER PLÁN PŘESTAVBY (v2 — OVĚŘENO PROTI REÁLNÉMU KÓDU)

Tento dokument je závazným technickým a produktovým plánem přestavby monorepa **CzechMate** (ESP-IDF firmware `esp32_chess_v24` na ESP32-C6 H8 + Flutter aplikace `flutter_czechmate` pro iOS a Android).

Vychází z přímé inspekce zdrojového kódu a řeší jak architektonické chyby, tak produktové rozšíření (Apple Fluid UI, interaktivní lekce zahájení, 3-fázové koncovky, offline Stockfish + Syzygy, spolehlivé BLE OTA, optimalizaci paměti, stolní hodiny a Strava-like Share Studio).

---

## 0. PROVOZNÍ PRAVIDLA PRO AGENTA

1. **Zdroj pravdy:** Vycházej výhradně z kompilovaného zdrojového kódu (`.c`, `.h`, `.dart`, `sdkconfig`, `pubspec.yaml`). Staré `.md` soubory mimo tento plán ignoruj.
2. **Respekt k lokálním pravidlům prostředí:** Nepoužívej sub-agenty, pokud si je uživatel výslovně nevyžádá. Před mazáním nebo úpravou souborů v nové vlně si vyžádej schválení uživatele, pokud ti nedal výslovný souhlas pro danou vlnu.
3. **Nedotknutelné hardwarové vrstvy:** Nesahej do nízkoúrovňového skenování v `components/squares_task/` ani do nízkoúrovňového LED driveru v `components/led_task/` (kromě cíleného znovupoužití/rozšíření barevné palety v `led_board_restore_guide.c`). S hrou a LED komunikuj přes stabilní kontrakt `game_submit` / `game_command_queue` a `game_led_frame_*` / `led_set_*`.
4. **Žádné lepení záplat a tiché polykání chyb:** Mrtvé soubory a slepé cesty po ověření importů odstraňuj. Nepiš prázdné `catch (_) {}` ani nehlídané `unawaited(...)` u kritických síťových/BLE stavů.
5. **Ověřovací brána po každé vlně:** Každá vlna končí zeleným buildem (`idf.py build` pro firmware, `flutter analyze` + `flutter test` pro Flutter) a stručným reportem pro uživatele.

---

## 1. FIRMWARE ESP32-C6: PAMĚŤ, RÁDIO, STAVY, LED A BLE OTA

### 1.1 Optimalizace paměti (RAM/Heap) a 2,4 GHz koexistence
ESP32-C6 má jediné 2,4 GHz rádio sdílené mezi Wi-Fi a BLE (`CONFIG_ESP_COEX_SW_COEXIST_ENABLE=y`).
- **Potlačení BLE snapshotů při aktivním Wi-Fi `/ws`:** Jakmile klient provede `session_claim` přes Wi-Fi (`transport: "wifi"`), firmware zastaví odesílání 20 KiB `CM` snapshot chunků přes BLE GATT. BLE zůstane připojené jen jako tichý záložní kanál (přijímá příkazy / `session_claim(transport: "ble")` při fallbacku).
- **Koexistence rádia:** Při současně aktivním BLE a Wi-Fi (když není prioritní MQTT přenos) povol koexistenční řízení (`WIFI_PS_MIN_MODEM` místo tvrdého konfliktu `WIFI_PS_NONE` + 7,5 ms BLE intervalu) a při aktivním `/ws` povol uvolněnější BLE connection interval (např. 60–100 ms), aby si BLE a Wi-Fi nekradly rádio.
- **Lehký 3s Keepalive místo 20 KiB snapshotu:** Pokud se od posledního odeslání nezměnila `state_version`, 3sekundový timer NESMÍ volat `build_snapshot_json` (který blokuje 20 KiB + 8 KiB sloty ve `shared_buffer_pool.c`). Pošle jen malý heartbeat/clock JSON (< 512 B: `type: "heartbeat"`, `state_version`, `clock`, `board_state`).
- **Bezpečné HTTPS OTA v `sdkconfig`:** Zapni `CONFIG_MBEDTLS_SSL_VARIABLE_BUFFER_LENGTH=y` a `CONFIG_MBEDTLS_DYNAMIC_BUFFER=y` (případně uprav `CONFIG_MBEDTLS_SSL_IN_CONTENT_LEN` dle testu GitHub TLS), aby TLS spojení nevyžadovalo souvislý 16 KiB blok z fragmentovaného heapu.
- **Audit stacků a Wi-Fi bufferů:** Změř FreeRTOS `uxTaskGetStackHighWaterMark` u `web_server_task` (20 KiB), `led_task` (8 KiB), `ha_light_task` (8 KiB) a `coord_mux_task` (8 KiB) a bezpečně zkrať prokázané přebytky + prověř snížení Wi-Fi `dynamic TX` (16 → 8–10) a `mgmt sbuf` (32 → 16–24) se zachováním stability.

### 1.2 Okamžité události senzorů, `board_state` a pravý `fen`
- **Okamžitý bump bez 250ms brzdy:**
  - Chraň zápis `piece_lifted` krátkým `game_mutex` (nikdy nedrž mutex přes celé `classify`).
  - V `game_hall_position.c` přidej dirty flag a jeden bump `state_version` na konci service při každé změně třídy (zvednutí, položení zpět, `RESTORE`, neúspěšný commit, vstup do chaosu).
  - Doplň chybějící bump při vypršení hodin (`game_timer.c`) a dokončení rezignace (`game_resignation.c`).
  - Ve `web_server_process_snapshot_notify_queue` (`web_server_task.c`) přeskoč 250ms bránu, kdykoliv se změnila `state_version`.
- **Nový JSON kontrakt v `game_json_export.c`** (při zachování stávajícího `game_state` do dokončení Flutter migrace):
  - `"fen"`: pravý FEN přímo z `position_to_fen()` v `chess_core`.
  - `"board_state"`: 8 jednoznačných stavů: `"idle"`, `"setup_required"`, `"playing"`, `"tutorial"`, `"error_recovery"`, `"promotion_pending"`, `"paused"`, `"finished"`. *(Lampa zůstává samostatným překryvem `light_mode`/`light_state`, aby nezakryla běžící partii.)*
  - `"error_state"`: při fyzickém `GAME_HALL_POS_RESTORE` aktivuj zámek korekce; doplň `"piece"` tam, kde je jednoznačné (jinak `null` + seznam rozházených polí `mismatched_squares`), vedle `active`, `invalid_pos`, `original_pos`, `error_count`.
  - `"setup_diff"`: pro `setup_required` pole `missing` (včetně očekávaného kódu figury pro UI) a `extra`.
  - `"guide"`: strukturovaná aktivní nápověda `{kind, from, to, zone, threat, ray}`.

### 1.3 Sjednocený barevný jazyk LED & oprava `setup_tutorial`
**Hardwarové limity k respektování (`game_led_direct.c`):** max 64 pevných pixelů (`s_frame_px[64]`), max **4 dýchající pole** na snímek (`GAME_EVT_BREATHE_MAX = 4`), bez hardwarových vrstev (pozdější zápis přepíše předchozí).

1. **Vrstva A — Rozestavení figur (`setup_required` pro start, zahájení i koncovky):**
   - **Oprava chyby v `game_init.c`:** `setup_tutorial` nesmí vymazat logickou cílovou desku na `PIECE_EMPTY`! Cílová pozice (startovní pozice nebo pozice z `new_game_fen`) musí zůstat v logické desce, zatímco stav je `setup_required`.
   - **Kanonická paleta figur:** Rozestavení MUSÍ používat přesnou existující tabulku `color_for_piece()` + `scale_rgb()` z `components/led_task/led_board_restore_guide.c` (bílé i černé figury 1–6 s jejich pulzováním `2400 ± 240 ms` a 360ms fade-outem).
   - **Zhasínání při položení:** Jakmile Hall senzory potvrdí správnou obsazenost pole (s tolerancí na nejednoznačnost barvy a bandu Král/Dáma v `hall_home_band_match` u `new_game_fen`, aby se hráč v koncovce nikdy nezasekl!), pole plynule zhasne (`360 ms`). Extra figura mimo cílová pole svítí kanonickou červenou `EXTRA_*` (`{255, 36, 48, 120}`).
2. **Vrstva B — Hra, výuka, hrozby a chyby (jednotná funkce `game_led_guide_squares` v `game_led_direct.c`):**
   Kompozice v jednom průchodu s jasnou prioritou (`Error` > `Threat` > `Move From/To` > `Zone/Ray`) a hlídáním limitu ≤ 4 dýchajících polí:
   - **Tvůj tah (Guided / Hint):** Zdroj (`from`) = jemně pulzující **tyrkysová/bílá**; Cíl (`to`) = sytě **zelená** (braní = teplá **oranžová**).
   - **Tah soupeře (Zahájení / Stockfish / Lichess):** **Modrá** (`from` → `to`), aby hráč na první pohled věděl, že posouvá soupeřovu figuru.
   - **Strategická zóna / dráha (`zone` / `ray` v dialozích lekcí):** Tlumená **fialová/zlatá** (statické pixely, nečerpají limit 4 breathe polí).
   - **Hrozba / napadené pole (`threat` v dialozích lekcí):** Pulzující **jantarová/oranžová** (např. slabý bod `f7` pod palbou střelce).
   - **Chyba (`error_recovery`):** Pulzující **červená** na chybném poli + **bílá** tam, kam figuru vrátit.

### 1.4 Čistý příkaz `tutorial_step` a parita příkazů (BLE == `/ws`)
- **Čistý `tutorial_step` (žádný hack přes `GCMD_WEB_HINT`):** Zaveď řádný příkaz `GCMD_TUTORIAL_STEP` v `game_dispatch.c`, který funguje přímo v režimu `tutorial` (v zahájení i v úvodu koncovky) a podporuje:
  - `mode`: `"explain"` (zobrazí vizuální scénu k otevřenému dialogu: `source`, `ray[]`, `zone[]`, `threat[]`, bez očekávání tahu), `"guided_move"` (rozsvítí `from` → `to` + volitelnou `zone` a čeká na tah hráče), `"drill_move"` (deska nesvítí, vyhodnotí tah hráče z paměti), `"opponent_move"` (modře ukáže posun soupeřovy figury).
- **Parita BLE GATT a `/ws`:**
  - Zvyš vstupní limit `/ws` v `web_ws.c` na **1024 B** a napoj `/ws` na společný JSON dispatcher bez BLE SMP brány (Wi-Fi chrání token).
  - Sjednoť `cmd_ack` (`{"cmd", "id": <req>, "ok", "code"}`) s jasnou sémantikou `ok = zařazeno do fronty` (výsledek tahu přijde okamžitým snapshotem).
  - Doplň přes oba transporty: `new_game_fen`, `tutorial_step`, `undo`, `mqtt_config`, `settings_led_guidance`, `settings_guided_hints`, `settings_auto_lamp_timeout`.
  - *Pozn. k `wifi_survey`:* Protože JSON z 10–15 sítí může překročit 1024 B, omez `wifi_survey` na top 8–10 nejsilnějších unikátních 2,4 GHz SSID (nebo dedikovaný HTTP GET při Wi-Fi) tak, aby nikdy nepřetekl 8 KiB stack `httpd` ani BLE MTU.

### 1.5 Neprůstřelný BLE & LAN OTA přenos
- **Worker task pro BLE OTA (ESP-IDF):**
  - Přesuň `esp_ota_begin`, `esp_ota_write` a `esp_ota_end` z NimBLE callbacku `czechmate_gatt_access` do dedikovaného **BLE OTA worker tasku** s frontou/ring bufferem chunků a pravidelným `esp_task_wdt_reset()` / `vTaskDelay(1)`. NimBLE host tak nikdy nezamrzne při mazání flash sektorů.
  - **Idempotentní retry chunku:** Pokud přijde `chunk_idx == s_ble_ota_next_idx - 1` (ztracená ATT odpověď na předchozí chunk), vrať `OK` místo fatálního abortu `chunk_order`!
  - **Potlačení snapshotů při `BLE_OTA_SUSPENDED`:** Během pozastaveného BLE OTA nespouštěj zpět snapshot notifikace, aby nezahlcovaly linku při navázání.
  - **Zrychlení iOS/Android BLE OTA:** Přidej podporu `BLE_GATT_CHR_F_WRITE_NO_RSP` pro `OB` chunky s aplikačním **window ACK** každých `N = 8` chunků (přes `cmd_ack`: `{"cmd":"ota_ble_win","next_chunk":...}`), případně po přesunu do worker tasku odstraň umělou 55ms pauzu na iOS.
- **Flutter BLE OTA odolnost:**
  - Nastav `state.busy = true` po celou dobu BLE OTA, aby `_recoverLiveLink` nikdy neodstřelil probíhající přenos.
  - Ulož metadata probíhající BLE OTA session (verze, velikost, očekávaný hash) do `SharedPreferences`, aby bylo možné navázat na 24h okno desky i po zabití aplikace.
- **LAN HTTP OTA a manifest:**
  - V `ota_update.c` povol `http://` výhradně na lokální LAN podsíti (`192.168.4.0/24` nebo aktivní STA `/24`); internetové URL vyžadují striktně `https://`.
  - Přidej timeout při stahování `.bin` do telefonu a volitelnou SHA-256 kontrolu, pokud `version.json` pole `sha256` obsahuje (doporučeno doplnit do `firmware/version.json`).

---

## 2. FLUTTER: KOMUNIKACE, VÝKON A ENGINE KASKÁDA

### 2.1 `ConnectionOrchestrator` (Jediný zapisovač + výkon)
- **Single Active Data Plane:** Zruš souběžný zápis BLE + 2s HTTP poll + WS. Stavový automat:
  `Disconnected` → `BleConnecting` (`await session_claim`, obnova notify `snapshot`+`network`+`cmd_ack`, na iOS nikdy počáteční GATT READ) → `BleRealtime` → `LanProbing` (po zjištění IP z network chr.) → `WifiData` (aktivní jen `/ws`, HTTP poll vypnut, BLE bez snapshotů) → `WifiSilent` → `BleFallback` (`ensureGattReadyForCommands` s povinnou obnovou snapshot notify + `await session_claim(transport: "ble")`, bez resetu partie!).
- **Obě pořadí zapnutí:** Automatický background reconnect loop pro *appka → pak deska do zásuvky* i *deska → pak appka*.
- **Odvod všech přímých `BoardApiClient` volání:** MQTT, Wi-Fi provisioning, LED guidance, guided hints, demo, factory reset i párování půjdou výhradně přes `BoardSessionNotifier`.
- **Výkonové opravy (z auditu):**
  1. Odstraň dvojí `jsonDecode` ve `web_socket_manager.dart` + `game_snapshot_codec.dart` (parsuj JSON jednou).
  2. V `_applySnapshot` (`board_session_notifier.dart`) sluč aktualizaci `snapshot` + `timer` do **jednoho** `state = state.copyWith(...)`.
  3. V `_BleChunkAssembler` nahraď kvadratické realokace `Uint8List` předalokovaným bufferem (20 480 B) nebo `BytesBuilder`.
  4. Zápis `setStatsPeakMoveCountIfHigher` do `SharedPreferences` volej jen tehdy, když se počet tahů skutečně zvýšil.
  5. Přidej Riverpod `.select(...)` do všech 9 široce sledujících widgetů (`chess_board_widget`, `timer_display`, `status_pill`, `game_screen`, `game_control_panel`, `move_history_view`, `coach_chat_panel`, `settings_screen`, `puzzle_screen`).
- **Zapomenout desku:** Jedno čisté tlačítko, které zavolá `session_release`, odpojí linky a smaže všechny uložené klíče desky (`lastBleRemoteId`, tokeny, `boardBaseURL`, `lastMdnsHost`, `lastBoardLinkKind`).

### 2.2 4-úrovňová Stockfish & Tablebase kaskáda (`ChessEngineOrchestrator`)
Nahraď pomalý 60s sekvenční fallback bez Elo za rychlou, offline-first kaskádu:
1. **Priorita 1 (Výchozí & 100% Offline) — Lokální FFI Stockfish:**
   - Přidej `multistockfish` (`StockfishFlavor.light` s integrovanou ~1 MB NNUE sítí; zkontroluj `ios/Podfile` statické linkování `use_frameworks! :linkage => :static` a Android `build.gradle.kts` 16KB page alignment + ABI filtry; záložní alternativa `stockfish_flutter_plus`).
   - Nativní podpora UCI `UCI_LimitStrength = true` + `UCI_Elo` (400–2800) pro reálný výběr obtížnosti.
2. **Priorita 2 (Koncovky ≤ 7 figur) — Lichess Syzygy Tablebase:**
   - `GET https://tablebase.lichess.ovh/standard?fen={fen}` (timeout 4 s) — matematicky dokonalá hra a vyhodnocení pro Endgames Trainer.
3. **Priorita 3 (Okamžitá hluboká analýza & Share Studio) — Lichess Cloud Eval:**
   - `GET https://lichess.org/api/cloud-eval?fen={fen}&multiPv=3` (timeout 5 s), včetně správného parsování pole `mate` (dnes ignorováno!).
4. **Priorita 4 (Cloud REST Fallbacky při selhání lokálního enginu):**
   - `POST https://chess-api.com/v1` (timeout zkrácen na **7 s**),
   - `GET https://stockfish.online/api/s/v2.php` (timeout zkrácen na **8 s**).
- Zachovej stávající balík `chess: ^0.8.1`, pokud není nutný přechod na `dartchess` (vyhni se zbytečnému plošnému přepisu funkčních modelů).

---

## 3. APPLE FLUID DESIGN & KLÍČOVÉ PRODUKTOVÉ MODULY

### 3.1 Vizuální jazyk a navigace (Minimum kliknutí, Clean Look)
- **Design System (`lib/core/theme/`):** Primární **Obsidian Dark** (`#0B0D11` pozadí, `#151921` povrchy, jemné 1px poloprůsvitné okraje, `BackdropFilter` skleněné panely) + čistý **Light Mode**, `SpringSimulation` přechody, haptická odezva a **tabulární číslice** (`FontFeature.tabularFigures()`) na hodinách a metrikách.
- **Plovoucí „Dynamic Pill“ + Quick Board Sheet (1 klepnutí odkudkoli):**
  - Zobrazuje kanál (zelená Wi-Fi / modré BT / oranžová Reconnect / šedá Offline) + `board_state` + druhý sub-řádek při zapnuté lampě. Při `error_recovery` se plynule roztáhne do červena s instrukcí vrácení figury.
  - 1 tap otevře skleněný **Quick Board Sheet**: přepínač **Stolní lampa** + barva, posuvník **Jas LED**, přepínač **Úrovně LED vedení**, detail spojení / Wi-Fi.
- **3 čisté záložky (`AppShell`):**
  1. **Hrát (Play):** Nahoře karta *Pokračovat v rozehrané partii* (pokud běží); pod ní rychlý **Game Launcher** (1-tap start s naposledy použitým časem/Elo + čistý **Time Control Picker**: Bullet 1+0/2+1, Blitz 3+0/3+2/5+0, Rapid 10+0/15+10, Klasika 30+0, Bez hodin, Vlastní; Stockfish Elo slider 400–2800; Lichess Online).
  2. **Trénink (Train):** Zahájení (Openings), Koncovky (Endgames), Úlohy (Puzzles) + Průvodce rozestavením, Historie & Analýza (+ Share Studio).
  3. **Deska (Device):** Wi-Fi sítě (`wifi_survey` s předvybraným SSID telefonu), Home Assistant (MQTT funkční přes BLE i Wi-Fi), Osvětlení, Nastavení AI Trenéra (provider-agnostic), Chytrá OTA aktualizace, Reset Hall senzorů, Tovární reset, **Zapomenout desku** a sbalená sekce *Pokročilé* (Demo, diagnostika, izolovaný Watch bridge).

### 3.2 Focus Game Screen & Stolní Šachové Hodiny (Tabletop Clock Mode)
- **Oddělený `BoardView` (připraveno pro budoucí 2.5D/3D):** Přijímá čistě neměnný `BoardUiState` (včetně `liftedSquare`, `guide`, `errorOverlay`, `setupDiff`) + explicitní vstupní callbacky (`onSquareTap`, `onPromotionPick`).
- **Spodní 4-tlačítkový dok:** (1) **Nápověda na LED** (Stockfish → `hint_highlight`), (2) **Zpět (Undo)**, (3) **Stolní hodiny / Otočit**, (4) **AI Coach / Menu (`•••`)**.
- **Tabletop Chess Clock Mode** (ruční tlačítko nebo auto-landscape při hře na čas):
  - Plnoobrazovkový vysoce kontrastní split-screen s `wakelock_plus`.
  - **Oboustranný sync s deskou:** Dokončení fyzického tahu na šachovnici automaticky přepne hodiny soupeři bez dotyku telefonu; funguje i klasickým poklepáním na displej.
  - Obří tabulární číslice (desetiny sekundy pod 20 s), jantarové/karmínové varování v časové tísni (< 30 s / < 10 s), centrální lišta (Pauza, stav desky, počet tahů, zpět na šachovnici).

### 3.3 Interaktivní lekce Zahájení (Openings Trainer)
6 nejoblíbenějších zahájení (Italská hra, Španělská / Ruy Lopez, Sicilská obrana, Caro-Kann, Dámský gambit, Londýnský systém), každé rozdělené do **4 kapitol**:
1. *Kostra zahájení* (první 3–4 tahy a boj o střed),
2. *Hlavní varianta* (nejčastější odpověď soupeře),
3. *Pasti a alternativy* (např. Fried Liver / odbočky),
4. *Ostrý Drill* (zkouška z paměti s ukládáním Mastery %).
- **Živé interaktivní dialogy synchronizované s LED:** Každý krok může nést vysvětlující dialog (např. *„Pozor! Bílý střelec z c4 teď míří na slabý bod f7“*). Po dobu otevření dialogu aplikace pošle `tutorial_step(mode: "explain", source: "c4", ray: ["d5","e6"], threat: ["f7"])` a fyzická šachovnice v reálném čase rozsvítí přesně to, o čem dialog mluví.
- **Tah soupeře:** Modře navedený na LED, aby hráč posunul soupeřovu figuru.
- **Okamžitá zpětná vazba v Drillu:** Špatný tah vyvolá kontextový tip + červenou LED korekci vrácení figury.

### 3.4 3-fázový Trénink Koncovek (Endgames Trainer)
Katalog podle témat (Základní maty K+D, K+V; Pěšcové — Opozice, Čtverec; Věžové — Lucena, Philidor; Lehké figury):
1. **Fáze 1 (`setup_required`):** `new_game_fen(startFen)` → deska rozsvítí chybějící figury jejich **kanonickými barvami figur**; po položení každé pole zhasne.
2. **Fáze 2 (`tutorial`):** Krátká strategická karta + `tutorial_step(mode: "explain", zone: keySquares)` rozsvítí klíčová pole (např. opozici králů).
3. **Fáze 3 (`playing`):** Ostré dohrání proti **Syzygy Tablebase + lokálnímu Stockfishi** s tlačítkem LED nápovědy a AI Trenéra.

### 3.5 Modulární AI Trenér (AI Coach Chat)
- Zachovat univerzální provider-agnostic architekturu (OpenAI, Gemini, Anthropic, lokální Ollama / custom OpenAI-compatible URL).
- Otevírá se jako skleněný bottom sheet odkudkoliv (hra, analýza, zahájení, koncovka) s automatickou injekcí pravého `fen`, PGN historie, evaluace enginu a kontextu lekce.
- 1-klik chytré chipsy: *„Vysvětli můj poslední tah“*, *„Jaký mám teď plán?“*, *„Jen slovní nápověda bez prozrazení tahu“*, *„Moje největší chyba v partii“*.

### 3.6 Strava-like Share & Replay Studio
- **Výpočet metrik lokálně:** Accuracy % (z ACPL), Estimated Performance Elo, počty tahů (`!!`, `?!`, `?`, `??`), Eval graf (`fl_chart`).
- **4 prémiové šablony statických PNG karet** (`share_plus` + uložení do galerie):
  1. *Transparent Glass Overlay* (průhledné PNG pro položení přes fotku svítící fyzické šachovnice na Instagram/Stravu),
  2. *Obsidian Pro Card*,
  3. *Editorial Light*,
  4. *Match Summary 9:16 Poster*.
- **Plná customizace (toggles):** Výsledek & ECO zahájení, Odhadované Elo & Přesnost %, Eval graf, Finální šachovnice, Přehled skvělých tahů/hrubek, Časová kontrola, Vodoznak CzechMate.
- **Animovaný replay export (Phase 1 — 100% stabilní bez rizika rozbitého MediaCodecu):** Renderování animovaného průběhu partie s živou eval lištou, značkami kvality tahů a závěrečnou Strava kartou do **GIF / animovaného WebP** pomocí již nainstalovaného balíku `image: ^4.3.0` (`share_plus` ready). *(Nativní MP4 přes `AVAssetWriter`/`MediaCodec` až jako samostatný bonusový krok v budoucí fázi.)*

---

## 4. REALIZAČNÍ VLNY (MENŠÍ, BEZPEČNÉ, S OVĚŘOVACÍ BRÁNOU)

Každá vlna má jasný rozsah a končí ověřeným buildem + reportem:

- **Vlna 0 — Úklid mrtvého kódu:** Po ověření importů odstranit potvrzený mrtvý kód (`ble_client.dart`, `GameJsonRepair.repairStatusBytes`, `BoardCommandPayload.sessionClaim()`, mrtvé obrazovky `LearnScreen`, `ProgressScreen`, `SetupScreen`, `settings_modules_page` a mrtvé FreeRTOS fronty). Brána: `idf.py build` + `flutter analyze`.
- **Vlna 1 — Firmware: Rádio, RAM, okamžité senzory, `board_state` a pravý `fen`:** Mutex pro `piece_lifted`, okamžitý bump bez 250ms brzdy, lehký 3s heartbeat, potlačení BLE snapshotů při aktivním `/ws`, koexistence, `board_state` + `fen` + `error_state.piece` + `setup_diff` + `guide`, mbedTLS dynamické buffery v `sdkconfig`. Brána: `idf.py build` + kontrola heapu/stacků.
- **Vlna 2 — Firmware: Oprava `setup_tutorial`, sjednocené LED, `tutorial_step`, `/ws` parita a BLE OTA worker:** Oprava `PIECE_EMPTY` chyby + kanonická paleta z `led_board_restore_guide.c`, `game_led_guide_squares` (respektující limit 4 breathe), čistý `GCMD_TUTORIAL_STEP`, `/ws` 1024 B bez SMP brány, `new_game_fen`, BLE OTA worker task + idempotentní duplicitní chunk + LAN omezení `http://` OTA. Brána: `idf.py build`.
- **Vlna 3 — Flutter: `ConnectionOrchestrator`, výkonové opravy a odolné BLE OTA:** Jediný zapisovač, oprava `ensureGattReadyForCommands` (obnova snapshot notify), odstranění dvojího `jsonDecode` / dvojího `copyWith` / kvadratického `_BleChunkAssembler` / nadbytečných prefs zápisů, `.select(...)` do 9 widgetů, `state.busy` + resume pro BLE OTA, odstranění přímých `BoardApiClient` volání, *Zapomenout desku* + unit testy orchestrátoru. Brána: `flutter analyze` + `flutter test`.
- **Vlna 4 — Flutter: 4-úrovňová Stockfish & Syzygy kaskáda:** Integrace lokálního FFI enginu (`multistockfish` / `stockfish_flutter_plus` s ošetřením iOS Podfile a Android 16KB alignment) + Lichess Syzygy Tablebase + oprava `mate` v Cloud Eval + rychlé cloud fallbacky. Brána: `flutter analyze` + unit testy engine kaskády + test buildu.
- **Vlna 5A — Flutter UI: Apple Fluid Design System, `AppShell`, Dynamic Pill & sekce Deska:** Téma (Obsidian Dark + Light), skleněné komponenty, Dynamic Pill + Quick Board Sheet, 3-kartový `AppShell`, kompletní sekce Deska (Wi-Fi survey, MQTT přes oba transporty, OTA, AI config, Zapomenout desku). Brána: `flutter analyze` + widget testy.
- **Vlna 5B — Flutter UI: `BoardUiState`, `BoardView`, Game Launcher, Focus Game & Tabletop Clock:** Oddělený `BoardView`, 1-tap Game Launcher + Time Control Picker + Elo slider, Focus Game Screen se 4-tlačítkovým dokem, celoobrazovkový Tabletop Chess Clock s oboustranným syncem desky. Brána: `flutter analyze` + widget testy stavů.
- **Vlna 6 — Flutter: Interaktivní Zahájení, 3-fázové Koncovky & AI Coach:** 6 zahájení po 4 kapitolách s živými LED dialogy (`tutorial_step`), 3-fázové koncovky s kanonickým LED rozestavením + Syzygy/Stockfish dohráním, vyčištěný kontextový AI Coach sheet s 1-klik chipsy. Brána: `flutter analyze` + unit testy.
- **Vlna 7 — Flutter: Strava-like Share & Replay Studio + Finální Audit:** Výpočet Accuracy % / Performance Elo / klasifikace tahů, `fl_chart` eval křivka, 4 přepínatelné PNG šablony (včetně transparentního Glass Overlay), customizační toggles, animovaný GIF/WebP replay přes `image: ^4.3.0`, finální kontrola `idf.py build` + `flutter analyze` + `flutter test`.
