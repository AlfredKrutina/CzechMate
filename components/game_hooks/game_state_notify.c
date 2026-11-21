/**
 * @file game_state_notify.c
 * @brief Default weak implementation (no web_server dependency).
 * @details Weak symbol so a build without the web server still links. The strong definition lives in web_server_task.c.
 */
#include "game_state_notify.h"

void __attribute__((weak)) czechmate_on_game_state_changed(void) {}
