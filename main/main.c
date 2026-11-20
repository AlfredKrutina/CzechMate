/**
 * @file main.c
 * @brief ESP32-C6 Chess System: entry point, queues, tasks, boot and NVS
 * cooperation.
 *
 * @author Alfred Krutina
 * @version 1.8.0
 * @date 2025-08-24
 *
 * @details
 * This file will run app_main(), create FreeRTOS queues and mutexes, set
 * WDT and run system tasks (LED, matrix, button, game, UART, web, test).
 * Animation task is disabled (LED animation in led_task). After a short wait, it's running
 * centralized boot animation; followed by initialize_chess_game() which
 * respects restoring saved game from NVS in game_task.
 *
 * @subsection ss_queues Queues
 * - game_command_queue: commands for game_task (UART, matrix, web).
 * - button_event_queue: events from buttons (ISR -> button_task).
 *
 * @subsection ss_priorities Priorities (indicative)
 * led_task (7) > squares_task (6) > button_task (5) > game_task (4) >
 * uart / web (3) > test_task (1) > IDLE (0).
 *
 * @subsection ss_boot_nvs Boot and NVS
 * game_task_start() drive before the end of the boot animation: initializes the board, possibly
 * load a snapshot from NVS or start a new game according to the boot tracker. After fade-out
 * calls main initialize_chess_game(): if the state is already loaded from NVS or already
 * new game was not forced, GAME_CMD_NEW_GAME was not sent (otherwise it would be overwritten
 * restoration). When refreshing without matrix guard, LEDs are added via game_refresh_leds().
 *
 * @warning Queues must exist before xTaskCreate. Check the return values
 * xQueueCreate and xTaskCreate.
 */

// #include "animation_task.h"  // DISABLED — legacy component moved to kos/unused/components/animation_task
#include "button_task.h"
#include "chess_types.h"
#include "sdkconfig.h"
// #include "driver/uart.h" // UNUSED
// #include "driver/uart_vfs.h" // UNUSED
#include "esp_console.h"
#include "esp_log.h"
#include "esp_pm.h"
#include "esp_private/rtc_clk.h"
// #include "esp_random.h" // UNUSED
#include "esp_sleep.h"
#include "esp_system.h"
#include "esp_task_wdt.h"
#include "esp_timer.h"
// #include "esp_vfs_dev.h" // UNUSED
// #include "freertos/FreeRTOS.h" // UNUSED
#include "freertos/queue.h"
#include "freertos/semphr.h"
#include "freertos/task.h"
#include "freertos/timers.h"
#include "freertos_chess.h"
#include "task_wdt.h"
#include "game_task.h"
#include "led_task.h"
#include "power_guard.h"
#include "squares_task.h"
#include "board_api_auth.h"
#include "nvs_flash.h"
#include "ota_guard.h"
#include "stm32_i2c_bl.h"
#if CONFIG_CHESS_ENABLE_TEST_TASK
#include "test_task.h"
#endif
#include "uart_task.h"
// #include <inttypes.h> // UNUSED
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
// #include "matter_task.h" // DISABLED - Matter is not supported in this version
// FW
// #include "config_manager.h" // UNUSED
#include "ble_task.h"
#include "game_led_animations.h"
#include "ha_light_task.h"
#include "web_server_task.h"

// ============================================================================
// RESET REASON DIAGNOSTICS (PRODUCTION STABILITY)
// ============================================================================

static const char *reset_reason_to_str(esp_reset_reason_t reason) {
  switch (reason) {
  case ESP_RST_POWERON:
    return "POWERON";
  case ESP_RST_EXT:
    return "EXT (external reset pin)";
  case ESP_RST_SW:
    return "SW (esp_restart)";
  case ESP_RST_PANIC:
    return "PANIC";
  case ESP_RST_INT_WDT:
    return "INT_WDT";
  case ESP_RST_TASK_WDT:
    return "TASK_WDT";
  case ESP_RST_WDT:
    return "WDT (other watchdog)";
  case ESP_RST_DEEPSLEEP:
    return "DEEPSLEEP";
  case ESP_RST_BROWNOUT:
    return "BROWNOUT";
  case ESP_RST_SDIO:
    return "SDIO";
  default:
    return "UNKNOWN";
  }
}

static const char *TAG = "MAIN";

/**
 * OTA confirm gate: the image is confirmed only while an OTA transport is up,
 * so a confirmed image is always one that can receive the next update.
 */
static bool main_ota_transport_ready(void) {
  return web_server_is_task_running() &&
         (web_server_is_active() || ble_task_host_synced());
}

// ============================================================================
// BOOT CYCLE COUNTER FOR DEEP SLEEP PROTECTION
// ============================================================================

/** @brief NVS namespace for boot counter */
#define BOOT_COUNTER_NAMESPACE "boot_counter"
/** @brief NVS key for boot count */
#define BOOT_COUNTER_KEY "count"
/** @brief NVS key for last boot timestamp */
#define BOOT_COUNTER_TIME_KEY "last_time"
/** @brief Boot count before deep sleep (10) */
#define BOOT_CYCLES_LIMIT 10
/** @brief Time window for counting boots (30 seconds) */
#define BOOT_CYCLES_WINDOW_MS 30000

/**
 * @brief Structure for storing boot counter state
 */
typedef struct {
  uint8_t count;          ///< Boot count
  uint32_t last_boot_ms;  ///< Last boot time in ms
} boot_counter_state_t;

/**
 * @brief Load boot counter state from NVS
 * @param[out] state Pointer to structure to fill with state
 * @return ESP_OK on success
 */
static esp_err_t boot_counter_load(boot_counter_state_t *state) {
  nvs_handle_t nvs_handle;
  esp_err_t ret = nvs_open(BOOT_COUNTER_NAMESPACE, NVS_READONLY, &nvs_handle);
  if (ret != ESP_OK) {
    state->count = 0;
    state->last_boot_ms = 0;
    return ESP_OK; // Return default values
  }

  uint8_t count = 0;
  ret = nvs_get_u8(nvs_handle, BOOT_COUNTER_KEY, &count);
  if (ret != ESP_OK) {
    count = 0;
  }

  uint32_t last_time = 0;
  ret = nvs_get_u32(nvs_handle, BOOT_COUNTER_TIME_KEY, &last_time);
  if (ret != ESP_OK) {
    last_time = 0;
  }

  nvs_close(nvs_handle);

  state->count = count;
  state->last_boot_ms = last_time;
  return ESP_OK;
}

