/**
 * @file game_gesture.h
 * @brief Game-task side of the V2 button: mode commit, new game, pairing, sleep.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Game-task side of the V2 button: mode commit, new game, pairing, sleep.
 */
#ifndef GAME_GESTURE_H
#define GAME_GESTURE_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * @brief Apply a finished button gesture: lamp commit, new game, pairing, or sleep.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_gesture_poll(void);

/** Drop a pending post-sweep new-game start. Safe if none is armed. */
void game_gesture_cancel_new_game_dwell(void);

/** Outward lamp wave, then commit HA mode. Same picture as the button. */
void game_gesture_request_lamp_wave(void);

/** Inward wave that shrinks the current lamp color to black, then leaves the lamp off. */
void game_gesture_request_lamp_off_wave(void);

/** Drop a pending lamp-off or lamp-mode wave so a game frame can own the strip. */
void game_gesture_release_lamp_hold(void);

/** Live animation show. Nothing is stored; it ends on reset, stop, or a piece move. */
void game_demo_show_set(bool on);
/**
 * @brief Return true while the live demo animation is running.
 * @return true while the show is on.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_demo_show_active(void);

#ifdef __cplusplus
}
#endif

#endif /* GAME_GESTURE_H */
