/**
 * @file position.h
 * @brief Standalone chess position. No FreeRTOS, LED, queues, or game_task.
 *
 * @details Standalone chess rules. No FreeRTOS, LED, or queue. Two static `position_t` buffers live in this component: `s_core_trial` (FEN parse, legality, repetition) and `s_core_apply` (apply scratch). They are not reentrant and must be used only from `game_task`, without nesting. History keeps at most 200 plies; older plies are dropped, so undo and threefold repetition cannot see them. A last-rank pawn move with `POS_PROMO_NONE` is accepted, leaves the pawn in place, and does not switch side: that is the promotion-entry state.
 */

#ifndef POSITION_H
#define POSITION_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Numeric values match piece_t so a publish can copy board bytes. */
typedef enum {
  POS_EMPTY = 0,
  POS_WHITE_PAWN = 1,
  POS_WHITE_KNIGHT = 2,
  POS_WHITE_BISHOP = 3,
  POS_WHITE_ROOK = 4,
  POS_WHITE_QUEEN = 5,
  POS_WHITE_KING = 6,
  POS_BLACK_PAWN = 7,
  POS_BLACK_KNIGHT = 8,
  POS_BLACK_BISHOP = 9,
  POS_BLACK_ROOK = 10,
  POS_BLACK_QUEEN = 11,
  POS_BLACK_KING = 12
} position_piece_t;

#define POS_CASTLE_WK 0x01u
#define POS_CASTLE_WQ 0x02u
#define POS_CASTLE_BK 0x04u
#define POS_CASTLE_BQ 0x08u
#define POSITION_SQUARE_NONE 0xFFu
#define POSITION_HIST_CAP 200 /* same count as MAX_MOVES_HISTORY */

typedef enum {
  POS_PROMO_NONE = 0,
  POS_PROMO_Q = 1,
  POS_PROMO_R = 2,
  POS_PROMO_B = 3,
  POS_PROMO_N = 4
} position_promo_t;

typedef struct {
  uint8_t from; /* 0..63, same index squares_task sends */
  uint8_t to;
  position_promo_t promo;
} position_move_t;

typedef struct {
  position_move_t mv;
  uint8_t captured;
  uint8_t castling_before;
  uint8_t ep_before;
  uint8_t side_before;
  uint16_t halfmove_before;
  uint16_t fullmove_before;
} position_hist_t;

typedef struct position {
  uint8_t board[8][8];
  uint8_t side;      /* 0 white, 1 black, same numbers as player_t */
  uint8_t castling;  /* POS_CASTLE_* */
  uint8_t ep_square; /* 0..63 or POSITION_SQUARE_NONE */
  uint16_t halfmove;
  uint16_t fullmove;
  position_hist_t hist[POSITION_HIST_CAP];
  uint16_t hist_len;
} position_t;

typedef struct {
  bool in_check;
  bool checkmate;
  bool stalemate;
  bool fifty_move;
  bool repetition;
  bool insufficient_material;
} position_status_t;

/**
 * @brief Load the standard start position and clear history.
 * @param[in] p Position buffer. Caller-owned.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
void position_reset(position_t *p);
/**
 * @brief Parse a FEN into `p`. The parse buffer is `s_core_trial`.
 * @param[in] p Position buffer. Caller-owned.
 * @param[in] fen NUL-terminated FEN. Not retained.
 * @return false when `p` or `fen` is NULL or the FEN is illegal.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
bool position_from_fen(position_t *p, const char *fen);
/**
 * @brief Write a FEN. Does not use the static trial buffer.
 * @param[in] p Position buffer. Caller-owned.
 * @param[out] out Caller-owned output.
 * @param[in] out_cap Capacity of `out` in bytes.
 * @return false when `out_cap` is below 128.
 * @note Caller owns `out`. Stack use is a small local board string.
 */
bool position_to_fen(const position_t *p, char *out, size_t out_cap);
/**
 * @brief Return true when the move can be applied, including a last-rank pawn with no promotion piece yet.
 * @param[in] p Position buffer. Caller-owned.
 * @param[in] mv Move under test.
 * @return true when `position_apply` accepts the move.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
bool position_legal(const position_t *p, position_move_t mv);
/**
 * @brief Apply a move. On failure `p` is unchanged, unless `p` aliases `s_core_apply`.
 * @param[in] p Position buffer. Caller-owned.
 * @param[in] mv Move under test.
 * @return false when the move is illegal or leaves the mover in check.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls. A last-rank pawn with `POS_PROMO_NONE` stays a pawn and the side does not change.
 */
bool position_apply(position_t *p, position_move_t mv);
/**
 * @brief Reverse one ply from history.
 * @param[in] p Position buffer. Caller-owned.
 * @return false when `p` is NULL or history is empty.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls.
 */
bool position_undo(position_t *p);
/**
 * @brief Check, mate, stalemate, fifty-move, repetition, and insufficient material.
 * @param[in] p Position buffer. Caller-owned.
 * @return Zeroed status when `p` is NULL.
 * @note No FreeRTOS objects. Not reentrant: `position_from_fen`, `position_legal`, and repetition replay share `s_core_trial`; `position_apply` uses `s_core_apply`. Call from `game_task` only, and do not nest those calls. Repetition only sees history still inside the 200-ply cap.
 */
position_status_t position_status(const position_t *p);

#endif /* POSITION_H */
