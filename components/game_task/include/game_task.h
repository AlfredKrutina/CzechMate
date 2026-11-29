/**
 * @file game_task.h
 * @brief Game task entry: rules, command dispatch, and JSON export.
 *
 * @note Physical moves live in game_physical. Power-loss persistence lives in
 * game_snapshot (one automatic NVS snapshot after a valid move). Hall piece
 * match and board-restore guidance are separate. LED writes go through led_task.
 *
 * This header defines the interface for the game task:
 * - Game state types and structures
 * - Prototypes of the game task function
 * - Functions for control and game state
 *
 * @author Alfred Krutina
 * @version 1.8.0
 * @date 2025-08-24
 *
 * @details
 * Game task is the center of the game system. Manages the entire game state,
 * performs move validation, enforces the chess rules and communicates
 * with the last tasks through the queues.
 *
 * Main functions:
 * - Laws of chess for every piece
 * - Special moves (castling, en passant, promotion)
 * - Check, checkmate, and stalemate
 * - Drag history and undo functionality
 * - Game statistics and material balance
 * - Integration with LEDs for visual feedback
 * - Integration with the time system
 * - JSON export for web interface
 */

#ifndef GAME_TASK_H
#define GAME_TASK_H

#include "esp_err.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/semphr.h"
#include "freertos/task.h"
#include "freertos/timers.h"
#include <stdbool.h>
#include <stdint.h>

// Shared chess clock (timer_system).
#include "../../timer_system/include/timer_system.h"

// ============================================================================
// Constants
// ============================================================================

// Shared types live in chess_types.h.
#include "chess_types.h"

// chess_move_t and move_suggestion_t live in chess_types.h.

// ============================================================================
// Notation helpers
// ============================================================================

/**
 * @brief Converts chess notation to chessboard coordinates
 *
 * @param notation Algebraic square, for example "e2"
 * @param[out] row Output row (0-7)
 * @param[out] col Output column (0-7)
 * @return true if the conversion is successful, false on error
 */
bool game_notation_to_coords(const char *notation, uint8_t *row,
                                uint8_t *col);

/**
 * @brief Converts chessboard coordinates to chess notation
 *
 * @param row Row (0-7)
 * @param col Column (0-7)
 * @param[out] notation Output buffer for notation (min. 3 characters)
 * @return true if the conversion is successful, false on error
 */
bool game_coords_to_notation(uint8_t row, uint8_t col, char *notation);

/**
 * @brief Process a chess move from game_submit (web, BLE, squares, main)
 *
 * @param cmd Display with stroke
 */
void game_process_chess_move(const game_cmd_t *cmd);

// ============================================================================
// JSON EXPORT FUNCTION FOR WEB SERVER
// ============================================================================

/**
 * @brief Export the board to a JSON string
 *
 * @param[out] buffer Output buffer for JSON string
 * @param size Buffer size
 * @return ESP_OK on success, error code on failure
 */
esp_err_t game_get_board_json(char *buffer, size_t size);

/**
 * @brief Export game state to JSON string
 *
 * @param[out] buffer Output buffer for JSON string
 * @param size Buffer size
 * @return ESP_OK on success, error code on failure
 */
/**
 * @brief Return the current number of turns (thread-safe)
 * @return The current number of turns since the start of the game
 */
uint32_t game_get_move_count(void);

/**
 * @brief Export game state to JSON string
 *
 * @param[out] buffer Output buffer for JSON string
 * @param size Buffer size
 * @return ESP_OK on success, error code on failure
 */
esp_err_t game_get_status_json(char *buffer, size_t size);

/**
 * @brief Forced LED refresh according to the state of the game (highlights, check, errors, promotion).
 * @details Call after returning from HA, after fade-out boot when restoring NVS (main), etc.
 */
void game_refresh_leds(void);

/**
 * @brief Export the pull history to a JSON string
 *
 * @param[out] buffer Output buffer for JSON string
 * @param size Buffer size
 * @return ESP_OK on success, error code on failure
 */
esp_err_t game_get_history_json(char *buffer, size_t size);

/**
 * @brief Export captured pieces to a JSON string
 *
 * @param[out] buffer Output buffer for JSON string
 * @param size Buffer size
 * @return ESP_OK on success, error code on failure
 */
esp_err_t game_get_captured_json(char *buffer, size_t size);

/**
 * @brief Export the history of material benefits to JSON (for the benefits chart)
 *
 * @param[out] buffer Output buffer for JSON string
 * @param size Buffer size
 * @return ESP_OK on success, error code on failure
 */
esp_err_t game_get_advantage_json(char *buffer, size_t size);

// ============================================================================
// Task entry
// ============================================================================

/**
 * @brief Start game task
 *
 * The main functions of the game task. Initializes the board and runs indefinitely
 * command and event processing loops.
 *
 * @param pvParameters Task parameters (not used)
 */
void game_task_start(void *pvParameters);

// ============================================================================
// GAME INITIALIZATION FUNCTIONS
// ============================================================================

/**
 * @brief Initialize the board to the start position
 *
 * Set all pieces to the standard starting position.
 */
void game_initialize_board(void);

typedef struct position position_t;

/** Starting position in position_t, then publish. */
void game_logic_reset(void);

/** Copy live globals into the session position. History in position_t is cleared. */
void game_logic_adopt_globals(void);
/** Sync side, castling bools, and en passant globals from a position_t. */
void game_logic_sync_globals_from_position(const position_t *p);
struct position *game_logic_position(void);

/** Shared scratch position for non-reentrant game_task helpers. */
struct position *game_logic_scratch_position(void);

/** Copy live globals into out. Does not keep move history. */
void game_logic_copy_globals(struct position *out);

/** Install one session mode, or NULL for ordinary play. */
struct game_mode;
/**
 * @brief Install the active session mode. NULL restores ordinary play.
 * @param[in] mode Mode vtable. Not copied; the caller keeps it alive. NULL clears.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_mode_set(const struct game_mode *mode);

/**
 * Apply one move on the session position and publish.
 * promo is POS_PROMO_*. A castling-rook completion only publishes.
 */
bool game_logic_play(uint8_t from_row, uint8_t from_col, uint8_t to_row,
                     uint8_t to_col, int promo);

/**
 * @brief Reset the game to its initial state
 *
 * Clears history, resets statistics, and reinitializes the board.
 */
void game_reset_game(void);

/**
 * @brief Start a new game
 *
 * Complete reset of the game including the system timer.
 */
