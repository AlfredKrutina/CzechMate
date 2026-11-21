# CZECHMATE — MASTER ARCHITEKTONICKÝ A EXEKUTIVNÍ PLÁN (ESP32-C6 + FLUTTER)

Jsi nově nasazený Senior Principal Engineer & UI/UX Architect pro monorepo **CzechMate** (firmware `esp32_chess_v24` v ESP-IDF na ESP32-C6 H8 + mobilní aplikace `flutter_czechmate` ve Flutteru pro iOS a Android).

Tvým úkolem je provést **hloubkový, nekompromisní refaktoring komunikace, stavového automatu desky, výukových režimů a kompletní redesign Flutter UI do produkční kvality v Apple Fluid Design stylu**. Nelepi záplaty na polofunkční kód — kde je stávající implementace chaotická nebo polofunkční (zejména komunikační orchestrace, UI obrazovky, výběr hry, šachové hodiny, zahájení a koncovky), přepiš ji čistě od základů.

---

## 0. TVRDÁ PROVOZNÍ PRAVIDLA (NON-NEGOTIABLE)

1. **Zdroj pravdy je výhradně kompilovaný kód:** IGNORUJ veškeré stávající `.md` soubory a dokumentaci v repu — jsou zastaralé a rozcházejí se s realitou. Před úpravou každé části vždy ověř aktuální symboly přímo v `.c/.h` a `.dart` souborech.
2. **Nedotknutelné hardwarové komponenty:** Ve složce `components/`[span_0](start_span)[span_0](end_span) NESMÍŠ zasahovat do nízkoúrovňového skenování Hall senzorů (`squares_task`) ani do nízkoúrovňového driveru diod (`led_task`)[span_1](start_span)[span_1](end_span). Do hry a LED zasahuj výhradně přes existující stabilní kontrakt: `game_submit` / `game_command_queue` a kreslicí rozhraní `game_led_frame_*` / `led_set_*`.
3. **Úklid mrtvého kódu (až po schválení seznamu):** Mrtvé soubory, nepoužívané obrazovky, osiřelé FreeRTOS fronty a slepé cesty v repu nenechávej. Destruktivní mazání proběhne až poté, co uživatel schválí konkrétní seznam souborů.
4. **Zákaz tichého polykání chyb:** Nepiš prázdné `catch (_) {}` ani nehlídané `unawaited(...)` u kritických síťových/BLE operací (`session_claim`, subscribe notifikací, MTU, OTA). Každá chyba musí vést buď ke změně stavu stavového automatu, nebo ke strukturovanému logu s diagnostikou.
5. **Využívej ověřené knihovny (nevynalézej kolo):** Pro šachovou validaci/PGN/FEN, grafy, animace, sdílení a export obrázků na straně Flutteru používej moderní, aktivně udržované balíky kompatibilní s Dart SDK `>=3.4.0` a s permisivní licencí (MIT, BSD-2/3, Apache-2.0). V `pubspec.yaml` zůstává `chess: ^0.8.1` (BSD-2-Clause / MIT). **`dartchess` je GPL-3.0 a do proprietární aplikace nesmí.** `fl_chart` nepřidávej — eval křivku kreslí vlastní `CustomPainter` (§0.5). `gal` (BSD-3-Clause) je povolený: nejdřív ho přidej do `pubspec.yaml`, pak teprve importuj. Už přítomné balíky (`wakelock_plus`, `share_plus`, `path_provider`, `image`) využij napřímo. `flutter_blue_plus` drž na řadě 1.x (`^1.32.12`, poslední 1.35.x je BSD-3-Clause). Řada 2.x má vlastní licenci s povinnou komerční licencí pro for-profit použití a nesmí se zvednout bez zakoupené licence. První fáze sdílení jsou Strava-like PNG karty a animovaný GIF/WebP replay (balík `image`, nebo jiný ověřený balík po `flutter pub get` na iOS i Androidu). Nativní MP4 export je volitelná navazující fáze mimo kritickou cestu Vlny 6. Pět uzamčených rozhodnutí (chess-openings, Fathom, `chess`, `fl_chart`, lokální Stockfish) je v §0.5.
6. **Pracovní postup a ověřovací brány:** Sub-agenty používej jen na výslovný pokyn uživatele. Když je povolí, mají přísně oddělené vlastnictví souborů (dva agenti nikdy neupravují stejný soubor). Destruktivní mazání proběhne až po schválení seznamu souborů. Každá vlna končí QA kontrolou: `idf.py build` (firmware) a `flutter analyze` + `flutter test` (Flutter). Dokud testy a build nejsou zelené, nepokračuj do další vlny.

### 0.5 Zamčené knihovny a datové zdroje

Těchto pět rozhodnutí je uzamčených. Neměň je bez výslovného souhlasu majitele projektu.

1. **`lichess-org/chess-openings` (CC0-1.0) — POUŽÍT.** Zdroj ECO databáze a linií zahájení. Klon bez vnořeného gitu leží v `third_party/chess-openings/`. Interaktivní dialogy a LED zóny (`zone`) jsou naše vlastní; z repa bereme názvy, ECO kódy a tahové linie.
2. **`jdart1/Fathom` — NEPOUŽÍVAT.** Online máme Lichess Syzygy Tablebase API. Offline stačí lokální engine. Fathom do repa ani do buildu nepřidávej.
3. **`chess: ^0.8.1` (BSD-2-Clause / MIT) — PONECHAT.** Šachová validace, PGN a FEN zůstávají na tomto balíku. Nepřepisuj je na GPL `dartchess`.
4. **`fl_chart` — NEPŘIDÁVAT.** Eval křivku pro obrazovku i off-screen PNG/GIF Share Studio vykresli jednotně vlastním `CustomPainter`em. Do `pubspec.yaml` ho nepřidávej.
5. **Lokální Stockfish — POUŽÍT pro vývoj a prototyp.** Striktně ho izoluj za obecné UCI rozhraní `LocalChessEngine`, aby šel před komerčním vydáním vyměnit za MIT/Apache engine na jednom místě. Zbytek aplikace volá jen `LocalChessEngine`, nikdy Stockfish napřímo.

---

## 1. ARCHITEKTURA FIRMWARU (ESP32-C6 / ESP-IDF)

Deska nemá baterii — napájí se ze sítě. ESP32-C6 má jediné 2,4 GHz rádio, proto Wi-Fi a BLE koexistují přes SW koexistenci (`CONFIG_ESP_COEX_SW_COEXIST_ENABLE=y`): rádio se časově sdílí (modem sleep a koexistenční plánování). Power-save je třeba doladit. Při aktivním BLE přenosu používej `WIFI_PS_MIN_MODEM`. `WIFI_PS_NONE` jen když aktivní BLE přenos neběží, a vždy s ohledem na MQTT keepalive. Trvalé `WIFI_PS_NONE` při zapnutém BLE na C6 koexistenci láme, protože rádio pak nemá slot pro druhý protokol.

