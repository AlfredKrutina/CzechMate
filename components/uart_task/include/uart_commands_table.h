/**
 * @file uart_commands_table.h
 * @brief UART command registry (name → handler).
 * @details Null-terminated table. The parser walks it from the UART task. Do not mutate the table at runtime.
 */

#ifndef UART_COMMANDS_TABLE_H
#define UART_COMMANDS_TABLE_H

#include "uart_task.h"

extern const uart_command_t uart_commands[];

#endif /* UART_COMMANDS_TABLE_H */
