/**
 * @file web_ws.c
 * @brief WebSocket handler and snapshot broadcast (/ws).
 * @details WebSocket /ws. Snapshot frames use the shared slab. A watchdog tick must not build JSON on the esp_timer stack; it only queues a rebuild.
 */

#include "web_server_task.h"
#include "web_server_internal.h"
#include "board_api_auth.h"
#include "cmd_wire.h"

#include "esp_http_server.h"
#include "esp_log.h"
#include "esp_system.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/semphr.h"

#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *TAG = "WEB_WS";
static uint32_t s_ws_drops;

/** @brief Ws note drop. */
static void ws_note_drop(void) {
  __atomic_fetch_add(&s_ws_drops, 1, __ATOMIC_RELAXED);
}

uint32_t web_ws_drop_count(void) {
  return __atomic_load_n(&s_ws_drops, __ATOMIC_RELAXED);
}

#define WS_MOVE_FRAME_MAX 1024
static uint8_t s_ws_move_frame[WS_MOVE_FRAME_MAX];
static SemaphoreHandle_t s_ws_move_frame_mutex;

#if CONFIG_HTTPD_WS_SUPPORT
static esp_timer_handle_t ws_broadcast_timer = NULL;

/** @brief Ws query token. */
static bool ws_query_token(httpd_req_t *req, uint8_t out[BOARD_PAIR_TOKEN_LEN]) {
  char query[160];
  if (httpd_req_get_url_query_str(req, query, sizeof(query)) != ESP_OK) {
    return false;
  }
  char hex[80];
  if (httpd_query_key_value(query, "token", hex, sizeof(hex)) != ESP_OK) {
    return false;
  }
  size_t n = strlen(hex);
  if (n != 64) {
    return false;
  }
  for (size_t i = 0; i < 32; i++) {
    int hi = -1;
    int lo = -1;
    char a = hex[i * 2];
    char b = hex[i * 2 + 1];
    if (a >= '0' && a <= '9') hi = a - '0';
    else if (a >= 'a' && a <= 'f') hi = a - 'a' + 10;
    else if (a >= 'A' && a <= 'F') hi = a - 'A' + 10;
    if (b >= '0' && b <= '9') lo = b - '0';
    else if (b >= 'a' && b <= 'f') lo = b - 'a' + 10;
    else if (b >= 'A' && b <= 'F') lo = b - 'A' + 10;
    if (hi < 0 || lo < 0) {
      return false;
    }
    out[i] = (uint8_t)((hi << 4) | lo);
  }
  return true;
}

/** @brief Ws send text. */
static void ws_send_text(httpd_req_t *req, const char *msg) {
  httpd_ws_frame_t frame;
  memset(&frame, 0, sizeof(frame));
  frame.type = HTTPD_WS_TYPE_TEXT;
  frame.payload = (uint8_t *)msg;
  frame.len = strlen(msg);
  if (httpd_ws_send_frame(req, &frame) != ESP_OK) {
    ws_note_drop();
  }
}

/** @brief Ws ack err. */
static void ws_ack_err(httpd_req_t *req, const char *text, const char *code) {
  char cmd[40];
  uint32_t id = 0;
  char body[192];
  cmd[0] = '\0';
  if (text != NULL) {
    (void)cmd_wire_json_string(text, "cmd", cmd, sizeof(cmd));
    (void)cmd_wire_correlation_id(text, &id);
  }
  snprintf(body, sizeof(body),
           "{\"channel\":\"cmd_ack\",\"cmd\":\"%s\",\"id\":%" PRIu32
           ",\"ok\":false,\"code\":\"%s\"}",
           cmd[0] != '\0' ? cmd : "unknown", id,
           code != NULL ? code : "error");
  ws_send_text(req, body);
}