Při aktivní Wi-Fi `/ws` session firmware potlačí BLE notifikace snapshotů `CM`. Spouštěč je `session_claim(transport: "ws")` nebo příznak `ws_active` na desce. BLE v tom stavu zůstane tichý watchdog a nepouští `CM` chunky do 2,4 GHz pásma.

### 1.1 Okamžitá odezva bez umělého zpoždění (Event-Driven Snapshots)
Současné vady k okamžité opravě:
- **Mutex race na `piece_lifted`:** Zápis `piece_lifted` dnes probíhá bez `game_mutex`, čtení pod ním. Uzamkni zápis krátkým zámkem (nikdy nedrž mutex přes celé `classify`).
- **Okamžitý bump `state_version`:** Přidej dirty flag a jeden kontrolovaný bump na konec `game_hall_position_service` vždy, když se změnila klasifikace desky (zvednutí figury, položení zpět, `RESTORE`, neúspěšný commit, vstup do chaosu). Doplň chybějící bump při vypršení hodin (`game_timer.c`) a dokončení rezignace (`game_resignation.c`).
- **Zrušení 250ms brzdy:** Ve `web_server_process_snapshot_notify_queue` přeskoč 250ms throttling, pokud se změnila `state_version`. Třísekundový timer ponech jen jako tichý heartbeat pro kontrolu spojení.
- **Stack safety:** JSON snapshot se nadále skládá výhradně v úloze webového serveru (20 KiB stack), nikdy v `game_task` (6 KiB stack).

### 1.2 Nový stavový automat (`board_state`) a pravdivý JSON kontrakt
V `game_json_export.c` rozšiř snapshot bez okamžitého rozbití zpětné kompatibility (`game_state` ponech do dokončení migrace Flutteru, poté ukliď mrtvé větve):

1. **Nové pole `board_state`** (8 jednoznačných stavů):
   - `"idle"` — deska v klidu, neběží partie ani lekce.
   - `"setup_required"` — čeká se na rozestavení figur (start hry, koncovka, úloha, zahájení). V snapshotu posílej `setup_diff: {missing: [...], extra: [...]}` podle **obsazenosti polí** vůči FENu (viz limity Hall senzorů níže).
   - `"playing"` — živá partie (1v1, proti Stockfishi, Lichess, ostré dohrání koncovky). Obsahuje `piece_lifted` (pole zvednuté figury) a `castling_in_progress`.
   - `"tutorial"` — interaktivní výuka (zahájení, řízený úvod koncovky, úlohy, setup tutorial).
   - `"error_recovery"` — nelegální tah (z aplikace, UARTu **i fyzický Hall `GAME_HALL_POS_RESTORE`**).
   - `"promotion_pending"` — čekání na volbu figury při proměně pěšce.
   - `"paused"` — pozastavené hodiny / hra.
   - `"finished"` — konec partie / lekce s přesným `result` a `reason`.
   - **Stolní lampa (`lamp`) NENÍ `board_state`:** Zůstává samostatným překryvem (`light_mode` / `light_state`), aby rozsvícení lampy nezakrylo rozehranou partii.

   **Fyzické limity Hall senzorů** (`hall_i2c_squares.c`, `game_hall_match.c`): senzory neumí spolehlivě rozlišit barvu figury, král a dáma splývají a mezi pěšcem, jezdcem a střelcem jsou překryvy. Pro `new_game_fen` a `setup_required` je proto primární kontrola obsazenosti: `occupied` proti očekávané pozici z FENu (na poli figura stojí, nebo chybí). `missing` = FEN čeká figuru a pole je prázdné. `extra` = FEN čeká prázdno a na poli něco stojí. Hráč se nesmí zaseknout na nerozlišené barvě ani na záměně dámy a krále. Nízkoúrovňové skenování v `squares_task` se nemění; rozhodnutí o obsazenosti staví na stávajícím kontraktu `game_hall_match`.

2. **Pravý `fen` přímo z `chess_core`:**
   - Přidej pole `"fen"` generované přímo přes `position_to_fen()` z `chess_core`[span_2](start_span)[span_2](end_span). Dnešní Flutter si FEN jen odhadoval (chyboval v rošádách, vypínal en passant a nerespektoval halfmove/fullmove počítadla).

3. **Kompletní `error_state` (i pro fyzické chyby):**
   - Při fyzickém `GAME_HALL_POS_RESTORE` aktivuj zámek korekce stejně jako u nelegálního tahu z aplikace.
   - Do JSON objektu `error_state` doplň pole `"piece"` vedle `"active"`, `"invalid_pos"`, `"original_pos"` a `"error_count"`. Pole `"piece"` je **best-effort** z paměťového `chess_core` nebo z posledního známého tahu. Při nejednoznačném vícenásobném `GAME_HALL_POS_RESTORE` může chybět. UI pak zobrazí obecnou instrukci podle `original_pos` a `invalid_pos` (např. *„Vrať figuru z E5 na D4“*). Přesný typ figury (*„Vrať jezdce…“*) ukaž jen když `"piece"` dorazí.

4. **Nové pole `guide` pro LED výuku a nápovědy:**
   - Objekt `"guide": {"kind": "hint"|"opening"|"endgame"|"puzzle"|"setup", "from": "e2", "to": "e4", "zone": ["d5", "f5"], "message_key": "..."}`.

### 1.3 Sjednocený LED naváděcí vykreslovač
- V `game_led_direct.c` implementuj centrální funkci `game_led_guide_squares(...)` pracující uvnitř otevřeného snímku (`game_led_frame_sq` / `game_led_frame_breathe`) bez zásahu do `led_task`[span_3](start_span)[span_3](end_span).
- Musí vizuálně jasně a barevně odlišit:
  - **Zdrojové pole tahu** (např. jemný pulzující cyan/zlatá),
  - **Cílové pole tahu** (zelená),
  - **Klíčová / kontrolovaná zóna (`zone`)** pro výuku zahájení a koncovek (např. fialová/modrá pro opozici králů nebo kontrolu centra),
  - **Chybová pole (`error_recovery`)** (pulzující červená na špatném poli + pulzující bílá/zelená tam, kam figurku vrátit),
  - **Rozestavení (`setup_required`)** (azurová na prázdných polích, kam postavit figuru; oranžová tam, kde figura přebývá). Pole se rozsvěcují podle obsazenosti vůči FENu, ne podle nespolehlivého typu nebo barvy z Hall senzoru.