void game_start_new_game(void);

/** NVS board_ng_mode: 0 none, 1 last app game, 2 board_ng_tc_type. */
uint8_t game_board_ng_mode(void);
/** NVS board_ng_tc_type (time_control_type). */
uint8_t game_board_ng_tc(void);
/** Persist mode 0..2 and a preset time_control_type (not custom). */
esp_err_t game_board_ng_save(int mode, int tc_type);
/** Button/gesture new game: apply the NVS tempo before game_start_new_game(). */
void game_apply_board_gesture_new_game_time(void);
/**
 * App/web new game. Optional preset replaces the clock first.
 * The resulting type is the mode-1 "last game" tempo (RAM only).
 */
void game_prepare_app_new_game_time(bool from_app, bool has_tc, uint8_t tc);

/**
 * @brief New game from FEN. Keeps castling, en passant and the halfmove clock.
 *        Returns false when the FEN is rejected and leaves the current game.
 */
bool game_start_new_game_from_fen(const char *fen);

/** True while a FEN game is waiting for physical occupancy to match the position. */
bool game_is_fen_setup_pending(void);
/**
 * @brief Drop a FEN that was waiting for the physical board to match.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_clear_fen_setup_pending(void);
/** Occupancy of the Hall matrix matches the logical board (empty vs piece). */
bool game_physical_matches_logical_board(void);

/**
 * @brief Monotone version of game state (ETag / If-None-Match on snapshot).
 */
uint32_t game_get_state_revision(void);

/**
 * @brief Resets the error recovery state (returning pieces to the flashing field).
 * Call, for example, when the demo mode is turned on, so that the demo can play even after the previous one
 * wrong move by the user.
 */
void game_reset_error_recovery_state(void);

// ============================================================================
// UTILITY FUNCTIONS FOR CABINET
// ============================================================================

/**
 * @brief Return true when the square is on the board
 *
 * @param row Row (0-7)
 * @param col Column (0-7)
 * @return true if position is valid
 */
bool game_is_valid_position(int row, int col);

/**
 * @brief Return the piece on a square
 *
 * @param row Row (0-7)
 * @param col Column (0-7)
 * @return Piece on that square
 */
piece_t game_get_piece(int row, int col);
/**
 * @brief Write one square of the logical board.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @param[in] piece Engine piece.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_set_piece(int row, int col, piece_t piece);
/** One square from the published session snapshot. Does not read s_logic. */
piece_t game_session_snap_piece(int row, int col);
/**
 * @brief Return the reason code of the finished game.
 * @return End-game reason, or 0 when the game is not finished.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
uint8_t game_endgame_reason(void);
/**
 * @brief Return true while the captured en-passant pawn still has to leave the board.
 * @return true while that physical capture is unfinished.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_ep_capture_waiting(void);

/**
 * @brief Check if the position is empty
 *
 * @param row Row (0-7)
 * @param col Column (0-7)
 * @return true if position is empty
 */
bool game_is_empty(int row, int col);

/**
 * @brief Return true when the piece has been captured
 *
 * @param[in] piece Piece to test
 * @return true when that piece is in the captured list
 */
bool game_is_white_piece(piece_t piece);

/**
 * @brief Return true for a black piece
 *
 * @param[in] piece Piece to test
 * @return true for a black piece
 */
bool game_is_black_piece(piece_t piece);

/**
 * @brief Return true when two pieces share a color
 *
 * @param piece1 The first piece
 * @param piece2 The second piece
 * @return true if the pieces are the same color
 */
bool game_is_same_color(piece_t piece1, piece_t piece2);

// ============================================================================
// PUSH VALIDATION FUNCTION
// ============================================================================

/**
 * @brief Validate a move for the piece that is moving
 *
 * @param move Move to validate
 * @param[in] piece Moving piece
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_is_valid_move(const chess_move_t *move);

/**
 * @brief Validate an extended move
 *
 * @param move Move to validate
 * @param[in] piece Piece
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_validate_piece_move_enhanced(const chess_move_t *move,
                                               piece_t piece);

/**
 * @brief Validate sand move
 *
 * @param move Move to validate
 * @param piece The piece
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_validate_pawn_move_enhanced(const chess_move_t *move,
                                              piece_t piece);

/**
 * @brief Validate the horse's move
 *
 * @param move Move to validate
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_validate_knight_move_enhanced(const chess_move_t *move);

/**
 * @brief Validate shooter move
 *
 * @param move Move to validate
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_validate_bishop_move_enhanced(const chess_move_t *move);

/**
 * @brief Validate wire pull
 *
 * @param move Move to validate
 * @return MOVE_ERROR_NONE on success, otherwise error code
 */
move_error_t game_validate_rook_move_enhanced(const chess_move_t *move);

/**
 * @brief Validate a checker move
 *
 * @param move Move to validate
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_validate_queen_move_enhanced(const chess_move_t *move);

/**
 * @brief Validate the king's move
 *
 * @param move Move to validate
 * @return MOVE_ERROR_NONE for a valid move, otherwise error code
 */
move_error_t game_validate_king_move_enhanced(const chess_move_t *move);

// Helper functions for extended validation

/**
 * @brief Check if the move would leave the mover's king in check
 *
 * @param move The move to verify
 * @return true if the move would leave the mover's king in check
 */
bool game_would_move_leave_king_in_check(const chess_move_t *move);

/**
 * @brief Verify if en passant is possible
 *
 * @param move The move to verify
 * @return true if en passant is possible
 */
bool game_is_en_passant_possible(const chess_move_t *move);

/**
 * @brief Validate dew
 *
 * @param move Dew move to validate
 * @return MOVE_ERROR_NONE if the cast is valid, otherwise an error code
 */
move_error_t game_validate_castling(const chess_move_t *move);

/**
 * @brief Verify insufficient mat material
 *
 * @return true if there is insufficient material (automatic draw)
 */
bool game_is_insufficient_material(void);

// Showing move instructions

/**
 * @brief Show suggested destinations for the piece
 *
 * @param[in] row Rank index (0-7)
 * @param[in] col File index (0-7)
 */
void game_show_move_suggestions(uint8_t row, uint8_t col);

/**
 * @brief List legal destinations for the piece on a square
 *
 * @param[in] row Rank index (0-7)
 * @param[in] col File index (0-7)
 * @param[out] suggestions Field for suggested moves
 * @param max_suggestions Maximum number of suggestions
 * @return The number of moves found
 */
