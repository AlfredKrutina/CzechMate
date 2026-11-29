/**
 * @file ble_nimble_impl.c
 * @brief NimBLE GATT — only compiles when CONFIG_BT_ENABLED.
 * @details Runs on the NimBLE host task (stack CONFIG_BT_NIMBLE_HOST_TASK_STACK_SIZE, 8192). GATT callbacks must not block on game_task. Pairing flags that cross the esp_timer and the host task are covered by s_pair_mux.
 */
#include <inttypes.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#if CONFIG_BT_ENABLED

#include "ble_task.h"
#include "board_api_auth.h"
#include "esp_app_desc.h"
#include "esp_log.h"
#include "esp_system.h"
#include "esp_timer.h"
#include "esp_wifi.h"
#include "nvs.h"
#include "host/ble_att.h"
#include "host/ble_gap.h"
#include "host/ble_gatt.h"
#include "host/ble_hs.h"
#include "host/ble_hs_mbuf.h"
#include "host/ble_sm.h"
#include "host/ble_store.h"
#include "host/ble_uuid.h"
#include "nimble/nimble_npl.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

/** NimBLE store/config — in ESP-IDF examples (bleprph) without a prototype in the public header. */
void ble_store_config_init(void);
#include "esp_task_wdt.h"
#include "freertos/FreeRTOS.h"
#include "freertos/portmacro.h"
#include "game_state_notify.h"
#include "cmd_wire.h"
#include "ota_update.h"
#include "transport_policy.h"
#include "web_server_task.h"
#include "web_server_internal.h"
#include <assert.h>
#include <inttypes.h>
#include <string.h>

#if CONFIG_ESP_COEX_ENABLED
#include "esp_coexist.h"
#endif

static bool s_snap_notify_enabled;

static const char *TAG = "BLE_NIMBLE";

/*
 * UUID: A0B40001-9267-4AB6-BDCC-E8336F8A8D9E
 *
 * IMPORTANT: BLE_UUID128_INIT requires LITTLE-ENDIAN byte order —
 * i.e. REVERSE compared to a readable UUID string (RFC 4122 = big-endian).
 *
 * Bad (big-endian, broken):
 * 0xa0,0xb4,0x00,0x01, 0x92,0x67, 0x4a,0xb6, 0xbd,0xcc,
 * 0xe8,0x33,0x6f,0x8a,0x8d,0x9e Correct (little-endian, functional):
 * 0x9e,0x8d,0x8a,0x6f, 0x33,0xe8, 0xcc,0xbd, 0xb6,0x4a, 0x67,0x92,
 * 0x01.0x00.0xb4.0x0
 *
 * The original big-endian version caused: iOS to scan UUID "A0B40001-..."
 * but ESP advertised "9E8D8A6F-..." → the phone never found the checkerboard!
 */
static const ble_uuid128_t czechmate_svc_uuid =
    BLE_UUID128_INIT(0x9e, 0x8d, 0x8a, 0x6f, 0x33, 0xe8, 0xcc, 0xbd, 0xb6, 0x4a,
                     0x67, 0x92, 0x01, 0x00, 0xb4, 0xa0);

static const ble_uuid128_t czechmate_snap_chr_uuid =
    BLE_UUID128_INIT(0x9e, 0x8d, 0x8a, 0x6f, 0x33, 0xe8, 0xcc, 0xbd, 0xb6, 0x4a,
                     0x67, 0x92, 0x02, 0x00, 0xb4, 0xa0);

static const ble_uuid128_t czechmate_cmd_chr_uuid =
    BLE_UUID128_INIT(0x9e, 0x8d, 0x8a, 0x6f, 0x33, 0xe8, 0xcc, 0xbd, 0xb6, 0x4a,
                     0x67, 0x92, 0x03, 0x00, 0xb4, 0xa0);

static const ble_uuid128_t czechmate_net_chr_uuid =
    BLE_UUID128_INIT(0x9e, 0x8d, 0x8a, 0x6f, 0x33, 0xe8, 0xcc, 0xbd, 0xb6, 0x4a,
                     0x67, 0x92, 0x04, 0x00, 0xb4, 0xa0);

/** A0B40005-… — JSON result of last CMD (notify); iOS parses channel=cmd_ack */
static const ble_uuid128_t czechmate_cmd_ack_chr_uuid =
    BLE_UUID128_INIT(0x9e, 0x8d, 0x8a, 0x6f, 0x33, 0xe8, 0xcc, 0xbd, 0xb6, 0x4a,
                     0x67, 0x92, 0x05, 0x00, 0xb4, 0xa0);

static uint16_t g_snap_val_handle;
static uint16_t g_cmd_val_handle;
static uint16_t g_net_val_handle;
static uint16_t g_cmd_ack_val_handle;
static uint16_t s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
static bool s_net_notify_enabled = false;
static bool s_cmd_ack_notify_enabled = false;
static uint32_t s_ble_drops;

/** @brief Ble note drop. */
static void ble_note_drop(void) {
  __atomic_fetch_add(&s_ble_drops, 1, __ATOMIC_RELAXED);
}

#if CONFIG_BT_NIMBLE_SECURITY_ENABLE
/** Deferred retry of SMP after CONNECT — iOS sometimes does not respond to the first security request. */
static struct ble_npl_callout s_sec_retry_co;
static bool s_sec_retry_co_ready;
static uint8_t s_sec_deferred_attempts;
#endif

/** Periodically verify GAP advertising when no central office is connected. */
static esp_timer_handle_t s_adv_watchdog_timer;
/** Schedule watchdog logic to the default NimBLE event queue (GAP only from host
 * context). ble_hs_sched() is not in the ESP-IDF 5.5 / NimBLE public API. */
static struct ble_npl_event s_idle_adv_watchdog_npl_ev;
static bool s_idle_adv_watchdog_npl_ev_inited;
static struct ble_npl_event s_pair_npl_ev;
static bool s_pair_npl_ev_inited;

/** 60 s new-device window. A second triple-click cancels it. */
#define PAIR_WINDOW_US (60LL * 1000 * 1000)
static portMUX_TYPE s_pair_mux = portMUX_INITIALIZER_UNLOCKED;
static volatile bool s_pair_window_open;
static volatile uint32_t s_pair_window_gen;
static uint32_t s_pair_timer_gen;
static esp_timer_handle_t s_pair_window_timer;
static struct ble_npl_event s_pair_expire_ev;
static bool s_pair_expire_ev_ready;
static struct ble_npl_event s_pair_finish_ev;
static bool s_pair_finish_ev_ready;
/** This link was allowed only because the window was open. */
static bool s_admit_unknown;
static bool s_new_pair_done;
/** Pulse stays up until the outcome is published, even after claim. */
static bool s_pair_pulse;
/** 0 = none, 1 = token issued, 2 = pairing failed. */
static uint8_t s_pair_result;
static char s_pending_pair_json[180];
static bool s_pending_pair_json_ready;

/** One GATT write at a time per guest task — saves stack compared to local tmp[768]. */
static char s_ble_cmd_copy[768];

static int czechmate_gap_event(struct ble_gap_event *event, void *arg);

/** Leave only safe characters for JSON string in cmd. */
static void ble_sanitize_cmd_token(const char *src, char *dst, size_t dst_cap) {
  if (dst_cap == 0) {
    return;
  }
  size_t j = 0;
  for (size_t i = 0; src[i] != '\0' && j + 1 < dst_cap; i++) {
    unsigned char c = (unsigned char)src[i];
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
        (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.') {
      dst[j++] = (char)c;
    }
  }
  dst[j] = '\0';
}

size_t ble_task_cmd_ack_max_bytes(void) {
  uint16_t mtu = 23;
  if (s_conn_handle != BLE_HS_CONN_HANDLE_NONE) {
    mtu = ble_att_mtu(s_conn_handle);
  }
  if (mtu < 23) {
    mtu = 23;
  }
  return (size_t)mtu - 3U;
}

void ble_task_notify_cmd_ack_json(const char *json_utf8) {
  if (json_utf8 == NULL) {
    return;
  }
  if (g_cmd_ack_val_handle == 0 ||
      s_conn_handle == BLE_HS_CONN_HANDLE_NONE || !s_cmd_ack_notify_enabled) {
    ESP_LOGD(TAG, "cmd_ack_json skipped (no conn/sub)");
    return;
  }
  size_t len = strlen(json_utf8);
  size_t max_b = ble_task_cmd_ack_max_bytes();
  static const char slim[] =
      "{\"channel\":\"cmd_ack\",\"ok\":false,\"code\":\"truncated\"}";
  if (len > max_b) {
    ESP_LOGW(TAG, "cmd_ack_json %u B exceeds ATT payload %u", (unsigned)len,
             (unsigned)max_b);
    if (strlen(slim) <= max_b) {
      json_utf8 = slim;
      len = strlen(slim);
    } else {
      return;
    }
  }
  struct os_mbuf *om = ble_hs_mbuf_from_flat(json_utf8, (uint16_t)len);
  if (om == NULL) {
    ble_note_drop();
    ESP_LOGW(TAG, "cmd_ack_json: mbuf alloc failed");
    return;
  }
  int rc = ble_gatts_notify_custom(s_conn_handle, g_cmd_ack_val_handle, om);
  if (rc != 0) {
    ble_note_drop();
    ESP_LOGW(TAG, "cmd_ack_json: notify_custom rc=%d", rc);
  }
}

