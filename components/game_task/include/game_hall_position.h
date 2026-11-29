/**
 * @file game_hall_position.h
 * @brief Last legal position compared with the live Hall snapshot.
 *
 * Hall only. board[][] stays the last legal position. Moves, takeback, and
 * restore are decided from that diff. Pickup and drop events do not commit.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Last legal position compared with the live Hall snapshot.
 */
#ifndef GAME_HALL_POSITION_H
#define GAME_HALL_POSITION_H

#include "sdkconfig.h"
#include "chess_types.h"
#include <stdbool.h>
#include <stdint.h>

#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL

typedef enum {
  GAME_HALL_POS_EQUAL = 0,
  GAME_HALL_POS_ONE_LEGAL,
  GAME_HALL_POS_PREVIOUS,
  GAME_HALL_POS_CAPTURE_PARTIAL,
  GAME_HALL_POS_EP_PARTIAL,
  GAME_HALL_POS_CASTLE_PARTIAL,
  GAME_HALL_POS_MOVE_PARTIAL,
  GAME_HALL_POS_RESTORE,
} game_hall_pos_class_t;

/** Copy board[][] into the last-legal snapshot. Call after a real position change. */
void game_hall_snapshot_last_valid(void);

/** Drop rook-first convert and the castle-partial guide. */
void game_hall_position_clear_castle_wait(void);

/**
 * True when occupancy matches and no settled reading contradicts expected.
 * Empty type, unsettled readings, and the shared king/queen band do not fail.
 * No I2C. False when readings are not usable or expected is NULL.
 */
bool game_hall_positions_equal(const piece_t expected[8][8]);

/** True when live Hall sensors match the last legal snapshot. */
bool game_hall_sensors_match_last_valid(void);

/** Squares that differ from the snapshot, capped so callers can stop early. */
int game_hall_position_mismatch_count(void);

/**
 * Classify the cached sensors. One legal move commits only after the
 * occupancy stays still. A single lifted own piece gets destination LEDs
 * on the first diff. Does not read the pickup/drop queue.
 */
void game_hall_position_service(void);

/**
 * Matrix pickup/drop woke the game task. Record an identity hint and
 * classify now so a single lift can light destinations in this command.
 */
void game_hall_position_on_matrix_event(const game_cmd_t *cmd);

/** True while lift or restore LEDs own the board. Idle redraw must wait. */
bool game_hall_position_blocks_idle_leds(void);

/** Next idle refresh may paint even while restore or chaos still owns the class. */
void game_hall_position_arm_idle_handover(void);

/** Defer idle movable-hint repaint until Hall readings stabilize. */
void game_hall_position_mark_idle_repaint_pending(void);

/** Clear a pending idle repaint (successful idle refresh calls this). */
void game_hall_position_clear_idle_repaint_pending(void);

/**
 * Scrambled board during play. Hold the clock and show the restore guide
 * until the sensors match the last legal position. No-op outside an active game.
 */
void game_hall_position_enter_chaos_restore(void);

/** True while the scramble guide is waiting for the last legal position. */
bool game_hall_position_in_chaos_restore(void);

/** User clock command owns the pause. Do not resume it when a takeback hold ends. */
void game_hall_note_user_clock_control(void);

/**
 * GCMD_MOVE is about to commit logically. Keep the pre-move Hall snapshot
 * until the pieces actually move.
 */
void game_hall_remote_defer_snapshot(bool defer);

/** True while that remote commit must not refresh the Hall snapshot. */
bool game_hall_remote_snapshot_deferred(void);

/**
 * After a remote move. Guidance stays up while Hall occupancy differs.
 * @return true when the from/to guide owns the board.
 */
bool game_hall_remote_move_finish(uint8_t from_row, uint8_t from_col,
                                  uint8_t to_row, uint8_t to_col, bool capture);

/** True until Hall matches the post-move position, or a snapshot clears it. */
bool game_hall_remote_move_waiting(void);

/**
 * Hold a legal AI move until Hall shows it. Does not call game_execute_move.
 * @return false when @p move is NULL.
 */
bool game_hall_defer_ai_move(const chess_move_t *move, char promotion);

/** Drop a deferred AI move (new game, FEN, reset, undo, snapshot). */
void game_hall_clear_deferred_ai(void);

/** @return true while a deferred AI move is waiting, and write from/to. */
bool game_hall_deferred_ai_notation(char from[4], char to[4]);

#endif /* CONFIG_CHESS_MATRIX_INPUT_I2C_HALL */

#ifndef CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
static inline void game_hall_note_user_clock_control(void) {}
static inline void game_hall_remote_defer_snapshot(bool defer) { (void)defer; }
static inline bool game_hall_remote_snapshot_deferred(void) { return false; }
static inline bool game_hall_remote_move_finish(uint8_t from_row, uint8_t from_col,
                                                uint8_t to_row, uint8_t to_col,
                                                bool capture) {
  (void)from_row;
  (void)from_col;
  (void)to_row;
  (void)to_col;
  (void)capture;
  return false;
}
static inline bool game_hall_remote_move_waiting(void) { return false; }
static inline bool game_hall_defer_ai_move(const chess_move_t *move,
                                           char promotion) {
  (void)move;
  (void)promotion;
  return false;
}
static inline void game_hall_clear_deferred_ai(void) {}
static inline bool game_hall_deferred_ai_notation(char from[4], char to[4]) {
  (void)from;
  (void)to;
  return false;
}
#endif

#endif /* GAME_HALL_POSITION_H */
