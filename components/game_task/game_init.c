/**
 * @file game_init.c
 * @brief Game reset, new game, board setup tutorial, and state revision.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Game reset, new game, board setup tutorial, and state revision.
 */

#include "game_physical_undo.h"
#include "game_task.h"
#include "game_led_direct.h"
#include "game_events.h"
#include "game_board_core.h"
#include "game_board_machine.h"
#include "game_snapshot.h"
#include "game_squares_guard.h"
#include "game_mode.h"
#include "game_board_core.h"
#include "game_board_transition.h"
#include "game_snapshot.h"
#include "game_squares_guard.h"
#include "game_hall_match.h"
#include "game_hall_hand.h"
#include "game_hall_restore_guide.h"
#include "game_policy.h"
#include "game_required_step.h"
#include "game_gesture.h"

#include "../ha_light_task/include/ha_light_task.h"
#include "../squares_task/include/squares_task.h"
#include "../led_task/include/led_task.h"
#include "../unified_animation_manager/include/unified_animation_manager.h"
#include "../game_hooks/include/game_state_notify.h"
#include "game_led_animations.h"
#include "led_mapping.h"
#include "freertos_chess.h"

#include "esp_log.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "freertos/task.h"

#include <string.h>

static const char *TAG = "GAME_INIT";
/* Web baseline: empty logic, matrix guard suppressed. */
static bool s_board_setup_tutorial_active = false;

bool *game_state_board_setup_tutorial_active(void) { return &s_board_setup_tutorial_active; }
#define board_setup_tutorial_active (*game_state_board_setup_tutorial_active())


#ifndef NDEBUG
#define STAGING_LOGI(tag, fmt, ...) ESP_LOGI(tag, "[STAGING] " fmt, ##__VA_ARGS__)
#else
#define STAGING_LOGI(tag, fmt, ...) ((void)0)
#endif

// ============================================================================
// GAME INITIALIZATION FUNCTIONS
// ============================================================================

#if !CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
/** Matrix samples when checking the default position (reed contacts often "knock"). */
#define GAME_START_POS_MATRIX_SAMPLES 5
#define GAME_START_POS_MAJORITY_VOTES 3
#endif

/** @brief Helper `game_board_starting_occupancy_matches`. @note Called from `game_task`. */
static bool game_board_starting_occupancy_matches(const uint8_t state[64]) {
  for (int row = 2; row < 6; row++) {
    for (int col = 0; col < 8; col++) {
      if (state[row * 8 + col] != 0) {
        return false;
      }
    }
  }
  for (int row = 0; row < 2; row++) {
    for (int col = 0; col < 8; col++) {
      if (state[row * 8 + col] == 0) {
        return false;
      }
    }
  }
  for (int row = 6; row < 8; row++) {
    for (int col = 0; col < 8; col++) {
      if (state[row * 8 + col] == 0) {
        return false;
      }
    }
  }
  return true;
}

#if !CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
/** @brief Helper `game_log_first_startpos_mismatch`. @note Called from `game_task`. */
static void game_log_first_startpos_mismatch(const uint8_t state[64]) {
  char sq[4];
  for (int row = 2; row < 6; row++) {
    for (int col = 0; col < 8; col++) {
      int idx = row * 8 + col;
      if (state[idx] != 0) {
        squares_square_to_notation((uint8_t)idx, sq);
        ESP_LOGW(TAG,
                 "starting position: rank 3–6 square %s must be empty "
                 "(majority vote saw piece)",
                 sq);
        return;
      }
    }
  }
  for (int row = 0; row < 2; row++) {
    for (int col = 0; col < 8; col++) {
      int idx = row * 8 + col;
      if (state[idx] == 0) {
        squares_square_to_notation((uint8_t)idx, sq);
        ESP_LOGW(TAG,
                 "starting position: rank 1–2 square %s must be occupied "
                 "(majority vote saw empty)",
                 sq);
        return;
      }
    }
  }
  for (int row = 6; row < 8; row++) {
    for (int col = 0; col < 8; col++) {
      int idx = row * 8 + col;
      if (state[idx] == 0) {
        squares_square_to_notation((uint8_t)idx, sq);
        ESP_LOGW(TAG,
                 "starting position: rank 7–8 square %s must be occupied "
                 "(majority vote saw empty)",
                 sq);
        return;
      }
    }
  }
}
#endif /* !CONFIG_CHESS_MATRIX_INPUT_I2C_HALL */

