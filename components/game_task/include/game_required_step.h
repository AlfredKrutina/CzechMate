/**
 * @file game_required_step.h
 * @brief Mandatory physical steps: persistent LEDs and idle timeout.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Mandatory physical steps: persistent LEDs and idle timeout.
 */

#ifndef GAME_REQUIRED_STEP_H
#define GAME_REQUIRED_STEP_H

#include <stdbool.h>
#include <stdint.h>

/**
 * @brief Drop the mandatory physical step and its LEDs.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_required_step_clear(void);
/**
 * @brief Repaint the mandatory step if one is active.
 * @note Runs in `game_task`. Posts a game event for `led_task`. Does not write WS2812 pixels in this task.
 */
void game_required_step_refresh(void);
/**
 * @brief Expire a mandatory step that has been idle too long.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_required_step_service(void);
/**
 * @brief Return true when a mandatory step owns the LEDs and restore must wait.
 * @return true while that step is showing.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_required_step_blocks_restore(void);

#endif /* GAME_REQUIRED_STEP_H */