void ble_task_notify_command_result(esp_err_t err, const char *json_body) {
  char cmd_safe[48] = {0};
  if (json_body != NULL) {
    char raw[44] = {0};
    if (web_server_ble_extract_cmd_for_ack(json_body, raw, sizeof(raw))) {
      ble_sanitize_cmd_token(raw, cmd_safe, sizeof(cmd_safe));
    }
  }

  const char *code = "internal_error";
  const char *ok_str = "false";
  const char *msg = "Internal error while processing command.";

  switch (err) {
  case ESP_OK:
    ok_str = "true";
    code = "ok";
    msg = "Command accepted.";
    break;
  case ESP_ERR_NOT_SUPPORTED:
    code = "unknown_command";
    msg = "Board does not recognize this command.";
    break;
  case ESP_ERR_NOT_FOUND:
    code = "missing_cmd";
    msg = "JSON is missing the cmd field.";
    break;
  case ESP_ERR_INVALID_ARG:
    code = "invalid_argument";
    msg = "Invalid command parameters.";
    break;
  case ESP_ERR_INVALID_STATE:
    code = "blocked";
    msg = "Action is blocked (web lock or board state).";
    break;
  case ESP_ERR_NOT_FINISHED:
    code = "tutorial_finish_conflict";
    msg =
        "Physical board does not match the starting position (ranks 1-2 and 7-8 full).";
    break;
  case ESP_FAIL:
    code = "internal_error";
    msg = "Internal error while processing command.";
    break;
  case ESP_ERR_TIMEOUT:
    code = "busy";
    msg = "Command queue is full.";
    break;
  case ESP_ERR_INVALID_VERSION:
    code = "stale";
    msg = "Session epoch does not match the board owner.";
    break;
  default:
    code = "error";
    msg = "Error while processing command.";
    break;
  }

  uint32_t ack_id = 0;
  if (json_body != NULL) {
    (void)cmd_wire_correlation_id(json_body, &ack_id);
  }

  char out[320];
  int n = snprintf(out, sizeof(out),
                   "{\"channel\":\"cmd_ack\",\"ok\":%s,\"code\":\"%s\","
                   "\"cmd\":\"%s\",\"message\":\"%s\",\"esp\":%d,\"id\":%" PRIu32 "}",
                   ok_str, code, cmd_safe, msg, (int)err, ack_id);
  if (n < 0 || (size_t)n >= sizeof(out)) {
    ESP_LOGW(TAG, "cmd_ack JSON truncate");
  }

  if (err == ESP_OK) {
    ESP_LOGD(TAG, "[cmd_ack] %s", out);
  } else {
    ESP_LOGI(TAG, "[cmd_ack] %s", out);
  }

  if (g_cmd_ack_val_handle == 0 ||
      s_conn_handle == BLE_HS_CONN_HANDLE_NONE || !s_cmd_ack_notify_enabled) {
    ESP_LOGD(TAG,
             "cmd_ack notify skipped (h=%u conn=%d sub=%d)",
             (unsigned)g_cmd_ack_val_handle, (int)s_conn_handle,
             (int)s_cmd_ack_notify_enabled);
    return;
  }

  size_t len = strlen(out);
  struct os_mbuf *om = ble_hs_mbuf_from_flat(out, (uint16_t)len);
  if (om == NULL) {
    ble_note_drop();
    ESP_LOGW(TAG, "cmd_ack: mbuf alloc failed");
    return;
  }
  int rc = ble_gatts_notify_custom(s_conn_handle, g_cmd_ack_val_handle, om);
  if (rc != 0) {
    ble_note_drop();
    ESP_LOGW(TAG, "cmd_ack: notify_custom rc=%d", rc);
  }
}

/** @brief Czechmate build network json. */
static int czechmate_build_network_json(char *buf, size_t cap) {
  char sta_ip[16] = {0};
  char sta_ssid[33] = {0};
  esp_err_t ip_ret = wifi_get_sta_ip(sta_ip, sizeof(sta_ip));
  esp_err_t ssid_ret = wifi_get_sta_ssid(sta_ssid, sizeof(sta_ssid));
  bool sta_connected = (ip_ret == ESP_OK && sta_ip[0] != '\0');
  const bool ap_on = wifi_ap_is_broadcasting();
  const char *ap_ip_lit = ap_on ? "192.168.4.1" : "";
  const char *ap_ssid_lit = wifi_ap_effective_ssid();
  char mdns_host[24] = {0};
  czechmate_mdns_copy_hostname(mdns_host, sizeof(mdns_host));

  int sta_rssi = 0;
  if (sta_connected) {
    wifi_ap_record_t ap_info;
    if (esp_wifi_sta_get_ap_info(&ap_info) == ESP_OK) {
      sta_rssi = (int)ap_info.rssi;
    }
  }
  int ble_rssi = 0;
  int ble_interval_hundredths = 0;
  uint32_t ble_drops = 0;
  ble_task_link_quality(&ble_rssi, &ble_interval_hundredths, &ble_drops);
  const unsigned long free_heap = (unsigned long)esp_get_free_heap_size();
  const unsigned long min_free_heap =
      (unsigned long)esp_get_minimum_free_heap_size();

  snprintf(buf, cap,
           "{"
           "\"sta_connected\":%s,"
           "\"sta_ip\":\"%s\","
           "\"sta_ssid\":\"%s\","
           "\"ap_ip\":\"%s\","
           "\"ap_ssid\":\"%s\","
           "\"ap_active\":%s,"
           "\"online\":%s,"
           "\"mdns_host\":\"%s\","
           "\"sta_rssi\":%d,"
           "\"free_heap\":%lu,"
           "\"min_free_heap\":%lu,"
           "\"ble_rssi\":%d,"
           "\"ble_interval_ms\":%d.%02d,"
           "\"ble_drops\":%lu,"
           "\"ws_drops\":%lu"
           "}",
           sta_connected ? "true" : "false",
           sta_connected ? sta_ip : "",
           (ssid_ret == ESP_OK && sta_ssid[0] != '\0') ? sta_ssid : "",
           ap_ip_lit,
           ap_ssid_lit,
           ap_on ? "true" : "false",
           sta_connected ? "true" : "false",
           mdns_host,
           sta_rssi,
           free_heap,
           min_free_heap,
           ble_rssi,
           ble_interval_hundredths / 100,
           ble_interval_hundredths % 100,
           (unsigned long)ble_drops,
           (unsigned long)web_ws_drop_count());
  return 0;
}

