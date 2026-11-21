/**
 * @file chess_types.h
 * @brief ESP32-C6 Chess System v1.8.0 - Common type definition
 *
 * This header contains all common definitions of the used type
 * in the chess system. Prevents circular dependencies and provides
 * consistent type definitions across all components.
 *
 * @author Alfred Krutina
 * @version 1.8.0
 * @date 2025-08-24
 *
 * @details
 * This file defines all basic data types used in storage
 * system:
 * - Chess piece types (piece_t)
 * - Game states (game_state_t)
 * - Players (player_t)
 * - Move and error types (move_error_t)
 * - Structures for moves (chess_move_t, chess_move_extended_t)
 * - Commands (game_cmd.h) and responses (game_response_t)
 * - LED commands and events
 * - Button and event matrix
 * - System configuration
 */

#ifndef CHESS_TYPES_H
#define CHESS_TYPES_H

#include "esp_err.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "game_cmd.h"
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// ============================================================================
// DEFINITION OF SACH'S PIECES
// ============================================================================

/**
 * @brief Piece types
 *
 * Enumeration defining all types of chess pieces for both colors.
 * The value 0 is an empty square.
 */
typedef enum {
  PIECE_EMPTY = 0, ///< Empty square
  // White pieces
  PIECE_WHITE_PAWN = 1,   ///< White pawn
  PIECE_WHITE_KNIGHT = 2, ///< White knight
  PIECE_WHITE_BISHOP = 3, ///< White bishop
  PIECE_WHITE_ROOK = 4,   ///< White rook
  PIECE_WHITE_QUEEN = 5,  ///< White queen
  PIECE_WHITE_KING = 6,   ///< White king
  // Black pieces
  PIECE_BLACK_PAWN = 7,   ///< Black pawn
  PIECE_BLACK_KNIGHT = 8, ///< Black knight
  PIECE_BLACK_BISHOP = 9, ///< Black bishop
  PIECE_BLACK_ROOK = 10,  ///< Black rook
  PIECE_BLACK_QUEEN = 11, ///< Black queen
  PIECE_BLACK_KING = 12   ///< Black King
} piece_t;

// ============================================================================
// GAME STATE DEFINITION
// ============================================================================

/**
 * @brief chess game states
 *
 * An enumeration defining all possible chess game states since initialization
 * and until the end of the game and error handling.
 */
typedef enum {
  GAME_STATE_IDLE = 0,              ///< Idle state (before initialization)
  GAME_STATE_INIT = 1,              ///< Initialize the game
  GAME_STATE_ACTIVE = 2,            ///< Active game
  GAME_STATE_PAUSED = 3,            ///< Paused
  GAME_STATE_FINISHED = 4,          ///< Finished
  GAME_STATE_ERROR = 5,             ///< Error condition
  GAME_STATE_PLAYING = 6,           ///< In progress
  GAME_STATE_PROMOTION = 7,         ///< Waiting for a promotion choice
  GAME_STATE_ERROR_RECOVERY = 8,    ///< Error recovery (new state)
  GAME_STATE_WAITING_FOR_RETURN = 9, ///< Waiting for the lifted piece to be returned
  GAME_STATE_WAITING_FOR_BOARD_SETUP = 10 ///< Waiting for the physical pieces to be placed
} game_state_t;

/**
 * @brief Player colors
 *
 * The two colors in a chess game.
 */
typedef enum {
  PLAYER_WHITE = 0, ///< White
  PLAYER_BLACK = 1  ///< Black player
} player_t;

/**
 * @brief Game result types for stats
 *
 * An enumeration defining all possible outcomes of the game, including a draw.
 */
typedef enum {
  RESULT_WHITE_WINS = 0,       ///< White wins
  RESULT_BLACK_WINS = 1,       ///< Black wins
  RESULT_DRAW_STALEMATE = 2,   ///< Draw by stalemate
  RESULT_DRAW_50_MOVE = 3,     ///< Draw by the fifty-move rule
  RESULT_DRAW_REPETITION = 4,  ///< Draw by threefold repetition
  RESULT_DRAW_INSUFFICIENT = 5, ///< Draw by insufficient material
  RESULT_DRAW_AGREEMENT = 6     ///< Draw by agreement
} game_result_type_t;