/**
 * @brief Save boot counter state to NVS
 * @param state Pointer to structure with state to save
 * @return ESP_OK on success
 */
static esp_err_t boot_counter_save(const boot_counter_state_t *state) {
  nvs_handle_t nvs_handle;
  esp_err_t ret = nvs_open(BOOT_COUNTER_NAMESPACE, NVS_READWRITE, &nvs_handle);
  if (ret != ESP_OK) {
    return ret;
  }

  ret = nvs_set_u8(nvs_handle, BOOT_COUNTER_KEY, state->count);
  if (ret != ESP_OK) {
    nvs_close(nvs_handle);
    return ret;
  }

  ret = nvs_set_u32(nvs_handle, BOOT_COUNTER_TIME_KEY, state->last_boot_ms);
  if (ret != ESP_OK) {
    nvs_close(nvs_handle);
    return ret;
  }

  ret = nvs_commit(nvs_handle);
  nvs_close(nvs_handle);
  return ret;
}

/**
 * @brief Update boot counter and check whether deep sleep should be entered
 * @return true if deep sleep should be entered (boot limit exceeded)
 */
static bool boot_counter_check_and_update(void) {
  boot_counter_state_t state;
  boot_counter_load(&state);

  uint32_t current_time_ms = esp_timer_get_time() / 1000;

  // Check whether we are within the time window (30s since last boot)
  if (current_time_ms - state.last_boot_ms > BOOT_CYCLES_WINDOW_MS) {
    // Outside window - reset counter
    state.count = 1;
    state.last_boot_ms = current_time_ms;
    boot_counter_save(&state);
    ESP_LOGI(TAG, "Boot counter: reset (outside 30s window), count=1");
    return false;
  }

  // Inside window - increment counter
  state.count++;
  state.last_boot_ms = current_time_ms;
  boot_counter_save(&state);

  ESP_LOGI(TAG, "Boot counter: count=%d/%d (within 30s window)",
           state.count, BOOT_CYCLES_LIMIT);

  // Check limit
  if (state.count >= BOOT_CYCLES_LIMIT) {
    ESP_LOGW(TAG, "Boot counter: LIMIT REACHED (%d boots in 30s)",
             state.count);
    return true;
  }

  return false;
}

/**
 * @brief Reset boot counter (call after successful start)
 */
static void boot_counter_reset(void) {
  boot_counter_state_t state = {0, 0};
  boot_counter_save(&state);
  ESP_LOGI(TAG, "Boot counter: reset after successful boot");
}

// ============================================================================
// FORWARD DECLARATIONS
// ============================================================================

void show_boot_animation_and_board(void);

/** @brief Global UART mutex for clean output */
SemaphoreHandle_t uart_mutex = NULL;

/** @brief Handle pro LED task */
TaskHandle_t led_task_handle = NULL;
/** @brief Handle pro Matrix task */
TaskHandle_t squares_task_handle = NULL;
/** @brief Handle pro Button task */
TaskHandle_t button_task_handle = NULL;
/** @brief Handle pro UART task */
TaskHandle_t uart_task_handle = NULL;
/** @brief Handle pro Game task */
TaskHandle_t game_task_handle = NULL;
/** @brief Legacy orphan tasks (logic in button_task); NULL unless re-enabled */
TaskHandle_t reset_button_task_handle = NULL;
TaskHandle_t promotion_button_task_handle = NULL;
/** @brief Handle pro Test task */
TaskHandle_t test_task_handle = NULL;
// TaskHandle_t matter_task_handle = NULL;  // DISABLED - Matter not needed
/** @brief Handle pro Web Server task */
TaskHandle_t web_server_task_handle = NULL;
/** @brief Handle pro HA Light task */
TaskHandle_t ha_light_task_handle = NULL;

/** @brief Demo mod configuration - is the demo mod enabled */
/** @brief Demo mod configuration - is the demo mod enabled */
static volatile bool demo_mode_enabled = false;
/** @brief Delay between demo moves in milliseconds - dynamically changed */
static uint32_t current_demo_delay_ms = 3000;

// Forward declaration
void demo_report_activity(void);

/** @brief Demo game 1: Scholar's Mate - White wins in 4 moves (fast checkmate)
 */
static const char *DEMO_GAME_WHITE_WIN[] = {
    "e2e4", "e7e5", // 1. e4 e5
    "f1c4", "b8c6", // 2. Bc4 Nc6
    "d1h5", "g8f6", // 3. Qh5 Nf6
    "h5f7"          // 4. Qxf7# - Checkmate! White wins
};

// Demo game definitions removed to save memory:
// - DEMO_GAME_BLACK_WIN (Fool's Mate)
// - DEMO_GAME_DRAW (Italian Game)

/** @brief Demo game 4: Opera Game - Morphy's Masterpiece (Paris 1858, White
 * wins) */
static const char *DEMO_GAME_OPERA[] = {
    "e2e4", "e7e5", // 1. e4 e5
    "g1f3", "d7d6", // 2. Nf3 d6
    "d2d4", "c8g4", // 3. d4 Bg4
    "d4e5", "g4f3", // 4. dxe5 Bxf3
    "d1f3", "d6e5", // 5. Qxf3 dxe5
    "f1c4", "g8f6", // 6. Bc4 Nf6
    "f3b3", "d8e7", // 7. Qb3 Qe7
    "b1c3", "c7c6", // 8. Nc3 c6
    "c1g5", "b7b5", // 9. Bg5 b5
    "c3b5", "c6b5", // 10. Nxb5 cxb5
    "c4b5", "b8d7", // 11. Bxb5+ Nbd7
    "e1c1", "a8d8", // 12. O-O-O Rd8
    "d1d7", "d8d7", // 13. Rxd7 Rxd7
    "h1d1", "e7e6", // 14. Rd1 Qe6
    "b5d7", "f6d7", // 15. Bxd7+ Nxd7
    "b3b8", "d7b8", // 16. Qb8+! Nxb8
    "d1d8"          // 17. Rd8# - Checkmate! Beautiful queen sacrifice
};

/** @brief Array of all demo games */
static const char **DEMO_GAMES[] = {DEMO_GAME_WHITE_WIN, DEMO_GAME_OPERA};

/** @brief Number of moves in each demo game */
static const int DEMO_GAME_LENGTHS[] = {
    sizeof(DEMO_GAME_WHITE_WIN) / sizeof(DEMO_GAME_WHITE_WIN[0]),
    sizeof(DEMO_GAME_OPERA) / sizeof(DEMO_GAME_OPERA[0])};