### 1.4 100% parita příkazů (BLE GATT == Wi-Fi WebSocket)
- Zvyš maximální **příchozí** rámec `/ws` v `web_ws.c` z 256 B na **1024 B**, aby prošly `mqtt_config`, dlouhá Wi-Fi hesla i `tutorial_step` se zónou polí.
- U **odchozího** `wifi_survey` přes `/ws` počítej s limitem JSON bufferu: 1024 B nestačí při 10 a více sítích. Zkrať payload na top N sítí (SSID, RSSI, auth), nebo zvětši odchozí buffer s ohledem na heap. Stejný příkaz musí dávat smysluplnou odpověď i přes BLE GATT.
- Směruj veškerý JSON provoz z `/ws` do stejného centrálního dispatcheru (`cmd_wire.c` / `web_server_ble_command_dispatch`) jako BLE, ale **bez BLE SMP encryption brány pro lokální Wi-Fi vstup** (Wi-Fi je chráněná session tokenem).
- Sjednoť `cmd_ack`: každá odpověď přes BLE i `/ws` vrací `{"cmd": "...", "id": <req>, "ok": true/false, "code": "..."}`. U příkazů zařazovaných do `game_submit` znamená `ok: true` stav **`queued`** (příkaz je ve frontě). Není to potvrzení legality tahu. Výsledek legality přijde v následném event-driven snapshotu (`board_state`, případně `error_state`). `ok: false` znamená, že se příkaz do fronty nedostal a `code` řekne proč.
- `tutorial_step` (pole `from`, `to`, `zone`, `message_key`) je řádný příkaz v `cmd_wire.c`, `game_dispatch.c` a `game_led_direct.c`. Funguje i uvnitř režimu `tutorial` (výuka zahájení a koncovek) a rozsvítí zdroj, cíl i zónu přes `game_led_guide_squares`. Nesmí to být skrytý alias na `GCMD_WEB_HINT` a nesmí se zablokovat, když je trénink otevřený.
- Ověř, že **všechny JSON příkazy** fungují přes oba transporty: `move`, `new_game`, `new_game_fen` (klíčové pro koncovky), `undo`, `resign`, `draw`, `promotion`, `timer_config`, `timer_pause`, `timer_resume`, `timer_reset`, `hint_highlight`, `hint_clear`, `tutorial_step`, `setup_tutorial`, `puzzle`, `opening`, `brightness`, `light_command`, `light_game_mode`, `settings_led_guidance`, `settings_guided_hints`, `settings_auto_lamp_timeout`, `mqtt_config`, `wifi_survey`, `wifi_sta_config`, `wifi_ap_set`, `hall_rest`, `ota_start`, `factory_reset`.
- Binární `OB` chunky zůstávají výhradně na BLE GATT. Přes `/ws` jde jen `ota_start` s URL; deska si firmware stáhne sama.
- Doplň podporu `new_game_fen` přes oba transporty tak, aby deska načetla libovolnou pozici koncovky/úlohy do `chess_core` a přešla do `setup_required`. Dokončení rozestavení hlídá obsazenost polí vůči FENu (limity Hall senzorů v §1.2).
- Při aktivní `/ws` session (`session_claim` s `transport: "ws"`, nebo příznak `ws_active`) firmware potlačí BLE notifikace `CM` snapshotů. BLE zůstane připojené jako tichý watchdog.
- Kvalita spojení nepatří do herního `CM` snapshotu. Stejná pole jako `GET /api/wifi/status` (RSSI, heap) mají přijít i v BLE network JSON. Obrazovka v aplikaci je v §3.4.

### 1.5 Neprůstřelná OTA a integrita
- V `ota_update.c` zpřísni `http://` Phone-Host OTA: povol `http://` výhradně na lokální LAN podsíti (`192.168.4.0/24` v AP režimu nebo aktivní STA `/24`). Pro internetové URL vyžaduj striktně `https://`.
- Přidej volitelný **4B little-endian CRC32 trailer** za payload BLE OTA chunků (`OB`), aktivovaný příznakem `"crc": true` v `ota_ble_begin`. Chunky `OB` se posílají jen přes BLE GATT.
- Ve Flutteru přidej síťový timeout a **SHA-256 verifikaci** `.bin` souboru staženého do telefonu před jeho posláním desce. Manifest `firmware/version.json` musí obsahovat pole `"sha256"` (hex digest daného `.bin`). Bez tohoto pole klient verifikaci neprohlásí za úspěšnou.

---

## 2. HYBRIDNÍ KOMUNIKAČNÍ JÁDRO VE FLUTTERU (`ConnectionOrchestrator`)

Zruš současný chaotický stav, kdy do UI současně zapisují BLE, 2s HTTP poll a WebSocket bez zámku.

### 2.1 Jediný zapisovač a stavový automat transportu
Vytvoř dedikovaný `ConnectionOrchestrator` (Riverpod provider), který spravuje **jedinou aktivní datovou rovinu**:

| Stav orchestrátoru | Kdo smí aplikovat snapshot | Kam odcházejí příkazy | Chování pozadí |
| :--- | :--- | :--- | :--- |
| `Disconnected` | nikdo | fronta zakázána | Cold-start background scan / auto-reconnect na uloženou desku |
| `BleConnecting` | nikdo | zakázáno | BLE connect → GATT discovery → subscribe `snapshot` + `cmd_ack` + `network` → **`await session_claim`** |
| `BleRealtime` | **pouze BLE `CM`** | BLE GATT | Čte síťovou charakteristiku; jakmile má deska platnou `sta_ip` / `ap_ip`, spustí tichou sondu na LAN |
| `LanProbing` | pořád BLE `CM` | pořád BLE GATT | Ověří `GET /api/game/snapshot` na IP + otevře `/ws` + čeká na první validní WS snapshot |
| `WifiData` | **pouze `/ws`** (HTTP poll VYPNUT) | **`/ws` JSON** | Po `session_claim(transport: "ws")` (nebo `ws_active` na desce) firmware potlačí BLE `CM` notifikace. BLE je tichý watchdog: drží linku, hlídá 3s heartbeat a nepumpuje `CM` chunky do 2,4 GHz pásma |
| `WifiSilent` | drží poslední snímek (žádné `new_game`!) | krátká čekací fronta | Detekce 2–3 zmeškaných heartbeatů nebo pádu socketu |
| `BleFallback` | **okamžitě BLE `CM`** | BLE GATT | `ensureGattReadyForCommands` (včetně povinné obnovy snapshot notify!) + `await session_claim(transport: "ble")` |

- **Potlačení BLE snapshotů ve `WifiData`:** Přechod do `WifiData` pošle `session_claim(transport: "ws")`. Dokud je WS session aktivní, orchestrátor nebere BLE `CM` chunky jako datovou rovinu. Návrat do `BleFallback` znovu přihlásí snapshot notify a zavolá `session_claim(transport: "ble")`, čímž se `CM` notifikace na desce znovu povolí.