/**
 * @brief Move error codes
 *
 * Enumeration defining all possible reasons a move is refused.
 * Used for detailed error handling and reports to the player.
 */
typedef enum {
  MOVE_ERROR_NONE = 0,              ///< No error
  MOVE_ERROR_INVALID_SYNTAX = 1,    ///< Move text is not a square or UCI move
  MOVE_ERROR_INVALID_PARAMETER = 2, ///< Invalid parameter
  MOVE_ERROR_PIECE_NOT_FOUND = 3,   ///< Piece not found
  MOVE_ERROR_INVALID_MOVE = 4,      ///< Illegal move
  MOVE_ERROR_BLOCKED_PATH = 5,      ///< Path is blocked
  MOVE_ERROR_CHECK_VIOLATION = 6,   ///< Move would leave the mover's king in check
  MOVE_ERROR_SYSTEM_ERROR = 7,      ///< System error
  // Other error types needed in game_task.c
  MOVE_ERROR_NO_PIECE = 8,            ///< Source square is empty
  MOVE_ERROR_WRONG_COLOR = 9,         ///< Wrong piece color (not on turn)
  MOVE_ERROR_INVALID_PATTERN = 10,    ///< Piece cannot move that way
  MOVE_ERROR_KING_IN_CHECK = 11,      ///< King is in check
  MOVE_ERROR_CASTLING_BLOCKED = 12,   ///< Castling is blocked
  MOVE_ERROR_EN_PASSANT_INVALID = 13, ///< Illegal en passant
  MOVE_ERROR_DESTINATION_OCCUPIED =
      14,                          ///< Destination holds a friendly piece
  MOVE_ERROR_OUT_OF_BOUNDS = 15,   ///< Square is off the board
  MOVE_ERROR_GAME_NOT_ACTIVE = 16, ///< The game is not active
  MOVE_ERROR_INVALID_MOVE_STRUCTURE = 17, ///< Move record is incomplete
  MOVE_ERROR_INVALID_COORDINATES = 18,    ///< Coordinates are not on the board
  MOVE_ERROR_ILLEGAL_MOVE = 19            ///< Illegal move
} move_error_t;

// ============================================================================
// PROMOTION CHOICE
// ============================================================================

/**
 * @brief Promotion piece
 *
 * Piece a pawn promotes to on the last rank.
 */
typedef enum {
  PROMOTION_QUEEN = 0,  ///< Queen
  PROMOTION_ROOK = 1,   ///< Rook
  PROMOTION_BISHOP = 2, ///< Bishop
  PROMOTION_KNIGHT = 3  ///< Knight
} promotion_choice_t;

// ============================================================================
// MOVE RECORDS
// ============================================================================

/**
 * @brief One committed move
 *
 * Source, destination, moving piece, and any captured piece.
 */
typedef struct {
  uint8_t from_row;       ///< Source rank (0-7)
  uint8_t from_col;       ///< Source file (0-7)
  uint8_t to_row;         ///< Destination rank (0-7)
  uint8_t to_col;         ///< Destination file (0-7)
  piece_t piece;          ///< Piece that moves
  piece_t captured_piece; ///< Captured piece, or `PIECE_EMPTY`
  uint32_t timestamp;     ///< Timestamp in milliseconds
} chess_move_t;

/**
 * @brief Special-move kind
 *
 * Quiet, capture, castling, en passant, or promotion.
 */
typedef enum {
  MOVE_TYPE_NORMAL = 0,       ///< Quiet move
  MOVE_TYPE_CAPTURE = 1,      ///< Capture
  MOVE_TYPE_CASTLE_KING = 2,  ///< Kingside castling
  MOVE_TYPE_CASTLE_QUEEN = 3, ///< Queenside castling
  MOVE_TYPE_EN_PASSANT = 4,   ///< En passant
  MOVE_TYPE_PROMOTION = 5     ///< Promotion
} move_type_t;

/**
 * @brief Move plus rule flags
 *
 * Move plus promotion, check, checkmate, and stalemate flags.
 */