/**
 * @brief Checks if board is physically in starting position (occupancy only)
 *
 * Rows 0–1 and 6–7 full, 2–5 empty. Hall uses one published snapshot from
 * squares_get_state(). That read does not take game_mutex and does not wait
 * for a matrix edge or a settled piece identity.
 */
bool game_is_board_in_starting_position(void) {
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  uint8_t occ[64];
  squares_get_state(occ);
  return game_board_starting_occupancy_matches(occ);
#else
  uint8_t votes[64] = {0};

  for (int s = 0; s < GAME_START_POS_MATRIX_SAMPLES; s++) {
    uint8_t snap[64];
    squares_get_state(snap);
    for (int i = 0; i < 64; i++) {
      votes[i] += snap[i];
    }
    if (s + 1 < GAME_START_POS_MATRIX_SAMPLES) {
      game_led_flush(); vTaskDelay(pdMS_TO_TICKS(12));
    }
  }

  uint8_t stable[64];
  for (int i = 0; i < 64; i++) {
    stable[i] = (votes[i] >= GAME_START_POS_MAJORITY_VOTES) ? 1 : 0;
  }

  if (!game_board_starting_occupancy_matches(stable)) {
    game_log_first_startpos_mismatch(stable);
    return false;
  }

  return true;
#endif
}

/**
 * @brief Show a red LED on spaces where pieces are missing in the starting position
 * 
 * Used in GAME_STATE_WAITING_FOR_BOARD_SETUP state for indication
 * the user, which fields must be filled with figures.
 */
void game_show_missing_pieces_led(void) {
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  /* Setup glow is drawn by the Hall restore guide. */
  return;
#endif
}


void game_bump_revision_and_notify(void) {
  game_task_wdt_reset_safe();
  (*game_state_game_state_revision())++;
  if ((*game_state_game_state_revision()) == 0U) {
    (*game_state_game_state_revision()) = 1U;
  }
  game_task_wdt_reset_safe();
  czechmate_on_game_state_changed();
  game_task_wdt_reset_safe();
}

uint32_t game_get_state_revision(void) { return (*game_state_game_state_revision()); }

/**
 * @brief Resets the game to its default state
 *
 * This function resets the game to its default state. Erases all strokes,
 * resets game states and initializes a new game.
 *
 * @details
 * The function resets:
 * - Game state on IDLE
 * - Current games on WHITE
 * - Number of moves to 0
 * - All castling flags
 * - En passant status
 * - History of move
 * - Error recovery status
 */
