/**
 * @file position_internal.h
 * @brief Helpers shared inside chess_core. Not a public header.
 *
 * @details Private to chess_core. The two accessors return the static buffers documented on `position.h`.
 */

#ifndef POSITION_INTERNAL_H
#define POSITION_INTERNAL_H

#include "position.h"

#include <stdbool.h>

/**
 * @brief Return true when `by_white` attacks this square.
 * @param[in] board[8][8 See @brief.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @param[in] by_white Nonzero when the attackers are white.
 * @return true when the square is attacked.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
bool position_sq_attacked(const uint8_t board[8][8], int row, int col, int by_white);
/**
 * @brief Return true when `side` has its king attacked.
 * @param[in] p Position buffer. Caller-owned.
 * @param[in] side 0 white, 1 black.
 * @return true when that king is in check.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
bool position_mover_in_check(const position_t *p, uint8_t side);
/**
 * @brief Return true when `side` to move has at least one legal move.
 * @param[in] p Position buffer. Caller-owned.
 * @return true when a legal move exists. Uses `s_core_trial` via `position_legal`.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
bool position_has_legal_move(const position_t *p);

/* trial: FEN parse, position_legal, repetition replay (those calls are not nested).
 * apply: position_apply only. position_legal holds trial across that call. */
position_t *position_core_trial(void);
position_t *position_core_apply(void);

#endif /* POSITION_INTERNAL_H */