uint32_t game_get_available_moves(uint8_t row, uint8_t col,
                                  move_suggestion_t *suggestions,
                                  uint32_t max_suggestions);

/** Scratch move list for game_task hot paths (single-threaded, 64 entries). */
move_suggestion_t *game_move_suggestions_work(void);

// ============================================================================
// FUNCTION TO MAKE A MOVE
// ============================================================================

/**
 * @brief Publish a check animation
 *
 * Performs the move if valid. Updates the board, history
 * and post LED feedback.
 *
 * @param move The move to perform
 * @return true if the move was made successfully
 */
bool game_execute_move(const chess_move_t *move);

// ============================================================================
// GAME STATE FUNCTIONS
// ============================================================================

/**
 * @brief Get the current state of the game
 *
 * @return The current state of the game (GAME_STATE_IDLE, GAME_STATE_PLAYING, etc.)
 */
game_state_t game_get_state(void);

/**
 * @brief Get the current player on a turn
 *
 * @return The current player (PLAYER_WHITE or PLAYER_BLACK)
 */
player_t game_get_current_player(void);

/** Why resign is refused (also used by HTTP/BLE for the reply). */
typedef enum {
  GAME_RESIGN_OK = 0,
  GAME_RESIGN_ERR_NOT_RUNNING = 1, ///< No game in progress (idle / finished)
  GAME_RESIGN_ERR_MODE = 2,        ///< Puzzle, opening trainer or setup tutorial
  GAME_RESIGN_ERR_SIDE = 3         ///< Expected side is not on move
} game_resign_result_t;

/**
 * @brief Validate an app resignation without changing state.
 * @param side GAME_RESIGN_SIDE_TO_MOVE / _WHITE / _BLACK
 */
game_resign_result_t game_resign_check(uint8_t side);

/**
 * @brief Resign the side on move (game_task context only).
 * @details Same end path as the 10 s king-lift resignation.
 */
bool game_resign_from_app(uint8_t side);

/** Hall: own king held off its square for 10 s. No button LEDs. */
void game_resign_from_king_hold(player_t loser);

/** Agreed draw. Game task only. Same guards as resign of the side on move. */
bool game_agree_draw(void);

/**
 * @brief Turns guided capture LED on/off (game logic remains active)
 */
void game_set_guided_capture_hints_enabled(bool enabled);

/**
 * @brief Returns the state of the guided capture help LED
 */
bool game_get_guided_capture_hints_enabled(void);

/**
 * @brief Matrix: enable second UP in a row (victim in hand + attacker, or 3-step take).
 * @details Without it, squares_detect_moves() evaluates the status as ambiguous and turns on the guard.
 */
bool game_squares_allow_second_sequential_lift(void);

/**
 * @brief Level of LED help while playing (1 = minimum … 5 = full).
 * @details Controls move highlighting, LED chess, guided capture, etc.
 */
void game_set_led_guidance_level(uint8_t level);
/**
 * @brief Return the in-game LED help level (1..5).
 * @return Guidance level stored for the session.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
uint8_t game_get_led_guidance_level(void);

/** Web tutorial assembly from a blank board (LED + instructions). */
void game_enter_board_setup_tutorial(void);
/**
 * @brief Leave the board-setup tutorial.
 * @param[in] apply_full_start_position true loads the standard start position.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_exit_board_setup_tutorial(bool apply_full_start_position);
/**
 * @brief Return true during the board-setup tutorial.
 * @return true while the tutorial mode is installed.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_is_board_setup_tutorial_active(void);
/** Physical occupancy of rows 0–1 and 6–7 full, 2–5 empty (matrix). */
bool game_is_physical_board_starting_occupancy(void);
/** Ends the tutorial and starts a new game only if the physical position fits. */
bool game_finish_board_setup_tutorial_from_web(void);
/**
 * @brief Start a built-in puzzle when the physical board already matches its FEN.
 * @param[in] puzzle_id Built-in puzzle id.
 * @return true when play starts.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_puzzle_start(uint8_t puzzle_id);
/**
 * @brief Leave the puzzle session and release its mode.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_puzzle_cancel(void);
/**
 * @brief Return true while a puzzle line is being played.
 * @return true during puzzle play.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_is_puzzle_active(void);
/**
 * @brief Stage a puzzle and wait until the sensors match its FEN.
 * @param[in] puzzle_id Built-in puzzle id.
 * @return true when setup is entered.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_puzzle_enter_setup(uint8_t puzzle_id);
/**
 * @brief Return true while puzzle pieces are still being placed.
 * @return true during puzzle setup.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_is_puzzle_setup_active(void);
/** Copy a solver-first UCI line. Does not move pieces; queue apply/start after. */
bool game_puzzle_stage_line(const char *fen, const char *title,
                            const char solution[][8], uint8_t count);
/**
 * @brief Remember a built-in puzzle without starting the clock.
 * @param[in] puzzle_id Built-in puzzle id.
 * @return true when the id is known.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_puzzle_stage_builtin(uint8_t puzzle_id);
/**
 * @brief Load the staged puzzle FEN into the logical board.
 * @return true when the staged FEN loads.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_puzzle_apply_staged_setup(void);
/**
 * @brief Start the staged puzzle if the sensors match.
 * @return true when play starts.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_puzzle_try_start_staged(void);
/**
 * @brief Return true when a new game must not wipe an active puzzle.
 * @return true while a puzzle owns the session.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_blocks_new_game(void);
/**
 * @brief Return true after the solver's last ply was accepted.
 * @return true when the line is complete.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_is_solved(void);
/**
 * @brief Return true while the opponent ply must be played on the wood.
 * @return true while that ply is pending.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_awaiting_opponent(void);
/**
 * @brief Return true while logic and sensors are being brought back together.
 * @return true during the hold.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_sync_hold(void);
bool game_puzzle_drop_is_expected(uint8_t from_row, uint8_t from_col,
                                 uint8_t to_row, uint8_t to_col);
/**
 * @brief Advance the puzzle line after a move the engine accepted.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_puzzle_after_accepted_move(void);
/**
 * @brief Light the expected puzzle move.
 * @return true when a hint was published.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
bool game_puzzle_hint(void);
/**
 * @brief Refresh puzzle LEDs from the current ply.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_puzzle_service_leds(void);
/**
 * @brief Repaint the puzzle source and destination.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_puzzle_refresh_play_leds(void);
/**
 * @brief Show destinations after a lift during a puzzle.
 * @param[in] square Square 0..63, a1 = 0, rank-major.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_puzzle_paint_lift(uint8_t square);
/** Hall: accept the expected puzzle ply from a stable occupancy snapshot. */
void game_puzzle_service_hall_move(void);
/**
 * @brief Return true when ordinary move hints must stay off.
 * @return true while the puzzle owns the hint layer.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_suppress_move_hints(void);
const char *game_puzzle_staged_fen(void);
const char *game_puzzle_title(void);
/**
 * @brief Return the current ply index in the puzzle line.
 * @return Zero-based ply index.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
uint8_t game_puzzle_ply(void);
/**
 * @brief Return how many plies the staged line contains.
 * @return Ply count.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
uint8_t game_puzzle_ply_total(void);
const char *game_puzzle_expected_from(void);
const char *game_puzzle_expected_to(void);
const char *game_puzzle_last_uci(void);
/**
 * @brief Return the id of the current puzzle session.
 * @return Session id, or 0 when none is active.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
uint16_t game_puzzle_session_id(void);
/**
 * @brief Return true when Hall occupancy matches the puzzle FEN.
 * @return true on a physical match.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_status_physical_match(void);

/** Compare reed matrix occupancy (0/1) to FEN piece placement. */
bool game_physical_squares_matches_fen(const char *fen);