/** @brief Game type names for logging */
static const char *DEMO_GAME_NAMES[] = {"Scholar's Mate (White Wins)",
                                        "Opera Game (Morphy 1858)"};

/** @brief Total number of demo games */
static const int DEMO_GAMES_COUNT = sizeof(DEMO_GAMES) / sizeof(DEMO_GAMES[0]);

/** @brief Current demo game being played (0-2) */
static int current_demo_game = 0;

/** @brief Current move index within the current game */
static int demo_move_index = 0;

/** @brief Current game's move array (pointer to active game) */
static const char **current_demo_moves = DEMO_GAME_WHITE_WIN;

/** @brief Current game's move count */
static int demo_moves_count =
    sizeof(DEMO_GAME_WHITE_WIN) / sizeof(DEMO_GAME_WHITE_WIN[0]);

// ============================================================================
// SYSTEM INITIALIZATION FUNCTIONS
// ============================================================================

/**
 * @brief Initializes the main system components of the application
 *
 * This function initializes all system components required for operation
 * sach system. Creates mutexes, initializes the FreeRTOS chess component,
 * starts timers and verifies the availability of all queues.
 *
 * @return ESP_OK on success, ESP_FAIL on error
 */
esp_err_t main_system_init(void) {
  ESP_LOGI(TAG, "🔧 Initializing chess system components...");

  // Create UART mutex for clean output
  uart_mutex = xSemaphoreCreateMutex();
  if (uart_mutex == NULL) {
    ESP_LOGE(TAG, "Failed to create UART mutex");
    return ESP_FAIL;
  }
  ESP_LOGI(TAG, "✅ UART mutex created");

  // Initialize FreeRTOS chess component (queues)
  ESP_LOGI(TAG, "🔄 Initializing FreeRTOS chess component...");
  esp_err_t ret = chess_system_init();
  if (ret != ESP_OK) {
    ESP_LOGE(TAG, "Failed to initialize FreeRTOS chess component: %s",
             esp_err_to_name(ret));
    return ret;
  }
  ESP_LOGI(TAG, "✅ FreeRTOS chess component initialized");

  // Start FreeRTOS timers
  ESP_LOGI(TAG, "🔄 Starting FreeRTOS timers...");
  ret = chess_start_timers();
  if (ret != ESP_OK) {
    ESP_LOGE(TAG, "Timer start failed: %s", esp_err_to_name(ret));
    return ret;
  }
  ESP_LOGI(TAG, "✅ FreeRTOS timers started successfully");

  // LED system will be initialized automatically when LED task starts

  // Verify all queues are available
  if (game_command_queue == NULL) {
    ESP_LOGE(TAG, "Game command queue not available");
    return ESP_FAIL;
  }
  // LED command queue removed - using direct LED calls
  ESP_LOGI(TAG, "LED system using direct calls (no queue)");
  if (squares_command_queue == NULL) {
    ESP_LOGE(TAG, "Matrix command queue not available");
    return ESP_FAIL;
  }
  if (button_event_queue == NULL) {
    ESP_LOGE(TAG, "Button event queue not available");
    return ESP_FAIL;
  }

  // Verify UART queues
  if (uart_command_queue == NULL) {
    ESP_LOGE(TAG, "UART command queue not available");
    return ESP_FAIL;
  }
  if (uart_response_queue == NULL) {
    ESP_LOGE(TAG, "UART response queue not available");
    return ESP_FAIL;
  }

  // DISABLED: Verify Matter queues - Matter not needed
  /*
  if (matter_command_queue == NULL || matter_status_queue == NULL) {
      ESP_LOGE(TAG, "Matter queues not available");
      return ESP_FAIL;
  }
  */

  // Verify Web server queues
  if (web_server_command_queue == NULL || web_server_status_queue == NULL) {
    ESP_LOGE(TAG, "Web server queues not available");
    return ESP_FAIL;
  }

#if CONFIG_CHESS_ENABLE_TEST_TASK
  if (test_command_queue == NULL) {
    ESP_LOGE(TAG, "Test command queue not available");
    return ESP_FAIL;
  }
#endif

  ESP_LOGI(TAG, "✅ All system queues verified");

  // Initialize endgame animation system
  ESP_LOGI(TAG, "🔄 Initializing endgame animation system...");
  ret = init_endgame_animation_system();
  if (ret != ESP_OK) {
    ESP_LOGE(TAG, "Failed to initialize endgame animation system: %s",
             esp_err_to_name(ret));
    return ret;
  }
  ESP_LOGI(TAG, "✅ Endgame animation system initialized");

  ble_task_init();

  return ESP_OK;
}

// ============================================================================
// STARTUP SEQUENCE FUNCTIONS
// ============================================================================

/**
 * @brief Complete game start after boot animation: optional GAME_CMD_NEW_GAME, LED,
 * button.
 *
 * @details
 * Call after show_boot_animation_and_board() (flag led_is_booting() is already
 *false). game_task_start() drive set the board and possibly loaded the NVS snapshot
 * or game_start_new_game() according to the boot tracker.
 *
 * - @c nvs_restored: don't send GAME_CMD_NEW_GAME; the status will come from the NVS. Mon
 * fade-out call game_refresh_leds() only when matrix guard is not active
 * (LED protection when the nut does not match the stored position).
 * - @c boot_already_new: boot tracker has already started a new game in game_task;
 * don't send duplicate GAME_CMD_NEW_GAME.
 * - Otherwise send GAME_CMD_NEW_GAME for a full reset as a drive (rear plates
 * snapshot).
 *
 * Always call led_update_button_availability_from_game().
 *
 * @note game_active after NVS recovery sets game_load_snapshot_from_nvs();
 * drive was doing it with the NEW_GAME command from this function.
 *
 * @see game_was_snapshot_loaded_on_boot()
 * @see game_was_boot_new_game_triggered()
 * @see game_is_squares_guard_active()
 * @see game_refresh_leds()
 */