void game_reset_game(void) {
  ESP_LOGI(TAG, "Resetting game...");
  game_coach_hint_clear();
  game_hall_hand_reset();

  // Stop resignation timer if it is running (silent cleanup, game resets)
  if ((*game_state_resignation_state()).active) {
    resignation_stop(true);
  }

  // Reset game state
  current_game_state = GAME_STATE_IDLE;
  current_player = PLAYER_WHITE;
  (*game_state_game_start_time()) = 0;
  (*game_state_last_move_time()) = 0;
  move_count = 0;
  game_active = false;

  // Reset extended statistics
  (*game_state_white_time_total()) = 0;
  (*game_state_black_time_total()) = 0;
  (*game_state_white_moves_count()) = 0;
  (*game_state_black_moves_count()) = 0;
  (*game_state_white_captures()) = 0;
  (*game_state_black_captures()) = 0;
  (*game_state_white_checks()) = 0;
  (*game_state_black_checks()) = 0;
  (*game_state_white_castles()) = 0;
  (*game_state_black_castles()) = 0;
  moves_without_capture = 0;
  max_moves_without_capture = 0;
  game_set_fifty_move_counter(0);
  position_history_count = 0;
  (*game_state_game_result()) = GAME_STATE_IDLE;
  (*game_state_current_result_type()) = RESULT_WHITE_WINS;           // Reset pro novou hru
  (*game_state_current_endgame_reason()) = ENDGAME_REASON_CHECKMATE; // Reset endgame reason.
  (*game_state_last_move_type()) = LAST_MOVE_NORMAL;                 // Reset last move type.
  game_saved = false;
  saved_game_name[0] = '\0';

  // Clear move history
  memset(move_history, 0, sizeof(move_history));
  memset(move_history_kind, 0, sizeof(move_history_kind));
  memset(move_history_meta, 0, sizeof(move_history_meta));
  history_index = 0;
  game_physical_undo_reset();
  (*game_state_puzzle_active()) = false;
  (*game_state_puzzle_active_id()) = 0;
  (*game_state_puzzle_setup_active()) = false;
  (*game_state_puzzle_setup_id()) = 0;
  (*game_state_puzzle_feedback()) = PUZZLE_FEEDBACK_NONE;

  // Clear captured pieces
  (*game_state_white_captured_count()) = 0;
  (*game_state_black_captured_count()) = 0;
  (*game_state_white_captured_index()) = 0;
  (*game_state_black_captured_index()) = 0;

  // Clear material advantage history
  (*game_state_advantage_history_count()) = 0;
  memset(game_state_material_advantage_history(), 0,
         GAME_TASK_MAX_ADVANTAGE_HISTORY * sizeof(int8_t));

  // Clear last move tracking
  has_last_move = false;

  // Complete reset error recovery state
  (*game_state_error_recovery_state()).has_invalid_piece = false;
  (*game_state_error_recovery_state()).invalid_row = 0;
  (*game_state_error_recovery_state()).invalid_col = 0;
  (*game_state_error_recovery_state()).original_valid_row = 0;
  (*game_state_error_recovery_state()).original_valid_col = 0;
  (*game_state_error_recovery_state()).piece_type = PIECE_EMPTY;
  (*game_state_error_recovery_state()).waiting_for_move_correction = false;
  (*game_state_error_recovery_state()).error_count = 0;

  // Reset opponent piece recovery state
  opponent_piece_moved = false;
  opponent_piece_type = PIECE_EMPTY;
  opponent_original_row = 0;
  opponent_original_col = 0;
  opponent_current_row = 0;
  opponent_current_col = 0;

  game_required_step_clear();
  game_ep_capture_reset();

  // Reset capture state
  capture_in_progress = false;
  game_board_transition_reset();
  capture_target_row = 0;
  capture_target_col = 0;
  capture_removed_piece = PIECE_EMPTY;

  // Reset guided capture state
  guided_capture_state.active = false;
  guided_capture_state.target_row = 0;
  guided_capture_state.target_col = 0;
  guided_capture_state.target_piece = PIECE_EMPTY;
  guided_capture_state.attacker_count = 0;
  memset(guided_capture_state.attacker_rows, 0,
         sizeof(guided_capture_state.attacker_rows));
  memset(guided_capture_state.attacker_cols, 0,
         sizeof(guided_capture_state.attacker_cols));
  memset(guided_capture_state.attacker_pieces, 0,
         sizeof(guided_capture_state.attacker_pieces));

  // Reset matrix guard pause state (full clear after board init below).
  resync_required_after_restore = false;

  // Reset promotion state to prevent blocking moves in a new game.
  (*game_state_promotion_state()).pending = false;
  (*game_state_promotion_state()).square_row = 0;
  (*game_state_promotion_state()).square_col = 0;
  (*game_state_promotion_state()).player = PLAYER_WHITE;

  // Reset lifted piece state.
  piece_lifted = false;
  lifted_piece_row = 0;
  lifted_piece_col = 0;
  lifted_piece = PIECE_EMPTY;

  /* Each full game reset ends with a setup tutorial; enter the tutorial now
   * turns on again (game_enter_board_setup_tutorial). It used to remain true after “New
   * game” from the web → ignored matrix guard and frozen detection from the matrix. */
  board_setup_tutorial_active = false;

  // Reset auto-new game detection flags.
  // This allows auto-new game to work after manual resets or when pieces are
  // manually arranged into starting position
  (*game_state_auto_new_game_in_starting_position()) = false;
  (*game_state_auto_new_game_triggered()) = false;
  (*game_state_auto_new_game_blocked_until_move()) = false; // Reset block flag too
  ESP_LOGI(TAG, "✅ Auto new game detection flags reset in game_reset_game()");

  // Stop endgame animation on game reset
  game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);

  // Reinitialize board
  game_initialize_board();

  game_squares_guard_clear_both_layers();
  game_mode_set(NULL);

  ESP_LOGI(TAG, "Game reset completed");
  game_bump_revision_and_notify();
}

/**
 * After game_reset_game(): flush logic and IDLE — common for input/output from
 * setup tutorial.
 */