/** Opening trainer — multi-ply line with virtual opponent replies. */
void game_opening_cancel(void);
/**
 * @brief Return true while an opening line is being trained.
 * @return true during opening play.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_is_opening_trainer_active(void);
/**
 * @brief Return true while the opening start position is being set up.
 * @return true during opening setup.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_is_opening_trainer_setup_active(void);
/**
 * @brief Return true when the sensors match the opening start FEN.
 * @return true on a match.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_opening_physical_matches_start(void);
/**
 * @brief Wait until the physical board matches the opening start.
 * @return true when setup begins.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_enter_setup_phase(void);
bool game_opening_load_config(const char *line_id, const char *start_fen,
                              const char line_uci[][6], uint8_t line_uci_count,
                              const uint8_t *player_ply_indices,
                              uint8_t player_ply_count,
                              const uint8_t *checkpoint_ply_indices,
                              uint8_t checkpoint_count, uint8_t mode,
                              uint8_t player_side_white,
                              uint8_t opponent_mode);
/**
 * @brief Start the staged opening if the start position matches.
 * @return true when the player's first ply is ready.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_start(void);
/** Load the built-in Italian line when none is loaded, then start or enter setup. */
bool game_opening_ensure_and_start(void);
/**
 * @brief Light the expected opening move.
 * @return true when a hint was published.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
bool game_opening_hint(void);
/**
 * @brief Accept a checkpoint once the physical board matches.
 * @return true when the checkpoint clears.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_checkpoint_ack(void);
/**
 * @brief Return true while the opponent move must be made on the board.
 * @return true while that ply is waiting.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_opening_awaiting_opponent_physical(void);
/**
 * @brief Return true when the opponent's plies are physical, not virtual.
 * @return true in physical-opponent mode.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_opening_is_physical_opponent_mode(void);
/**
 * @brief Return true when the lifted square is the opponent ply's source.
 * @param[in] from_row Source rank, 0 = rank 1.
 * @param[in] from_col Source file, 0 = file a.
 * @return true when the lift matches the line.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_validate_opponent_pickup(uint8_t from_row, uint8_t from_col);
/**
 * @brief Update opening LEDs after the opponent piece leaves its square.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_opening_on_opponent_piece_lifted(void);
/**
 * @brief Advance the line after the opponent's physical move.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_opening_advance_after_opponent_physical(void);
bool game_opening_validate_expected_move(uint8_t from_row, uint8_t from_col,
                                         uint8_t to_row, uint8_t to_col);
/**
 * @brief Advance the line after the player's correct move.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_opening_advance_after_correct(void);
/** Hall: accept the expected trainer ply from a stable occupancy snapshot. */
void game_opening_service_hall_move(void);
/**
 * @brief Record a move played on the wrong ply.
 * @return true when the trainer consumed the error.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_on_wrong_player_move(void);
void game_opening_record_wrong_uci(uint8_t from_row, uint8_t from_col,
                                   uint8_t to_row, uint8_t to_col);
/**
 * @brief Record an illegal attempt on the player's ply.
 * @return true when the trainer consumed the error.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_on_illegal_player_move(void);
/**
 * @brief Apply one UCI move from the opening line on the logical board.
 * @param[in] uci UCI move. Not retained.
 * @return true when the move is legal in the current position.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_opening_apply_uci(const char *uci);
/**
 * @brief Return true when the sensors match the checkpoint position.
 * @return true on a match.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_opening_validate_checkpoint_physical(void);
/**
 * @brief Return true when opening status must include the sensor snapshot.
 * @return true when the app should read the matrix.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_opening_status_needs_squares(void);
const char *game_opening_feedback_key(void);
const char *game_opening_opponent_mode_key(void);
/**
 * @brief Append the opening object to a JSON buffer the caller owns.
 * @param[out] buf Caller-owned JSON buffer.
 * @param[in] buf_size Capacity of `buf` in bytes.
 * @param[in,out] offset In/out write offset in `buf`.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task. `buf` is caller-owned and is not retained.
 */
void game_opening_export_status_json(char *buf, size_t buf_size, size_t *offset);

/**
 * @brief Matrix guard: active pause when the matrix does not match the logic board.
 * @details true = user must flatten the physical board before further moves.
 */
bool game_is_squares_guard_active(void);

/**
 * @brief Count of fields with conflict (array vs. expected state after refresh).
 */
uint8_t game_get_squares_guard_conflict_count(void);

/** @brief Bitova maska zvednutych poli (spodnich 32 poli), matrix guard. */
uint32_t game_get_squares_guard_lifted_mask_low(void);
/** @brief Bitova maska zvednutych poli (hornich 32 poli), matrix guard. */
uint32_t game_get_squares_guard_lifted_mask_high(void);
/** @brief Bitova maska polozenych poli (spodnich 32), matrix guard. */
uint32_t game_get_squares_guard_dropped_mask_low(void);
/** @brief Bitova maska polozenych poli (hornich 32), matrix guard. */
uint32_t game_get_squares_guard_dropped_mask_high(void);

