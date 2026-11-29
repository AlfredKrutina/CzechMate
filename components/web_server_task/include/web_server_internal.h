/**
 * @file web_server_internal.h
 * @brief Internal API between web_server_task.c sibling files.
 * @details Private to the web_server_task component. snapshot_buffer is a shared-pool slab; release it with web_snapshot_buffer_release(). httpd workers have about 8 KiB of stack: do not put JSON_BUFFER_SIZE on that stack.
 */
#ifndef WEB_SERVER_INTERNAL_H
#define WEB_SERVER_INTERNAL_H

#include "sdkconfig.h"
#include "esp_err.h"
#include "freertos/semphr.h"
#include "freertos/queue.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

struct cJSON;

#if CONFIG_CHESS_ENABLE_WEB_SERVER
#include "esp_http_server.h"
#else
typedef void *httpd_handle_t;
#endif

#define JSON_BUFFER_SIZE 8192
#define SNAPSHOT_BUFFER_SIZE 20480
#define TIMER_HTTP_JSON_MAX 1024
#define WIFI_STATUS_JSON_MAX 1024

/** Large snapshot JSON; valid until web_snapshot_buffer_release(). */
extern char *snapshot_buffer;

void web_snapshot_buffer_release(void);
extern SemaphoreHandle_t snapshot_build_mutex;
extern uint8_t cached_brightness;
extern bool cached_brightness_valid;

esp_err_t web_server_task_wdt_reset_safe(void);
esp_err_t build_snapshot_json(size_t *out_len);
esp_err_t web_server_apply_hint_highlight_json_body(const char *buf);
bool web_game_submit_hint_clear(void);
/** True only when body is one finished JSON object and was not cut short. */
bool web_json_body_complete(const char *body, int received, int content_len);
#if CONFIG_CHESS_ENABLE_WEB_SERVER
/** Read the whole body. False means drop it: do not paint LEDs. */
bool web_recv_json_body(httpd_req_t *req, char *buf, size_t cap);
#endif
esp_err_t web_server_opening_dispatch_body(const char *json);
esp_err_t web_server_puzzle_dispatch_body(const char *json, char *response,
                                         size_t response_len);
esp_err_t web_server_opening_dispatch_json(struct cJSON *root);
uint8_t web_opening_action_code(const char *action);
void inject_web_status_fields(char *buf, size_t buf_size);
void setup_tutorial_reset_finish_cooldown(void);
bool setup_tutorial_finish_in_cooldown(void);
void setup_tutorial_note_finish_conflict(void);

/**
 * @brief Whether the body contains the factory-reset confirm phrase.
 * @param[in] json NUL-terminated body. NULL returns false.
 * @return true when both "confirm" and erase_all_nvs occur anywhere in the text.
 * @warning This is a substring test, not a JSON parse of the confirm field.
 */
bool json_body_has_factory_confirm(const char *json);
/**
 * @brief Start a worker that erases NVS and restarts.
 * @return ESP_OK when the worker task was created.
 * @note The worker delays 500 ms, then erases the data NVS partition. Irreversible.
 */
esp_err_t factory_reset_schedule(void);

/**
 * @brief Running HTTP server, or NULL before start.
 * @return httpd handle owned by the web server task.
 */
httpd_handle_t web_server_get_httpd_handle(void);
/**
 * @brief Create the snapshot-notify queue if it does not exist yet.
 * @note Safe to call more than once. Does not block for long.
 */
void czechmate_ensure_snapshot_notify_queue(void);
#if CONFIG_CHESS_ENABLE_WEB_SERVER
/**
 * @brief Build a snapshot and push it to every WebSocket client.
 * @note Not for the esp_timer callback. The build needs the web server stack.
 */
void ws_broadcast_snapshot(void);
/** Send `snapshot_buffer` of `len` bytes. The caller already built it. */
void ws_broadcast_prepared(size_t len);
/** Text frame that does not use the 20 KiB snapshot slab. */
void ws_broadcast_bytes(const uint8_t *data, size_t len);
void web_ws_shutdown(void);
#endif

