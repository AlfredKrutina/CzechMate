/**
 * @file uart_queue_message.h
 * @brief Common message type for UART output queue (one true for sizeof).
 *
 * freertos_chess.c creates a queue with item size = sizeof(uart_message_t).
 * uart_task.c sends/receives the same type — mustn't mess with magic numbers.
 *
 * @details freertos_chess. Queues, mutexes, types, and stack sizes shared by the tasks. Common message type for UART output queue (one true for sizeof).
 */
#pragma once

#include <stdbool.h>

typedef enum {
  UART_MSG_NORMAL = 0,
  UART_MSG_ERROR = 1,
  UART_MSG_WARNING = 2,
  UART_MSG_SUCCESS = 3,
  UART_MSG_INFO = 4,
  UART_MSG_DEBUG = 5
} uart_msg_type_t;

/** Bytes in one UART queue item, including the NUL. Matches the earlier 128-byte slot. */
#define UART_MESSAGE_TEXT_MAX 128

typedef struct {
  uart_msg_type_t type;
  bool add_newline;
  char message[UART_MESSAGE_TEXT_MAX];
} uart_message_t;