static int czechmate_gatt_access(uint16_t conn_handle, uint16_t attr_handle,
                                 struct ble_gatt_access_ctxt *ctxt, void *arg) {
  (void)arg;
  ESP_LOGD(TAG,
           "[STAGING] GATT access conn=%u op=%d attr=%u snap_h=%u cmd_h=%u net_h=%u",
           (unsigned)conn_handle, (int)ctxt->op, (unsigned)attr_handle,
           (unsigned)g_snap_val_handle, (unsigned)g_cmd_val_handle,
           (unsigned)g_net_val_handle);
  switch (ctxt->op) {
  case BLE_GATT_ACCESS_OP_READ_CHR:
    if (attr_handle == g_snap_val_handle) {
      char *snap = NULL;
      size_t len = 0;
      esp_err_t e = web_server_build_game_snapshot_json_shared(&snap, &len);
      if (e != ESP_OK || len == 0 || snap == NULL) {
        ESP_LOGW(TAG,
                 "[STAGING] BLE read snapshot: build failed (%s)",
                 esp_err_to_name(e));
        return BLE_ATT_ERR_UNLIKELY;
      }
      if (len > 65535U) {
        ESP_LOGW(TAG, "[STAGING] BLE read snapshot: JSON > 65535 B");
        web_snapshot_buffer_release();
        return BLE_ATT_ERR_UNLIKELY;
      }
      int rc = os_mbuf_append(ctxt->om, snap, (uint16_t)len);
      web_snapshot_buffer_release();
      if (rc != 0) {
        ESP_LOGW(TAG, "[STAGING] os_mbuf_append failed rc=%d", rc);
        return BLE_ATT_ERR_INSUFFICIENT_RES;
      }
      return 0;
    }
    if (attr_handle == g_net_val_handle) {
      char net_json[768];
      czechmate_build_network_json(net_json, sizeof(net_json));
      size_t len = strlen(net_json);
      int rc = os_mbuf_append(ctxt->om, net_json, (uint16_t)len);
      if (rc != 0) {
        ESP_LOGW(TAG, "[STAGING] os_mbuf_append network failed rc=%d", rc);
        return BLE_ATT_ERR_INSUFFICIENT_RES;
      }
      ESP_LOGI(TAG, "[STAGING] BLE read network: %s", net_json);
      return 0;
    }
    break;
  case BLE_GATT_ACCESS_OP_WRITE_CHR:
    if (attr_handle == g_cmd_val_handle) {
      /*
       * hint_highlight / hint_clear: synchronous web_server_ble_command_dispatch in frame
       * ATT write; after it cmd_ack notify on another characteristic. Snapshot notify is running
       * separately (game task → ble_task_push_snapshot_json) — different GATT handle; NimBLE
       * serializes notifications; long snapshot chunks may delay further notifications, but
       * must not drop CMD itself (verify when debugging MTU and board load).
       */
      uint16_t om_len = OS_MBUF_PKTLEN(ctxt->om);
      uint8_t tmp[768];
      uint16_t n = om_len > sizeof(tmp) ? (uint16_t)sizeof(tmp) : om_len;
      if (n > 0) {
        os_mbuf_copydata(ctxt->om, 0, n, tmp);
      }
      /* Raw firmware chunk: magic OB + idx/total + payload (do not copy it into the JSON command buffer). */
      if (n >= 7 && tmp[0] == 'O' && tmp[1] == 'B') {
        if (!ble_task_conn_is_encrypted()) {
          ESP_LOGW(TAG, "OTA BLE chunk rejected: link not encrypted");
          return BLE_ATT_ERR_INSUFFICIENT_AUTHOR;
        }
        esp_err_t derr = ota_update_ble_feed_chunk(tmp, n);
        if (derr == ESP_ERR_TIMEOUT) {
          return BLE_ATT_ERR_UNLIKELY;
        }
        static const char ack_chunk_bad[] =
            "{\"cmd\":\"ota_ble_chunk\",\"ok\":false}";
        /*
         * Success chunk: don't send cmd_ack notify — OTA client doesn't wait for ACK,
         * only on ATT write response; notify each chunk overflows the queue on iOS.
         */
        if (derr != ESP_OK) {
          ble_task_notify_command_result(derr, ack_chunk_bad);
        }
        if (derr == ESP_OK || derr == ESP_ERR_NOT_SUPPORTED) {
          return 0;
        }
        if (derr == ESP_ERR_INVALID_STATE) {
          ESP_LOGW(TAG, "OTA BLE chunk blocked: %s", esp_err_to_name(derr));
          return BLE_ATT_ERR_INSUFFICIENT_AUTHOR;
        }
        if (derr == ESP_ERR_INVALID_ARG || derr == ESP_ERR_INVALID_SIZE) {
          return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
        }
        ESP_LOGW(TAG, "OTA BLE chunk: %s", esp_err_to_name(derr));
        return BLE_ATT_ERR_UNLIKELY;
      }
      /* Must conform to web_server_ble_command_dispatch (larger JSON: timer/virtual). */
      if (om_len >= sizeof(s_ble_cmd_copy)) {
        om_len = (uint16_t)(sizeof(s_ble_cmd_copy) - 1);
      }
      if (om_len > 0) {
        os_mbuf_copydata(ctxt->om, 0, om_len, s_ble_cmd_copy);
      }
      s_ble_cmd_copy[om_len] = '\0';
      if (s_admit_unknown && !s_new_pair_done) {
        ESP_LOGW(TAG, "[STAGING] CMD rejected: pairing not finished");
        {
          uint32_t pair_id = 0;
          bool pair_has = cmd_wire_correlation_id(s_ble_cmd_copy, &pair_id);
          cmd_wire_notify_with_id(
              "{\"channel\":\"cmd_ack\",\"ok\":false,\"code\":\"not_pairing\","
              "\"message\":\"Board is not in pairing mode.\"}",
              pair_id, pair_has);
        }
        return BLE_ATT_ERR_INSUFFICIENT_AUTHEN;
      }
      if (strstr(s_ble_cmd_copy, "\"pair_token\"") != NULL) {
        struct ble_gap_conn_desc iddesc;
        char hex[65];
        memset(&iddesc, 0, sizeof(iddesc));
        bool sent = false;
        if (ble_gap_conn_find(s_conn_handle, &iddesc) == 0 &&
            (board_pair_copy_token_hex(iddesc.peer_id_addr.type,
                                       iddesc.peer_id_addr.val, hex,
                                       sizeof(hex)) ||
             board_pair_copy_token_hex(iddesc.peer_ota_addr.type,
                                       iddesc.peer_ota_addr.val, hex,
                                       sizeof(hex)))) {
          char body[180];
          snprintf(body, sizeof(body),
                   "{\"channel\":\"cmd_ack\",\"ok\":true,\"code\":\"paired\","
                   "\"api_token\":\"%s\"}",
                   hex);
          {
            uint32_t pair_id = 0;
            bool pair_has = cmd_wire_correlation_id(s_ble_cmd_copy, &pair_id);
            cmd_wire_notify_with_id(body, pair_id, pair_has);
          }
          sent = true;
        }
        if (!sent) {
          uint32_t pair_id = 0;
          bool pair_has = cmd_wire_correlation_id(s_ble_cmd_copy, &pair_id);
          cmd_wire_notify_with_id(
              "{\"channel\":\"cmd_ack\",\"ok\":false,\"code\":\"not_pairing\","
              "\"message\":\"Board is not in pairing mode.\"}",
              pair_id, pair_has);
        }
        return 0;
      }
      esp_err_t derr =
          web_server_ble_command_dispatch(s_ble_cmd_copy, om_len);
      if (derr == ESP_ERR_TIMEOUT) {
        return BLE_ATT_ERR_UNLIKELY;
      }
      cmd_wire_note_dispatch_result(derr);
      if (!web_server_ble_dispatch_custom_ack_was_sent()) {
        ble_task_notify_command_result(derr, s_ble_cmd_copy);
      }
      if (derr == ESP_OK && s_snap_notify_enabled &&
          strstr(s_ble_cmd_copy, "\"session_claim\"") != NULL) {
        web_server_note_full_snapshot_needed();
        czechmate_on_game_state_changed();
      }
      if (derr == ESP_OK || derr == ESP_ERR_NOT_SUPPORTED) {
        ESP_LOGD(TAG,
                 "[STAGING] CMD dispatch %s (%u B) — ATT write response OK",
                 esp_err_to_name(derr), (unsigned)om_len);
        return 0;
      }
      /*
       * ATT Insufficient Authorization (0x08) is only for a real SMP reject
       * (needs_encryption ack already sent). iOS maps 0x08 to apple-code 8
       * "Authorization is insufficient". Web-lock and other app rejects stay
       * in cmd_ack and the write itself succeeds.
       */
      if (derr == ESP_ERR_INVALID_STATE &&
          web_server_ble_dispatch_custom_ack_was_sent()) {
        ESP_LOGW(TAG, "CMD blocked: encryption required");
        return BLE_ATT_ERR_INSUFFICIENT_AUTHOR;
      }
      if (derr == ESP_ERR_INVALID_STATE || derr == ESP_ERR_NOT_ALLOWED) {
        ESP_LOGW(TAG, "CMD app reject %s — ATT OK, see cmd_ack",
                 esp_err_to_name(derr));
        return 0;
      }
      if (derr == ESP_ERR_NOT_FOUND) {
        ESP_LOGW(TAG, "CMD missing field");
        return BLE_ATT_ERR_ATTR_NOT_FOUND;
      }
      if (derr == ESP_ERR_INVALID_ARG) {
        ESP_LOGW(TAG, "CMD invalid JSON/args");
        return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
      }
      ESP_LOGW(TAG, "CMD dispatch: %s", esp_err_to_name(derr));
      return BLE_ATT_ERR_UNLIKELY;
    }
    break;
  default:
    break;
  }
  return BLE_ATT_ERR_UNLIKELY;
}

static const struct ble_gatt_svc_def czechmate_svcs[] = {
    {
        .type = BLE_GATT_SVC_TYPE_PRIMARY,
        .uuid = &czechmate_svc_uuid.u,
        .characteristics =
            (struct ble_gatt_chr_def[]){
                {
                    .uuid = &czechmate_snap_chr_uuid.u,
                    .access_cb = czechmate_gatt_access,
                    .flags = BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_NOTIFY,
                    .val_handle = &g_snap_val_handle,
                },
                {
                    .uuid = &czechmate_cmd_chr_uuid.u,
                    .access_cb = czechmate_gatt_access,
                    .flags = BLE_GATT_CHR_F_WRITE,
                    .val_handle = &g_cmd_val_handle,
                },
                {
                    .uuid = &czechmate_net_chr_uuid.u,
                    .access_cb = czechmate_gatt_access,
                    .flags = BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_NOTIFY,
                    .val_handle = &g_net_val_handle,
                },
                {
                    .uuid = &czechmate_cmd_ack_chr_uuid.u,
                    .access_cb = czechmate_gatt_access,
                    .flags = BLE_GATT_CHR_F_NOTIFY,
                    .val_handle = &g_cmd_ack_val_handle,
                },
                {
                    0,
                },
            },
    },
    {
        0,
    },
};

