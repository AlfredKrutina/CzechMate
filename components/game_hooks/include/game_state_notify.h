/**
 * @file game_state_notify.h
 * @brief Thin hook from game_task — status change notification (WebSocket push, etc.).
 * @details Call after a committed game-state change. The strong override only queues work; it must not build JSON on the caller's stack.
 *
 * The weak body in game_state_notify.c is empty. web_server_task.c provides the strong override that queues a snapshot.
 */
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

/** Call after a stable game state change (turn, reset, new game, ...). */
void czechmate_on_game_state_changed(void);

#ifdef __cplusplus
}
#endif