/** @brief Json hex field. */
static bool json_hex_field(const char *json, const char *key, uint8_t out[32]) {
  char pattern[24];
  snprintf(pattern, sizeof(pattern), "\"%s\"", key);
  const char *p = strstr(json, pattern);
  if (p == NULL) {
    return false;
  }
  p = strchr(p, ':');
  if (p == NULL) {
    return false;
  }
  p++;
  while (*p == ' ' || *p == '\t' || *p == '"') {
    p++;
  }
  for (size_t i = 0; i < 32; i++) {
    int hi = -1;
    int lo = -1;
    char a = p[i * 2];
    char b = p[i * 2 + 1];
    if (a >= '0' && a <= '9') hi = a - '0';
    else if (a >= 'a' && a <= 'f') hi = a - 'a' + 10;
    else if (a >= 'A' && a <= 'F') hi = a - 'A' + 10;
    if (b >= '0' && b <= '9') lo = b - '0';
    else if (b >= 'a' && b <= 'f') lo = b - 'a' + 10;
    else if (b >= 'A' && b <= 'F') lo = b - 'A' + 10;
    if (hi < 0 || lo < 0) {
      return false;
    }
    out[i] = (uint8_t)((hi << 4) | lo);
  }
  return true;
}
#endif

#if CONFIG_HTTPD_WS_SUPPORT
#define WS_MAX_CLIENT_FDS 32

static struct {
  int fd;
  uint8_t token[BOARD_PAIR_TOKEN_LEN];
  bool used;
} s_ws_token[8];

static int s_ws_clients;

/** @brief Ws clients set. */
static void ws_clients_set(int n) {
  if (n < 0) {
    n = 0;
  }
  s_ws_clients = n;
  cmd_wire_note_ws_session(n > 0);
}

/** @brief Ws remember token. */
static void ws_remember_token(int fd, const uint8_t token[BOARD_PAIR_TOKEN_LEN]) {
  int free_slot = -1;
  for (int i = 0; i < 8; i++) {
    if (s_ws_token[i].used && s_ws_token[i].fd == fd) {
      memcpy(s_ws_token[i].token, token, BOARD_PAIR_TOKEN_LEN);
      return;
    }
    if (!s_ws_token[i].used && free_slot < 0) {
      free_slot = i;
    }
  }
  if (free_slot < 0) {
    free_slot = 0;
  }
  s_ws_token[free_slot].fd = fd;
  s_ws_token[free_slot].used = true;
  memcpy(s_ws_token[free_slot].token, token, BOARD_PAIR_TOKEN_LEN);
}

/** @brief Ws recall token. */
static bool ws_recall_token(int fd, uint8_t out[BOARD_PAIR_TOKEN_LEN]) {
  for (int i = 0; i < 8; i++) {
    if (s_ws_token[i].used && s_ws_token[i].fd == fd) {
      memcpy(out, s_ws_token[i].token, BOARD_PAIR_TOKEN_LEN);
      return true;
    }
  }
  return false;
}

/** @brief Ws forget token. */
static void ws_forget_token(int fd) {
  for (int i = 0; i < 8; i++) {
    if (s_ws_token[i].used && s_ws_token[i].fd == fd) {
      s_ws_token[i].used = false;
    }
  }
}