### 2.2 Kritické opravy iOS / Android spolehlivosti
- **Obě pořadí zapnutí:** Musí fungovat *nejdřív appka → pak deska do zásuvky* i *deska v zásuvce → pak otevřít appku* (automatický background reconnect loop s rozumným backoffem, bez nutnosti otevírat párovací obrazovku).
- **Oprava `ensureGattReadyForCommands`:** Při každém reconnectu a fallbacku MUSÍ znovu přihlásit notifikace pro `snapshot` (`…0002…`), `network` (`…0004…`) i `cmd_ack` (`…0005…`), nikoli jen příkazovou charakteristiku.
- **iOS specifika:** Nikdy neprováděj počáteční GATT `READ` snapshotu na iOS (krátký read rozbíjí JSON), respektuj BLE MTU chunk limity a řaď všechny BLE zápisy (včetně OTA) přes jedinou serializovanou frontu (žádné přeskakování OTA chunků herními příkazy).
- **Eliminace přímých `BoardApiClient` volání:** Veškeré widgety (MQTT, Wi-Fi provisioning, LED guidance, guided hints, demo, factory reset, párování) musí volat výhradně metody `BoardSessionNotifier` / `ConnectionOrchestrator`.
- **Wi-Fi Provisioning (Zero-Friction):** Po prvním BLE spárování nabídni jedním klepnutím zrychlení přes Wi-Fi: deska pošle `wifi_survey`, aplikace předvybere aktuální SSID telefonu, uživatel zadá heslo pouze jednou a deska si jej uloží do NVS. Odpověď `wifi_survey` přes `/ws` drž v limitu odchozího JSON bufferu (top N sítí, nebo větší buffer s ohledem na heap — viz §1.4).
- **Funkce „Zapomenout desku“:** Jedno čisté tlačítko v sekci Deska, které ukončí spojení, uvolní session (`session_release`) a kompletně smaže všechny uložené preference (`lastBleRemoteId`, tokeny, `lastMdnsHost`, `boardBaseURL`, `lastBoardLinkKind`).

---

## 3. DESIGN SYSTEM & UX ARCHITEKTURA (APPLE FLUID DESIGN)

Aplikace musí působit jako špičkový nativní Apple produkt (úroveň Apple Fitness+, Strava, Chess.com pro-tier) — rychlá, klidná, čitelná, bez vizuálního šumu a s častými akcemi na **1–2 klepnutí**.

### 3.1 Vizuální jazyk a fyzika
- **Barevný systém:** Primárně luxusní **Obsidian Dark** (`#0B0D11` pozadí, `#151921` vyvýšené povrchy, jemné 1px poloprůsvitné okraje `rgba(255,255,255,0.08)`), na kterém skvěle vyniknou RGB barvy LED a zlaté/smaragdové akcenty. Podporuj i čistý **Light Mode** v systémovém přepínači.
- **Materiály a hloubka:** Skleněné vysouvací listy (`BackdropFilter` blur), jemné vrstvené stíny, žádné těžké rámečky ani zastaralé Material 2 dialogy.
- **Fyzikální pohyb (120 FPS Impeller):** Přerušitelné pružinové animace (`SpringSimulation`), plynulé morphování stavové pilulky, kaskádové (staggered) načítání karet a promyšlená hmatová odezva (`HapticFeedback.lightImpact` / `mediumImpact` / `heavyImpact`) při tahu, zvednutí figury, chybě a konci partie.
- **Typografie:** Vysoký kontrast, jasná hierarchie, přísné použití **tabular figures (`FontFeature.tabularFigures()`)** u šachových hodin, hodnocení enginu a Elo metrik, aby čísla při běhu neposkakovala.

### 3.2 Globální „Dynamic Pill“ + Quick Board Sheet
- Nahoře na každé obrazovce (mimo full-screen Tabletop Clock) pluje tenká skleněná **Dynamic Pill**:
  - Zelená ikona Wi-Fi = lokální WebSocket | Modrá ikona BT = přímé BLE | Oranžová pulzující = připojuji se | Šedá = offline.
  - Při aktivní lampě ukazuje jemný teplý indikátor na druhém sub-řádku.
  - Při `error_recovery` se pilulka plynule roztáhne do červena a ukáže instrukci z `error_state`. Když je `piece` k dispozici, text obsahuje typ figury. Když chybí, pilulka ukáže obecnou instrukci podle `original_pos` a `invalid_pos`.
- **1 klepnutí na pilulku odkudkoli** otevře vysouvací **Quick Board Sheet**:
  - Okamžitý přepínač **Stolní lampa** + výběr barvy/teploty.
  - Posuvník **Jas LED**.
  - Rychlý segmentovaný přepínač **Úrovně LED vedení** (`Vypnuto` / `Chyby` / `Legální tahy` / `Plná nápověda`).
  - Živý stav spojení + tlačítko *Připojit / Nastavit Wi-Fi*.

### 3.3 Struktura navigace (3 čisté záložky + Focus režimy)
1. **Hrát (Play):**
   - Pokud na desce běží nedohraná partie → nahoře dominantní karta **Pokračovat v partii** s náhledem aktuálního stavu.
   - Čistý **Game Launcher** s 1-tap startem pro naposledy použité nastavení + snadným výběrem režimu:
     - **1v1 na desce** (výběr času + volba režimu Stolní hodiny).
     - **Proti Stockfishi** (plynulý slider síly 400–2800 Elo s čitelnými úrovněmi + barva figur + čas).
     - **Lichess Online** (připojení k účtu, rychlý výběr časové kontroly, synchronizace s deskou).
   - **Výběr času (Time Control Picker):** Luxusní vizuální mřížka kategorií (**Bullet** 1+0, 2+1 | **Blitz** 3+0, 3+2, 5+0 | **Rapid** 10+0, 15+10 | **Klasika** 30+0 | **Bez hodin** | **Vlastní čas + inkrement**).
2. **Trénink (Train):**
   - 4 jasné vizuální sekce s ukazatelem pokroku:
     - **Zahájení (Openings)**
     - **Koncovky (Endgames)**
     - **Úlohy (Puzzles)** & **Průvodce rozestavením**
     - **Historie & Analýza (Coach + Export Studio)**
3. **Deska (Device):**
   - Čistý iOS-style seskupený seznam:
     - *Konektivita:* Wi-Fi sítě šachovnice (`wifi_survey`), spárování nové desky, **Zapomenout desku**.
     - *Chytrá domácnost:* Home Assistant (MQTT konfigurace — funkční přes BLE i Wi-Fi).
     - *Osvětlení & LED:* Auto-vypnutí lampy, jemná kalibrace.
     - *AI Trenér:* Nastavení poskytovatele/API klíče/modelu pro modulární AI Coach (zachovat univerzální připojitelnost kamkoliv).
     - *Systém:* Aktualizace firmwaru (jedno chytré tlačítko — aplikace sama vybere nejrychlejší dostupný transport LAN/HTTPS/BLE), Reset Hall senzorů (`hall_rest`), Tovární reset.
     - *Pokročilé (sbaleno):* Demo režim, technická diagnostika spojení (§3.4), IP filtr, integrace hodinek (čistě izolovaná v `watch_command_binding`).

### 3.4 Pokročilé — technická diagnostika spojení

Jedna sbalená obrazovka v **Deska → Pokročilé**. Ukazuje kvalitu linky z čipu i z orchestrátoru. Herní `CM` snapshot se o tato pole nerozšiřuje.

**Co už ESP umí**