/** @brief Czechmate advertise. */
static void czechmate_advertise(void) {
  struct ble_gap_adv_params adv_params;
  struct ble_hs_adv_fields fields;
  struct ble_hs_adv_fields rsp_fields;
  int rc;

  ESP_LOGD(TAG, "[STAGING] czechmate_advertise: set ADV + scanRsp fields");

  /*
   * Primary ADV packet (max 31 B):
   * Flags: 3 B (2 header + 1 value)
   * UUID128: 18 B (2 header + 16 UUID)
   * = 21 B — OK, below the 31 B limit.
   * Name moved to Scan Response (makes room, iOS 13+ sends ScanReq
   * automatically).
   */
  memset(&fields, 0, sizeof(fields));
  fields.flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
  fields.uuids128 = &czechmate_svc_uuid;
  fields.num_uuids128 = 1;
  fields.uuids128_is_complete = 1;

  rc = ble_gap_adv_set_fields(&fields);
  if (rc != 0) {
    ESP_LOGE(TAG, "adv_set_fields rc=%d", rc);
    return;
  }

  /* Scan Response: full name (iOS reads it as
   * CBAdvertisementDataLocalNameKey). */
  memset(&rsp_fields, 0, sizeof(rsp_fields));
  const char *name = "CZECHMATE";
  rsp_fields.name = (uint8_t *)name;
  rsp_fields.name_len = strlen(name);
  rsp_fields.name_is_complete = 1;
  /* Scan response, company id 0x02E5 (Espressif) + magic 0xC2 + status.
   * status bit0 = pairing window, bit1 = a commander already holds the link.
   * Phones read this instead of opening a second GATT connection. */
  static uint8_t s_pair_mfg[4];
  uint8_t air = 0;
  if (s_pair_window_open) {
    air |= 1u;
  }
  if (s_conn_handle != BLE_HS_CONN_HANDLE_NONE) {
    air |= 2u;
  }
  s_pair_mfg[0] = 0xE5;
  s_pair_mfg[1] = 0x02;
  s_pair_mfg[2] = 0xC2;
  s_pair_mfg[3] = air;
  rsp_fields.mfg_data = s_pair_mfg;
  rsp_fields.mfg_data_len = sizeof(s_pair_mfg);

  rc = ble_gap_adv_rsp_set_fields(&rsp_fields);
  if (rc != 0) {
    /* Scan response is not critical — log but continue */
    ESP_LOGW(TAG, "adv_rsp_set_fields rc=%d", rc);
  }

  memset(&adv_params, 0, sizeof(adv_params));
  adv_params.conn_mode = BLE_GAP_CONN_MODE_UND;
  adv_params.disc_mode = BLE_GAP_DISC_MODE_GEN;
  rc = ble_gap_adv_start(BLE_OWN_ADDR_PUBLIC, NULL, BLE_HS_FOREVER, &adv_params,
                         czechmate_gap_event, NULL);
  if (rc != 0) {
    /* Fallback: RPA (random private address) — if the ESP does not have a valid public BD
     * addr. */
    ESP_LOGW(TAG, "adv_start PUBLIC rc=%d — fallback na RPA", rc);
    rc =
        ble_gap_adv_start(BLE_OWN_ADDR_RPA_PUBLIC_DEFAULT, NULL, BLE_HS_FOREVER,
                          &adv_params, czechmate_gap_event, NULL);
    if (rc != 0) {
      ESP_LOGE(TAG, "adv_start RPA fallback rc=%d", rc);
      return;
    }
    ESP_LOGD(TAG, "[STAGING] adv_start ok (RPA address)");
  } else {
    ESP_LOGD(TAG, "[STAGING] adv_start ok (PUBLIC address)");
  }
}

/**
 * Discoverable advertising (undirected GAP) will start again.
 * Call after a connection drop or when the watchdog detects that ADV has stopped — iOS then board
 * will see again in the scan even after hours of uptime.
 */
static void czechmate_gap_restart_advertising(void) {
  int sr = ble_gap_adv_stop();
  if (sr != 0) {
    ESP_LOGD(TAG, "adv_stop rc=%d (typically OK if ADV was no longer running)", sr);
  }
  czechmate_advertise();
}

/** @brief Peer has bond. */
static bool peer_has_bond(const ble_addr_t *addr) {
  if (addr == NULL) {
    return false;
  }
  struct ble_store_key_sec key;
  struct ble_store_value_sec value;
  memset(&key, 0, sizeof(key));
  key.peer_addr = *addr;
  return ble_store_read_peer_sec(&key, &value) == 0;
}

/** @brief Discard admitted peer. */
static void discard_admitted_peer(void) {
  if (!s_admit_unknown || s_new_pair_done ||
      s_conn_handle == BLE_HS_CONN_HANDLE_NONE) {
    return;
  }
  struct ble_gap_conn_desc desc;
  if (ble_gap_conn_find(s_conn_handle, &desc) == 0) {
    ble_store_util_delete_peer(&desc.peer_id_addr);
    if (ble_addr_cmp(&desc.peer_id_addr, &desc.peer_ota_addr) != 0) {
      ble_store_util_delete_peer(&desc.peer_ota_addr);
    }
  }
  s_admit_unknown = false;
  s_pending_pair_json_ready = false;
  ESP_LOGW(TAG, "[STAGING] pairing: unfinished bond discarded");
  ble_gap_terminate(s_conn_handle, BLE_ERR_CONN_TERM_LOCAL);
}

/** NimBLE host context. The window flag is already cleared by claim. */
static void pair_window_cleanup(void) {
  if (s_pair_window_timer != NULL) {
    (void)esp_timer_stop(s_pair_window_timer);
  }
  discard_admitted_peer();
  czechmate_gap_restart_advertising();
}

/** @brief Pair expire timer cb. */
static void pair_expire_timer_cb(void *arg) {
  (void)arg;
  if (!s_pair_window_open || s_pair_timer_gen != s_pair_window_gen ||
      !s_pair_expire_ev_ready) {
    return;
  }
  struct ble_npl_eventq *evq = nimble_port_get_dflt_eventq();
  if (evq == NULL) {
    return;
  }
  ble_npl_eventq_put(evq, &s_pair_expire_ev);
}

/** @brief Pair expire npl cb. */
static void pair_expire_npl_cb(struct ble_npl_event *ev) {
  (void)ev;
  if (s_pair_timer_gen != s_pair_window_gen) {
    return;
  }
  if (!ble_task_claim_pairing_success()) {
    return;
  }
  ESP_LOGI(TAG, "[STAGING] pairing window expired");
  ble_task_publish_pairing_result(false);
  pair_window_cleanup();
}

/** @brief Pair window arm. */
static void pair_window_arm(void) {
  /* Keep existing bonds intact across triple-clicks so bonded phones stay valid. */
  s_admit_unknown = false;
  s_new_pair_done = false;
  s_pending_pair_json_ready = false;
  uint16_t conn_to_drop = s_conn_handle;
  if (conn_to_drop != BLE_HS_CONN_HANDLE_NONE &&
      ble_gap_terminate(conn_to_drop, BLE_ERR_REM_USER_CONN_TERM) == 0) {
    ESP_LOGI(TAG, "[STAGING] pairing: terminating active link handle=%d",
             (int)conn_to_drop);
  }
  if (s_pair_window_timer == NULL) {
    const esp_timer_create_args_t args = {
        .callback = &pair_expire_timer_cb,
        .name = "ble_pair_win",
        .skip_unhandled_events = true,
    };
    if (esp_timer_create(&args, &s_pair_window_timer) != ESP_OK) {
      ESP_LOGE(TAG, "pairing window timer create failed");
    }
  }
  if (!s_pair_expire_ev_ready) {
    ble_npl_event_init(&s_pair_expire_ev, pair_expire_npl_cb, NULL);
    s_pair_expire_ev_ready = true;
  }
  taskENTER_CRITICAL(&s_pair_mux);
  s_pair_window_open = true;
  s_pair_window_gen++;
  s_pair_timer_gen = s_pair_window_gen;
  s_pair_pulse = true;
  s_pair_result = 0;
  taskEXIT_CRITICAL(&s_pair_mux);
  if (s_pair_window_timer != NULL) {
    (void)esp_timer_stop(s_pair_window_timer);
    (void)esp_timer_start_once(s_pair_window_timer, PAIR_WINDOW_US);
  }
  ESP_LOGI(TAG, "[STAGING] pairing window open (60 s)");
  czechmate_gap_restart_advertising();
}

bool ble_task_pairing_window_is_open(void) { return s_pair_window_open; }

bool ble_task_pairing_pulse_wanted(void) { return s_pair_pulse; }

void ble_task_publish_pairing_result(bool success) {
  taskENTER_CRITICAL(&s_pair_mux);
  s_pair_result = success ? 1 : 2;
  s_pair_pulse = false;
  taskEXIT_CRITICAL(&s_pair_mux);
}

bool ble_task_take_pairing_result(bool *success) {
  uint8_t result;
  taskENTER_CRITICAL(&s_pair_mux);
  result = s_pair_result;
  s_pair_result = 0;
  taskEXIT_CRITICAL(&s_pair_mux);
  if (result == 0) {
    return false;
  }
  if (success != NULL) {
    *success = (result == 1);
  }
  return true;
}

bool ble_task_claim_pairing_success(void) {
  bool claimed = false;
  taskENTER_CRITICAL(&s_pair_mux);
  if (s_pair_window_open) {
    s_pair_window_open = false;
    s_pair_window_gen++;
    claimed = true;
  }
  taskEXIT_CRITICAL(&s_pair_mux);
  return claimed;
}

