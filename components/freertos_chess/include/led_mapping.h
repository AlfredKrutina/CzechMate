/**
 * @file led_mapping.h
 * @brief ESP32-C6 Chess System - LED Mapping function
 * 
 * This module provides functions to convert between drawer positions and LED indices.
 * Four identical 4x4 boards. The chain starts at e1. Each next board
 * is the same serpentine rotated 90 degrees counter-clockwise.
 *
 * Chain:
 * - LEDs 0-15:  e1 e2 e3 e4 f4 f3 f2 f1 g1 g2 g3 g4 h4 h3 h2 h1
 * - LEDs 16-31: h5 g5 f5 e5 e6 f6 g6 h6 h7 g7 f7 e7 e8 f8 g8 h8
 * - LEDs 32-47: d8 d7 d6 d5 c5 c6 c7 c8 b8 b7 b6 b5 a5 a6 a7 a8
 * - LEDs 48-63: a4 b4 c4 d4 d3 c3 b3 a3 a2 b2 c2 d2 d1 c1 b1 a1
 *
 * @details Maps ranks and files onto the quadrant LED chain. Index 0 is e1. @warning `chess_pos_to_led_index` and `chess_notation_to_led_index` return 0 when the input is invalid, which is also the LED for e1. Callers cannot tell an error from e1. `led_index_to_chess_pos` writes a1 (0,0) on a bad index.
 */

#ifndef LED_MAPPING_H
#define LED_MAPPING_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// POSITION MAPPING FUNCTION
// ============================================================================

/**
 * @brief Square to LED index
 * 
 * This function converts the rank and file to an LED index
 * in serpentine layout.
 * 
 * @param[in] row Rank index (0 = rank 1)
 * @param[in] col File index (0 = file a)
 * @return LED index 0-63. @warning Invalid input returns 0, which is e1.
 * 
 * @note The function automatically handles invalid inputs and logs the error
 */
uint8_t chess_pos_to_led_index(uint8_t row, uint8_t col);

/**
 * @brief LED index to square
 * 
 * This function converts the LED index to the rank and file
 * in serpentine layout.
 * 
 * @param led_index LED index (0-63)
 * @param[out] row Pointer to output row (0-7)
 * @param[out] col Pointer to output column (0-7)
 * 
 * @note The function automatically handles invalid inputs and logs the error
 */
void led_index_to_chess_pos(uint8_t led_index, uint8_t* row, uint8_t* col);

/**
 * @brief Algebraic square to LED index
 * 
 * This function converts algebraic notation ("e2", "a8") to an LED index
 * Uses the quadrant serpentine.
 * 
 * @param[in] notation Algebraic square. Not retained.
 * @return LED index (0-63) for the given notation, or 0 on error
 * 
 * @note The function automatically handles invalid inputs and logs the error
 * 
 * @par Example to use:
 * @code
 * uint8_t led = chess_notation_to_led_index("e4");  // LED for field e4
 * @endcode
 */
uint8_t chess_notation_to_led_index(const char* notation);

/**
 * @brief Tests the correctness of the LED mapping
 * 
 * This function will automatically test all known positions and verify
 * correctness of conversion between positions and LED indexes.
 * 
 * @note Test results are written to the log
 */
void test_led_mapping(void);

#ifdef __cplusplus
}
#endif

#endif // LED_MAPPING_H