esp_err_t web_ws_handler(httpd_req_t *req) {
  if (req->method == HTTP_GET) {
    /* Snapshot clients stay anonymous. A command client may pass ?token=
     * on this same socket; the token is remembered for later command frames.
     * Snapshot push does not require it. */
    uint8_t token[BOARD_PAIR_TOKEN_LEN];
    ws_clients_set(s_ws_clients + 1);
    web_server_note_full_snapshot_needed();
    if (ws_query_token(req, token)) {
      int fd = httpd_req_to_sockfd(req);
      ws_remember_token(fd, token);
      /* The open socket is the commander's life. A second token still
       * receives snapshots; it just does not take the seat. */
      int verdict = board_pair_ws_command(token, fd);
      if (verdict == BOARD_PAIR_CMD_BUSY) {
        ESP_LOGW(TAG, "[STAGING] ws snapshot open, command seat busy");
      }
    }
    ESP_LOGD(TAG, "WebSocket handshake OK (/ws)");
    return ESP_OK;
  }

  httpd_ws_frame_t ws_pkt;
  memset(&ws_pkt, 0, sizeof(ws_pkt));
  ws_pkt.type = HTTPD_WS_TYPE_TEXT;
  esp_err_t ret = httpd_ws_recv_frame(req, &ws_pkt, 0);
  if (ret != ESP_OK) {
    ESP_LOGD(TAG, "ws recv (len): %s", esp_err_to_name(ret));
    return ret;
  }
  if (ws_pkt.type == HTTPD_WS_TYPE_CLOSE) {
    int fd = httpd_req_to_sockfd(req);
    ws_forget_token(fd);
    board_pair_ws_release_fd(fd);
    web_game_on_client_drop();
    ws_clients_set(s_ws_clients > 0 ? s_ws_clients - 1 : 0);
    ws_note_drop();
    return ESP_OK;
  }
  if (ws_pkt.len == 0) {
    return ESP_OK;
  }
  if (ws_pkt.len + 1U > WS_MOVE_FRAME_MAX) {
    return ESP_ERR_INVALID_SIZE;
  }
  if (s_ws_move_frame_mutex == NULL) {
    s_ws_move_frame_mutex = xSemaphoreCreateMutex();
  }
  if (s_ws_move_frame_mutex == NULL ||
      xSemaphoreTake(s_ws_move_frame_mutex, pdMS_TO_TICKS(500)) != pdTRUE) {
    return ESP_ERR_NO_MEM;
  }
  ws_pkt.payload = s_ws_move_frame;
  ret = httpd_ws_recv_frame(req, &ws_pkt, ws_pkt.len);
  if (ret != ESP_OK) {
    xSemaphoreGive(s_ws_move_frame_mutex);
    ESP_LOGD(TAG, "ws recv payload: %s", esp_err_to_name(ret));
    return ret;
  }
  s_ws_move_frame[ws_pkt.len] = '\0';
  const char *text = (const char *)s_ws_move_frame;
  bool command = strstr(text, "\"from\"") != NULL || strstr(text, "\"cmd\"") != NULL;
  if (!command) {
    xSemaphoreGive(s_ws_move_frame_mutex);
    return ESP_OK;
  }
  uint8_t token[BOARD_PAIR_TOKEN_LEN];
  int fd = httpd_req_to_sockfd(req);
  bool have = json_hex_field(text, "token", token) || ws_recall_token(fd, token) ||
              ws_query_token(req, token);
  int verdict = have ? board_pair_ws_command(token, fd) : BOARD_PAIR_CMD_NEED_TOKEN;
  if (verdict == BOARD_PAIR_CMD_NEED_TOKEN) {
    ws_ack_err(req, text, "api_token_required");
    xSemaphoreGive(s_ws_move_frame_mutex);
    return ESP_OK;
  }
  if (verdict == BOARD_PAIR_CMD_BUSY) {
    ws_ack_err(req, text, "board_busy");
    xSemaphoreGive(s_ws_move_frame_mutex);
    return ESP_OK;
  }
  if (web_is_locked()) {
    ws_ack_err(req, text, "web_locked");
    xSemaphoreGive(s_ws_move_frame_mutex);
    return ESP_OK;
  }
  char cmd_name[40];
  cmd_name[0] = '\0';
  if (!cmd_wire_json_string(text, "cmd", cmd_name, sizeof(cmd_name)) &&
      strstr(text, "\"from\"") != NULL && text[0] == '{' &&
      ws_pkt.len + 13 < WS_MOVE_FRAME_MAX) {
    memmove(s_ws_move_frame + 13, s_ws_move_frame + 1, ws_pkt.len);
    memcpy(s_ws_move_frame, "{\"cmd\":\"move\",", 13);
    s_ws_move_frame[ws_pkt.len + 12] = '\0';
    text = (const char *)s_ws_move_frame;
    strncpy(cmd_name, "move", sizeof(cmd_name) - 1);
  }
  uint32_t req_id = 0;
  (void)cmd_wire_correlation_id(text, &req_id);
  esp_err_t derr = web_server_ws_command_dispatch(text, strlen(text), fd);
  if (!web_server_ble_dispatch_custom_ack_was_sent()) {
    bool ok = false;
    const char *code = cmd_wire_ack_code(derr, &ok);
    char body[192];
    snprintf(body, sizeof(body),
             "{\"channel\":\"cmd_ack\",\"cmd\":\"%s\",\"id\":%" PRIu32
             ",\"ok\":%s,\"code\":\"%s\"}",
             cmd_name[0] != '\0' ? cmd_name : "unknown", req_id,
             ok ? "true" : "false", code);
    ws_send_text(req, body);
  }
  xSemaphoreGive(s_ws_move_frame_mutex);
  return ESP_OK;
}