- **UART:** `STATUS` (aliasy `S`, `INFO`) v `uart_cmd_status` vypíše Wi-Fi STA RSSI v dBm a kanál (nebo `disconnected`), volný heap, minimum heap, počet úloh, high-water stacků, největší volný blok, uptime a počty příkazů/chyb. Příkazy `wifi_scan`, `wifi_connect` a `wifi_status` v UART tabulce nejsou — komentář v `uart_task.c` je zastaralý. Scan a connect jdou přes HTTP a BLE.
- **HTTP:** `GET /api/wifi/status` (`wifi_get_sta_status_json`) vrací `sta_rssi`, `sta_connected`, `sta_ssid`, `sta_ip`, `online`, AP pole, `free_heap`, `min_free_heap`, `uptime_sec`, `cpu_mhz`, `tasks_count`, `locked`, `mdns_host`, `sta_blk_oct`.
- **BLE network** (`czechmate_build_network_json`, notify `ble_task_push_network_info`): `sta_connected`, `sta_ip`, `sta_ssid`, `ap_ip`, `ap_ssid`, `ap_active`, `online`, `mdns_host`. Bez RSSI, heapu, intervalu a počítadla výpadků.
- **Snapshot** (`build_snapshot_json`, `GET /api/status`, `/ws`, BLE `CM`): hra a web/lampa. `inject_web_status_fields` přidává lock, `internet_connected`, jas a matrix guard, ne kvalitu linky.
- **`transport_policy`:** při BLE connect žádá interval 7,5–15 ms, latency 0 a supervision 500 ms a jen to zaloguje. Vyjednaný interval, BLE RSSI ani drops ven neposílá.

**Co už Flutter ukazuje**

- Vývojářské nastavení (`developer_settings_view.dart`) z `EspWifiStatus` / `GET /api/wifi/status`: Wi-Fi RSSI, CPU, volný a minimální heap, počet úloh, uptime. Jen když je LAN.
- `ConnectionDiagnosticsScreen`: aktivní transport, Wi-Fi URL, poll a WebSocket zapnuto/vypnuto, počty úspěšných a neúspěšných pollů, počet WS rámců, poslední poll a poslední chyba. Jsou to čítače aplikace, ne telemetrie z ESP.
- BLE network JSON se čte kvůli IP a SSID. RSSI u `wifi_survey` je síla okolních sítí při skenu, ne kvalita aktivního spojení.

**Co doplnit na tu obrazovku**

- RSSI Wi-Fi (už je na UART a v `/api/wifi/status`; do BLE network JSON ho dopsat) a RSSI BLE (z ESP dnes nikde nejde).
- Aktivní transport (v aplikaci už je; složit ho s údaji z desky na jedné obrazovce).
- Interval a latence (firmware interval jen žádá, neměří a neposílá).
- Výpadky (aplikace má poll failure; deska počítadlo disconnectů nepublikuje).
- Volný heap (UART, `/api/wifi/status` a vývojářská obrazovka; v BLE network JSON a ve snapshotu není).

Až půjde BLE bez LAN, stejný JSON jako `/api/wifi/status` má jet i network charakteristikou: nejdřív `sta_rssi`, `free_heap`, `min_free_heap`, potom `ble_rssi`, vyjednaný interval a počítadlo výpadků, jakmile je firmware umí změřit.

---

## 4. DETAILNÍ SPECIFIKACE KLÍČOVÝCH PRODUKTOVÝCH MODULŮ

### 4.1 Aktivní herní obrazovka (Focus Game Screen) & Oddělené `BoardUiState`
- **Čistá separace pro budoucí 3D/2.5D:** Vytvoř neměnný datový model `BoardUiState` (`fen`, `boardState`, `liftedSquare`, `lastMove`, `guideOverlay`, `errorOverlay`, `setupDiff`, `orientation`, `evaluation`, `clocks`, `captured`). `BoardView` z něj pouze čte stav a zároveň přijímá vstupní callbacky `onSquareTap`, `onPromotionSelect` a `onVirtualMove`, aby šly hrát tahy, volit proměnu a virtuální tahy. V budoucnu půjde šachovnici vyměnit za izometrický 2.5D/3D widget bez zásahu do logiky, pokud nový widget dodrží stejný stav a stejné callbacky.
- **Spodní 4-tlačítkový dok (vše časté na 1 klepnutí):**
  1. **Nápověda (LED):** Zavolá lokální engine přes `LocalChessEngine` (§0.5) na aktuální pravý `fen` a rozsvítí nejlepší tah přímo na fyzické desce (`hint_highlight`) + ukáže jej v UI.
  2. **Zpět (Undo):** Pošle `undo` do desky a přepne vizuální vedení pro fyzické vrácení figury.
  3. **Hodiny / Otočit:** Otevře celoobrazovkový **Tabletop Clock Mode** (u hry na čas) nebo otočí orientaci desky.
  4. **AI Coach / Menu (`•••`):** Otevře kontextový AI Chat sheet nebo akce (*Vzdát*, *Remíza*, *Pauza*, *Nová hra*).
- **Automatické reakce na stavy desky:**
  - `setup_required`: Interaktivní overlay podle `setup_diff` (chybějící a přebývající pole z obsazenosti vůči FENu).
  - `promotion_pending`: Okamžitý skleněný výběr figury (Dáma / Věž / Střelec / Jezdec) nad polem proměny, napojený na `onPromotionSelect`.
  - `error_recovery`: Červená šipka a pulzující pole. Přesná hláška s typem figury jen když best-effort `error_state.piece` dorazí; jinak obecná instrukce z `original_pos` a `invalid_pos`.

### 4.2 Režim Stolních Šachových Hodin (Tabletop Chess Clock Mode)
Když hráč položí telefon vedle fyzické šachovnice na stůl (buď ručním tlačítkem, nebo automaticky při otočení telefonu na šířku během partie):
- **Plnoobrazovkový, vysoce čitelný split-screen design** (dvě obrovské poloviny pro Bílého a Černého s `wakelock_plus`, aby displej nezhasínal).
- **Oboustranná synchronizace s fyzickou deskou:** Jakmile hráč dokončí tah na fyzické šachovnici, hodiny na telefonu se automaticky přepnou a odečítají soupeři (funguje i v 1v1 bez nutnosti sahat na displej!). Současně lze hodiny přepínat i fyzickým klepnutím na polovinu displeje (pro offline/klasické použití bez desky).
- **Vizuální a hmatová kvalita:**
  - Obří tabulární číslice (pod 20 s zobrazují desetiny sekundy `0:14.8`).
  - Aktivní strana je jasná a kontrastní, neaktivní jemně ztlumená.
  - Časová tíseň (< 30 s jantarová, < 10 s jemně pulzující karmínová + volitelný zvuk/vibrace).
  - Centrální minimalistická lišta: **Pauza**, **Indikátor spojení desky**, **Počet tahů**, **Zpět na šachovnici**.