typedef struct {
  uint8_t from_row;       ///< Source rank (0-7)
  uint8_t from_col;       ///< Source file (0-7)
  uint8_t to_row;         ///< Destination rank (0-7)
  uint8_t to_col;         ///< Destination file (0-7)
  piece_t piece;          ///< Piece that moves
  piece_t captured_piece; ///< Captured piece
  move_type_t move_type;  ///< Move type (normal, capture, castle, ...)
  promotion_choice_t
      promotion_piece; ///< Promotion piece, when the move promotes
  uint32_t timestamp;  ///< Timestamp in milliseconds
  bool is_check;       ///< Move gives check
  bool is_checkmate;   ///< Move is checkmate
  bool is_stalemate;   ///< Move is stalemate
} chess_move_extended_t;



/**
 * @brief Game response types
 *
 * Defines the types of responses that the game task sends back via UART.
 */
typedef enum {
  GAME_RESPONSE_SUCCESS = 0,     ///< Done successfully
  GAME_RESPONSE_ERROR = 1,       ///< Execution error
  GAME_RESPONSE_BOARD = 2,       ///< The response contains a mailbox
  GAME_RESPONSE_MOVES = 3,       ///< The response contains the move list
  GAME_RESPONSE_STATUS = 4,      ///< The response contains the state of the game
  GAME_RESPONSE_HISTORY = 5,     ///< The response contains the history of the move
  GAME_RESPONSE_MOVE_RESULT = 6, ///< The response contains the result of the move
  GAME_RESPONSE_LED_STATUS = 7   ///< The response contains the LED status
} game_response_type_t;

/**
 * @brief Game response structure for UART communication
 *
 * This structure contains the response of the game task to the command.
 * It is sent back via UART for display by the user.
 */
typedef struct {
  uint8_t type;         ///< Response Type (game_response_type_t)
  uint8_t command_type; ///< Response tag (unused by the command queue)
  uint8_t error_code;   ///< Error code (move_error_t, 0 if no error)
  char data[64];        ///< Response data (reduced from 3584 to 64 bytes for
                        ///< memory optimization)
  uint32_t timestamp;   ///< Response timestamp (in milliseconds)
} game_response_t;

// ============================================================================
// LED COMMANDS
// ============================================================================

/**
 * @brief LED command opcode
 *
 * Complete list of all commands for controlling the LED system.
 * Pixels, animations, and error prompts. Some legacy numbers are reserved.
 */
