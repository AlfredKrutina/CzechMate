/**
 * @file uart_task.h
 * @brief ESP32-C6 Chess System v1.8.0 - UART Task Header
 * 
 * This header defines the UART task interface:
 * - USB Serial JTAG console interface
 * - Character input without blocking
 * - Parsing and executing the command
 * - System testing and diagnostics
 * - Formatting and output of the response
 * 
 * @author Alfred Krutina
 * @version 1.8.0
 * @date 2025-01-27
 * 
 * @details
 * UART Task processes all communication with the user via USB Serial JTAG.
 * Provides a line terminal with history, auto-completion and color output.
 * 
 * Klicova improvements:
 * - Non-blocking I/O
 * - Better error handling
 * - Simplified input processing
 */

#ifndef UART_TASK_LINENOISE_H
#define UART_TASK_LINENOISE_H

#include <stdint.h>
#include <stdbool.h>
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "esp_err.h"
#include "chess_types.h"
#include "uart_queue_message.h"

#ifdef __cplusplus
extern "C" {
#endif

// Forward declarations
// Game commands are game_cmd_t in game_cmd.h. UART does not enqueue them.

// ============================================================================
// COMMAND RESULT TYPES
// ============================================================================

/**
 * @brief The result types of the command
 */
typedef enum {
    CMD_SUCCESS = 0,                  ///< Done successfully
    CMD_ERROR_INVALID_SYNTAX = -1,    ///< Neplatna syntaxe
    CMD_ERROR_INVALID_PARAMETER = -2, ///< Neplatny parameter
    CMD_ERROR_SYSTEM_ERROR = -3,      ///< System error
    CMD_ERROR_NOT_FOUND = -4          ///< Command not found
} command_result_t;

/**
 * @brief Command handler type (command processing function)
 */
typedef command_result_t (*command_handler_t)(const char* args);

// ============================================================================
// TYPY UART ZPRAV (uart_message_t v uart_queue_message.h)
// ============================================================================

/**
 * @brief UART command structure
 */
typedef struct {
    const char* name;             ///< Command name
    command_handler_t handler;    ///< Function for processing
    const char* description;      ///< Command description
    const char* usage;            ///< Use command
    bool requires_args;           ///< Vyzaduje argumenty?
    const char* aliases[5];       ///< Max 5 aliasu
} uart_command_t;

// ============================================================================
// External variables
// ============================================================================

/** @brief Queue for UART output */
extern QueueHandle_t uart_output_queue;

// ============================================================================
// Main prototypes
// ============================================================================

/**
 * @brief The main functions of the UART task
 * 
 * @param pvParameters Task parameters (not used)
 */
void uart_task_start(void *pvParameters);
void uart_task_wdt_set_subscribed(bool subscribed);

// ============================================================================
// FEATURE FOR LINE-BASED INPUT
// ============================================================================

/**
 * @brief Write string immediately to UART
 * 
 * @param str The string to write
 */
void uart_write_string_immediate(const char* str);

/**
 * @brief Write character immediately to UART
 * 
 * @param c The character to write
 */
void uart_write_char_immediate(char c);

// ============================================================================
// FUNCTIONS FOR COMMANDS
// ============================================================================

command_result_t uart_cmd_help(const char* args);
command_result_t uart_cmd_status(const char* args);
command_result_t uart_cmd_clear(const char* args);
/**
 * @brief Restart the chip. @p args is ignored.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_reset(const char* args);
/**
 * @brief Cycle every LED through a color test.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_ledtest(const char* args);
/**
 * @brief Play one named animation, or ALL.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_anim(const char* args);
/**
 * @brief Loop the animation show until DEMO OFF.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_demo(const char* args);
/**
 * @brief Print the Hall image, or light one square.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_hall(const char* args);
/**
 * @brief Stop the Hall print.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_hall_stop(const char* args);
/**
 * @brief Magnet bench. The argument is a square such as e4.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_mag(const char* args);
/**
 * @brief STM32 ROM bootloader subcommands. See STM32 HELP.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_stm32(const char* args);
/**
 * @brief Set the log level. The argument is none, error, warn, info, debug, or verbose.
 * @param[in] args Rest of the command line. May be empty. Not NULL from the parser.
 * @return CMD_SUCCESS or a command_result_t error.
 * @note UART task. Do not call from the NimBLE host.
 */
command_result_t uart_cmd_log(const char* args);

// ============================================================================
// HELPFUL FUNCTIONS
// ============================================================================

/**
 * @brief Write one red error line.
 * @param[in] message Text. NULL is ignored.
 * @note Console output. Keep it off the NimBLE host stack when the line is large.
 */
void uart_send_error(const char* message);
/**
 * @brief printf-style console line. The format string is trusted firmware, not user text.
 * @param[in] format printf format.
 * @return Nothing.
 * @note UART task or a caller that already serialized console access.
 */
void uart_send_formatted(const char* format, ...);
/**
 * @brief Write one plain line and a newline.
 * @param[in] message Text. NULL is ignored.
 * @note Console output. Keep it off the NimBLE host stack when the line is large.
 */
void uart_send_line(const char* str);

/**
 * @brief Show main help
 */
void uart_display_main_help(void);

#ifdef __cplusplus
}
#endif

#endif // UART_TASK_LINENOISE_H