### 4.3 Interaktivní výuka Zahájení (Openings Trainer Flow)
Oprav současný polofunkční stav a vybuduj plnohodnotný, spolehlivý tréninkový tok:
1. **Katalog zahájení:** ECO databáze a tahové linie pocházejí z `lichess-org/chess-openings` (**CC0-1.0**, `third_party/chess-openings/`, §0.5). Nad nimi postav vlastní interaktivní dialogy a LED zóny. Základní repertoár pro bílé i černé (např. Italská hra, Španělská / Ruy Lopez, Sicilská obrana, Francouzská, Caro-Kann, Dámský gambit, Londýnský systém, Královská indická) — každá varianta má název a ECO kód z této databáze, barvu hráče, seznam hlavních tahů (SAN/UCI), naše krátké strategické vysvětlení každého tahu a naše klíčová pole (`zone`) pro LED vizualizaci.
2. **Dva režimy průchodu:**
   - **Režim „Naučit se“ (Guided):** Deska je v režimu `tutorial`. U každého tahu hráče aplikace pošle řádný příkaz `tutorial_step` (`from`, `to`, `zone`, `message_key`). Příkaz projde `cmd_wire.c` / `game_dispatch.c` / `game_led_direct.c` i při otevřeném tréninku a fyzická deska rozsvítí tah i kontrolovaná pole. Není to alias `GCMD_WEB_HINT`. Spodní karta vysvětlí *proč* se tah hraje (s tlačítkem *„Zeptat se AI trenéra hlouběji“*). Po zahrání tahu na fyzické desce aplikace automaticky ukáže tah soupeře (LED navedou hráče k posunu soupeřovy figury).
   - **Režim „Procvičit“ (Test / Drill):** Deska tah hráče předem nerozsvítí. Hráč musí tah zahrát z paměti. Špatný tah vyvolá jemnou korekci na LED (vrat figurku zpět) a nabídne 1-klik nápovědu. Po dokončení linie se uloží **Mastery %** a série úspěchů.

### 4.4 Skutečný trénink Koncovek (Endgames Trainer Flow)
Koncovky NEJSOU jen 1-tahové hádanky. Postav plnohodnotný 3-fázový tok:
1. **Katalog koncovek podle tématu a obtížnosti:**
   - Základní maty (Dáma + Král, Věž + Král, Dva střelci).
   - Pěšcové koncovky (Opozice králů, Pravidlo čtverce, Klíčová pole).
   - Věžové koncovky (Lucenova pozice / stavění mostu, Philidorova obrana).
   - Lehké figury (Střelec vs. Jezdec, špatný střelec).
   - Každá koncovka obsahuje: `startFen`, `playerColor`, `goal` (`win` / `draw`), `keySquares` (pro LED zónu), úvodní strategickou kartu a doporučenou sílu Stockfishe.
2. **3-fázový průběh na fyzické šachovnici:**
   - **Fáze 1 — LED Rozestavení (`setup_required`):** Aplikace pošle `new_game_fen(startFen)`. Deska přes `game_led_guide_squares` rozsvítí pole podle obsazenosti vůči FENu (chybí figura / figura přebývá). Hall senzory barvu ani dámu vůči králi spolehlivě nerozliší, proto se hráč nesmí zaseknout na těchto záměnách. V aplikaci běží živý seznam polí k doplnění a k uvolnění. Jakmile obsazenost sedí s FEN, tok pokračuje dál.
   - **Fáze 2 — Strategický náhled (`tutorial`):** Krátká karta vysvětlí princip koncovky (např. *„Získej opozici na poli e5“*) a deska na 1 klik rozsvítí klíčová pole (`zone`) přes řádný `tutorial_step`.
   - **Fáze 3 — Ostré dohrání proti Stockfishi (`playing`):** Hráč pozici dohraje na fyzické desce proti enginu, dokud nedosáhne cíle (mat / proměna / remíza). Kdykoliv může kliknout na **LED nápovědu** nebo se zeptat **AI Trenéra**, proč jeho tah ztratil výhodu.

### 4.5 Modulární AI Šachový Trenér (AI Coach Chat)
- Zachovej a vyčisti existující modulární, provider-agnostic architekturu AI trenéra (abychom mohli připojit OpenAI, Gemini, Anthropic, lokální Ollama / OpenAI-compatible endpoint jen změnou konfigurace).
- **Automatický živý kontext:** Při otevření AI chatu (jako plynulý skleněný bottom sheet přes hru, analýzu nebo trénink) se do systémového promptu automaticky vloží:
  - Pravý `fen` z desky,
  - PGN dosavadní historie,
  - Poslední tah + Stockfish evaluace a nejlepší doporučená linie,
  - Aktuální režim (1v1 / Stockfish / Zahájení / Koncovka).
- **Rychlé kontextové chipsy (1 klepnutí bez psaní):**
  - *„Vysvětli můj poslední tah“*
  - *„Jaký mám teď strategický plán?“*
  - *„Dej mi jen slovní nápovědu bez prozrazení tahu“*
  - *„Kde jsem v téhle partii udělal největší chybu?“*

### 4.6 Strava-like Share & Replay Studio (PNG karty + GIF/WebP)
Po každé dohrané partii (i u libovolné partie v historii) nabídni tlačítko **Sdílet výsledek (Share Studio)**. První fáze jsou Strava-like PNG karty a animovaný GIF/WebP replay. Nativní MP4 export je volitelná navazující fáze mimo kritickou cestu Vlny 6.

1. **Strava-like Statické Karty (PNG export + přímé sdílení přes `share_plus` / uložení do galerie):**
   - **4 prémiové vizuální šablony (přepínatelné swipem):**
     1. *Transparent Glass Overlay* (průhledné PNG s bílými/zlatými statistikami, grafem a mini-šachovnicí — uživatel si to na Instagramu / Stravě položí přímo přes fotku své svítící fyzické šachovnice!).
     2. *Obsidian Pro Card* (hluboké tmavé pozadí s jemným barevným zářením podle výsledku).
     3. *Editorial Light* (čistá minimalistická karta s výraznou typografií).
     4. *Match Summary Poster* (vertikální 9:16 formát připravený na Stories/Reels).
   - **Výpočet metrik (čistě lokálně nad Stockfish analýzou):**
     - **Přesnost hry (%)** (standardní převod z Average Centipawn Loss).
     - **Odhadované výkonnostní Elo (Estimated Performance Rating)** z přesnosti a kvality tahů.
     - **Klasifikace tahů:** Skvělé (`!!`), Nejlepší, Nepřesnosti (`?!`), Chyby (`?`), Hrubky (`??`).
     - **Graf průběhu převahy (Eval Curve)** vykreslený jednotně vlastním `CustomPainter`em (obrazovka i off-screen PNG/GIF). `fl_chart` nepřidávej (§0.5).
   - **Plná customizace (toggles před exportem):** Uživatel si jedním klepnutím zapíná/vypíná jednotlivé prvky na kartě:
     - `[x]` Výsledek & jméno zahájení (ECO)
     - `[x]` Odhadované Elo & Přesnost %
     - `[x]` Eval graf průběhu partie
     - `[x]` Finální pozice šachovnice
     - `[x]` Přehled skvělých tahů / hrubek
     - `[x]` Časová kontrola & délka partie
     - `[x]` Vodoznak / značka CzechMate