typedef enum {
  LED_CMD_SET_PIXEL = 0,       ///< Set one LED
  LED_CMD_SET_ALL = 1,         ///< Set all LEDs to the same color
  LED_CMD_CLEAR = 2,           ///< Clear all LEDs
  LED_CMD_SHOW_BOARD = 3,      ///< Show the board
  LED_CMD_BUTTON_FEEDBACK = 4, ///< Button feedback (availability of the button)
  LED_CMD_BUTTON_PRESS = 5,    ///< Button pressed
  LED_CMD_BUTTON_RELEASE = 6,  ///< Button released
  LED_CMD_ANIMATION = 7,       ///< Start animation
  LED_CMD_TEST = 8,            ///< Test pattern
  LED_CMD_TEST_ALL = 10,       ///< Test all LEDs (progressive lighting)
  LED_CMD_SQUARES_OFF = 11,     ///< Turn off LED effects when scanning the matrix
  LED_CMD_SQUARES_ON = 12,      ///< Turn on LED effects when scanning the matrix

  // Reserved legacy animation commands
  LED_CMD_RESERVED_SLOT_13 = 13, ///< Reserved legacy opcode
  LED_CMD_RESERVED_SLOT_14 = 14, ///< Reserved legacy opcode
  LED_CMD_RESERVED_SLOT_15 = 15, ///< Reserved legacy opcode
  LED_CMD_RESERVED_SLOT_16 = 16, ///< Reserved legacy opcode
  LED_CMD_RESERVED_SLOT_17 = 17, ///< Reserved legacy opcode
  LED_CMD_RESERVED_SLOT_18 = 18, ///< Reserved legacy opcode

  // Check, mate, and end-game animations
  LED_CMD_ANIM_PLAYER_CHANGE = 19, ///< Player change animation (beams)
  LED_CMD_ANIM_MOVE_PATH = 20,     ///< Move-path animation
  LED_CMD_ANIM_CASTLE = 21,        ///< Castling animation
  LED_CMD_ANIM_PROMOTE = 22,       ///< Promotion animation
  LED_CMD_ANIM_ENDGAME = 23,       ///< End-game waves
  LED_CMD_ANIM_CHECK = 24,         ///< Check animation
  LED_CMD_ANIM_CHECKMATE = 25,     ///< Checkmate animation
  LED_CMD_RESERVED_SLOT_26 = 26,   ///< Reserved legacy opcode

  // Commands for controlling components
  /**
   * @warning Same numeric value as `LED_CMD_ANIM_CHECKMATE` (25).
   * `LED_CMD_ENABLE` below aliases `LED_CMD_RESERVED_SLOT_26` (26).
   * `led_task` has a case for checkmate, not for these names.
   */
  LED_CMD_DISABLE = 25, ///< Disable the LED driver (alias of checkmate; see file warning)
  LED_CMD_ENABLE = 26,  ///< Enable the LED driver (alias of slot 26; see file warning)

  // Commands for LED button logic
  LED_CMD_BUTTON_PROMOTION_AVAILABLE =
      27, ///< Promotion button available
  LED_CMD_BUTTON_PROMOTION_UNAVAILABLE =
      28,                          ///< Promotion button unavailable
  LED_CMD_BUTTON_SET_PRESSED = 29, ///< Set button as pressed
  LED_CMD_BUTTON_SET_RELEASED = 30, ///< Set button as released

  // Commands to integrate with game state
  LED_CMD_GAME_STATE_UPDATE = 31, ///< Update the LED according to the current state of the game
  LED_CMD_HIGHLIGHT_PIECES = 32,  ///< Highlight pieces that can move
  LED_CMD_HIGHLIGHT_MOVES = 33,   ///< Highlight the possible moves for the selected piece
  LED_CMD_CLEAR_HIGHLIGHTS = 34,  ///< Clear all highlights
  LED_CMD_PLAYER_CHANGE = 35,     ///< Game change animation

  // Error handling commands
  LED_CMD_ERROR_INVALID_MOVE = 36, ///< Show invalid move error
  LED_CMD_ERROR_RETURN_PIECE = 37, ///< Ask the player to put the piece back
  LED_CMD_ERROR_RECOVERY = 38,     ///< Recovery from an error state
  LED_CMD_SHOW_LEGAL_MOVES =
      39, ///< Show the legal moves of one piece

  // Castling guidance
  LED_CMD_CASTLING_GUIDANCE =
      40,                      ///< Show the rook squares for castling
  LED_CMD_CASTLING_ERROR = 41, ///< Show castling error indication
  LED_CMD_CASTLING_CELEBRATION = 42, ///< Show castling completion celebration
  LED_CMD_CASTLING_TUTORIAL = 43,    ///< Show castling tutorial
  LED_CMD_CASTLING_CLEAR = 44,       ///< Clear castling LEDs
  LED_CMD_HIGHLIGHT_HINT = 45,       ///< Hint pair: `led_index` is the source, `data` is the destination index

  LED_CMD_STATUS_ACTIVE = 97,   ///< Status display - active LED
  LED_CMD_STATUS_COMPACT = 98,  ///< Status display - compact output
  LED_CMD_STATUS_DETAILED = 99, ///< Status display - detailed output
  LED_CMD_SET_BRIGHTNESS = 100  ///< Set global brightness (0-100)
} led_command_type_t;

/**
 * @brief The structure of the LED command
 *
 * This structure contains all the information necessary for execution
 * one LED command (color, index, duration).
 */
typedef struct {
  led_command_type_t type;      ///< Opcode
  uint8_t led_index;            ///< LED index (0-72)
  uint8_t red;                  ///< Red component (0-255)
  uint8_t green;                ///< Green component (0-255)
  uint8_t blue;                 ///< Blue component (0-255)
  uint32_t duration_ms;         ///< Duration of the effect in milliseconds
  void *data;                   ///< Additional data specific to the command
  QueueHandle_t response_queue; ///< Queue for sending responses
} led_command_t;