/**
 * @brief Emergency cancel matrix guard (game + matrix layer) and restore LED hint.
 * @details Use only when the board is physically level, but the guard is left hanging.
 * Prefer clearing the guard when the sensors match the logical pieces again.
 */
void game_force_clear_squares_guard(void);

/**
 * @brief true if game_load_snapshot_from_nvs() in game_task_start successfully loaded the game.
 * @see game_was_boot_new_game_triggered()
 */
bool game_was_snapshot_loaded_on_boot(void);

/**
 * @brief true if a minimal snapshot (min) was used instead of a full one (full).
 */
bool game_is_snapshot_fallback_used(void);

/** @brief Snapshot restore failure (CRC / format). */
bool game_has_snapshot_restore_failure(void);

/** @brief Last snapshot save to NVS failed. */
bool game_has_snapshot_save_failure(void);

/**
 * @brief After restoring from NVS: the physical board does not fit the saved position (prompt to resync).
 */
bool game_is_resync_required_after_restore(void);

/**
 * @brief Boot tracker vynutil novou hru (napr. prilis casty restart); main neposila NEW_GAME.
 */
bool game_was_boot_new_game_triggered(void);

/**
 * @brief Get the number of moves made
 *
 * @return The number of turns since the start of the game
 */
uint32_t game_get_move_count(void);

/**
 * @brief Print the board in ASCII
 *
 * ASCII board with file and rank labels.
 */
void game_print_board(void);

/**
 * @brief Return the English piece name
 *
 * @param[in] piece Piece
 * @return English name such as "White Pawn" or "Black Queen". Not retained.
 */
const char *game_get_piece_name(piece_t piece);

// ============================================================================
// COMMAND PROCESSING FUNCTIONS
// ============================================================================

/**
 * @brief Process game commands from the queue
 *
 * Reads commands from game_command_queue and executes them.
 */
bool game_submit(const game_cmd_t *cmd);

/**
 * @brief Drain `game_command_queue` and run each command.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_process_commands(void);

/**
 * @brief Zpracuj neplatny tah
 *
 * Displays an error message and LED feedback for an invalid move.
 *
 * @param error Typ chyby
 * @param move Neplatny tah
 */
void game_handle_invalid_move(move_error_t error, const chess_move_t *move);


// ============================================================================
// PRIME LED FEATURE (no queues) - USED IN game_led_direct.c
// ============================================================================

/** @brief Show move directly via LED */
void game_show_move_direct(uint8_t from_row, uint8_t from_col, uint8_t to_row,
                           uint8_t to_col);
/** @brief Show check directly via LED */
void game_show_check_direct(uint8_t king_row, uint8_t king_col);
/** @brief Clear highlight directly via LED */
void game_clear_highlights_direct(void);

// ============================================================================
// SMOOTH ANIMATION FEATURE - USED IN game_led_direct.c
// ============================================================================

/** @brief Show the lifted piece through led_task */
void game_show_piece_lift_direct(uint8_t row, uint8_t col);

// ============================================================================
// ERROR HANDLING LED FUNCTION - USED IN game_led_direct.c
// ============================================================================

/** @brief Display an invalid move error */
void game_show_invalid_move_error(uint8_t from_row, uint8_t from_col,
                                  uint8_t to_row, uint8_t to_col);
/** @brief Show button error */
void game_show_button_error(uint8_t button_id);
/** @brief Show instructions for dew */
void game_show_castling_guidance(uint8_t king_row, uint8_t king_col,
                                 uint8_t rook_row, uint8_t rook_col,
                                 bool is_kingside);

/**
 * @brief Verify checkmate/checkmate conditions
 *
 * Checks whether the king is in check, checkmate or tail.
 */
void game_check_game_conditions(void);

/**
 * @brief Converts the coordinates of a box to an array string
 *
 * @param row Row (0-7)
 * @param col Column (0-7)
 * @param[out] square Output array string (eg "e2")
 */
void game_coords_to_square(uint8_t row, uint8_t col, char *square);

/**
 * @brief List the state of the game
 *
 * Displays detailed information about the state of the game (player on turn, number of turns, etc.).
 */
void game_print_status(void);

/**
 * @brief Number of plies stored in the engine move history.
 * @return history_index. Zero means no moves yet.
 */
uint32_t game_move_history_count(void);

/**
 * @brief Format one history ply the same way game_print_move_history() logs it.
 * @param index Zero-based index.
 * @param[out] buf Destination, NUL-terminated on success.
 * @param cap Size of buf.
 * @return false if buf is unusable or index is past the current history.
 */
bool game_format_move_history_line(uint32_t index, char *buf, size_t cap);

/** @brief Log the engine move list with ESP_LOGI. */
void game_print_move_history(void);

// ============================================================================
// STATISTIKY A DETEKCE KONCE HRY
// ============================================================================

/** @brief Vypis statistiky hry */
void game_print_game_stats(void);
/** @brief Ziskej pocet vyher bileho */
uint32_t game_get_white_wins(void);
/** @brief Ziskej pocet vyher cerneho */
uint32_t game_get_black_wins(void);
/** @brief Ziskej pocet remiz */
uint32_t game_get_draws(void);
/** @brief Ziskej celkovy pocet her */
uint32_t game_get_total_games(void);
/** @brief Get the game state text string */
const char *game_get_game_state_string(void);
/** @brief Compute hash positions for repetition detection */
uint32_t game_calculate_position_hash(void);
/** @brief Verify if the position has been repeated */
bool game_is_position_repeated(void);
/** @brief Add position to history for repeat detection */
void game_add_position_to_history(void);
/** @brief Vypocitej materialovou rovnovahu */
int game_calculate_material_balance(int *white_material, int *black_material);
/** @brief Ziskej textovy retezec material balance */
void game_get_material_string(char *buffer, size_t buffer_size);
/** @brief Check if the king is in chess */
bool game_is_king_in_check(player_t player);
/** @brief Check if the player has legal moves */
bool game_has_legal_moves(player_t player);
/** @brief Overi podminky konce hry */
game_state_t game_check_end_game_conditions(void);

// ============================================================================
// EVENT MATRIX PROCESSED
// ============================================================================

/**
 * @brief Highlight all moving pieces of the current player
 *
 * Display a soft yellow on every piece that can move.
 */
void game_highlight_movable_pieces(void);

// ============================================================================
// CASTLING ANIMATION SYSTEM
// ============================================================================