/** @brief Pair finish npl cb. */
static void pair_finish_npl_cb(struct ble_npl_event *ev) {
  (void)ev;
  pair_window_cleanup();
}

void ble_task_finish_pairing_window(void) {
  struct ble_npl_eventq *evq = nimble_port_get_dflt_eventq();
  if (evq == NULL) {
    return;
  }
  if (!s_pair_finish_ev_ready) {
    ble_npl_event_init(&s_pair_finish_ev, pair_finish_npl_cb, NULL);
    s_pair_finish_ev_ready = true;
  }
  ble_npl_eventq_put(evq, &s_pair_finish_ev);
}

/** @brief Czechmate pair npl cb. */
static void czechmate_pair_npl_cb(struct ble_npl_event *ev) {
  (void)ev;
  if (s_pair_window_open) {
    if (ble_task_claim_pairing_success()) {
      ESP_LOGI(TAG, "[STAGING] pairing window cancelled");
      ble_task_publish_pairing_result(false);
      pair_window_cleanup();
    }
    return;
  }
  pair_window_arm();
}

void ble_task_request_pairing(void) {
  if (!ble_hs_synced()) {
    ESP_LOGW(TAG, "[STAGING] pairing: host not synced yet");
    return;
  }
  struct ble_npl_eventq *evq = nimble_port_get_dflt_eventq();
  if (evq == NULL) {
    return;
  }
  if (!s_pair_npl_ev_inited) {
    ble_npl_event_init(&s_pair_npl_ev, czechmate_pair_npl_cb, NULL);
    s_pair_npl_ev_inited = true;
  }
  ble_npl_eventq_put(evq, &s_pair_npl_ev);
}

/** @brief Czechmate idle adv watchdog host. */
static void czechmate_idle_adv_watchdog_host(void *param) {
  (void)param;
  if (s_conn_handle != BLE_HS_CONN_HANDLE_NONE) {
    return;
  }
  if (ble_gap_adv_active()) {
    return;
  }
  ESP_LOGW(TAG,
           "GAP: no BLE connection and advertising is not running — restart GAP (visibility "
           "pro sken v aplikaci)");
  czechmate_gap_restart_advertising();
}

/** @brief Czechmate idle adv watchdog npl cb. */
static void czechmate_idle_adv_watchdog_npl_cb(struct ble_npl_event *ev) {
  (void)ev;
  czechmate_idle_adv_watchdog_host(NULL);
}

/** @brief Adv watchdog timer cb. */
static void adv_watchdog_timer_cb(void *arg) {
  (void)arg;
  if (!ble_hs_synced()) {
    return;
  }
  struct ble_npl_eventq *evq = nimble_port_get_dflt_eventq();
  if (evq == NULL) {
    return;
  }
  if (!s_idle_adv_watchdog_npl_ev_inited) {
    ble_npl_event_init(&s_idle_adv_watchdog_npl_ev,
                       czechmate_idle_adv_watchdog_npl_cb, NULL);
    s_idle_adv_watchdog_npl_ev_inited = true;
  }
  ble_npl_eventq_put(evq, &s_idle_adv_watchdog_npl_ev);
}

/** @brief Czechmate start adv watchdog timer. */
static void czechmate_start_adv_watchdog_timer(void) {
  if (s_adv_watchdog_timer != NULL) {
    return;
  }
  const esp_timer_create_args_t args = {
      .callback = &adv_watchdog_timer_cb,
      .arg = NULL,
      .dispatch_method = ESP_TIMER_TASK,
      .name = "ble_adv_wd",
      .skip_unhandled_events = true,
  };
  esp_err_t e = esp_timer_create(&args, &s_adv_watchdog_timer);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "adv watchdog esp_timer_create: %s", esp_err_to_name(e));
    return;
  }
  /* 45 s: longer than Wi‑Fi coexistence jitter; shorter than the typical "I forget to scan". */
  e = esp_timer_start_periodic(s_adv_watchdog_timer, 45 * 1000 * 1000);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "adv watchdog esp_timer_start_periodic: %s", esp_err_to_name(e));
    return;
  }
  ESP_LOGI(TAG,
           "GAP advertising watchdog: every 45 s check (only without active "
           "BLE connection = no pair/central)");
}

#if CONFIG_BT_NIMBLE_SECURITY_ENABLE
/** @brief Smp allowed for link. */
static bool smp_allowed_for_link(void) {
  if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE) {
    return false;
  }
  /* Known bond: quiet encryption. Unknown peer: only inside the window. */
  if (!s_admit_unknown) {
    return true;
  }
  return s_pair_window_open;
}

/** @brief Czechmate security retry cb. */
static void czechmate_security_retry_cb(struct ble_npl_event *ev) {
  (void)ev;
  if (!s_sec_retry_co_ready || s_conn_handle == BLE_HS_CONN_HANDLE_NONE) {
    return;
  }
  if (!smp_allowed_for_link()) {
    ESP_LOGW(TAG, "[STAGING] SMP skipped: unknown peer outside pairing window");
    discard_admitted_peer();
    return;
  }
  if (ble_task_conn_is_encrypted()) {
    ESP_LOGI(TAG, "[STAGING] SMP: encryption OK (after delayed retry)");
    s_sec_deferred_attempts = 0;
    return;
  }
  int rc = ble_gap_security_initiate(s_conn_handle);
  ESP_LOGI(TAG,
           "[STAGING] SMP deferred attempt %u: ble_gap_security_initiate rc=%d",
           (unsigned)(s_sec_deferred_attempts + 1), rc);
  s_sec_deferred_attempts++;
  if (s_sec_deferred_attempts < 6 && !ble_task_conn_is_encrypted()) {
    ble_npl_error_t e = ble_npl_callout_reset(
        &s_sec_retry_co, ble_npl_time_ms_to_ticks32(2500));
    if (e != BLE_NPL_OK) {
      ESP_LOGW(TAG, "SMP callout_reset rc=%d", (int)e);
    }
  } else if (!ble_task_conn_is_encrypted()) {
    ESP_LOGW(TAG,
             "[STAGING] SMP: still no encryption after %u retries",
             (unsigned)s_sec_deferred_attempts);
    s_sec_deferred_attempts = 0;
  }
}
#endif