void game_apply_empty_logical_board_after_full_reset(void) {
  for (int row = 0; row < 8; row++) {
    for (int col = 0; col < 8; col++) {
      game_set_piece(row, col, PIECE_EMPTY);
    }
  }
  memset(piece_moved, 0, sizeof(piece_moved));
  current_game_state = GAME_STATE_IDLE;
  game_active = false;
  move_count = 0;
  white_king_moved = true;
  white_rook_a_moved = true;
  white_rook_h_moved = true;
  black_king_moved = true;
  black_rook_a_moved = true;
  black_rook_h_moved = true;
  memset(&castling_state, 0, sizeof(castling_state));
  en_passant_available = false;
  game_logic_adopt_globals();
  game_check_promotion_needed();
}

/** @brief Handle lift. @note Called from `game_task`. */
static void tutorial_on_lift(const position_t *pos, uint8_t square) {
  (void)pos;
  (void)square;
}

/** @brief Handle drop. @note Called from `game_task`. */
static void tutorial_on_drop(const position_t *pos, uint8_t from, uint8_t to,
                             bool has_from) {
  (void)pos;
  (void)from;
  (void)to;
  (void)has_from;
  game_mode_reject_drop();
}

/** @brief Handle move applied. @note Called from `game_task`. */
static void tutorial_on_move_applied(const position_t *pos, position_move_t mv) {
  (void)pos;
  (void)mv;
}

static void tutorial_on_leds(const position_t *pos) { (void)pos; }

static const game_mode_t s_tutorial_mode = {
    tutorial_on_lift,
    tutorial_on_drop,
    tutorial_on_move_applied,
    tutorial_on_leds,
};

void game_enter_board_setup_tutorial(void) {
  game_led_wake_output();
  /* Preserve opening config while user aligns physical board (setup_phase). */
  if (!game_is_opening_trainer_setup_active()) {
    game_opening_cancel();
  }
  game_puzzle_cancel();
  game_reset_game();
  game_apply_empty_logical_board_after_full_reset();
  board_setup_tutorial_active = true;
  game_mode_set(&s_tutorial_mode);
  game_refresh_leds();
  game_led_wake_commit_pending();
  STAGING_LOGI(TAG,
               "board_setup_tutorial: entered (empty logical, guard bypass)");
}

void game_exit_board_setup_tutorial(bool apply_full_start_position) {
  game_mode_clear(&s_tutorial_mode);
  board_setup_tutorial_active = false;
  if (apply_full_start_position) {
    game_start_new_game();
    STAGING_LOGI(TAG, "board_setup_tutorial: exited with full start position");
    return;
  }
  game_reset_game();
  game_apply_empty_logical_board_after_full_reset();
  STAGING_LOGI(TAG, "board_setup_tutorial: cancelled (empty logical board)");
}

bool game_is_board_setup_tutorial_active(void) {
  return board_setup_tutorial_active;
}

bool game_is_physical_board_starting_occupancy(void) {
  return game_is_board_in_starting_position();
}

bool game_finish_board_setup_tutorial_from_web(void) {
  if (!board_setup_tutorial_active) {
    return false;
  }
  if (!game_is_board_in_starting_position()) {
    return false;
  }
  game_mode_clear(&s_tutorial_mode);
  board_setup_tutorial_active = false;
  game_start_new_game();
  STAGING_LOGI(TAG,
               "board_setup_tutorial: finish OK — physical start, new game");
  return true;
}



/**
 * @brief Start a new game
 *
 * This function will start a new chess game. Initializes the board,
 * resets all states and prepares the game for play.
 *
 * @details
 * Features:
 * - Initializes the board to the start position
 * - Resets all game states
 * - Set the first game to WHITE
 * - Stop all animations
 * - Updates LED feedback
 * - Increase the number of games
 */
static bool s_fen_setup_pending;

bool game_is_fen_setup_pending(void) { return s_fen_setup_pending; }

void game_clear_fen_setup_pending(void) { s_fen_setup_pending = false; }

bool game_physical_matches_logical_board(void) {
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  if (!hall_i2c_squares_readings_usable()) {
    return false;
  }
#endif
  uint8_t phys[64];
  int sq;
  squares_get_state(phys);
  for (sq = 0; sq < 64; sq++) {
    bool want = game_get_piece(sq / 8, sq % 8) != PIECE_EMPTY;
    bool have = phys[sq] != 0;
    if (want != have) {
      return false;
    }
  }
  return true;
}

