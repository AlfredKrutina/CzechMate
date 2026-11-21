/**
 * @file game_hall_hand.h
 * @brief Lift list for reed switches and UART up/dn.
 *
 * Hall play does not decide from this list. The physical snapshot does.
 * A Hall drop must not rename a held piece from one reading.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Lift list for reed switches and UART up/dn.
 */
#ifndef GAME_HALL_HAND_H
#define GAME_HALL_HAND_H

#include "sdkconfig.h"
#include "chess_types.h"
#include <stdbool.h>
#include <stdint.h>

#define GAME_HALL_HAND_MAX 4

/**
 * @brief Drop every lifted piece and the last captured piece.
 * @note Hall hand only. Runs in `game_task`. The list is not the legal position.
 */
void game_hall_hand_reset(void);
/**
 * @brief Record a lift. Capacity is `GAME_HALL_HAND_MAX` (4).
 * @param[in] piece Engine piece.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @return false when the list is full or the piece is empty.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
bool game_hall_hand_push(piece_t piece, uint8_t row, uint8_t col);
/**
 * @brief Return how many pieces are currently in hand.
 * @return Count from 0 to 4.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
int game_hall_hand_count(void);
/**
 * @brief Copy one hand slot into the caller's outputs.
 * @param[in] index Zero-based slot.
 * @param[in] piece Engine piece.
 * @param[out] row Rank index, 0 = rank 1.
 * @param[out] col File index, 0 = file a.
 * @return false when `index` is out of range. `piece`, `row`, and `col` are outputs.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
bool game_hall_hand_get(int index, piece_t *piece, uint8_t *row, uint8_t *col);
/**
 * @brief Remove one hand slot.
 * @param[in] index Zero-based slot.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_hall_hand_remove_at(int index);
/**
 * @brief Remove the hand slot that was lifted from this square.
 * @param[in] row Rank index, 0 = rank 1.
 * @param[in] col File index, 0 = file a.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_hall_hand_remove_origin(uint8_t row, uint8_t col);
/**
 * @brief Relabel a hand slot after a Hall reading.
 * @param[in] index Zero-based slot.
 * @param[in] piece Engine piece.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_hall_hand_set_piece(int index, piece_t piece);
/**
 * @brief Remember the piece most recently captured.
 * @param[in] piece Engine piece.
 * @note Runs in `game_task` (stack `GAME_TASK_STACK_SIZE`, 6 KB). Session globals belong to that task; another task must hold `game_mutex`.
 */
void game_hall_hand_note_captured(piece_t piece);
/**
 * @brief Return the piece most recently captured.
 * @return Captured piece, or empty.
 * @note Runs in `game_task`. Read-only. Hold `game_mutex` if called from another task.
 */
piece_t game_hall_hand_last_captured(void);

#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL

typedef enum {
  GAME_HALL_PICK_NONE = 0,
  GAME_HALL_PICK_OK = 1,
} game_hall_pick_status_t;

typedef struct {
  int index;
  piece_t piece;
  uint8_t row;
  uint8_t col;
  bool corrected;    /* hand slot relabeled from a plausible Hall reading */
  bool contradicted; /* reading matches nothing plausible; piece is rule fallback */
  bool sensor_hit;   /* type+color named this slot; false when rules chose it */
} game_hall_pick_t;

/**
 * Choose which held piece landed on (to_row, to_col).
 * Unknown or unusable readings stay on the rules: own origin, then a legal
 * destination, then the newest lift. King and queen share one magnet band.
 */
game_hall_pick_status_t game_hall_hand_pick_drop(uint8_t to_row, uint8_t to_col,
                                                game_hall_pick_t *out);

#endif /* CONFIG_CHESS_MATRIX_INPUT_I2C_HALL */

#endif