/** @brief Czechmate gap event. */
static int czechmate_gap_event(struct ble_gap_event *event, void *arg) {
  (void)arg;
  ESP_LOGD(TAG, "[STAGING] GAP event type=%d", (int)event->type);
  switch (event->type) {
  case BLE_GAP_EVENT_CONNECT:
    if (event->connect.status == 0) {
      if (s_conn_handle != BLE_HS_CONN_HANDLE_NONE &&
          event->connect.conn_handle != s_conn_handle) {
        ESP_LOGW(TAG, "[STAGING] pairing: second link refused (board busy)");
        ble_gap_terminate(event->connect.conn_handle, BLE_ERR_CONN_TERM_LOCAL);
        return 0;
      }
      struct ble_gap_conn_desc arrived;
      memset(&arrived, 0, sizeof(arrived));
      bool known = false;
      if (ble_gap_conn_find(event->connect.conn_handle, &arrived) == 0) {
        known = peer_has_bond(&arrived.peer_id_addr) ||
                peer_has_bond(&arrived.peer_ota_addr);
      }
      if (!known && !s_pair_window_open) {
        ESP_LOGW(TAG, "[STAGING] pairing: unknown peer rejected (window closed)");
        ble_gap_terminate(event->connect.conn_handle, BLE_ERR_CONN_TERM_LOCAL);
        return 0;
      }
      s_conn_handle = event->connect.conn_handle;
      cmd_wire_on_ble_connect();
      s_admit_unknown = !known;
      s_new_pair_done = false;
      s_pending_pair_json_ready = false;
      ESP_LOGI(TAG, "connected handle=%d known=%d", s_conn_handle, (int)known);
      if (known) {
        const ble_addr_t *id = peer_has_bond(&arrived.peer_id_addr)
                                   ? &arrived.peer_id_addr
                                   : &arrived.peer_ota_addr;
        board_pair_on_ble_up(id->type, id->val);
        char hex[65];
        bool have = board_pair_copy_token_hex(id->type, id->val, hex, sizeof(hex));
        /* A bond from before command tokens, inside the window, is the
         * pairing that should mint the token and close the window. */
        if (!have && s_pair_window_open && ble_task_claim_pairing_success()) {
          have = board_pair_issue_for_peer(id->type, id->val, hex, sizeof(hex)) ==
                 ESP_OK;
          ble_task_publish_pairing_result(have);
          pair_window_cleanup();
          if (have) {
            ESP_LOGI(TAG, "[STAGING] pairing: token issued for known bond");
          } else {
            ESP_LOGW(TAG, "[STAGING] pairing: token issue failed for known bond");
          }
        }
        if (have) {
          snprintf(s_pending_pair_json, sizeof(s_pending_pair_json),
                   "{\"channel\":\"cmd_ack\",\"ok\":true,\"code\":\"paired\","
                   "\"api_token\":\"%s\"}",
                   hex);
          s_pending_pair_json_ready = true;
        }
      }
      transport_policy_on_ble_connect(s_conn_handle);
      web_server_note_ble_link();
#if CONFIG_ESP_COEX_ENABLED
      /* One Wi‑Fi + BLE radio: without moving to BLE, ATT often does not respond at all (iOS
       * "0 services"). PREFER_BALANCE was not enough for some C6 + AP+STA — we give
       * BLE more weight for the duration of the connection. */
      {
        esp_err_t ce = esp_coex_preference_set(ESP_COEX_PREFER_BT);
        if (ce != ESP_OK) {
          ESP_LOGW(TAG, "esp_coex_preference_set(BT) failed: %s",
                   esp_err_to_name(ce));
        } else {
          ESP_LOGI(TAG,
                   "coexistence: PREFER_BT while BLE connected (ATT/GATT)");
        }
      }
#endif
#if CONFIG_BT_NIMBLE_SECURITY_ENABLE
      /* iOS: SMP before central office completes GATT discovery often terminates disconnect 531 /
       * enc_change status≠0. Application typically starts discovery ~0.5-1.5s after LINK —
       * delay first ble_gap_security_initiate (~1.8s). */
      {
        s_sec_deferred_attempts = 0;
        if (s_sec_retry_co_ready) {
          ble_npl_callout_stop(&s_sec_retry_co);
          ble_npl_error_t ce = ble_npl_callout_reset(
              &s_sec_retry_co, ble_npl_time_ms_to_ticks32(1800));
          if (ce != BLE_NPL_OK) {
            ESP_LOGW(TAG, "SMP defer callout_reset rc=%d — immediate initiate",
                     (int)ce);
            int src = ble_gap_security_initiate(event->connect.conn_handle);
            ESP_LOGI(TAG, "[STAGING] ble_gap_security_initiate(fallback) rc=%d",
                     src);
            if (src != 0 && !ble_task_conn_is_encrypted()) {
              (void)ble_npl_callout_reset(
                  &s_sec_retry_co, ble_npl_time_ms_to_ticks32(450));
            }
          }
        } else {
          int src = ble_gap_security_initiate(event->connect.conn_handle);
          ESP_LOGI(TAG, "[STAGING] ble_gap_security_initiate(no_timer) rc=%d",
                   src);
        }
      }
#endif
      /* Keep advertising so another phone can see "busy" without a second link. */
      czechmate_gap_restart_advertising();
    } else {
      s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
      czechmate_gap_restart_advertising();
    }
    return 0;
#if CONFIG_BT_NIMBLE_SECURITY_ENABLE
  case BLE_GAP_EVENT_ENC_CHANGE:
    ESP_LOGI(TAG,
             "GAP enc_change status=%d handle=%u (0=ok; otherwise see ble_hs_errno /"
             "hci)",
             (int)event->enc_change.status,
             (unsigned)event->enc_change.conn_handle);
    if (event->enc_change.status == 0 &&
        event->enc_change.conn_handle == s_conn_handle) {
      struct ble_gap_conn_desc edesc = {0};
      if (ble_gap_conn_find(s_conn_handle, &edesc) == 0) {
        ESP_LOGI(TAG,
                 "[STAGING] po enc_change: encrypted=%u authenticated=%u bonded=%u "
                 "key_size=%u",
                 (unsigned)edesc.sec_state.encrypted,
                 (unsigned)edesc.sec_state.authenticated,
                 (unsigned)edesc.sec_state.bonded,
                 (unsigned)edesc.sec_state.key_size);
        if (edesc.sec_state.encrypted && s_sec_retry_co_ready) {
          ble_npl_callout_stop(&s_sec_retry_co);
          s_sec_deferred_attempts = 0;
        }
        if (edesc.sec_state.encrypted && s_pending_pair_json_ready &&
            s_cmd_ack_notify_enabled) {
          ble_task_notify_cmd_ack_json(s_pending_pair_json);
        }
        if (edesc.sec_state.encrypted && s_snap_notify_enabled) {
          web_server_note_full_snapshot_needed();
          czechmate_on_game_state_changed();
        }
      }
    } else if (event->enc_change.status != 0) {
      ESP_LOGW(TAG,
               "[STAGING] pairing: enc_change failed status=%d handle=%u — "
               "terminating link",
               (int)event->enc_change.status,
               (unsigned)event->enc_change.conn_handle);
      if (event->enc_change.conn_handle == s_conn_handle &&
          s_sec_retry_co_ready) {
        ble_npl_callout_stop(&s_sec_retry_co);
        s_sec_deferred_attempts = 0;
      }
      ble_gap_terminate(event->enc_change.conn_handle,
                        BLE_ERR_REM_USER_CONN_TERM);
    }
    return 0;
  case BLE_GAP_EVENT_PARING_COMPLETE:
    ESP_LOGI(TAG,
             "GAP pairing_complete status=%d handle=%u",
             (int)event->pairing_complete.status,
             (unsigned)event->pairing_complete.conn_handle);
    if (event->pairing_complete.status == 0 && s_admit_unknown &&
        event->pairing_complete.conn_handle == s_conn_handle) {
      if (!ble_task_claim_pairing_success()) {
        ESP_LOGW(TAG, "[STAGING] pairing finished after the window closed");
        discard_admitted_peer();
        return 0;
      }
      bool issued = false;
      struct ble_gap_conn_desc done;
      memset(&done, 0, sizeof(done));
      if (ble_gap_conn_find(s_conn_handle, &done) == 0) {
        char hex[65];
        if (board_pair_issue_for_peer(done.peer_id_addr.type, done.peer_id_addr.val,
                                      hex, sizeof(hex)) == ESP_OK) {
          issued = true;
          s_new_pair_done = true;
          snprintf(s_pending_pair_json, sizeof(s_pending_pair_json),
                   "{\"channel\":\"cmd_ack\",\"ok\":true,\"code\":\"paired\","
                   "\"api_token\":\"%s\"}",
                   hex);
          s_pending_pair_json_ready = true;
          board_pair_on_ble_up(done.peer_id_addr.type, done.peer_id_addr.val);
          if (s_cmd_ack_notify_enabled && ble_task_conn_is_encrypted()) {
            ble_task_notify_cmd_ack_json(s_pending_pair_json);
          }
          if (s_snap_notify_enabled && ble_task_conn_is_encrypted()) {
            web_server_note_full_snapshot_needed();
            czechmate_on_game_state_changed();
          }
          ESP_LOGI(TAG, "[STAGING] pairing: token issued, window closed");
        } else {
          ESP_LOGW(TAG, "[STAGING] pairing: token issue failed");
        }
      }
      /* Failure leaves s_new_pair_done clear so cleanup drops the partial bond. */
      ble_task_publish_pairing_result(issued);
      pair_window_cleanup();
    } else if (s_admit_unknown && !s_new_pair_done &&
               event->pairing_complete.status != 0) {
      if (ble_task_claim_pairing_success()) {
        ESP_LOGW(TAG, "[STAGING] pairing failed, partial bond removed");
        ble_task_publish_pairing_result(false);
        pair_window_cleanup();
      } else {
        struct ble_gap_conn_desc failed;
        if (ble_gap_conn_find(event->pairing_complete.conn_handle, &failed) == 0) {
          ble_store_util_delete_peer(&failed.peer_id_addr);
        }
        ESP_LOGW(TAG, "[STAGING] pairing failed, partial bond removed");
      }
    }
    return 0;
  case BLE_GAP_EVENT_REPEAT_PAIRING: {
    if (!s_pair_window_open) {
      ESP_LOGW(TAG, "[STAGING] REPEAT_PAIRING ignored (window closed)");
      return BLE_GAP_REPEAT_PAIRING_IGNORE;
    }
    struct ble_gap_conn_desc desc;
    int rc = ble_gap_conn_find(event->repeat_pairing.conn_handle, &desc);
    if (rc == 0) {
      ble_store_util_delete_peer(&desc.peer_id_addr);
    }
    s_admit_unknown = true;
    s_new_pair_done = false;
    return BLE_GAP_REPEAT_PAIRING_RETRY;
  }
  case BLE_GAP_EVENT_PASSKEY_ACTION: {
    const uint8_t act = event->passkey.params.action;
    ESP_LOGI(TAG, "[STAGING] PASSKEY_ACTION act=%u numcmp=%" PRIu32,
             (unsigned)act, (uint32_t)event->passkey.params.numcmp);
    if (act == BLE_SM_IOACT_NONE) {
      return 0;
    }
    struct ble_sm_io io = {0};
    io.action = act;
    switch (act) {
    case BLE_SM_IOACT_NUMCMP:
      /* Headless peripherals: the user verifies the value on the phone (iOS). */
      io.numcmp_accept = 1;
      break;
    case BLE_SM_IOACT_DISP:
      io.passkey = event->passkey.params.numcmp;
      break;
    case BLE_SM_IOACT_INPUT:
      io.passkey = event->passkey.params.numcmp;
      break;
    default:
      ESP_LOGW(TAG, "PASSKEY_ACTION act=%u — not supported (eg OOB)", (unsigned)act);
      return 0;
    }
    int rc = ble_sm_inject_io(event->passkey.conn_handle, &io);
    if (rc != 0) {
      ESP_LOGW(TAG, "ble_sm_inject_io act=%u rc=%d", (unsigned)act, rc);
    }
    return 0;
  }
#endif
  case BLE_GAP_EVENT_DISCONNECT:
#if CONFIG_BT_NIMBLE_SECURITY_ENABLE
    if (s_sec_retry_co_ready) {
      ble_npl_callout_stop(&s_sec_retry_co);
    }
    s_sec_deferred_attempts = 0;
#endif
    /* Release ongoing BLE OTA stream — otherwise hang s_ble_ota_rx + s_ota_sem. */
    ota_update_ble_on_disconnect();
    ble_note_drop();
    if (s_admit_unknown && !s_new_pair_done) {
      ble_store_util_delete_peer(&event->disconnect.conn.peer_id_addr);
      if (ble_addr_cmp(&event->disconnect.conn.peer_id_addr,
                       &event->disconnect.conn.peer_ota_addr) != 0) {
        ble_store_util_delete_peer(&event->disconnect.conn.peer_ota_addr);
      }
      if (ble_task_claim_pairing_success()) {
        ESP_LOGW(TAG, "[STAGING] pairing: disconnect before token, window closed");
        ble_task_publish_pairing_result(false);
        pair_window_cleanup();
      }
    }
    s_conn_handle = BLE_HS_CONN_HANDLE_NONE;
    s_admit_unknown = false;
    s_new_pair_done = false;
    s_pending_pair_json_ready = false;
    board_pair_on_ble_down();
    s_snap_notify_enabled = false;
    s_net_notify_enabled = false;
    s_cmd_ack_notify_enabled = false;
    ESP_LOGI(TAG, "disconnect reason=%d", event->disconnect.reason);
    web_game_on_client_drop();
    transport_policy_on_ble_disconnect();
    cmd_wire_on_ble_disconnect();
    web_server_note_ble_link();
#if CONFIG_ESP_COEX_ENABLED
    {
      esp_err_t ce = esp_coex_preference_set(ESP_COEX_PREFER_WIFI);
      if (ce != ESP_OK) {
        ESP_LOGW(TAG, "esp_coex_preference_set(WIFI) failed: %s",
                 esp_err_to_name(ce));
      } else {
        ESP_LOGI(TAG, "coexistence: PREFER_WIFI after BLE disconnect (web)");
      }
    }
#endif
    czechmate_gap_restart_advertising();
    return 0;
  case BLE_GAP_EVENT_SUBSCRIBE:
    if (event->subscribe.attr_handle == g_snap_val_handle) {
      s_snap_notify_enabled = event->subscribe.cur_notify;
      ESP_LOGI(TAG, "snapshot notify=%d", (int)s_snap_notify_enabled);
      if (s_snap_notify_enabled) {
        transport_policy_log_realtime_path_ble();
        web_server_note_full_snapshot_needed();
        czechmate_on_game_state_changed();
      }
    }
    if (event->subscribe.attr_handle == g_net_val_handle) {
      s_net_notify_enabled = event->subscribe.cur_notify;
      ESP_LOGI(TAG, "network notify=%d", (int)s_net_notify_enabled);
    }
    if (event->subscribe.attr_handle == g_cmd_ack_val_handle) {
      s_cmd_ack_notify_enabled = event->subscribe.cur_notify;
      ESP_LOGI(TAG, "cmd_ack notify=%d", (int)s_cmd_ack_notify_enabled);
      if (s_cmd_ack_notify_enabled && s_pending_pair_json_ready &&
          ble_task_conn_is_encrypted()) {
        ble_task_notify_cmd_ack_json(s_pending_pair_json);
      }
    }
    return 0;
  case BLE_GAP_EVENT_CONN_UPDATE_REQ:
    if (event->conn_update_req.peer_params != NULL) {
      ESP_LOGI(TAG,
               "[STAGING] conn_update_req h=%u itvl %u-%u lat=%u sup=%u (iOS "
               "— accept)",
               (unsigned)event->conn_update_req.conn_handle,
               event->conn_update_req.peer_params->itvl_min,
               event->conn_update_req.peer_params->itvl_max,
               event->conn_update_req.peer_params->latency,
               event->conn_update_req.peer_params->supervision_timeout);
    } else {
      ESP_LOGI(TAG, "[STAGING] conn_update_req h=%u",
               (unsigned)event->conn_update_req.conn_handle);
    }
    return 0;
  case BLE_GAP_EVENT_MTU:
    ESP_LOGI(TAG, "[STAGING] MTU h=%u cid=%u value=%u",
             (unsigned)event->mtu.conn_handle, (unsigned)event->mtu.channel_id,
             (unsigned)event->mtu.value);
    return 0;
  default:
    ESP_LOGD(TAG, "[STAGING] GAP event (unhandled in switch) type=%d",
             (int)event->type);
    return 0;
  }
}