/**
 * @brief Check if dewdrop animation is active
 *
 * @return true if it is waiting for the turn of the dew animation
 */
bool game_is_castle_animation_active(void);

/**
 * @brief Check if dew is expected
 *
 * @return true if the king is up and about to rosa
 */
bool game_is_castling_expected(void);

/** King is on g1/c1/g8/c8, or a castle move is waiting for its rook. */
bool game_castling_is_in_progress(void);

/** Hall saw the king land on a castle square before the rook finished. */
void game_castling_note_king_placed(bool placed);

/**
 * @brief Complete the dewdrop animation when moving
 *
 * @param from_row The source rows of the vehicle (0-7)
 * @param from_col The source column of the carrier (0-7)
 * @param to_row Destination rows (0-7)
 * @param to_col The destination column of the carriage (0-7)
 * @return true if the rosa was completed successfully
 */
bool game_complete_castle_animation(uint8_t from_row, uint8_t from_col,
                                    uint8_t to_row, uint8_t to_col);

/**
 * @brief Start looping the rope animation for the dewdrop
 */
void game_start_repeating_rook_animation(void);

/**
 * @brief Zastav opakovanou animaci veze
 */
void game_stop_repeating_rook_animation(void);

/**
 * @brief Process the DROP command (DN)
 *
 * @param cmd Drop command with position
 */
void game_process_drop_command(const game_cmd_t *cmd);

/**
 * @brief Process the PICKUP display (UP)
 */
void game_process_pickup_command(const game_cmd_t *cmd);

/**
 * @brief Process the CASTLE statement
 */
void game_process_castle_command(const game_cmd_t *cmd);

/**
 * @brief Process the PROMOTE command
 */
void game_process_promote_command(const game_cmd_t *cmd);

/**
 * @brief Timer callback pro opakovanou animaci veze
 *
 * @param xTimer Handle timeru
 */
void rook_animation_timer_callback(TimerHandle_t xTimer);

// ============================================================================
// ROZSIRENY SMART ERROR HANDLING
// ============================================================================

/**
 * @brief Zvyrazni neplatnou cilovou oblast cervenou LED
 *
 * @param row Radek neplatneho cile (0-7)
 * @param col Sloupec neplatneho cile (0-7)
 */
void game_highlight_invalid_target_area(uint8_t row, uint8_t col);

/**
 * @brief Highlight legal moves for one piece
 *
 * @param[in] row Rank index (0-7)
 * @param[in] col File index (0-7)
 */
void game_highlight_valid_moves_for_piece(uint8_t row, uint8_t col);

// ============================================================================
// ENHANCED CASTLING SYSTEM FEATURES
// ============================================================================

/**
 * @brief Display the LED guide for the cable pull during the rosade
 */
void game_show_castling_rook_guidance();

/**
 * @brief Show an animation of the finished dewdrop
 */
void show_castling_completion_animation();

/**
 * @brief Display a flashing red LED for an invalid move error
 *
 * @param error_row Row invalid position (0-7)
 * @param error_col Invalid position column (0-7)
 */
void game_show_invalid_move_error_with_blink(uint8_t error_row,
                                             uint8_t error_col);

/** Reed-style error lock and red blink without a command reply (Hall path). */
void game_finish_rejected_drop_no_reply(uint8_t from_row, uint8_t from_col,
                                        uint8_t to_row, uint8_t to_col,
                                        piece_t piece);

// ============================================================================
// INTEGRACE TIMER SYSTEMU
// ============================================================================

/**
 * @brief Export the timer state to a JSON string
 *
 * @param[out] buffer Output buffer for JSON
 * @param size Buffer size
 * @return ESP_OK on success
 */
esp_err_t game_get_timer_json(char *buffer, size_t size);

/**
 * @brief Start the timer for the current player's turn
 *
 * @param is_white_turn Is the white on turn?
 * @return ESP_OK on success
 */
esp_err_t game_start_timer_move(bool is_white_turn);

/**
 * @brief End the timer for the turn
 *
 * @return ESP_OK on success
 */
esp_err_t game_end_timer_move(void);

/**
 * @brief Pause the game timer
 *
 * @return ESP_OK on success
 */
esp_err_t game_pause_timer(void);

/**
 * @brief Reset game timer
 *
 * @return ESP_OK on success
 */
esp_err_t game_resume_timer(void);

/**
 * @brief Reset the game timer
 *
 * @return ESP_OK on success
 */
esp_err_t game_reset_timer(void);

/**
 * Pause a running clock for an illegal move or physical restore.
 * No-op when the clock is already stopped or the user paused it.
 * Sets paused_by_error_recovery and bumps state_version.
 */
void game_timer_pause_for_error_recovery(void);

/**
 * Resume only a clock that error recovery paused.
 * A manual pause leaves the clock stopped.
 */
void game_timer_resume_after_error_recovery(void);

/** True while the clock is stopped because of error recovery, not the user. */
bool game_timer_paused_by_error_recovery(void);

/** User pause or resume takes ownership. Error recovery must not resume over it. */
void game_timer_note_user_clock_control(void);

/**
 * @brief Get the player's remaining time
 *
 * @param is_white_turn Is the white on turn?
 * @return The remaining time in milliseconds
 */
uint32_t game_get_remaining_time(bool is_white_turn);

/**
 * @brief Initialize the timer system in the game task
 *
 * @return ESP_OK on success
 */
esp_err_t game_init_timer_system(void);

/**
 * @brief Process timer commands from the queue
 *
 * @param cmd Game command with timer operation
 * @return ESP_OK on success
 */
esp_err_t game_process_timer_command(const game_cmd_t *cmd);

/**
 * @brief Handle the timeout
 *
 * @return ESP_OK on success
 */
esp_err_t game_handle_time_expiration(void);

/**
 * @brief Update the timer display and verify the warning
 *
 * @return ESP_OK on success
 */
esp_err_t game_update_timer_display(void);

/**
 * @brief Verify if the timer is active
 *
 * @return true if the timer is active
 */
bool game_is_timer_active(void);

/**
 * @brief Return true when a promotion is waiting
 *
 * @param player Player (PLAYER_WHITE or PLAYER_BLACK)
 * @return true when that player still has to choose a promotion piece
 */
bool game_is_promotion_available(player_t player);

// ============================================================================
// INITIAL POSITION MONITORING SETUP
// ============================================================================

/**
 * @brief Sets the initial position watch
 *
 * @param enabled true to enable, false to disable
 */
