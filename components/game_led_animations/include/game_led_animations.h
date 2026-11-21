/**
 * @file game_led_animations.h
 * @brief ESP32-C6 Chess System - Advanced LED Animations Header
 * @details Animation frames advance from the LED task. Starting an animation must not block. Pixel buffers are owned by the LED task.
 * 
 * Advanced LED animations. Frames are advanced by the LED task; callers only start and stop them.
 * 
 * Author: Alfred Krutina
 * Version: 2.5 - ADVANCED ANIMATIONS
 * Date: 2025-09-04
 */

#ifndef GAME_LED_ANIMATIONS_H
#define GAME_LED_ANIMATIONS_H

#include "esp_err.h"
#include "freertos/FreeRTOS.h"
#include "freertos/timers.h"
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// Constants and definitions
// ============================================================================

#define MAX_WAVES 5          // Maximalni pocet vln soucasne
#define MAX_FIREWORKS 6      // Maximalni pocet ohnostroju soucasne

// ============================================================================
// VYCETOVE TYPY
// ============================================================================

/**
 * @brief Endgame animation kinds
 */
typedef enum {
    ENDGAME_ANIM_VICTORY_WAVE = 1,     // Vlna vitezstvi od krale
    ENDGAME_ANIM_VICTORY_CIRCLES = 2,  // Expandujici kruhy
    ENDGAME_ANIM_VICTORY_CASCADE = 3,  // Kaskadove padani
    ENDGAME_ANIM_VICTORY_FIREWORKS = 4,// Ohnostroj
    ENDGAME_ANIM_VICTORY_CROWN = 5,    // Korunka pro viteze
    ENDGAME_ANIM_MAX                   // Maximalni hodnota
} endgame_animation_type_t;

/**
 * @brief Subtle animation kinds
 */
typedef enum {
    SUBTLE_ANIM_GENTLE_WAVE = 0,    // Jemna vlna - mirne zmeny sytosti
    SUBTLE_ANIM_WARM_GLOW = 1,      // Teple zareni - zluty/oranzovy nadech
    SUBTLE_ANIM_COOL_PULSE = 2,     // Chladne pulzovani - modry/fialovy nadech
    SUBTLE_ANIM_WHITE_WINS = 3,     // Bily vitezi - bila animace
    SUBTLE_ANIM_BLACK_WINS = 4,     // Cerny vitezi - cerna animace
    SUBTLE_ANIM_DRAW = 5            // Remiza - neutralni animace
} subtle_anim_type_t;

// ============================================================================
// STRUKTURY
// ============================================================================

/**
 * @brief One RGB color
 */
typedef struct {
    uint8_t r;
    uint8_t g; 
    uint8_t b;
} rgb_color_t;

/**
 * @brief State of a single wave
 */
typedef struct {
    float radius;
    bool active;
} wave_t;

/**
 * @brief Wave-animation state
 */
typedef struct {
    uint8_t center_pos;      // Center Position (King of Knights)
    float max_radius;        // Maximalni radius vlny
    float current_radius;    // Current radius
    float wave_speed;        // Rychlost vlny
    int active_waves;        // Number of active waves
    wave_t waves[MAX_WAVES]; // Jednotlive vlny
    uint32_t frame;          // Citac snimku
} wave_animation_state_t;

/**
 * @brief Fireworks-animation state
 */
typedef struct {
    uint8_t center_x, center_y;  // Stred ohnostroje
    float radius;                // Current radius
    float max_radius;            // Maximalni radius
    uint8_t color_idx;           // Index barvy
    bool active;                 // Active status
    int delay;                   // Delayed before the start
} firework_t;

/**
 * @brief Subtle-animation state
 */
typedef struct {
    bool active;                 // Active status
    subtle_anim_type_t type;     // Typ animace
    uint32_t frame;              // Citac snimku
    rgb_color_t base_color;      // Zakladni barva
} subtle_animation_state_t;

// ============================================================================
// MAIN API FUNCTIONS
// ============================================================================

/**
 * @brief Initialization of the animation system
 * @return ESP_OK on success, error code on failure
 */
esp_err_t game_led_animations_init(void);

/**
 * @brief Start the endgame animation
 * @param animation_type Animation type (1-5)
 * @param king_position Position of the knight king (0-63)
 * @return ESP_OK on success, error code on failure
 */
esp_err_t start_endgame_animation(endgame_animation_type_t animation_type, uint8_t king_position);

/**
 * @brief Stop endgame animation
 * @return ESP_OK on success
 */
esp_err_t stop_endgame_animation(void);

/**
 * @brief Check if the endgame animation is running
 * @return true if the animation is running
 */
bool is_endgame_animation_running(void);

/**
 * @brief Animation name for logs
 * @param[in] animation_type Animation kind.
 * @return Stable string. Never NULL.
 */
const char* get_endgame_animation_name(endgame_animation_type_t animation_type);

// ============================================================================
// Subtle animations
// ============================================================================

/**
 * @brief Start a soft animation for the figurine
 * @param piece_position Piece position (0-63)
 * @param anim_type Fine animation type
 * @return ESP_OK on success, error code on failure
 */
esp_err_t start_subtle_piece_animation(uint8_t piece_position, subtle_anim_type_t anim_type);

/**
 * @brief Start a soft animation for the button
 * @param button_id Button ID (0-8)
 * @param anim_type Fine animation type
 * @return ESP_OK on success, error code on failure
 */
esp_err_t start_subtle_button_animation(uint8_t button_id, subtle_anim_type_t anim_type);

/**
 * @brief Stop all fine animations
 * @return ESP_OK on success
 */
esp_err_t stop_all_subtle_animations(void);

// ============================================================================
// HELPER FUNCTIONS FOR INTEGRATION
// ============================================================================

/**
 * @brief Enable soft animations for moving figures
 * @param movable_positions Array of movable figure positions
 * @param count Number of positions
 * @return ESP_OK on success
 */
esp_err_t activate_subtle_animations_for_movable_pieces(uint8_t* movable_positions, uint8_t count);

/**
 * @brief Enable soft animations for available buttons
 * @param available_buttons Array of available buttons
 * @param count Number of buttons
 * @return ESP_OK on success
 */
esp_err_t activate_subtle_animations_for_buttons(uint8_t* available_buttons, uint8_t count);

// ============================================================================
// Compatibility aliases for existing callers
// ============================================================================

/**
 * @brief Alias kept for existing callers
 */
#define init_endgame_animation_system() game_led_animations_init()

#ifdef __cplusplus
}
#endif

#endif // GAME_LED_ANIMATIONS_H