/** @brief Ws has clients. */
static bool ws_has_clients(void) {
  if (web_server_get_httpd_handle() == NULL) {
    return false;
  }
  size_t n = WS_MAX_CLIENT_FDS;
  int fds[WS_MAX_CLIENT_FDS];
  if (httpd_get_client_list(web_server_get_httpd_handle(), &n, fds) != ESP_OK) {
    return false;
  }
  for (size_t i = 0; i < n; i++) {
    if (httpd_ws_get_fd_info(web_server_get_httpd_handle(), fds[i]) ==
        HTTPD_WS_CLIENT_WEBSOCKET) {
      return true;
    }
  }
  return false;
}

/** @brief Ws broadcast frame. */
static void ws_broadcast_frame(const uint8_t *data, size_t len) {
  if (data == NULL || len == 0 || web_server_get_httpd_handle() == NULL ||
      !web_server_is_active()) {
    return;
  }
  if (!ws_has_clients()) {
    return;
  }
  (void)web_server_task_wdt_reset_safe();
  httpd_ws_frame_t ws_pkt = {.type = HTTPD_WS_TYPE_TEXT,
                             .payload = (uint8_t *)data,
                             .len = len};
  size_t n = WS_MAX_CLIENT_FDS;
  int fds[WS_MAX_CLIENT_FDS];
  if (httpd_get_client_list(web_server_get_httpd_handle(), &n, fds) != ESP_OK) {
    return;
  }
  size_t ws_count = 0;
  int ws_fds[WS_MAX_CLIENT_FDS];
  for (size_t i = 0; i < n; i++) {
    if (httpd_ws_get_fd_info(web_server_get_httpd_handle(), fds[i]) !=
        HTTPD_WS_CLIENT_WEBSOCKET) {
      continue;
    }
    if (ws_count < WS_MAX_CLIENT_FDS) {
      ws_fds[ws_count] = fds[i];
    }
    ws_count++;
    (void)web_server_task_wdt_reset_safe();
    esp_err_t err = httpd_ws_send_data(web_server_get_httpd_handle(), fds[i], &ws_pkt);
    if (err != ESP_OK) {
      ws_note_drop();
      ESP_LOGD(TAG, "WS send fd %d: %s", fds[i], esp_err_to_name(err));
    }
  }
  board_pair_ws_prune(ws_fds, (int)(ws_count < WS_MAX_CLIENT_FDS ? ws_count
                                                                  : WS_MAX_CLIENT_FDS));
  if (ws_count == 0 && s_ws_clients != 0) {
    ws_clients_set(0);
  } else if (ws_count > 0 && s_ws_clients == 0) {
    ws_clients_set((int)ws_count);
  }
  ESP_LOGD(TAG, "[STAGING] WS broadcast → %u WS client(s), %u B payload",
           (unsigned)ws_count, (unsigned)len);
}