void game_start_new_game(void) {
  s_fen_setup_pending = false;
  game_led_wake_output();
  ESP_LOGI(TAG, "Starting new game...");
  game_gesture_cancel_new_game_dwell();
  game_opening_cancel();
  game_puzzle_cancel();
  game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_RELEASE_HOLD, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_TRAIL_CANCEL, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_TAKEBACK_CLEAR, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_RESIGN_CANCEL, 0, 0, 0, 0);
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  game_hall_restore_guide_force_resync();
#endif

  game_task_wdt_reset_safe();
  game_task_wdt_reset_safe();

  game_snapshot_reset_failure_flags();

  // Reset game
  game_reset_game();
  game_task_wdt_reset_safe();

  // Reset the timer before a new game
  game_reset_timer();
  ESP_LOGI(TAG, "Timer reset for new game");

  /* Hall always checks the published occupancy. The menu flag still gates reed.
   * Type/color is not required: it stays wrong until a piece is lifted. */
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  if (!game_is_board_in_starting_position())
#else
  if ((*game_state_starting_position_check_enabled()) && !game_is_board_in_starting_position())
#endif
  {
    // The board is not physically ready - go to waiting state
    current_game_state = GAME_STATE_WAITING_FOR_BOARD_SETUP;
    game_active = false;
    
    // LED indication: red flashing of missing fields
    game_show_missing_pieces_led();
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
    game_hall_restore_guide_sync();
#endif
    
    // Notify web
    game_bump_revision_and_notify();
    
    ESP_LOGW(TAG, "Board not in starting position - waiting for physical setup");
    game_snapshot_persist_after_valid_move();
    game_led_wake_commit_pending();
    return;
  }

  // Set game state - only when the board is OK
  current_game_state = GAME_STATE_ACTIVE;
  game_active = true;
  (*game_state_game_start_time()) = esp_timer_get_time() / 1000;
  (*game_state_last_move_time()) = (*game_state_game_start_time());
  ha_game_report(HA_GAME_NEW, HA_REASON_NONE);

  // Start timer for white player if time control is active.
  // Hall waits until the opening guide hands the board over to play.

  // Initialize extended statistics
  (*game_state_white_time_total()) = 0;
  (*game_state_black_time_total()) = 0;
  (*game_state_white_moves_count()) = 0;
  (*game_state_black_moves_count()) = 0;
  (*game_state_white_captures()) = 0;
  (*game_state_black_captures()) = 0;
  (*game_state_white_checks()) = 0;
  (*game_state_black_checks()) = 0;
  (*game_state_white_castles()) = 0;
  (*game_state_black_castles()) = 0;
  moves_without_capture = 0;
  max_moves_without_capture = 0;
  game_set_fifty_move_counter(0);
  position_history_count = 0;
  (*game_state_game_result()) = GAME_STATE_IDLE;
  game_saved = false;
  saved_game_name[0] = '\0';

  (*game_state_total_games())++;

  ESP_LOGI(TAG, "New game started - White to move");
  ESP_LOGI(TAG, "Total games: %" PRIu32, (*game_state_total_games()));

  // Boot sequence: first game vs. restart.
  if ((*game_state_total_games()) > 1) {
    // Restart the game - stop all animations
    unified_animation_stop_all();
    stop_endgame_animation();     // Stop NEW endgame animations system
    ESP_LOGI(TAG, "✅ All animations stopped for new game (restart)");
  } else {
    // First game - boot sequence still in progress
    ESP_LOGI(TAG, "⏸️  Boot sequence: Skipping animation stop (first game)");
  }

  // Wait for boot animation to finish if running (critical for button LEDs)
  while (game_led_boot_active()) {
    game_led_flush(); vTaskDelay(pdMS_TO_TICKS(100));
    game_task_wdt_reset_safe();
  }

  // Update promotion LED indications
  game_check_promotion_needed();
  ESP_LOGI(TAG, "✅ Updated promotion button LED indications");

  // Reset auto-new game flags for all games (not just the first).
  // This allows auto-new game detection to work after manual resets
  (*game_state_auto_new_game_in_starting_position()) = false;
  (*game_state_auto_new_game_triggered()) = false;
  (*game_state_auto_new_game_blocked_until_move()) = false; // Reset block flag too
  ESP_LOGI(TAG, "✅ Auto new game detection flags reset for new game");

  game_led_flush(); vTaskDelay(pdMS_TO_TICKS(100));
  game_task_wdt_reset_safe();
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  /* Ranks already match. Do not wait for a Hall edge or the 150 ms guide settle. */
  game_hall_restore_guide_end_for_play();
  game_force_clear_squares_guard();
  game_led_wake_output();
  game_policy_highlight_movable_if_enabled();