void initialize_chess_game(void) {
  const bool nvs_restored = game_was_snapshot_loaded_on_boot();
  const bool boot_already_new = game_was_boot_new_game_triggered();

  if (nvs_restored) {
    ESP_LOGI(TAG, "[staging] Chess init: snapshot from NVS kept — skip "
                  "GAME_CMD_NEW_GAME");
  } else if (boot_already_new) {
    ESP_LOGI(TAG, "[staging] Chess init: boot rule already ran new game — skip "
                  "duplicate GAME_CMD_NEW_GAME");
  } else {
    ESP_LOGI(TAG, "🎯 Starting new chess game...");

    {
      game_cmd_t cmd = {0};
      cmd.kind = GCMD_NEW_GAME;

      if (!game_submit(&cmd)) {
        ESP_LOGE(TAG, "❌ Failed to send new game");
      } else {
        ESP_LOGI(TAG, "✅ New game command sent");
      }
    }
  }

  extern void led_update_button_availability_from_game(void);
  led_update_button_availability_from_game();

  /* After fade-out, the board is empty; drive NEW_GAME launched highlight v
   * game_task. */
  if (nvs_restored && !game_is_squares_guard_active()) {
    game_refresh_leds();
  }

  ESP_LOGI(TAG, "🎯 Game ready! White to move.");
  ESP_LOGI(TAG, "💡 Type 'HELP' for available commands");
  ESP_LOGI(TAG, "💡 Type 'DEMO ON' to enable automatic play");
}

/**
 * @brief Prepina demo mod on/off
 *
 * This function allows you to turn on or off the demo mod, which automatically
 * plays predefined moves. User can enable demo mod by command
 * "DEMO ON" and turn it off with the "DEMO OFF" command.
 *
 * @param enabled true to enable, false to disable
 *
 * @details
 * Demo mod allows automatic playing of predefined moves.
 * When enabled, the system automatically plays moves from the DEMO_MOVES field.
 * When disabled, the user can play manually.
 */
void toggle_demo_mode(bool enabled) {
  demo_mode_enabled = enabled;

  if (enabled) {
    ESP_LOGI(TAG, "🤖 SCREENSAVER MODE ENABLED");
    ESP_LOGI(TAG, "Automatic play will start with variable speed (0.7s - 4s)");
    ESP_LOGI(TAG, "Touch the board to interrupt!");

    // Clear game error recovery so demo moves are accepted (e.g. after "return
    // piece to e7")
    game_reset_error_recovery_state();

    // Reset demo state
    demo_move_index = 0;
    current_demo_game = 0; // Start from first game
    current_demo_moves = DEMO_GAMES[current_demo_game];
    demo_moves_count = DEMO_GAME_LENGTHS[current_demo_game];

    ESP_LOGI(TAG, "🔍 DEMO INIT DEBUG: Game=%d, MovesCount=%d, FirstMove=%s",
             current_demo_game, demo_moves_count,
             current_demo_moves ? current_demo_moves[0] : "NULL");

    // Ensure logs are flushed
    vTaskDelay(pdMS_TO_TICKS(10));

  } else {
    ESP_LOGI(TAG, "🤖 SCREENSAVER MODE DISABLED");
    ESP_LOGI(TAG, " returned to manual control");
  }
}

/**
 * @brief Report activity on the board (interrupt demo mode)
 * Called from squares_task when any change is detected
 */
void demo_report_activity(void) {
  if (demo_mode_enabled) {
    demo_mode_enabled = false;
    ESP_LOGW(TAG, "✋ DEMO INTERRUPTED by user activity!");
    // Optional: Send feedback to Web/UART if needed
  }
}

/**
 * @brief Get demo mode status
 * @return true if enabled, false otherwise
 */
bool is_demo_mode_enabled(void) { return demo_mode_enabled; }

/**
 * @brief Set demo mode speed
 * @param speed_ms Delay between moves in milliseconds
 */
void set_demo_speed_ms(uint32_t speed_ms) {
  if (speed_ms < 500)
    speed_ms = 500;
  if (speed_ms > 10000)
    speed_ms = 10000;
  current_demo_delay_ms = speed_ms;
  ESP_LOGI(TAG, "⏱️ Demo speed set to %lu ms", current_demo_delay_ms);
}

/**
 * @brief Performs one demo move
 *
 * This function will perform one move from a predefined demo move sequence.
 * Moves are stored in the DEMO_MOVES field and are played sequentially.
 * After all moves are completed, the sequence is reset.
 *
 * @details
 * The function takes the current move from the DEMO_MOVES field and sends it to the game task.
 * Moves are in "e2e4" format (from position e2 to position e4).
 * After all moves are completed, the index is reset to 0.
 */