void ws_broadcast_bytes(const uint8_t *data, size_t len) {
  ws_broadcast_frame(data, len);
}

void ws_broadcast_prepared(size_t len) {
  if (snapshot_buffer == NULL) {
    return;
  }
  ws_broadcast_frame((const uint8_t *)snapshot_buffer, len);
}

void ws_broadcast_snapshot(void) {
  size_t len = 0;
  if (build_snapshot_json(&len) != ESP_OK) {
    ESP_LOGD(TAG, "WS broadcast: build_snapshot_json failed");
    return;
  }
  ws_broadcast_prepared(len);
  web_snapshot_buffer_release();
}

/** @brief Ws broadcast timer cb. */
static void ws_broadcast_timer_cb(void *arg) {
  (void)arg;
  ESP_LOGD(TAG,
           "[STAGING] WS watchdog tick → defer snapshot (esp_timer stack too small)");
  czechmate_ensure_snapshot_notify_queue();
  if (snapshot_notify_queue == NULL) {
    ESP_LOGW(TAG, "WS watchdog: snapshot_notify_queue missing, skip");
    return;
  }
  uint8_t ping = 1;
  if (xQueueSend(snapshot_notify_queue, &ping, 0) != pdTRUE) {
    ESP_LOGD(TAG, "[STAGING] WS watchdog: notify coalesced (queue full)");
  }
}
#endif /* CONFIG_HTTPD_WS_SUPPORT */

// ============================================================================
// WEBSOCKET (snapshot push — same JSON as GET /api/game/snapshot)
// ============================================================================

void web_ws_send_text_fd(int fd, const char *msg) {
#if CONFIG_HTTPD_WS_SUPPORT
  if (fd < 0 || msg == NULL || web_server_get_httpd_handle() == NULL) {
    return;
  }
  httpd_ws_frame_t frame;
  memset(&frame, 0, sizeof(frame));
  frame.type = HTTPD_WS_TYPE_TEXT;
  frame.payload = (uint8_t *)msg;
  frame.len = strlen(msg);
  if (httpd_ws_send_data(web_server_get_httpd_handle(), fd, &frame) != ESP_OK) {
    ws_note_drop();
  }
#else
  (void)fd;
  (void)msg;
#endif
}

void web_server_websocket_init(void) {
#if CONFIG_HTTPD_WS_SUPPORT
  if (ws_broadcast_timer != NULL) {
    return;
  }
  const esp_timer_create_args_t args = {.callback = &ws_broadcast_timer_cb,
                                        .name = "ws_snap"};
  esp_err_t e = esp_timer_create(&args, &ws_broadcast_timer);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "WS timer create failed: %s", esp_err_to_name(e));
    return;
  }
  e = esp_timer_start_periodic(ws_broadcast_timer, 3000 * 1000);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "WS timer start failed: %s", esp_err_to_name(e));
    esp_timer_delete(ws_broadcast_timer);
    ws_broadcast_timer = NULL;
    return;
  }
  czechmate_ensure_snapshot_notify_queue();
  ESP_LOGI(TAG,
           "WebSocket: watchdog broadcast 3 s + immediate push on state change");
#else
  ESP_LOGD(TAG, "WebSocket disabled (CONFIG_HTTPD_WS_SUPPORT)");
#endif
}

void web_server_websocket_send_update(const char *data) {
  (void)data;
  if (!web_server_is_active()) {
    return;
  }
#if CONFIG_HTTPD_WS_SUPPORT
  ws_broadcast_snapshot();
#endif
}

void web_ws_shutdown(void) {
#if CONFIG_HTTPD_WS_SUPPORT
  if (ws_broadcast_timer != NULL) {
    esp_timer_stop(ws_broadcast_timer);
    esp_timer_delete(ws_broadcast_timer);
    ws_broadcast_timer = NULL;
  }
#endif
}