2. **Animovaný replay (GIF / WebP) — kritická cesta Vlny 6:**
   - Uživatel zvolí formát (`9:16 Stories` nebo `1:1 Čtverec`), tempo přehrávání (`1×`, `2×`, `Rychlý sestřih`) a přepínače pro **eval lištu**, **značky kvality tahů (`!!`, `?`, `??`)** a **závěrečnou kartu**.
   - Skládej snímky off-screen (`PictureRecorder` / `Canvas`: šachovnice, pohyb figur, eval lišta, závěrečná karta) a zakóduj je jako animovaný GIF nebo WebP. Použij existující balík `image` v `pubspec.yaml`, nebo jiný ověřený balík, který projde `flutter pub get` na iOS i Androidu.
   - Nativní MP4 video export (`AVAssetWriter` na iOS, `MediaCodec` / `MediaMuxer` na Androidu, případně FFmpeg) je volitelná navazující fáze **mimo kritickou cestu Vlny 6**. Do Vlny 6 vlastní enkodér nepiš.

---

## 5. EXEKUTIVNÍ PLÁN PO VLNÁCH

Postupuj striktně v tomto pořadí. Sub-agenty nespouštěj sám od sebe — jen na výslovný pokyn uživatele. Rozdělení níže je mapa vlastnictví souborů pro ten případ (dva agenti nikdy stejný soubor). Destruktivní mazání až po schválení seznamu souborů. Na konci každé vlny proveď povinný build a test check. Než přejdeš na další vlnu, podej report a počkej na potvrzení, pokud uživatel nedal volnou ruku.

### VLNA 0: Úklid repozitáře a zamknutí kontraktů
- Nejdřív sestav seznam kandidátů na smazání a počkej na schválení. Teprve potom maž.
- **Firmware cleanup:** Po schválení seznamu smaž mrtvé, nikdy nevolané FreeRTOS fronty (`squares_event_queue`, `squares_response_queue`, `web_command_queue`, `web_server_command_queue`, `animation_*`) a zakomentované mrtvé úlohy, které nic nedělají.
- **Flutter cleanup:** Po schválení seznamu smaž potvrzený mrtvý kód (`lib/core/services/ble_client.dart`, nepoužívané `GameJsonRepair.repairStatusBytes`, `BoardCommandPayload.sessionClaim()`, mrtvé obrazovky `LearnScreen`, `ProgressScreen`, `SetupScreen`, `settings_modules_page` a osiřelé stránky jazyka/vzhledu).
- **Brána:** `idf.py build` + `flutter analyze` bez nových chyb.

### VLNA 1: Firmware — Okamžité senzory, `board_state`, pravý `fen` a LED vedení
- **Game & Hall core:**
  - `game_hall_position.c`: mutex ochrana kolem `piece_lifted`, dirty bit + 1 bump na konci service při změně třídy, aktivace zámku chyby při `GAME_HALL_POS_RESTORE`.
  - `game_timer.c`, `game_resignation.c`: doplnění bumpu `state_version` při `FINISHED`.
  - `game_json_export.c`: přidání `board_state` (8 stavů), pravého `fen` (`position_to_fen`), `setup_diff` podle obsazenosti polí (Hall senzory v `hall_i2c_squares.c` / `game_hall_match.c` barvu ani D/K spolehlivě nerozliší), best-effort `error_state.piece` (smí chybět při nejednoznačném vícenásobném `GAME_HALL_POS_RESTORE`) a `guide`.
- **LED & Web Server:**
  - `web_server_task.c`: přeskočení 250ms brány ve `web_server_process_snapshot_notify_queue` při změně revize.
  - `game_led_direct.c`: implementace `game_led_guide_squares(...)` pro zdroj/cíl/zónu/chybu/rozestavení uvnitř otevřeného framu (bez zásahu do `led_task`). Rozestavení svítí podle obsazenosti, ne podle typu figury z Hall senzoru.
- **Brána:** `idf.py build` + kontrola velikosti stacků a JSON bufferu.

### VLNA 2: Firmware — 100% parita BLE/WebSocket a bezpečná OTA
- **Transport & Dispatcher:**
  - `web_ws.c`, `cmd_wire.c`, `web_server_task.c`: zvýšení příchozího WS rámce na 1024 B. Odchozí `wifi_survey` zkrať na top N sítí, nebo zvětši odchozí buffer s ohledem na heap (1024 B nestačí při 10+ sítích). Napojení `/ws` na společný JSON dispatcher bez SMP brány.
  - Jednotný `cmd_ack` (`id` == `req`): u příkazů do `game_submit` znamená `ok: true` stav `queued`. Legalita tahu přijde až v dalším event-driven snapshotu.
  - Řádný příkaz `tutorial_step` (`from`, `to`, `zone`, `message_key`) v `cmd_wire.c`, `game_dispatch.c` a `game_led_direct.c`. Funguje v režimu `tutorial`. Není to alias `GCMD_WEB_HINT` blokovaný při otevřeném tréninku.
  - `new_game_fen` s přechodem do `setup_required` a kontrolou obsazenosti polí vůči FENu.
  - Potlačení BLE `CM` snapshot notifikací při aktivní `/ws` session (`session_claim(transport: "ws")` nebo `ws_active`). BLE zůstane tichý watchdog.
  - Doladění Wi-Fi/BLE koexistence na ESP32-C6: `CONFIG_ESP_COEX_SW_COEXIST_ENABLE=y`, časové sdílení rádia, `WIFI_PS_MIN_MODEM` při aktivním BLE přenosu, `WIFI_PS_NONE` jen bez aktivního BLE přenosu a s ohledem na MQTT keepalive.
  - Plná JSON podpora `mqtt_config`, `settings_led_guidance`, `settings_guided_hints` a `undo` na obou transportech. Binární `OB` chunky jen na BLE GATT; přes `/ws` pouze `ota_start` s URL.
- **OTA & Integrity:**
  - `ota_update.c`: omezení `http://` OTA na LAN podsíť (`192.168.4.0/24` / STA `/24`), volitelný 4B LE CRC32 trailer pro BLE `OB` chunky při `"crc": true`.
  - `firmware/version.json`: pole `"sha256"` pro Flutter verifikaci staženého `.bin`.
- **Brána:** `idf.py build` + tabulka ověřených JSON příkazů na obou transportech. U OTA je v tabulce výslovně `OB` jen na BLE a `ota_start` s URL na `/ws`.