void execute_demo_move(void) {
  // Reset watchdog at function entry.
  // This function can block for 10+ seconds (castling), causing main task
  // timeout
  chess_task_wdt_reset_safe(TAG);

  if (!demo_mode_enabled || demo_move_index >= demo_moves_count) {
    return;
  }

  const char *move = current_demo_moves[demo_move_index];

  // DEBUG LOG - Critical to verify function entry
  ESP_LOGI(TAG, "🤖 EXECUTE DEMO MOVE: Game='%s', Ind=%d/%d, Move=%s",
           DEMO_GAME_NAMES[current_demo_game], demo_move_index + 1,
           demo_moves_count, move);

  // Use PICKUP/DROP commands for realistic demo (like up/dn)
  if (strlen(move) == 4 && game_command_queue != NULL) {
    game_cmd_t cmd = {0};

    cmd.kind = GCMD_BOARD_LIFT;
    cmd.is_demo = 1;
    strncpy(cmd.u.lift.square, move, 2);

    ESP_LOGI(TAG, "  ⬆️  Lifting piece from %c%c...", move[0], move[1]);
    cmd.response_queue = uart_response_queue;

    if (!game_submit(&cmd)) {
      ESP_LOGE(TAG, "❌ Failed to send pickup");
      return;
    }

    // Longer delay for Pickup animation
    vTaskDelay(pdMS_TO_TICKS(1500)); // 1.5 seconds
    chess_task_wdt_reset_safe(TAG);      // Reset after delay.

    // Step 2: DROP command (place piece on destination square)
    cmd.kind = GCMD_BOARD_DROP;
    cmd.is_demo = 1;
    cmd.u.drop.has_from = 1;
    strncpy(cmd.u.drop.from, move, 2);
    strncpy(cmd.u.drop.to, move + 2, 2);

    ESP_LOGI(TAG, "  ⬇️  Placing piece on %c%c...", move[2], move[3]);
    cmd.response_queue = uart_response_queue;

    if (!game_submit(&cmd)) {
      ESP_LOGE(TAG, "❌ Failed to send drop");
      return;
    }

    //  Wait for DROP animation
    vTaskDelay(pdMS_TO_TICKS(800)); // 0.8 seconds
    chess_task_wdt_reset_safe(TAG);     // Reset after delay.

    // Step 3: CASTLING Handling
    // If move is castling, we must also move the rook!
    char rook_from[3] = {0};
    char rook_to[3] = {0};
    bool is_castling = false;

    if (strcmp(move, "e1g1") == 0) { // White King-side
      strcpy(rook_from, "h1");
      strcpy(rook_to, "f1");
      is_castling = true;
    } else if (strcmp(move, "e1c1") == 0) { // White Queen-side
      strcpy(rook_from, "a1");
      strcpy(rook_to, "d1");
      is_castling = true;
    } else if (strcmp(move, "e8g8") == 0) { // Black King-side
      strcpy(rook_from, "h8");
      strcpy(rook_to, "f8");
      is_castling = true;
    } else if (strcmp(move, "e8c8") == 0) { // Black Queen-side
      strcpy(rook_from, "a8");
      strcpy(rook_to, "d8");
      is_castling = true;
    }

    if (is_castling) {
      ESP_LOGI(TAG, "  ♜ Castling detected! Moving rook %s -> %s", rook_from,
               rook_to);
      vTaskDelay(pdMS_TO_TICKS(500)); // Pause before moving rook
      chess_task_wdt_reset_safe(TAG);     // Reset during castling.

      // Rook Pickup
      memset(&cmd, 0, sizeof(cmd));
      cmd.kind = GCMD_BOARD_LIFT;
      cmd.is_demo = 1;
      strncpy(cmd.u.lift.square, rook_from, 2);
      cmd.response_queue = uart_response_queue;
      game_submit(&cmd);
      vTaskDelay(pdMS_TO_TICKS(1000));
      chess_task_wdt_reset_safe(TAG); // Reset after rook pickup delay.

      // Rook Drop
      memset(&cmd, 0, sizeof(cmd));
      cmd.kind = GCMD_BOARD_DROP;
      cmd.is_demo = 1;
      strncpy(cmd.u.drop.to, rook_to, sizeof(cmd.u.drop.to) - 1);
      cmd.response_queue = uart_response_queue;
      game_submit(&cmd);
      vTaskDelay(pdMS_TO_TICKS(800));
      chess_task_wdt_reset_safe(TAG); // Reset after rook drop delay.
    }
  }

  demo_move_index++;

  // Check if all moves were played (endgame reached).
  if (demo_move_index >= demo_moves_count) {
    ESP_LOGI(TAG, "🏁 Demo game '%s' complete! Endgame animations playing...",
             DEMO_GAME_NAMES[current_demo_game]);
    ESP_LOGI(TAG, "⏱️  Waiting 5 seconds for endgame animation to complete...");

    // Wait 5 seconds for endgame animation to play
    // Split into shorter delays with watchdog resets.
    for (int i = 0; i < 5; i++) {
      vTaskDelay(pdMS_TO_TICKS(1000));
      chess_task_wdt_reset_safe(TAG);
    }

    // Rotate to the next demo game.
    current_demo_game = (current_demo_game + 1) % DEMO_GAMES_COUNT;
    current_demo_moves = DEMO_GAMES[current_demo_game];
    demo_moves_count = DEMO_GAME_LENGTHS[current_demo_game];
    demo_move_index = 0;

    ESP_LOGI(TAG, "🔄 Starting new demo game: %s (%d moves)",
             DEMO_GAME_NAMES[current_demo_game], demo_moves_count);

    // Send reset command to start fresh game
    {
      game_cmd_t cmd = {0};
      cmd.kind = GCMD_NEW_GAME;
      cmd.response_queue = uart_response_queue;
      game_submit(&cmd);

      // Wait for the game reset to complete before starting the first move.
      ESP_LOGI(TAG, "⏱️  Waiting 1 second for game reset to complete...");
      vTaskDelay(pdMS_TO_TICKS(1000));
      chess_task_wdt_reset_safe(TAG); // Reset after game reset delay.
    }
  }
}

// ============================================================================
// SYSTEM INITIALIZATION FUNCTIONS
// ============================================================================

/**
 * @brief NVS initialization (for configuration), console and UART / USB Serial JTAG.
 *
 * @details
 * NVS flash to save configuration; esp_console for commands; without external
 * UART.
 */
static void init_console(void) {
  ESP_LOGI(TAG, "Initializing console...");

  // Initialize NVS
  esp_err_t ret = nvs_flash_init();
  if (ret == ESP_ERR_NVS_NO_FREE_PAGES ||
      ret == ESP_ERR_NVS_NEW_VERSION_FOUND) {
    ESP_ERROR_CHECK(nvs_flash_erase());
    ret = nvs_flash_init();
  }
  ESP_ERROR_CHECK(ret);
  power_guard_on_boot(esp_reset_reason());

  esp_err_t tok_ret = board_api_auth_init();
  if (tok_ret != ESP_OK) {
    ESP_LOGW(TAG, "board_api_auth_init: %s", esp_err_to_name(tok_ret));
  }

  // Initialize console (USB Serial JTAG only - no UART needed)
  ESP_LOGI(TAG,
           "Using USB Serial JTAG console - no UART initialization needed");

  // Initialize console
  esp_console_config_t console_config = {
      .max_cmdline_args = 8,
      .max_cmdline_length = 256,
  };
  ESP_ERROR_CHECK(esp_console_init(&console_config));

  // Register help command
  esp_console_register_help_command();

  ESP_LOGI(TAG, "Console initialized successfully");
}

/**
 * @brief Create all system tasks
 *
 * This function will create all FreeRTOS tasks necessary for the system to run.
 * Each task has its own priority and stack size. After creating the bag
 * the boot animation will be displayed and sach's game will be initialized.
 *
 * @return ESP_OK on success, error code on failure
 *
 * @details
 * Functions create main tasks:
 * - LED task: control of the LED strip
 * - Matrix task: scan 8x8 matrix
 * - Button task: control of buttons
 * - UART task: communication via UART
 * - Game task: the logic of Sacha's game
 * - Test task: system testing (optional menuconfig)
 * - Web server task: WiFi + HTTP API for the app (browser page is not served)
 * (Animation task disabled — see DISABLED block in create_system_tasks.)
 *
 * After the task is created, STM32 auto-flash waits synchronously for the flash to complete
 * in squares_task (before WiFi/web), then boot animation and game initialization.
 */
