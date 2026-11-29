/*
 @licstart  The following is the entire license notice for the JavaScript code in this file.

 The MIT License (MIT)

 Copyright (C) 1997-2020 by Dimitri van Heesch

 Permission is hereby granted, free of charge, to any person obtaining a copy of this software
 and associated documentation files (the "Software"), to deal in the Software without restriction,
 including without limitation the rights to use, copy, modify, merge, publish, distribute,
 sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all copies or
 substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
 BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
 DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

 @licend  The above is the entire license notice for the JavaScript code in this file
*/
var NAVTREE =
[
  [ "CZECHMATE", "index.html", [
    [ "Repository map", "index.html#autotoc_md154", null ],
    [ "Features", "index.html#autotoc_md155", null ],
    [ "Toolchain", "index.html#autotoc_md156", null ],
    [ "Runtime sketch", "index.html#autotoc_md157", null ],
    [ "Channels", "index.html#autotoc_md158", null ],
    [ "Documentation", "index.html#autotoc_md159", null ],
    [ "CzechMate wire protocol", "md_docs_2PROTOCOL.html", [
      [ "BLE GATT", "md_docs_2PROTOCOL.html#autotoc_md90", null ],
      [ "<span class=\"tt\">CM</span> snapshot notify", "md_docs_2PROTOCOL.html#autotoc_md91", null ],
      [ "<span class=\"tt\">OB</span> OTA write", "md_docs_2PROTOCOL.html#autotoc_md92", null ],
      [ "Command JSON and <span class=\"tt\">cmd_ack</span>", "md_docs_2PROTOCOL.html#autotoc_md93", null ],
      [ "Snapshot JSON", "md_docs_2PROTOCOL.html#autotoc_md94", null ],
      [ "Heartbeat", "md_docs_2PROTOCOL.html#autotoc_md95", null ],
      [ "Network telemetry", "md_docs_2PROTOCOL.html#autotoc_md96", null ],
      [ "BLE vs <span class=\"tt\">/ws</span>", "md_docs_2PROTOCOL.html#autotoc_md97", null ],
      [ "ConnectionOrchestrator and coexistence", "md_docs_2PROTOCOL.html#autotoc_md98", null ],
      [ "OTA rules (summary)", "md_docs_2PROTOCOL.html#autotoc_md99", null ]
    ] ],
    [ "Firmware architecture", "md_docs_2FIRMWARE__ARCHITECTURE.html", [
      [ "Tasks", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md101", null ],
      [ "Queues", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md102", null ],
      [ "Mutexes", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md103", null ],
      [ "Memory", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md104", null ],
      [ "<span class=\"tt\">board_state</span>", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md105", null ],
      [ "Hall sensors", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md106", null ],
      [ "LED guide and wake", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md107", null ],
      [ "Home Assistant MQTT", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md108", null ],
      [ "Boot order", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md109", null ],
      [ "Where to read next", "md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md110", null ]
    ] ],
    [ "Flutter architecture", "md_docs_2FLUTTER__ARCHITECTURE.html", [
      [ "Riverpod graph", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md112", null ],
      [ "<span class=\"tt\">BoardUiState</span>", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md113", null ],
      [ "<span class=\"tt\">ConnectionOrchestrator</span>", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md114", null ],
      [ "Engine", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md115", null ],
      [ "AI coach", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md116", null ],
      [ "<span class=\"tt\">TabletopClockScreen</span>", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md117", null ],
      [ "<span class=\"tt\">ShareStudio</span>", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md118", null ],
      [ "Snapshot decode", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md119", null ],
      [ "Commands", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md120", null ],
      [ "Layout", "md_docs_2FLUTTER__ARCHITECTURE.html#autotoc_md121", null ]
    ] ],
    [ "Code audit — open defects", "md_docs_2CODE__AUDIT__BUGS.html", [
      [ "Rechecked earlier reports", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md123", null ],
      [ "Open counts", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md124", null ],
      [ "CRITICAL", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md126", [
        [ "C-1 — <span class=\"tt\">factory_reset</span> confirm is a substring search", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md127", null ]
      ] ],
      [ "HIGH", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md129", [
        [ "H-1 — 768-byte buffer on the NimBLE host stack", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md130", null ],
        [ "H-2 — <span class=\"tt\">char error_msg[1024]</span> on the 6 KiB <span class=\"tt\">game_task</span> stack", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md131", null ],
        [ "H-3 — <span class=\"tt\">LED_CMD_DISABLE</span> and <span class=\"tt\">LED_CMD_ANIM_CHECKMATE</span> are both 25", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md132", null ],
        [ "H-4 — UART “WDT recovery” starts on any <span class=\"tt\">error_count &gt; 0</span>", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md133", null ],
        [ "H-5 — <span class=\"tt\">s_core_trial</span> is process-global and not reentrant", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md134", null ],
        [ "H-6 — Board orientation flips whenever the white king’s row index is smaller", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md135", null ]
      ] ],
      [ "MEDIUM", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md137", [
        [ "M-1 — Promotion hints never report check", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md138", null ],
        [ "M-2 — <span class=\"tt\">OpeningEco.titleForFen</span> lowercases the FEN", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md139", null ],
        [ "M-3 — End-game think time assigns Black’s gaps to White", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md140", null ],
        [ "M-4 — <span class=\"tt\">effectiveConnectionMode</span> ignores the saved mode", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md141", null ],
        [ "M-5 — <span class=\"tt\">wifiBlockedThirdOctets</span> is hard-wired empty", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md142", null ],
        [ "M-6 — <span class=\"tt\">power_guard_on_boot</span> sets <span class=\"tt\">s_noted</span> before NVS is usable", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md143", null ]
      ] ],
      [ "LOW", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md145", [
        [ "L-1 — Command <span class=\"tt\">Completer</span>s are abandoned on timeout", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md146", null ],
        [ "L-2 — <span class=\"tt\">beginEpoch()</span> resets <span class=\"tt\">_nextId</span> to 1", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md147", null ],
        [ "L-3 — <span class=\"tt\">dispose</span> leaves the BLE ack callback installed", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md148", null ]
      ] ],
      [ "LED index note (not a separate finding)", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md150", null ],
      [ "Not reproduced", "md_docs_2CODE__AUDIT__BUGS.html#autotoc_md151", null ]
    ] ],
    [ "Data Structures", "annotated.html", [
      [ "Data Structures", "annotated.html", "annotated_dup" ],
      [ "Data Structure Index", "classes.html", null ],
      [ "Data Fields", "functions.html", [
        [ "All", "functions.html", "functions_dup" ],
        [ "Variables", "functions_vars.html", "functions_vars" ]
      ] ]
    ] ],
    [ "Files", "files.html", [
      [ "File List", "files.html", "files_dup" ],
      [ "Globals", "globals.html", [
        [ "All", "globals.html", "globals_dup" ],
        [ "Functions", "globals_func.html", "globals_func" ],
        [ "Variables", "globals_vars.html", "globals_vars" ],
        [ "Typedefs", "globals_type.html", null ],
        [ "Enumerations", "globals_enum.html", null ],
        [ "Enumerator", "globals_eval.html", "globals_eval" ],
        [ "Macros", "globals_defs.html", "globals_defs" ]
      ] ]
    ] ]
  ] ]
];

var NAVTREEINDEX =
[
"annotated.html",
"chess__types_8h.html#a4b9c35d83af38787d5601d9c2443a66da279bafa5fec225b86ef70ef4ecdd2970",
"config__manager_8h.html#ae2b5da40b2f1c4930562a5d61ce8b408",
"freertos__chess_8h.html#ae3e3d6a0dd0a4eeee1c0959976e26e4e",
"game__board__transition_8h.html#a949e48b3b57832ddcf89f12aea18b9f8",
"game__events_8c.html#a870d68b469bbe052e61b003d22b66a37",
"game__led__animations_8c.html#a4f47ddefd68242ce100d748cc7493aff",
"game__opening__trainer_8c.html#a0508d47a416ebb2b26b92c908ec946e4",
"game__puzzle_8c.html#a37ac081a45e862482cb8fe3582ebb191",
"game__squares__guard_8h.html#a4cefc77ab59f5441880eedf1784edd9d",
"game__task_8h.html#a5c653c95107d02420f46ba00eda941ae",
"game__timer_8c.html#a95937d38b6f9490371d95bd51ec8460c",
"ha__light__task_8c.html#ad56c453c955333ca1f41d89353226217",
"led__game__events_8c.html#ab4c71111e50daaef922defa39b00947d",
"led__state__manager_8h.html#a05a4f73280afa625afe196d1929a08a3",
"led__task_8c.html#ac888595342bcfbaf64cb95f8c4272045",
"md_docs_2FIRMWARE__ARCHITECTURE.html#autotoc_md102",
"position_8h.html#a3b173a7ac8f96064c5065d8f5c86a85aa80d724864a8f455bc12774f2be299bef",
"streaming__output_8h.html#a19603309bb16a4e39d500f27a16101c1",
"structgame__cmd__move__fields__t.html#aad8d9ff4ee538d586144a34720ce6b95",
"structgame__snapshot__v2__t.html#a143942b0a01c3f3fa3de5ea08faa5658",
"structmove__undo__meta__t.html#a022ee0cdbcb6208334ae1f39380822ab",
"test__task_8c.html#a3bff828ce05f71a35ce5e7b77e2eff8c",
"uart__task_8c.html#a18b6871f5839ec673f8d865a6e90c56b",
"unified__animation__manager_8h.html#a1d14f93d2747753699b61ea7f84c97a6ac05057ec5b13965afd7265b2794b1f1c",
"web__server__internal_8h.html#ab17ad7844a24ac3ce03f648f18a3c976"
];

var SYNCONMSG = 'click to disable panel synchronization';
var SYNCOFFMSG = 'click to enable panel synchronization';
var LISTOFALLMEMBERS = 'List of all members';