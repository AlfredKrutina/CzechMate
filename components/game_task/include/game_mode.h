/**
 * @file game_mode.h
 * @brief One active session mode: puzzle, opening, tutorial, or guard.
 *
 * NULL means the board plays as it does with no mode installed.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. One active session mode: puzzle, opening, tutorial, or guard.
 */

#ifndef GAME_MODE_H
#define GAME_MODE_H

#include "position.h"

#include <stdbool.h>
#include <stdint.h>

typedef struct game_mode {
  void (*on_lift)(const position_t *pos, uint8_t square);
  void (*on_drop)(const position_t *pos, uint8_t from, uint8_t to, bool has_from);
  void (*on_move_applied)(const position_t *pos, position_move_t mv);
  void (*leds)(const position_t *pos);
} game_mode_t;

/**
 * @brief Install the active session mode. NULL restores ordinary play.
 * @param[in] mode Mode vtable. Not copied; the caller keeps it alive. NULL clears.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_mode_set(const game_mode_t *mode);
/**
 * @brief Return the active mode vtable.
 * @return NULL when no mode is installed.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
const game_mode_t *game_mode_current(void);

/** Drop `mode` if it is active or waiting under the guard. */
void game_mode_clear(const game_mode_t *mode);

/** Guard becomes the only active mode and keeps the previous one. */
void game_mode_suspend_for(const game_mode_t *mode);
/**
 * @brief Restore the mode that was saved under the matrix guard.
 * @param[in] mode Mode vtable. Not copied; the caller keeps it alive. NULL clears.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_mode_resume(const game_mode_t *mode);

/** on_drop asks the board machine to reject this drop. */
void game_mode_reject_drop(void);
/**
 * @brief Return and clear the mode's request to reject this drop.
 * @return true when the mode asked for a reject.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_mode_take_drop_reject(void);

/**
 * @brief Call the active mode's lift hook. NULL hooks are skipped.
 * @param[in] pos Position to read. Not modified by a mode hook.
 * @param[in] square Square 0..63, a1 = 0, rank-major.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_mode_call_lift(const position_t *pos, uint8_t square);
/**
 * @brief Call the active mode's drop hook.
 * @param[in] pos Position to read. Not modified by a mode hook.
 * @param[in] from Source square 0..63.
 * @param[in] to Destination square 0..63.
 * @param[in] has_from true when the drop names a source square.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_mode_call_drop(const position_t *pos, uint8_t from, uint8_t to,
                         bool has_from);
/**
 * @brief Call the active mode after a move was applied.
 * @param[in] pos Position to read. Not modified by a mode hook.
 * @param[in] mv Move under test.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_mode_call_move_applied(const position_t *pos, position_move_t mv);
/**
 * @brief Call the active mode's LED hook.
 * @param[in] pos Position to read. Not modified by a mode hook.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_mode_call_leds(const position_t *pos);

#endif /* GAME_MODE_H */
