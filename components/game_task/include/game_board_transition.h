/**
 * @file game_board_transition.h
 * @brief Apply board machine output via position_t and post-move hooks.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Apply board machine output via position_t and post-move hooks.
 */

#ifndef GAME_BOARD_TRANSITION_H
#define GAME_BOARD_TRANSITION_H

#include "game_board_machine.h"
#include "chess_types.h"

#include <stdbool.h>
#include <stdint.h>

typedef enum {
  GAME_BOARD_MOVE_QUIET = 0,
  GAME_BOARD_MOVE_CAPTURE,
  GAME_BOARD_MOVE_EN_PASSANT,
  GAME_BOARD_MOVE_CASTLE_KING,
  GAME_BOARD_MOVE_CASTLE_ROOK,
  GAME_BOARD_MOVE_PROMO_ENTRY,
} game_board_move_class_t;

/**
 * @brief Clear the physical board machine.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_board_transition_reset(void);

/**
 * @brief Tell the board machine and the active mode that a square was lifted.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_board_on_lift_square(uint8_t row, uint8_t col);

board_machine_out_t game_board_on_drop_squares(uint8_t from_row, uint8_t from_col,
                                             uint8_t to_row, uint8_t to_col,
                                             bool has_from);

/**
 * @brief Classify a committed move for LED and history side effects.
 * @param[in] move Move record. Not retained.
 * @return Move class, including promotion entry.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
game_board_move_class_t game_board_classify_move(const chess_move_t *move);

bool game_board_apply_machine_move(const board_machine_out_t *out,
                                   chess_move_t *move_out);

/**
 * @brief Replace the pawn that is waiting on the promotion rank.
 * @param[in] piece_char Promotion letter `q`, `r`, `b`, or `n`.
 * @return true when the piece letter is accepted.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_board_apply_promotion_piece(char piece_char);

/**
 * @brief Run the reject path after an illegal drop.
 * @param[in] to_row Destination rank, 0 = rank 1.
 * @param[in] to_col Destination file, 0 = file a.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_board_run_after_reject(uint8_t to_row, uint8_t to_col);

/**
 * @brief Return the engine piece on a square.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @return Piece, or empty when the square is off-board.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
piece_t game_board_piece_at(uint8_t row, uint8_t col);

/**
 * @brief Put the pawn back and keep the side that must still choose a piece.
 * @return true when a promotion was pending.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_board_undo_promotion_choice(void);

/**
 * @brief Apply a UART castling move on the logical position.
 * @param[in] kingside true is O-O; false is O-O-O.
 * @return true when castling is legal.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_board_apply_uart_castle(bool kingside);

/**
 * @brief Apply a UART promotion on the named square.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @param[in] piece_char Promotion letter `q`, `r`, `b`, or `n`.
 * @return true when the square holds a pawn on the last rank.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_board_apply_uart_promotion(uint8_t row, uint8_t col, char piece_char);

#endif /* GAME_BOARD_TRANSITION_H */