// ============================================================================
// BUTTON EVENTS
// ============================================================================

/**
 * @brief Button event types
 *
 * Defines all types of events that can occur when using buttons.
 */
typedef enum {
  BUTTON_EVENT_PRESS = 0,       ///< Button pressed
  BUTTON_EVENT_RELEASE = 1,     ///< Button released
  BUTTON_EVENT_LONG_PRESS = 2,  ///< Long press (more than 1 s)
  BUTTON_EVENT_DOUBLE_PRESS = 3 ///< Double press (within 300 ms)
} button_event_type_t;

/**
 * @brief The button event structure
 *
 * Contains information about the button event (type, button ID, time).
 */
typedef struct {
  button_event_type_t
      type; ///< Event type (press, release, long press, double press)
  uint8_t button_id;          ///< Button ID (0-8)
  uint32_t press_duration_ms; ///< Press time in milliseconds
  uint32_t timestamp;         ///< Event timestamp
} button_event_t;

// ============================================================================
// MATRIX EVENTS
// ============================================================================

/**
 * @brief Event matrix types
 *
 * Defines all types of events that can be generated by the matrix task
 * when a piece is lifted or placed.
 */
typedef enum {
  SQUARES_EVENT_PIECE_LIFTED = 0,  ///< Piece lifted
  SQUARES_EVENT_PIECE_PLACED = 1,  ///< Piece placed
  SQUARES_EVENT_MOVE_DETECTED = 2, ///< Complete move detected (lift + place)
  SQUARES_EVENT_ERROR = 3          ///< Detection error
} squares_event_type_t;

/**
 * @brief Event matrix structure
 *
 * Contains information about the event matrix (type, position, piece).
 */
typedef struct {
  squares_event_type_t type; ///< Event type (lifted, placed, move detected)
  uint8_t from_square;      ///< Source square (0-63)
  uint8_t to_square;        ///< Destination square (0-63)
  piece_t piece_type;       ///< Piece
  uint32_t timestamp;       ///< Event timestamp
  uint8_t from_row;         ///< Source rank (0-7)
  uint8_t from_col;         ///< Source file (0-7)
  uint8_t to_row;           ///< Destination rank (0-7)
  uint8_t to_col;           ///< Destination file (0-7)
} squares_event_t;

/**
 * @brief Matrix command types
 *
 * Defines the commands that can be sent to the matrix task.
 */
typedef enum {
  SQUARES_CMD_SCAN = 0,      ///< Perform matrix scan
  SQUARES_CMD_RESET = 1,     ///< Reset matrix state
  SQUARES_CMD_TEST = 2,      ///< Run a matrix self-test
  SQUARES_CMD_CALIBRATE = 3, ///< Calibrate matrix (sensitivity settings)
  SQUARES_CMD_DISABLE = 4,   ///< Turn off matrix scanning
  SQUARES_CMD_ENABLE = 5     ///< Enable matrix scanning
} squares_command_type_t;

/**
 * @brief Structure of matrix command
 *
 * Contains command information for the matrix task.
 */
typedef struct {
  squares_command_type_t type; ///< Command type
  uint8_t data[16];           ///< Additional data for the command
} squares_command_t;

// ============================================================================
// BOARD COUNTS
// ============================================================================

// LED counts
/** @brief Board LEDs (8x8 = 64) */
#define CHESS_LED_COUNT_BOARD 64
/** @brief Number of LEDs for buttons (8 promotion + 1 reset = 9) */
#define CHESS_LED_COUNT_BUTTONS 9
/** @brief Board LEDs plus button LEDs (73) */
#define CHESS_LED_COUNT_TOTAL (CHESS_LED_COUNT_BOARD + CHESS_LED_COUNT_BUTTONS)
/** @brief Alias of `CHESS_LED_COUNT_TOTAL`. */
#define CHESS_LED_COUNT 73 // Total number of LEDs (64 board + 9 buttons)

// Button count
/** @brief Number of buttons in the system (8 promotion + 1 reset = 9) */
#define CHESS_BUTTON_COUNT 9

// Matrix size
/** @brief Squares on the board (64). */
#define CHESS_SQUARES_SIZE 64