#endif
  game_task_wdt_reset_safe();
  game_bump_revision_and_notify();
  game_snapshot_persist_after_valid_move();
  game_led_wake_commit_pending();
}

bool game_start_new_game_from_fen(const char *fen) {
  if (fen == NULL || fen[0] == '\0') {
    game_start_new_game();
    return true;
  }

  game_fen_position_t parsed;
  if (!game_parse_fen(fen, &parsed)) {
    ESP_LOGE(TAG, "FEN rejected, current game left unchanged");
    return false;
  }

  ESP_LOGI(TAG, "Starting new game from FEN...");
  game_led_wake_output();
  game_gesture_cancel_new_game_dwell();
  game_opening_cancel();
  game_puzzle_cancel();
  game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_TRAIL_CANCEL, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_TAKEBACK_CLEAR, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_RESIGN_CANCEL, 0, 0, 0, 0);
  game_task_wdt_reset_safe();
  game_task_wdt_reset_safe();

  game_snapshot_reset_failure_flags();

  game_reset_game();
  game_task_wdt_reset_safe();
  game_reset_timer();

  player_t fen_player = PLAYER_WHITE;
  if (!game_load_position_from_fen(fen, &fen_player)) {
    ESP_LOGE(TAG, "FEN rejected after reset");
    game_led_wake_commit_pending();
    return false;
  }

  (*game_state_puzzle_active()) = false;
  (*game_state_puzzle_active_id()) = 0;
  (*game_state_puzzle_setup_active()) = false;
  (*game_state_puzzle_setup_id()) = 0;
  (*game_state_puzzle_feedback()) = PUZZLE_FEEDBACK_NONE;
  board_setup_tutorial_active = false;

  current_player = fen_player;
  s_fen_setup_pending = !game_physical_matches_logical_board();
  if (s_fen_setup_pending) {
    current_game_state = GAME_STATE_WAITING_FOR_BOARD_SETUP;
    game_active = false;
    ESP_LOGW(TAG, "FEN loaded — physical occupancy differs, setup_required");
  } else {
    current_game_state = GAME_STATE_ACTIVE;
    game_active = true;
    (*game_state_game_start_time()) = esp_timer_get_time() / 1000;
    (*game_state_last_move_time()) = (*game_state_game_start_time());
    ha_game_report(HA_GAME_NEW, HA_REASON_NONE);
    if (game_is_timer_active()) {
      game_start_timer_move(fen_player == PLAYER_WHITE);
    }
  }

  (*game_state_white_time_total()) = 0;
  (*game_state_black_time_total()) = 0;
  (*game_state_white_moves_count()) = 0;
  (*game_state_black_moves_count()) = 0;
  (*game_state_white_captures()) = 0;
  (*game_state_black_captures()) = 0;
  (*game_state_white_checks()) = 0;
  (*game_state_black_checks()) = 0;
  (*game_state_white_castles()) = 0;
  (*game_state_black_castles()) = 0;
  max_moves_without_capture = 0;
  (*game_state_game_result()) = GAME_STATE_IDLE;
  game_saved = false;
  saved_game_name[0] = '\0';
  (*game_state_total_games())++;

  if ((*game_state_total_games()) > 1) {
    unified_animation_stop_all();
    game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);
    stop_endgame_animation();
  }

  while (game_led_boot_active()) {
    game_led_flush(); vTaskDelay(pdMS_TO_TICKS(100));
    game_task_wdt_reset_safe();
  }

  game_check_promotion_needed();
  (*game_state_auto_new_game_in_starting_position()) = false;
  (*game_state_auto_new_game_triggered()) = false;
  (*game_state_auto_new_game_blocked_until_move()) = false;

  game_led_flush(); vTaskDelay(pdMS_TO_TICKS(100));
  game_task_wdt_reset_safe();
  if (!s_fen_setup_pending) {
    game_policy_highlight_movable_if_enabled();
  } else {
    game_hall_restore_guide_force_resync();
    (void)game_hall_restore_guide_show_target();
  }
  game_task_wdt_reset_safe();
  game_bump_revision_and_notify();
  game_snapshot_persist_after_valid_move();
  game_led_wake_commit_pending();
  return true;
}