void game_set_starting_position_check(bool enabled);

/**
 * @brief Returns the initial position guard status
 *
 * @return true if watchdog is on, false otherwise
 */
bool game_get_starting_position_check(void);

typedef struct {
  uint8_t id;
  uint8_t difficulty;
  const char *title;
  const char *teaser;
  const char *fen;
  const char *solution_from;
  const char *solution_to;
} game_puzzle_definition_t;

/**
 * @brief Return the halfmove clock used by the fifty-move rule.
 * @return Halfmoves since the last pawn move or capture.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
uint32_t game_get_fifty_move_counter(void);
/**
 * @brief Store the halfmove clock. Values above 65535 are later saturated in `position_t`.
 * @param[in] value New halfmove count.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_set_fifty_move_counter(uint32_t value);
/**
 * @brief Map a piece to its FEN character.
 * @param[in] piece Engine piece.
 * @return FEN letter, or a space for an empty square.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
char piece_to_char(piece_t piece);
/**
 * @brief Reset the task watchdog for `game_task` when it is already subscribed.
 * @return ESP_OK, or the watchdog error. Not subscribed is not fatal.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
esp_err_t game_task_wdt_reset_safe(void);
/**
 * @brief Ask `led_task` to play the end-of-game animation.
 * @param[in] winner Side that won.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_trigger_victory_animation(player_t winner);
/**
 * @brief Apply the promotion piece selected by a button.
 * @param[in] button_id Promotion button id.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_process_promotion_button(uint8_t button_id);
/**
 * @brief Replace the pending pawn with the chosen piece and finish the turn.
 * @param[in] choice Promotion piece.
 * @return true when a promotion was pending.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_execute_promotion(promotion_choice_t choice);
/**
 * @brief Switch side after a promotion choice has been written.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_promotion_finish_turn(void);
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
/**
 * @brief Refresh the Hall snapshot when a promotion is still waiting.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_promotion_sync_hall_if_pending(void);
#endif
/**
 * @brief Remember the pawn that en passant captured and that must still be lifted.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_ep_capture_arm(uint8_t row, uint8_t col);
/**
 * @brief Clear the en-passant prompt once that pawn has left the board.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_ep_capture_service(void);
/**
 * @brief Return true when this square is the en-passant pawn that must be lifted.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @return true for that square.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_ep_capture_is_victim(uint8_t row, uint8_t col);
/**
 * @brief Write the square of the en-passant pawn that is still on the board.
 * @param[out] row Rank index, 0 = rank 1.
 * @param[out] col File index, 0 = file a.
 * @return true when a victim square is armed. `row` and `col` are outputs.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_ep_capture_victim_square(uint8_t *row, uint8_t *col);
/**
 * @brief Forget any armed en-passant capture.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_ep_capture_reset(void);
/**
 * @brief Append a captured piece to the session list (cap 16).
 * @param[in] piece Engine piece.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_add_captured_piece(piece_t piece);
/**
 * @brief Update win/draw counters for this result.
 * @param[in] result_type How the game ended.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_update_endgame_statistics(game_result_type_t result_type);
/**
 * @brief Print the end-game report on the log/UART path.
 * @param[in] result_type How the game ended.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_print_endgame_report_uart(game_result_type_t result_type);
/**
 * @brief Sample the material balance into the advantage history.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_record_material_advantage(void);
/**
 * @brief Return true when a check may play the check animation.
 * @return true when the guidance level allows it.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_led_guidance_show_check_anim(void);
/**
 * @brief Fill the legal-move buffer for one side.
 * @param[in] player `PLAYER_WHITE` or `PLAYER_BLACK`.
 * @return Number of legal moves stored.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
uint32_t game_generate_legal_moves(player_t player);
/**
 * @brief Return true when a session mode must not sit under the matrix guard.
 * @return true when the guard should abort instead of pausing.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_task_squares_guard_mode_conflict_active(void);
/**
 * @brief Stop accepting moves while the matrix guard is paused.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_task_squares_guard_freeze_move_flow(void);
/**
 * @brief Scan the last ranks for a pawn that still needs a piece.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_check_promotion_needed(void);
/**
 * @brief Bump the session revision so web and BLE clients refresh.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_bump_revision_and_notify(void);
/**
 * @brief Return true when the logical board is the standard start.
 * @return true for the start position.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_is_board_in_starting_position(void);
/**
 * @brief Light squares whose pieces are missing during setup.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_show_missing_pieces_led(void);
/**
 * @brief Clear the logical board after a full physical reset.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_apply_empty_logical_board_after_full_reset(void);
const game_puzzle_definition_t *game_get_puzzle_definition(uint8_t puzzle_id);
/**
 * @brief Return true when the sensors match this FEN's occupancy.
 * @param[in] fen NUL-terminated FEN. Not retained.
 * @return true on a match. `fen` is not retained.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_puzzle_physical_matches_fen(const char *fen);
const char *game_puzzle_feedback_key(void);
const char *game_puzzle_feedback_message(void);
/**
 * @brief Return true when row and column are inside 0..7.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @return true for an on-board square.
 */
bool game_is_valid_square(int row, int col);
/**
 * @brief Return true when the piece belongs to the player.
 * @param[in] piece Engine piece.
 * @param[in] player `PLAYER_WHITE` or `PLAYER_BLACK`.
 * @return true for that side's piece.
 */
