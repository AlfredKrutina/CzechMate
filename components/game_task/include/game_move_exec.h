/**
 * @file game_move_exec.h
 * @brief Move execution (internal to game_task component).
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Move execution (internal to game_task component).
 */

#ifndef GAME_MOVE_EXEC_H
#define GAME_MOVE_EXEC_H

#include "chess_types.h"
#include <stdbool.h>

/**
 * @brief Detect check, checkmate, stalemate, and the draw rules for the side to move.
 * @param[in] player `PLAYER_WHITE` or `PLAYER_BLACK`.
 * @return Resulting `game_state_t`.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
game_state_t game_analyze_position(player_t player);
/**
 * @brief Apply an extended move, including castling and promotion bookkeeping.
 * @param[in,out] move Move record. Not retained.
 * @return true when the move was applied. `move` is updated in place.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_execute_move_enhanced(chess_move_extended_t *move);

#endif /* GAME_MOVE_EXEC_H */