/**
 * Must run BEFORE nimble_port_freertos_init() — same as ESP-IDF bleprph
 * gatt_svr_init() before guest task. ble_gatts_start() is called internally
 * ble_hs_start() only once; services added up in sync_cb would be in the ATT table
 * never received (snap/cmd handles would remain 0, iOS: "0 services").
 */
static void czechmate_gatt_register_before_host_start(void) {
  int rc;
  ble_svc_gap_init();
  ble_svc_gatt_init();
  rc = ble_gatts_count_cfg(czechmate_svcs);
  assert(rc == 0);
  rc = ble_gatts_add_svcs(czechmate_svcs);
  assert(rc == 0);
  rc = ble_svc_gap_device_name_set("CZECHMATE");
  assert(rc == 0);
  ESP_LOGI(TAG, "GATT defs queued (gap+gatt+CZECHMATE) — handles are set in "
                "ble_gatts_start()");
}

/** Pairing starts only from the triple-click gesture. */
void ble_task_pair_after_first_flash(void) {}

/** @brief Ble on sync. */
static void ble_on_sync(void) {
  ESP_LOGI(TAG,
           "ble_on_sync: ATT done — snap=%u cmd=%u net=%u ack=%u, start advertising",
           (unsigned)g_snap_val_handle, (unsigned)g_cmd_val_handle,
           (unsigned)g_net_val_handle, (unsigned)g_cmd_ack_val_handle);
  czechmate_advertise();
  czechmate_start_adv_watchdog_timer();
}

/** @brief Ble host task. */
static void ble_host_task(void *param) {
  (void)param;
  ESP_LOGD(
      TAG,
      "[STAGING] ble_host_task: entered (nimble_port_run — stack event loop)");
  nimble_port_run();
  ESP_LOGD(TAG, "[STAGING] ble_host_task: nimble_port_run returned");
  nimble_port_freertos_deinit();
}

void ble_nimble_stack_init(void) {
  /* ESP32-C6: nimble_port_init() initializes controller + host (without
   * esp_nimble_hci.h which is only when CONFIG_BT_NIMBLE_LEGACY_VHCI_ENABLE is on
   * older targets). */
  ESP_LOGD(TAG,
           "[STAGING] ble_nimble_stack_init: nimble_port_init + freertos host");
  ESP_ERROR_CHECK(nimble_port_init());
  ble_att_set_preferred_mtu(247);
  ble_hs_cfg.store_status_cb = ble_store_util_status_rr;
#if CONFIG_BT_NIMBLE_SECURITY_ENABLE
  if (!s_sec_retry_co_ready) {
    struct ble_npl_eventq *eq = nimble_port_get_dflt_eventq();
    if (eq != NULL) {
      int ci = ble_npl_callout_init(&s_sec_retry_co, eq, czechmate_security_retry_cb,
                                    NULL);
      if (ci != 0) {
        ESP_LOGW(TAG, "ble_npl_callout_init(SMP retry) failed rc=%d", ci);
      } else {
        s_sec_retry_co_ready = true;
      }
    }
  }
  /* Just Works + bonding — central (iOS) then uses encrypted ATT for long writes. */
  ble_hs_cfg.sm_io_cap = BLE_SM_IO_CAP_NO_IO;
  ble_hs_cfg.sm_bonding = 1;
  ble_hs_cfg.sm_sc = 1;
  ble_hs_cfg.sm_mitm = 0;
  /* ENC + ID — iOS often expects an identity when bonding (see SMP pairing_complete). */
  ble_hs_cfg.sm_our_key_dist |=
      (BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID);
  ble_hs_cfg.sm_their_key_dist |=
      (BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID);
#endif
  ble_hs_cfg.sync_cb = ble_on_sync;
  czechmate_gatt_register_before_host_start();
  ble_store_config_init();
  ESP_LOGI(TAG, "[STAGING] ble_store_config_init (SMP store callbacks — required for enc/link)");
  nimble_port_freertos_init(ble_host_task);
}