esp_err_t create_system_tasks(void) {
  ESP_LOGI(TAG, "Creating system tasks...");

  // Create LED task
  BaseType_t result = xTaskCreate((TaskFunction_t)led_task_start, "led_task",
                                  LED_TASK_STACK_SIZE, NULL, LED_TASK_PRIORITY,
                                  &led_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create LED task");
    return ESP_FAIL;
  }

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ LED task created successfully (%dKB stack) - will self-register "
           "with TWDT",
           LED_TASK_STACK_SIZE / 1024);

#if CONFIG_CHESS_STM32_I2C_BL_ENABLE && CONFIG_CHESS_STM32_BL_AUTO_FLASH_ON_BOOT
  /* Semaphore before squares_task — main waits right after squares_task (see below),
   * not after WiFi, otherwise web_server_task floods the serial log and shared I2C
   * needlessly contends with the bootloader. */
  stm32_i2c_bl_boot_flash_sync_prepare();
#endif

  // Create Matrix task
  result = xTaskCreate((TaskFunction_t)squares_task_start, "squares_task",
                       SQUARES_TASK_STACK_SIZE, NULL, SQUARES_TASK_PRIORITY,
                       &squares_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create squares_task");
    return ESP_FAIL;
  }

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ squares_task created successfully (%dKB stack) - will "
           "self-register with TWDT",
           SQUARES_TASK_STACK_SIZE / 1024);

#if CONFIG_CHESS_STM32_I2C_BL_ENABLE && CONFIG_CHESS_STM32_BL_AUTO_FLASH_ON_BOOT
  ESP_LOGI(TAG,
           "[staging] Waiting for STM32 auto-flash to finish (right after "
           "squares_task, before other tasks / WiFi)...");
  stm32_i2c_bl_boot_flash_sync_wait(pdMS_TO_TICKS(120000));
  ESP_LOGI(TAG,
           "[staging] STM32 auto-flash attempt finished (sync with squares_task) — "
           "success/error see STM32_AUTO / STM32_I2C_BL above; continuing tasks "
           "and boot animation");
#endif

  // Create Button task
  result = xTaskCreate((TaskFunction_t)button_task_start, "button_task",
                       BUTTON_TASK_STACK_SIZE, NULL, BUTTON_TASK_PRIORITY,
                       &button_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create Button task");
    return ESP_FAIL;
  }

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ Button task created successfully (%dKB stack) - will "
           "self-register with TWDT",
           BUTTON_TASK_STACK_SIZE / 1024);

  // Create UART task (but suspend it until after boot animation)
  result = xTaskCreate((TaskFunction_t)uart_task_start, "uart_task",
                       UART_TASK_STACK_SIZE, NULL, UART_TASK_PRIORITY,
                       &uart_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create UART task");
    return ESP_FAIL;
  }

  /* UART priority is above main, so the task has usually already subscribed
   * to the task watchdog. It stays suspended for the whole logo (~10 s).
   * A suspended subscriber cannot pet, and the watchdog then resets the
   * chip mid progress-bar. Drop it here; resume puts it back. */
  uart_task_wdt_set_subscribed(false);
  (void)esp_task_wdt_delete(uart_task_handle);
  vTaskSuspend(uart_task_handle);

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ UART task created successfully (%dKB stack) - suspended until "
           "after boot animation, will self-register with TWDT",
           UART_TASK_STACK_SIZE / 1024);

  // Create Game task
  result = xTaskCreate((TaskFunction_t)game_task_start, "game_task",
                       GAME_TASK_STACK_SIZE, NULL, GAME_TASK_PRIORITY,
                       &game_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create Game task");
    return ESP_FAIL;
  }

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ Game task created successfully (%dKB stack) - will self-register "
           "with TWDT",
           GAME_TASK_STACK_SIZE / 1024);

  ESP_LOGI(TAG,
           "⏭️ Animation task disabled (legacy component in kos/unused; LED "
           "animace: led_task / unified_animation_manager)");

#if CONFIG_CHESS_ENABLE_TEST_TASK
  result = xTaskCreate((TaskFunction_t)test_task_start, "test_task",
                       TEST_TASK_STACK_SIZE, NULL, TEST_TASK_PRIORITY,
                       &test_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create Test task");
    return ESP_FAIL;
  }

  ESP_LOGI(TAG,
           "✓ Test task created successfully (%dKB stack) - will self-register "
           "with TWDT",
           TEST_TASK_STACK_SIZE / 1024);
#else
  ESP_LOGI(
      TAG,
      "⏭️ Test task disabled (menuconfig: CzechMate → Enable automated test "
      "task)");
#endif

  // DISABLED: Create Matter task - Matter not needed
  /*
  result = xTaskCreate(
      (TaskFunction_t)matter_task_start, "matter_task", MATTER_TASK_STACK_SIZE,
  NULL, MATTER_TASK_PRIORITY, &matter_task_handle
  );

  if (result != pdPASS) {
      ESP_LOGE(TAG, "Failed to create Matter task");
      return ESP_FAIL;
  }

  ret = esp_task_wdt_add(matter_task_handle);
  if (ret != ESP_OK && ret != ESP_ERR_INVALID_ARG) {
      ESP_LOGW(TAG, "Warning: Matter task WDT registration failed: %s",
  esp_err_to_name(ret));
  }
  ESP_LOGI(TAG, "✓ Matter task created successfully (%dKB stack) and registered
  with TWDT", MATTER_TASK_STACK_SIZE / 1024);
  */

  // Create Web Server task
#if CONFIG_CHESS_ENABLE_WEB_SERVER
  ESP_LOGI(TAG, "Creating Web Server task (HTTP + BLE bridge)...");
#else
  ESP_LOGI(TAG, "Creating remote bridge task (HTTP disabled, BLE only)...");