### VLNA 3: Flutter — Produkční `ConnectionOrchestrator`, sjednocená data a OTA klient
- **Transport Core:**
  - Vytvoření `ConnectionOrchestrator` s jedinou aktivní datovou rovinou (`BleRealtime` ↔ `WifiData` ↔ `BleFallback`). Ve `WifiData` po `session_claim(transport: "ws")` orchestrátor ignoruje BLE `CM` jako datovou rovinu.
  - `ble_czechmate_client.dart`: oprava `ensureGattReadyForCommands` (obnova snapshot + network + ack notify), serializace všech zápisů včetně OTA, zákaz počátečního READ na iOS, přidání CRC32 traileru do `uploadFirmwareBle`. Binární `OB` zůstává jen na BLE.
  - `web_socket_manager.dart` + `board_command_port.dart`: plné posílání JSON příkazů a čekání na `cmd_ack` přes `/ws` (`ok: true` = `queued`), vypnutí HTTP pollu při aktivním `/ws`, `await session_claim`.
- **Data Layer & OTA Client:**
  - Stažení všech přímých `BoardApiClient` volání (MQTT, Wi-Fi, LED vedení, demo, factory reset) do `BoardSessionNotifier`.
  - Přechod modelů na čtení pravého `fen`, `board_state`, best-effort `error_state.piece` (UI umí obecnou instrukci z `original_pos` / `invalid_pos`), `setup_diff` podle obsazenosti a `guide`. Šachová logika zůstává na `chess: ^0.8.1`. Migrace na `dartchess` je zakázaná (§0.5, GPL-3.0). Bohatší logika/UI smí přijít jen z MIT balíků `bishop` a `squares`.
  - `firmware_phone_host_ota.dart`: timeout a SHA-256 validace staženého `.bin` proti poli `"sha256"` v `firmware/version.json`.
  - `wifi_survey` přes `/ws`: parsuj zkrácený top-N payload (nebo větší odpověď, pokud firmware zvětší odchozí buffer).
  - Implementace čisté funkce *Zapomenout desku*.
- **QA & Unit Tests:**
  - Napiš unit testy pro `ConnectionOrchestrator` (cold start v obou pořadích, přechod BLE → Wi-Fi s potlačením `CM`, výpadek Wi-Fi → okamžitý BLE fallback bez ztráty hry, zahození staré `state_version`, selhání `session_claim`).
- **Brána:** `flutter analyze` + `flutter test` 100% zelené.

### VLNA 4A: Flutter — Design System, AppShell, Dynamic Pill a čistá Deska
- Design System v `lib/core/theme/` (Obsidian Dark + Light, glassmorphism, spring přechody, haptika, tabulární typografie).
- `AppShell` se 3 záložkami (`Hrát`, `Trénink`, `Deska`).
- Globální **Dynamic Pill** + **Quick Board Sheet** (lampa, jas, LED vedení, spojení).
- Čistá sekce **Deska** (Wi-Fi survey provisioning, MQTT, OTA, AI nastavení, Zapomenout desku).
- **Brána:** `flutter analyze` + widget test shellu a pilulky.

### VLNA 4B: Flutter — `BoardUiState`, `BoardView`, Game Launcher a Focus Game Screen
- `BoardUiState` + `BoardView`, který stav jen čte a bere callbacky `onSquareTap`, `onPromotionSelect` a `onVirtualMove`.
- Vizualizace `piece_lifted`, `guide` zón, `error_recovery` (přesná hláška jen při best-effort `piece`, jinak obecná podle polí), `setup_required` podle obsazenosti a `promotion_pending` sheetu.
- Nový **Game Launcher**: Time Control Picker, Stockfish Elo slider, Lichess.
- **Focus Game Screen** se 4-tlačítkovým spodním dokem (LED nápověda, Undo, Hodiny/Otočit, AI Coach/Menu).
- **Brána:** `flutter analyze` + widget testy stavů `playing`, `error_recovery`, `setup_required`, `promotion_pending`.

### VLNA 4C: Flutter — Celoobrazovkový Tabletop Chess Clock Mode
- Celoobrazovkový **Tabletop Chess Clock Mode**: auto-sync s tahy na desce, dotykové přepínání, desetiny pod 20 s, landscape, `wakelock_plus`.
- **Brána:** `flutter analyze` + widget test přepnutí hodin po tahu a landscape layoutu.

### VLNA 5: Flutter — Openings Trainer, Endgames Trainer a Modulární AI Coach
- **Openings & Endgames:**
  - Strukturovaný repertoár Zahájení (režim *Naučit se* s řádným `tutorial_step` a LED zónami + režim *Procvičit* s trackingem pokroku).
  - 3-fázový trenér Koncovek (`new_game_fen` → LED `setup_required` podle obsazenosti → strategický náhled `tutorial` → ostré dohrání proti Stockfishi s vyhodnocením cíle).
  - Sjednocení Úloh (Puzzles) a Setup Tutorialu pod stejný LED naváděcí engine.
- **Modular AI Coach:**
  - Vyčištění a zpřehlednění provider-agnostic AI vrstvy (OpenAI / Gemini / Anthropic / custom endpoint).
  - Kontextový AI Chat bottom sheet s automatickou injekcí pravého FENu, PGN, Stockfish evaluace a 1-klik chytrými chipsy.
- **Brána:** `flutter analyze` + unit testy přechodů zahájení a koncovek.

### VLNA 6: Flutter — Strava-like PNG karty, GIF/WebP replay a finální polish
- **Analytics & Strava PNG karty:**
  - Výpočet Accuracy %, Estimated Performance Elo, klasifikace tahů (`!!`, `?!`, `?`, `??`) a eval křivky nad analýzou partie. Eval křivku pro obrazovku i off-screen PNG/GIF kresli jedním `CustomPainter`em. `fl_chart` nepřidávej (§0.5).
  - Share Studio se 4 přepínatelnými PNG šablonami (včetně průhledného Glass Overlay), přepínači viditelných statistik, sdílením (`share_plus`) a uložením do galerie. `gal` přidej vědomě.
- **Animovaný replay GIF/WebP:**
  - Off-screen snímky (`PictureRecorder` / `Canvas`) tahů, eval lišty, značek kvality a závěrečné karty.
  - Zakódování do animovaného GIF nebo WebP přes existující balík `image`, nebo jiný ověřený balík. Formáty 9:16 a 1:1.
  - Nativní MP4 (`AVAssetWriter`, `MediaCodec` / `MediaMuxer`) do této vlny nepatří. Je to volitelná navazující fáze mimo kritickou cestu.
- **Finální end-to-end audit:**
  - Kontrola všech obrazovek na overflow, kontrola `prefers-reduced-motion`, `flutter analyze`, `flutter test`, ověření `idf.py build` a sepsání stručného changelog reportu pro majitele projektu (co bylo smazáno, co změněno a jak otestovat na fyzické desce).

---

## JAK ZAČÍT TEĎ
1. Potvrď pochopení plánu jednou větou.
2. Zkontroluj v reálném kódu přesné cesty souborů pro **Vlnu 0 a Vlnu 1**.
3. Sub-agenty nespouštěj, dokud o to výslovně nepožádám. Destruktivní mazání (Vlna 0) nejdřív navrhni jako seznam souborů a proveď je až po mém schválení. Po každé vlně podej stručný technický report (změněné soubory, výsledek buildu/testů) a počkej na potvrzení před další vlnou, pokud jsem ti nedal volnou ruku pokračovat.