void ble_task_format_status(char *buf, size_t cap) {
  if (buf == NULL || cap == 0) {
    return;
  }
  snprintf(
      buf, cap,
      "BLE: %s | adv=%s | snap=%s net=%s ack=%s | h snap=%u cmd=%u net=%u ack=%u | NimBLE",
      s_conn_handle == BLE_HS_CONN_HANDLE_NONE ? "disconnected" : "connected",
      ble_gap_adv_active() ? "on" : "off",
      s_snap_notify_enabled ? "on" : "off",
      s_net_notify_enabled ? "on" : "off",
      s_cmd_ack_notify_enabled ? "on" : "off",
      (unsigned)g_snap_val_handle,
      (unsigned)g_cmd_val_handle,
      (unsigned)g_net_val_handle,
      (unsigned)g_cmd_ack_val_handle);
}

bool ble_task_host_synced(void) { return ble_hs_synced() != 0; }

void ble_task_link_quality(int *rssi, int *interval_hundredths, uint32_t *drops) {
  int out_rssi = 0;
  int out_hundredths = 0;
  if (s_conn_handle != BLE_HS_CONN_HANDLE_NONE) {
    struct ble_gap_conn_desc desc;
    if (ble_gap_conn_find(s_conn_handle, &desc) == 0) {
      out_hundredths = (int)desc.conn_itvl * 125;
    }
    int8_t raw = 0;
    if (ble_gap_conn_rssi(s_conn_handle, &raw) == 0) {
      out_rssi = (int)raw;
    }
  }
  if (rssi != NULL) {
    *rssi = out_rssi;
  }
  if (interval_hundredths != NULL) {
    *interval_hundredths = out_hundredths;
  }
  if (drops != NULL) {
    *drops = __atomic_load_n(&s_ble_drops, __ATOMIC_RELAXED);
  }
}

bool ble_task_conn_is_encrypted(void) {
  if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE) {
    return false;
  }
  struct ble_gap_conn_desc desc;
  int rc = ble_gap_conn_find(s_conn_handle, &desc);
  if (rc != 0) {
    return false;
  }
  return desc.sec_state.encrypted != 0;
}

void ble_task_push_network_info(void) {
  if (g_net_val_handle == 0) {
    ESP_LOGV(TAG, "push_network: skip (net handle 0)");
    return;
  }
  if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE || !s_net_notify_enabled) {
    ESP_LOGV(TAG, "push_network: skip (conn=%d notify=%d)",
             (int)s_conn_handle, (int)s_net_notify_enabled);
    return;
  }
  char net_json[768];
  czechmate_build_network_json(net_json, sizeof(net_json));
  size_t len = strlen(net_json);
  struct os_mbuf *om = ble_hs_mbuf_from_flat(net_json, (uint16_t)len);
  if (om == NULL) {
    ble_note_drop();
    ESP_LOGW(TAG, "push_network: mbuf alloc failed");
    return;
  }
  int rc = ble_gatts_notify_custom(s_conn_handle, g_net_val_handle, om);
  if (rc != 0) {
    ble_note_drop();
    ESP_LOGW(TAG, "push_network: notify_custom rc=%d", rc);
    return;
  }
  ESP_LOGI(TAG, "[STAGING] network notify: %s", net_json);
}

/*
 * One GATT notify = one ATT PDU with the value max (MTU − 3) B (NimBLE/iOS).
 * Old fixed chunk 400 + 4 B header "CM" = 404 B → on MTU 247 value only
 * 244 B → iOS truncates end, iOS assembles truncated parts → broken JSON ("…p\",me":0…).
 * Payload = min(remaining, ble_att_mtu − 3 − 4).
 */
#define SNAPSHOT_NOTIFY_CHUNK_CAP 508

bool ble_task_link_up(void) {
  return s_conn_handle != BLE_HS_CONN_HANDLE_NONE;
}

bool ble_task_should_push_snapshot(void) {
  if (cmd_wire_ble_snapshots_muted()) {
    return false;
  }
  if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE || !s_snap_notify_enabled) {
    return false;
  }
  if (ota_update_ble_is_rx_active()) {
    return false;
  }
  return true;
}

void ble_task_push_snapshot_json(const uint8_t *data, size_t len) {
  if (cmd_wire_ble_snapshots_muted()) {
    return;
  }
  if (data == NULL || len == 0 || g_snap_val_handle == 0) {
    ESP_LOGV(TAG, "push_snapshot: skip (no data or snap handle 0)");
    return;
  }
  if (s_conn_handle == BLE_HS_CONN_HANDLE_NONE || !s_snap_notify_enabled) {
    ESP_LOGV(TAG, "push_snapshot: skip (conn=%d notify=%d)", (int)s_conn_handle,
             (int)s_snap_notify_enabled);
    return;
  }
  uint16_t mtu = ble_att_mtu(s_conn_handle);
  if (mtu < 27) {
    mtu = 23;
  }
  size_t chunk_cap = (size_t)mtu - 7U;
  if (chunk_cap < 8U) {
    chunk_cap = 8U;
  }
  if (chunk_cap > SNAPSHOT_NOTIFY_CHUNK_CAP) {
    chunk_cap = SNAPSHOT_NOTIFY_CHUNK_CAP;
  }
  ESP_LOGD(TAG, "[STAGING] push_snapshot: %u B → notify chunk(s) mtu=%u cap=%u",
           (unsigned)len, (unsigned)mtu, (unsigned)chunk_cap);
  size_t off = 0;
  uint8_t part = 0;
  uint32_t total_u = (uint32_t)((len + chunk_cap - 1) / chunk_cap);
  if (total_u < 1U) {
    total_u = 1U;
  }
  /* The protocol has part/total in uint8 — max 255 notifications per snapshot. */
  if (total_u > 255U) {
    size_t need = (len + 254U) / 255U;
    if (need <= SNAPSHOT_NOTIFY_CHUNK_CAP && need + 7U <= (size_t)mtu) {
      chunk_cap = need;
      total_u = (uint32_t)((len + chunk_cap - 1) / chunk_cap);
    }
  }
  if (total_u > 255U) {
    ble_note_drop();
    ESP_LOGE(TAG,
             "push_snapshot: %u B @ mtu=%u cap=%u → %u chunks (max 255); MTU "
             "still or too small",
             (unsigned)len, (unsigned)mtu, (unsigned)chunk_cap,
             (unsigned)total_u);
    return;
  }
  uint8_t total = (uint8_t)total_u;
  while (off < len) {
    /* Called typically from web_server_task — a long line of notify; TWDT can't keep up otherwise. */
    (void)esp_task_wdt_reset();
    part++;
    size_t chunk = len - off;
    if (chunk > chunk_cap) {
      chunk = chunk_cap;
    }
    uint8_t pkt[4 + SNAPSHOT_NOTIFY_CHUNK_CAP];
    pkt[0] = 0x43;
    pkt[1] = 0x4D;
    pkt[2] = part;
    pkt[3] = total;
    memcpy(pkt + 4, data + off, chunk);
    struct os_mbuf *om = ble_hs_mbuf_from_flat(pkt, (uint16_t)(4 + chunk));
    if (om == NULL) {
      ble_note_drop();
      return;
    }
    int rc = ble_gatts_notify_custom(s_conn_handle, g_snap_val_handle, om);
    if (rc != 0) {
      ble_note_drop();
      ESP_LOGW(TAG, "notify_custom rc=%d", rc);
      return;
    }
    ESP_LOGD(TAG, "[STAGING] notify chunk %u/%u (%u B)", (unsigned)part,
             (unsigned)total, (unsigned)chunk);
    off += chunk;
  }
}

#else /* !CONFIG_BT_ENABLED */

void ble_nimble_stack_init(void) {}
bool ble_task_conn_is_encrypted(void) { return false; }
bool ble_task_link_up(void) { return false; }
bool ble_task_host_synced(void) { return false; }
bool ble_task_should_push_snapshot(void) { return false; }
void ble_task_push_snapshot_json(const uint8_t *data, size_t len) {
  (void)data;
  (void)len;
}
void ble_task_push_network_info(void) {}

void ble_task_link_quality(int *rssi, int *interval_hundredths, uint32_t *drops) {
  if (rssi != NULL) {
    *rssi = 0;
  }
  if (interval_hundredths != NULL) {
    *interval_hundredths = 0;
  }
  if (drops != NULL) {
    *drops = 0;
  }
}

void ble_task_notify_command_result(esp_err_t err, const char *json_body) {
  (void)err;
  (void)json_body;
}

void ble_task_notify_cmd_ack_json(const char *json_utf8) { (void)json_utf8; }
size_t ble_task_cmd_ack_max_bytes(void) { return 20; }

void ble_task_request_pairing(void) {}
void ble_task_pair_after_first_flash(void) {}
bool ble_task_pairing_window_is_open(void) { return false; }
bool ble_task_pairing_pulse_wanted(void) { return false; }
void ble_task_publish_pairing_result(bool success) { (void)success; }
bool ble_task_take_pairing_result(bool *success) {
  (void)success;
  return false;
}
bool ble_task_claim_pairing_success(void) { return false; }
void ble_task_finish_pairing_window(void) {}

void ble_task_format_status(char *buf, size_t cap) {
  if (buf && cap) {
    snprintf(buf, cap, "BLE: disabled (CONFIG_BT_ENABLED=n in sdkconfig)");
  }
}

#endif
