/**
 * @file game_led_direct.h
 * @brief PRIME LED FUNCTION FOR GAME TASK - Back Queue Hell
 * 
 * RESOLUTION: Use prime LED call instead of xQueueSend(led_command_queue).
 * - Back queue hell
 * - No timing problems
 * - Instant LED updates
 * 
 * @author Alfred Krutina
 * @version 1.8.0
 * @date 2025-09-02
 * 
 * @details
 * This module provides prime LED functions for game tasks without using queues.
 * Eliminates queue hell and timing problems by calling the LED function directly.
 * All functions are thread-safe thanks to the use of a mutex in led_task.
 */

#ifndef GAME_LED_DIRECT_H
#define GAME_LED_DIRECT_H

#include <stdbool.h>
#include <stdint.h>
#include "chess_types.h"

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// PRIME LED FUNCTION - REAR QUEUE HELL
// ============================================================================

/**
 * @brief Display a move with direct LED calls
 * 
 * Displays a move animation with the source and target fields gradually lighting up.
 * Uses colors: yellow (source), green (target), red (capture).
 * 
 * @param from_row Source rows (0-7)
 * @param from_col Source column (0-7)
 * @param to_row Target rows (0-7)
 * @param to_col Target column (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_move_direct(uint8_t from_row, uint8_t from_col, uint8_t to_row, uint8_t to_col);

/**
 * @brief Display raised figures with prime LED calls
 * 
 * Displays a gentle pulsating yellow-orange animation at the raised figure position.
 * 
 * @param row Row of figurines (0-7)
 * @param col Column of the figure (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_piece_lift_direct(uint8_t row, uint8_t col);

/**
 * @brief Display error with LED prime calls
 * 
 * Displays a red LED at the position where the error occurred.
 * 
 * @param row Error row (0-7)
 * @param col Error column (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_error_direct(uint8_t row, uint8_t col);

/**
 * @brief Clear highlighting with direct LED calls
 * 
 * Clears all LED highlights on the box (save button).
 * 
 * @note PRIME CALLS - no queue
 */
void game_clear_highlights_direct(void);

/**
 * @brief Show game state with prime LED calls
 * 
 * Displays the current position of all pieces on the chest with the help of LEDs.
 * White figures = white color, black figures = blue color.
 * 
 * @param board Pointer to the inbox state array (64 elements)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_state_direct(piece_t *board);

/**
 * @brief Display sach with prime LED calls
 * 
 * Displays a red flashing LED on the king position in chess.
 * 
 * @param king_row King row (0-7)
 * @param king_col King column (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_check_direct(uint8_t king_row, uint8_t king_col);

/**
 * @brief Show checkmate with prime LED calls
 * 
 * Displays an intense red flashing animation at the checkmate king position.
 * 
 * @param king_row King row (0-7)
 * @param king_col King column (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_checkmate_direct(uint8_t king_row, uint8_t king_col);

/**
 * @brief Show graduation with prime LED calls
 * 
 * Displays a gold-white flashing animation at the position of the graduated sand.
 * 
 * @param row Graduation row (0-7)
 * @param col Graduation column (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_promotion_direct(uint8_t row, uint8_t col);

/**
 * @brief Display a row with prime LED calls
 * 
 * Show rosady animation - king and rook movement.
 * 
 * @param king_from_row King source rows (0-7)
 * @param king_from_col Source king column (0-7)
 * @param king_to_row Target rows of the king (0-7)
 * @param king_to_col Target column of the king (0-7)
 * @param rook_from_row Source rows rook (0-7)
 * @param rook_from_col Source column of rook (0-7)
 * @param rook_to_row Target rook rows (0-7)
 * @param rook_to_col Destination column of rook (0-7)
 * 
 * @note PRIME CALLS - no queue
 */
void game_show_castling_direct(uint8_t king_from_row, uint8_t king_from_col, 
                               uint8_t king_to_row, uint8_t king_to_col,
                               uint8_t rook_from_row, uint8_t rook_from_col,
                               uint8_t rook_to_row, uint8_t rook_to_col);

/** Accumulate one board picture, then post a single game event. */
void game_led_frame_begin(uint16_t fade_ms, bool patch);
bool game_led_frame_is_open(void);
void game_led_frame_sq(uint8_t row, uint8_t col, uint8_t r, uint8_t g, uint8_t b);
void game_led_frame_breathe(uint8_t row, uint8_t col, uint8_t r, uint8_t g,
                            uint8_t b, uint8_t mode, uint8_t floor,
                            uint16_t period_ms, uint16_t phase_ms);
void game_led_frame_end(void);
void game_led_paint_led(uint8_t led, uint8_t r, uint8_t g, uint8_t b);
void game_led_flush(void);
void game_led_clear_board(void);

/** Stored app hint. Painted into an already open LED frame. */
void game_coach_hint_clear(void);
void game_coach_hint_paint(void);
bool game_coach_hint_is_set(void);

#define GAME_LED_GUIDE_SOURCE 1
#define GAME_LED_GUIDE_TARGET 2
#define GAME_LED_GUIDE_ZONE 3
#define GAME_LED_GUIDE_ERROR 4
#define GAME_LED_GUIDE_SETUP 5

/** One square inside an already open frame. breathe=0 uses a solid pixel. */
typedef struct {
  uint8_t square;
  uint8_t role;
  uint8_t r;
  uint8_t g;
  uint8_t b;
  uint8_t breathe;
  uint8_t floor;
} game_led_guide_sq_t;

typedef struct {
  bool active;
  char kind[16];
  uint8_t from_sq;
  uint8_t to_sq;
  uint8_t zone[8];
  uint8_t zone_n;
  char message_key[24];
} game_led_guide_info_t;

/**
 * Paint source, target, zone, error, or setup squares into the open frame.
 * Does nothing when the frame is closed. Does not call led_task.
 */
void game_led_guide_squares(const char *kind, const char *message_key,
                            const game_led_guide_sq_t *sq, uint8_t count);
bool game_led_guide_info(game_led_guide_info_t *out);
void game_led_guide_clear(void);

/** Full-board color for ~300 ms, then [then] redraws the real picture. */
void game_board_flash(uint8_t r, uint8_t g, uint8_t b, void (*then)(void));
bool game_board_flash_active(void);
void game_board_flash_poll(void);

#ifdef __cplusplus
}
#endif

#endif // GAME_LED_DIRECT_H
