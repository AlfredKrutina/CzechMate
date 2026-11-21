/**
 * @file game_move_validate.h
 * @brief Move validation (internal to game_task component).
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Move validation (internal to game_task component).
 */

#ifndef GAME_MOVE_VALIDATE_H
#define GAME_MOVE_VALIDATE_H

#include "chess_types.h"
#include <stdbool.h>

/**
 * @brief Return true when that side's king is attacked.
 * @param[in] player `PLAYER_WHITE` or `PLAYER_BLACK`.
 * @return true when the king is in check.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_is_king_in_check(player_t player);

#endif /* GAME_MOVE_VALIDATE_H */