#endif
  result = xTaskCreate((TaskFunction_t)web_server_task_start, "web_server_task",
                       WEB_SERVER_TASK_STACK_SIZE, NULL,
                       WEB_SERVER_TASK_PRIORITY, &web_server_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create Web Server task");
    return ESP_FAIL;
  }

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ Web Server task created successfully (%dKB stack) - will "
           "self-register with TWDT",
           WEB_SERVER_TASK_STACK_SIZE / 1024);

  // Create HA Light task (starts after WiFi STA is connected)
  result = xTaskCreate((TaskFunction_t)ha_light_task_start, "ha_light_task",
                       HA_LIGHT_TASK_STACK_SIZE, NULL, HA_LIGHT_TASK_PRIORITY,
                       &ha_light_task_handle);

  if (result != pdPASS) {
    ESP_LOGE(TAG, "Failed to create HA Light task");
    return ESP_FAIL;
  }

  // Task will register itself with TWDT internally
  ESP_LOGI(TAG,
           "✓ HA Light task created successfully (%dKB stack) - will "
           "self-register with TWDT",
           HA_LIGHT_TASK_STACK_SIZE / 1024);

  ESP_LOGI(TAG, "All system tasks created successfully");

  (void)chess_task_wdt_reset_safe(TAG);

  /* LED bloom and fade. Serial logo used to block this path on USB. */
  show_boot_animation_and_board();

  // Sladeni s NVS: initialize_chess_game() nemusi poslat GAME_CMD_NEW_GAME.
  initialize_chess_game();

  // UART stayed suspended so the logo is not mixed with the prompt.
  esp_err_t uart_wdt = esp_task_wdt_add(uart_task_handle);
  uart_task_wdt_set_subscribed(uart_wdt == ESP_OK ||
                               uart_wdt == ESP_ERR_INVALID_ARG);
  vTaskResume(uart_task_handle);
  ESP_LOGI(TAG, "✅ UART task resumed after boot animation");

  // led_is_booting() cisti az po fade_out (viz led_boot_animation_fade_out v
  // led_task).

  return ESP_OK;
}

// ============================================================================
// CENTRALIZED BOOT ANIMATION AND BOARD DISPLAY
// ============================================================================

/**
 * @brief Centralized boot animation: LED bloom, fade-out.
 *
 * @details
 * Call after creating a task. Step led_boot_animation_step() until the bloom
 * covers the board, then led_boot_animation_fade_out() clears it and
 * led_booting_active. This is followed by initialize_chess_game().
 *
 * @note game_task during led_is_booting() does not process moves (see
 * game_task_start).
 */
void show_boot_animation_and_board(void) {
  (void)chess_task_wdt_reset_safe(TAG);
  ESP_LOGI(TAG, "🎬 Starting centralized boot animation...");

  bool boot_led_done = false;
  while (!boot_led_done) {
    boot_led_done = led_boot_animation_step(0);
    (void)chess_task_wdt_reset_safe(TAG);
    if (!boot_led_done) {
      vTaskDelay(pdMS_TO_TICKS(25));
    }
  }
  led_boot_animation_fade_out();

  printf("\n\033[1;32m✓ Chess Engine Ready!\033[0m\n\n"); // Success message

  // Chess board will be displayed by game task after initialization
  ESP_LOGI(TAG, "🎯 Chess board will be displayed by game task...");

  // Show game guide after board
  printf("\n");
  printf("═══════════════════════════════════════════════════════════════\n");
  printf("UART service console. Type HELP for details.\n");
  printf("  HELP   STATUS   RESET   CLEAR\n");
  printf("  LEDTEST   ANIM   DEMO\n");
  printf("  HALL   STOP   MAG   STM32   LOG\n");
  printf("═══════════════════════════════════════════════════════════════\n");

  ESP_LOGI(TAG, "✅ Boot animation and board display completed");
}

// ============================================================================
// USB CONSOLE CLOCK
// ============================================================================

/* ESP32-C6 USB-Serial/JTAG PHY uses the 48 MHz BBPLL output. The IDF
 * connection monitor drops its PLL consumer after three missed SOF samples.
 * At CONFIG_FREERTOS_HZ=1000 those misses are not required to be consecutive
 * (the grace counter is never refilled), so after a short busy stretch DFS
 * scales to 40 MHz XTAL, turns the PLL off, and the COM port stays dead.
 * Tasks that then write the console stall. An extra consumer keeps the PHY
 * clock up for the whole run. Manual esp_light_sleep_start() is unaffected. */
static void usb_console_keep_clock(void) {
  rtc_clk_bbpll_add_consumer();

#if CONFIG_PM_ENABLE
  esp_pm_config_t pm = {
      .max_freq_mhz = CONFIG_ESP_DEFAULT_CPU_FREQ_MHZ,
      .min_freq_mhz = 80, /* 80 MHz is still PLL; XTAL 40 MHz is what gates it */
      .light_sleep_enable = false,
  };
  esp_err_t err = esp_pm_configure(&pm);
  if (err != ESP_OK) {
    ESP_LOGW(TAG, "USB keep-awake PM config failed: %s", esp_err_to_name(err));
  }

  static esp_pm_lock_handle_t usb_lock;
  err = esp_pm_lock_create(ESP_PM_NO_LIGHT_SLEEP, 0, "usb_alive", &usb_lock);
  if (err == ESP_OK) {
    err = esp_pm_lock_acquire(usb_lock);
  }
  if (err != ESP_OK) {
    ESP_LOGW(TAG, "USB no-light-sleep lock failed: %s", esp_err_to_name(err));
  } else {
    ESP_LOGI(TAG, "USB console clock held (PLL consumer, min 80 MHz)");
  }
#else
  ESP_LOGW(TAG, "PM disabled; USB PLL consumer is the only keep-alive");
#endif
}

// ============================================================================
// MAIN APPLICATION FUNCTION
// ============================================================================

/**
 * @brief The main functions of the application
 *
 * This function is the main entry point of the application. Initializes the system,
 * create tasks and start the main application loop. Contains error handling
 * a safe mode for errors.
 *
 * @details
 * The function is the steering wheel as the first one after starting the ESP32. Initializes Task Watchdog
 * Timer, create all system tasks and start the main application loop.
 * Includes error handling and safe mode for initialization errors.
 *
 * Main loop:
 * - Resets the watchdog timer
 * - Logs system status every 60 seconds
 * - Handles demo mods if enabled
 * - Waits 1 second between iterations
 */