bool game_is_own_piece(piece_t piece, player_t player);
/**
 * @brief Stop the invalid-move blink.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_stop_error_blink(void);
/**
 * @brief Advance the king-hold resignation timer. Called from the game loop.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void resignation_tick(void);
/**
 * @brief Handle a queued promotion choice.
 * @param[in] cmd Queued command. NULL is ignored.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_process_promotion_command(const game_cmd_t *cmd);
/**
 * @brief Handle a hint requested by the app.
 * @param[in] cmd Queued command. NULL is ignored.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_process_web_hint(const game_cmd_t *cmd);
/**
 * @brief Light the square that is waiting for a promotion piece.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_update_promotion_anchor_led(void);
void game_cmd_reply(const char *message, bool is_error,
                    QueueHandle_t response_queue);
/**
 * @brief Return true when the command came from the matrix, not from UART or HTTP.
 * @param[in] cmd Queued command. NULL is ignored.
 * @return true for a sensor command (NULL reply queue).
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_cmd_is_squares_origin(const game_cmd_t *cmd);
/**
 * @brief Return true when a lift may light legal destinations.
 * @return true when the guidance level allows destinations.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_led_guidance_show_destinations(void);
/**
 * @brief Return true when movable pieces may be shown in yellow.
 * @return true when the guidance level allows it.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_led_guidance_show_movable_yellow(void);
/**
 * @brief Start the ten-second king-hold resignation for one side.
 * @param[in] player `PLAYER_WHITE` or `PLAYER_BLACK`.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void resignation_start(player_t player, uint8_t row, uint8_t col);
/**
 * @brief Stop the resignation timer.
 * @param[in] finalize true commits the resignation; false cancels it.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void resignation_stop(bool finalize);
/**
 * @brief Clear the guided-capture prompt.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_reset_guided_capture_state(void);
/**
 * @brief Light the capture the player is being asked to finish.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_show_guided_capture_leds(void);
/**
 * @brief Return true when a chess clock is running for this session.
 * @return true when the timer system is active.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_timer_is_enabled(void);


/* Session fields are static in the .c file that owns them. Other files call the accessor. */
#define GAME_TASK_MAX_CAPTURED_PIECES 16
#define GAME_TASK_MAX_ADVANTAGE_HISTORY 200
typedef struct {
  bool pending;
  uint8_t square_row;
  uint8_t square_col;
  player_t player;
} game_task_promotion_state_t;
typedef enum {
  ENDGAME_REASON_CHECKMATE = 0,
  ENDGAME_REASON_CHECKMATE_EN_PASSANT = 1,
  ENDGAME_REASON_CHECKMATE_CASTLING = 2,
  ENDGAME_REASON_CHECKMATE_PROMOTION = 3,
  ENDGAME_REASON_CHECKMATE_DISCOVERED = 4,
  ENDGAME_REASON_STALEMATE = 10,
  ENDGAME_REASON_50_MOVE = 11,
  ENDGAME_REASON_REPETITION = 12,
  ENDGAME_REASON_INSUFFICIENT = 13,
  ENDGAME_REASON_TIMEOUT = 20,
  ENDGAME_REASON_RESIGNATION = 21,
  ENDGAME_REASON_AGREEMENT = 22
} endgame_reason_t;
typedef enum {
  LAST_MOVE_NORMAL = 0,
  LAST_MOVE_EN_PASSANT = 1,
  LAST_MOVE_CASTLING = 2,
  LAST_MOVE_PROMOTION = 3,
  LAST_MOVE_DISCOVERED = 4
} last_move_type_t;
typedef struct {
  bool has_invalid_piece;
  uint8_t invalid_row;
  uint8_t invalid_col;
  uint8_t original_valid_row;
  uint8_t original_valid_col;
  piece_t piece_type;
  bool waiting_for_move_correction;
  uint8_t error_count;
} game_task_error_recovery_t;
typedef struct {
  bool active;
  player_t player;
  uint8_t king_row;
  uint8_t king_col;
  TimerHandle_t main_timer;
  TimerHandle_t animation_timer;
  uint64_t start_time_ms;
  uint8_t last_countdown_sec;
} king_resignation_state_t;
typedef enum {
  PUZZLE_FEEDBACK_NONE = 0,
  PUZZLE_FEEDBACK_WRONG = 1,
  PUZZLE_FEEDBACK_SOLVED = 2,
  PUZZLE_FEEDBACK_ILLEGAL = 3,
  PUZZLE_FEEDBACK_OPPONENT = 4,
  PUZZLE_FEEDBACK_READY = 5
} puzzle_feedback_t;

game_task_promotion_state_t *game_state_promotion_state(void);
SemaphoreHandle_t *game_state_promotion_mutex(void);
bool *game_state_s_uart_move_immediate_promotion(void);
promotion_choice_t *game_state_s_uart_move_immediate_promotion_piece(void);
uint32_t *game_state_total_games(void);
uint32_t *game_state_white_wins(void);
uint32_t *game_state_black_wins(void);
uint32_t *game_state_draws(void);
bool *game_state_endgame_report_requested(void);
endgame_reason_t *game_state_current_endgame_reason(void);
last_move_type_t *game_state_last_move_type(void);
uint32_t *game_state_game_start_time(void);
uint32_t *game_state_last_move_time(void);
uint32_t *game_state_white_time_total(void);
uint32_t *game_state_black_time_total(void);
uint32_t *game_state_white_moves_count(void);
uint32_t *game_state_black_moves_count(void);
uint32_t *game_state_white_captures(void);
uint32_t *game_state_black_captures(void);
uint32_t *game_state_white_checks(void);
uint32_t *game_state_black_checks(void);
uint32_t *game_state_white_castles(void);
uint32_t *game_state_black_castles(void);
piece_t *game_state_white_captured_pieces(void);
piece_t *game_state_black_captured_pieces(void);
uint32_t *game_state_white_captured_count(void);
uint32_t *game_state_black_captured_count(void);
uint32_t *game_state_white_captured_index(void);
uint32_t *game_state_black_captured_index(void);
int8_t *game_state_material_advantage_history(void);
uint32_t *game_state_advantage_history_count(void);
game_state_t *game_state_game_result(void);
game_result_type_t *game_state_current_result_type(void);
game_task_error_recovery_t *game_state_error_recovery_state(void);
king_resignation_state_t *game_state_resignation_state(void);
bool *game_state_puzzle_active(void);
bool *game_state_puzzle_setup_active(void);
uint8_t *game_state_puzzle_setup_id(void);
uint8_t *game_state_puzzle_active_id(void);
uint8_t *game_state_puzzle_solution_from_row(void);
uint8_t *game_state_puzzle_solution_from_col(void);
uint8_t *game_state_puzzle_solution_to_row(void);
uint8_t *game_state_puzzle_solution_to_col(void);
puzzle_feedback_t *game_state_puzzle_feedback(void);
bool *game_state_board_setup_tutorial_active(void);
uint32_t *game_state_game_state_revision(void);
bool *game_state_auto_new_game_blocked_until_move(void);
bool *game_state_auto_new_game_in_starting_position(void);
uint32_t *game_state_auto_new_game_timer_start(void);
bool *game_state_auto_new_game_triggered(void);
bool *game_state_starting_position_check_enabled(void);
const char **game_state_piece_symbols(void);
const int8_t (*game_state_knight_moves(void))[2];

#ifdef __cplusplus
}
#endif

#endif // GAME_TASK_H