// History cap
/** @brief Maximum number of moves in history (200 moves) */
#define MAX_MOVE_HISTORY 200

/**
 * @brief One suggested move
 *
 * A candidate move plus capture, check, castling, and en passant flags.
 */
typedef struct {
  uint8_t from_row;   ///< Source rank (0-7)
  uint8_t from_col;   ///< Source file (0-7)
  uint8_t to_row;     ///< Destination rank (0-7)
  uint8_t to_col;     ///< Destination file (0-7)
  piece_t piece;      ///< Piece that moves
  bool is_capture;    ///< Capture
  bool is_check;      ///< Gives check
  bool is_castling;   ///< Castling
  bool is_en_passant; ///< En passant
  int score;          ///< Heuristic score (higher is better). Unused.
} move_suggestion_t;

// ============================================================================
// PIECE HELPERS
// ============================================================================

// Implemented in game_task.
/**
 * @brief Return true when the square is on the board
 * @param row Row (0-7)
 * @param col Column (0-7)
 * @return true if position is valid
 */
bool game_is_valid_square(int row, int col);

/**
 * @brief Return true when the piece belongs to `player`
 * @param[in] piece Piece to test
 * @param player The player
 * @return true when the piece belongs to `player`
 */
bool game_is_own_piece(piece_t piece, player_t player);

/**
 * @brief Return true when the piece belongs to the opponent
 * @param[in] piece Piece to test
 * @param player The player
 * @return true when the piece is an enemy piece
 */
bool game_is_enemy_piece(piece_t piece, player_t player);

/**
 * @brief Simulates the move and checks if it would leave the mover's king in check
 * @param move Move to simulate
 * @param player The player
 * @return true if the move would leave the mover's king in check
 */
bool game_simulate_move_check(chess_move_extended_t *move, player_t player);

// ============================================================================
// NVS CONFIG
// ============================================================================

/**
 * @brief System configuration structure
 *
 * Contains all system settings that can be saved to NVS flash.
 */
typedef struct {
  bool verbose_mode; ///< Verbose log
  bool quiet_mode;   ///< Silent mode (minimum output)
  bool guided_capture_hints_enabled; ///< LED help guided capture
  /** In-game LED help level: 1-5 (5 = full). Controls NVS key led_guide_lvl. */
  uint8_t led_guidance_level;
  uint8_t log_level; ///< ESP-IDF log level
  uint32_t command_timeout_ms; ///< Command timeout in milliseconds
  uint8_t brightness_level;    ///< Global LED brightness (0-100%)
  bool starting_position_check_enabled; ///< Start position monitoring (off by default)
} system_config_t;

// Implemented in config_manager.
/**
 * @brief Initializes the config manager
 * @return ESP_OK on success
 */
esp_err_t config_manager_init(void);

/**
 * @brief Load configuration from NVS flash
 * @param[out] config Pointer to a structure to load the configuration
 * @return ESP_OK on success
 */
esp_err_t config_load_from_nvs(system_config_t *config);

/**
 * @brief Save configuration to NVS flash
 * @param config Configuration to save
 * @return ESP_OK on success
 */
esp_err_t config_save_to_nvs(const system_config_t *config);

/**
 * @brief Applies configuration settings to system
 * @param config Configuration for the application
 * @return ESP_OK on success
 */
esp_err_t config_apply_settings(const system_config_t *config);

/**
 * @brief One LED animation
 *
 * Frame index, colors, and the squares the animation runs between.
 */
typedef struct {
  bool is_active;                    ///< Is the animation active?
  uint8_t animation_type;            ///< Animation id
  uint8_t current_frame;             ///< Current animation frame
  uint8_t total_frames;              ///< Frame count
  uint32_t frame_duration_ms;        ///< Frame time in milliseconds
  uint32_t last_update_time;         ///< Timestamp of last update
  uint8_t source_square;             ///< Source square (0-63)
  uint8_t target_square;             ///< Destination square (0-63)
  uint8_t color_r, color_g, color_b; ///< RGB color
  bool interrupt_on_placement;       ///< Stop when a piece is placed
} led_animation_state_t;

#ifdef __cplusplus
}
#endif

#endif // CHESS_TYPES_H