void app_main(void) {
  usb_console_keep_clock();

  ESP_LOGI(TAG, "🎯 ESP32-C6 Chess System v1.8.0 starting...");
  ESP_LOGI(TAG, "📅 Build Timestamp: %s %s", __DATE__, __TIME__);
  esp_reset_reason_t rr = esp_reset_reason();
  ESP_LOGI(TAG, "🔁 Reset reason: %d (%s)", (int)rr, reset_reason_to_str(rr));
  ESP_LOGI(TAG,
           "===============================================================");

  /* Before anything that can fail: arms the OTA confirm deadline and counts crash resets. */
  ota_guard_boot_early();

  // Check boot counter - if limit exceeded, enter deep sleep
  if (boot_counter_check_and_update()) {
    ESP_LOGW(TAG, "⚠️ Too many reboots detected! Entering deep sleep for 10 seconds...");
    ESP_LOGW(TAG, "   (This protects against boot loops)");
    // Deep sleep for 10 seconds
    esp_sleep_enable_timer_wakeup(10 * 1000000); // 10 seconds in microseconds
    esp_deep_sleep_start();
    // This code never runs - we wake from deep sleep as a new boot
  }

  // Raise WDT timeout for initialization
  esp_task_wdt_config_t twdt_config = {
      .timeout_ms = 30000, // boot: STM flash + logo must finish inside this
      .idle_core_mask = 0,
      .trigger_panic = true};
  // Use reconfigure instead of init to avoid "TWDT already
  // initialized" error
  esp_err_t ret = esp_task_wdt_reconfigure(&twdt_config);
  if (ret == ESP_ERR_INVALID_STATE) {
    ESP_LOGW(TAG, "TWDT already initialized, skipping reconfiguration");
  } else if (ret != ESP_OK) {
    ESP_LOGE(TAG, "Failed to configure TWDT: %s", esp_err_to_name(ret));
  } else {
    ESP_LOGI(TAG, "TWDT configured with %lu ms timeout",
             (unsigned long)twdt_config.timeout_ms);
  }

  // Add main task to Task Watchdog Timer BEFORE any initialization
  ret = esp_task_wdt_add(NULL);
  if (ret != ESP_OK && ret != ESP_ERR_INVALID_ARG) {
    ESP_LOGE(TAG, "Failed to add main task to TWDT: %s", esp_err_to_name(ret));
    return;
  } else {
    ESP_LOGI(TAG, "✅ Main task registered with Task Watchdog Timer");
  }

  // Initialize console and UART FIRST - before any system initialization
  // This ensures that safe mode can output error messages
  ESP_LOGI(TAG, "🔄 Initializing console and UART...");
  init_console();
  ESP_LOGI(TAG, "✅ Console and UART initialized successfully");

  // System initialization with error recovery
  ret = main_system_init();
  if (ret != ESP_OK) {
    ESP_LOGE(TAG, "❌ System init failed: %s", esp_err_to_name(ret));
    /* Unconfirmed OTA image → rollback; crash loop with a valid other slot → fallback. */
    ota_guard_on_init_failure("main_system_init");
    ESP_LOGE(TAG, "🔄 Entering safe mode - basic UART only");

    // Safe mode - UART only for debugging
    while (1) {
      ESP_LOGI(TAG, "💔 Safe mode: Init failed, system halted");
      // Note: No watchdog reset in safe mode - task not registered
      vTaskDelay(pdMS_TO_TICKS(5000));
    }
  }

  // Task Watchdog Timer is automatically initialized by ESP-IDF
  // (CONFIG_ESP_TASK_WDT_INIT=y in sdkconfig)
  ESP_LOGI(TAG, "Task Watchdog Timer initialized automatically by ESP-IDF");

  /* NVS is up: resolve the outcome of the last OTA attempt (journal + otadata). */
  ota_guard_init();

  // Create system tasks
  ret = create_system_tasks();
  if (ret != ESP_OK) {
    ESP_LOGE(TAG, "❌ Task creation failed: %s", esp_err_to_name(ret));
    ota_guard_on_init_failure("create_system_tasks");
    ESP_LOGE(TAG, "🔄 Entering safe mode - basic UART only");

    // Safe mode - UART only for debugging
    while (1) {
      ESP_LOGI(TAG, "💔 Safe mode: Task creation failed, system halted");
      // Note: No watchdog reset in safe mode - task not registered
      vTaskDelay(pdMS_TO_TICKS(5000));
    }
  }

  // Reset watchdog AFTER task creation
  chess_task_wdt_reset_safe(TAG);

  // Restore normal WDT timeout after init - optimized for web server
  twdt_config.timeout_ms = 20000;         // steady state, still catches a real stall
  esp_task_wdt_reconfigure(&twdt_config); // Use reconfigure instead of init

  // Main task is already registered with TWDT at the beginning of app_main()
  ESP_LOGI(TAG, "✓ Main task already registered with Task Watchdog Timer");

  // Wait for tasks to initialize (startup banner now handled by UART task)
  vTaskDelay(pdMS_TO_TICKS(200));

  // Main application loop
  // uint32_t loop_count = 0; // Unused variable removed
  uint32_t last_status_time = 0;
  uint32_t last_demo_move_time =
      0; // Track time in ms instead of seconds for finer granularity

  ESP_LOGI(TAG, "🎯 Main application loop started");

  // Reset boot counter - system started successfully
  boot_counter_reset();

  bool ota_confirmed = false;

  for (;;) {
    // CRITICAL: Reset watchdog for main task in every iteration
    chess_task_wdt_reset_safe(TAG);

    if (!ota_confirmed) {
      ota_confirmed = ota_guard_confirm_if_healthy(main_ota_transport_ready());
    }

    // Get current time in ms
    uint32_t current_time_ms = esp_timer_get_time() / 1000;
    uint32_t current_time_sec = current_time_ms / 1000;

    // Periodic system status logging (respects quiet_mode and verbose_mode)
    if (current_time_sec - last_status_time >= 60) { // Every 60 seconds
      ESP_LOGI(
          TAG, "🔄 System Status: Uptime=%lu s, FreeHeap=%zu bytes, Tasks=%d",
          current_time_sec, esp_get_free_heap_size(), uxTaskGetNumberOfTasks());

      // LOGS REMOVED FOR BREVITY
      last_status_time = current_time_sec;
    }

    // Demo mode processing
    if (demo_mode_enabled) {
      if (current_time_ms - last_demo_move_time >= current_demo_delay_ms) {
        ESP_LOGI(
            TAG,
            "⏱️ DEMO TICK: Time=%lu, Last=%lu, Delay=%lu -> EXECUTING PROBE",
            current_time_ms, last_demo_move_time, current_demo_delay_ms);

        execute_demo_move();

        // Update time AFTER execution to ensure delay is counted from end
        // of move Otherwise long execution time (>delay) causes immediate
        // re-trigger
        last_demo_move_time = esp_timer_get_time() / 1000;

        // ⏳ Delay is now controlled by user configuration via
        // set_demo_speed_ms current_demo_delay_ms is NOT modified here,
        // preserving user setting
      }
    }

    // Short delay to allow frequent checks (interruption, etc.) but not starve
    // WDT
    vTaskDelay(pdMS_TO_TICKS(100));
  }
}