extern QueueHandle_t snapshot_notify_queue;

esp_err_t wifi_get_sta_status_json(char *buffer, size_t buffer_size);

#if CONFIG_CHESS_ENABLE_WEB_SERVER
/**
 * @brief httpd handler for GET /api/advantage.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_advantage_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/board.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_board_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/captured.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_captured_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /chess.js.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_chess_js_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/demo/status.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_demo_status_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /favicon.ico.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_favicon_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/game/snapshot.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_game_snapshot_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/history.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_history_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/mqtt/status.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_mqtt_status_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_root_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/settings/start/pos/check.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_settings_start_pos_check_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/settings/ui.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_settings_ui_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/status.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_status_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/timer.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_timer_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/web/lock/status.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_web_lock_status_handler(httpd_req_t *req);
/**
 * @brief httpd handler for GET /api/wifi/status.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_get_wifi_status_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/demo/config.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_demo_config_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/demo/start.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_demo_start_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/system/factory_reset.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_factory_reset_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/guard/clear.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_guard_clear_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/hint/clear.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_hint_clear_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/hint/highlight.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_hint_highlight_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/move.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_move_handler(httpd_req_t *req);

/** Queue one move. @p err receives the game-task message on rejection. */
esp_err_t web_game_enqueue_move(const char *from, const char *to,
                                const char *promotion, bool deferred, char *err,
                                size_t err_cap, bool *accepted_async);
/** BLE game cmds; returns ESP_ERR_NOT_FOUND if cmd is not a game command. */
esp_err_t web_server_ble_game_command_dispatch(const char *cmd, char *buf);
esp_err_t web_server_ble_system_command_dispatch(const char *cmd, char *buf);
/**
 * @brief httpd handler for POST /api/game/new.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_new_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/resign.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_resign_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/draw.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_draw_handler(httpd_req_t *req);
esp_err_t web_server_draw_dispatch(const char **out_error);
/** Shared HTTP/BLE resign; @p out_error gets a short code on refusal. */
esp_err_t web_server_resign_dispatch_body(const char *json,
                                          const char **out_error);
/**
 * @brief httpd handler for POST /api/game/puzzle.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_puzzle_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/opening.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_opening_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/setup/tutorial.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_setup_tutorial_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/game/virtual/action.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_game_virtual_action_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/light/command.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_light_command_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/light/game/mode.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_light_game_mode_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/mqtt/config.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_mqtt_config_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/auto/lamp/timeout.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_auto_lamp_timeout_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/brightness.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_brightness_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/hall/rest.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_hall_rest_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/guided/hints.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_guided_hints_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/led/guidance.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_led_guidance_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/board_new_game.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 */
esp_err_t web_post_settings_board_new_game_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/start/pos/check.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_start_pos_check_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/settings/ui.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_settings_ui_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/timer/config.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_timer_config_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/timer/pause.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_timer_pause_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/timer/reset.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_timer_reset_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/timer/resume.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_timer_resume_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/wifi/clear.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_wifi_clear_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/wifi/config.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_wifi_config_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/wifi/connect.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_wifi_connect_handler(httpd_req_t *req);
/**
 * @brief httpd handler for POST /api/wifi/disconnect.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_post_wifi_disconnect_handler(httpd_req_t *req);
/**
 * @brief httpd handler for WebSocket /ws.
 * @param[in] req Active request. The handler writes the response.
 * @return ESP_OK after the response is queued.
 * @note httpd worker, about 8 KiB stack. Must not block on game_task
 * and must not put an 8 KiB JSON buffer on the stack.
 */
esp_err_t web_ws_handler(httpd_req_t *req);
#endif /* CONFIG_CHESS_ENABLE_WEB_SERVER */

#endif /* WEB_SERVER_INTERNAL_H */
