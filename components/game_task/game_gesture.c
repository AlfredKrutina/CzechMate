/**
 * @file game_gesture.c
 * @brief Applies gesture results: lamp/game commit, new game, pairing, sleep.
 *
 * The wave only previews colors. ha_light_request_mode() runs after the wave
 * covers every square, so a reset mid-wave leaves the previous mode.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Applies gesture results: lamp/game commit, new game, pairing, sleep.
 */

#include "freertos_chess.h"
#include "game_gesture.h"

#include "sdkconfig.h"

#include "button_gesture.h"
#include "game_hall_restore_guide.h"
#include "hall_i2c_squares.h"
#include "game_policy.h"
#include "game_task.h"
#include "game_led_direct.h"
#include "game_events.h"
#include "game_board_core.h"
#include "game_board_machine.h"
#include "game_snapshot.h"
#include "game_squares_guard.h"
#include "led_gesture_anim.h"
#include "led_mapping.h"

#include "../ble_task/include/ble_task.h"
#include "../ha_light_task/include/ha_light_task.h"
#include "../led_task/include/led_task.h"

#include "esp_log.h"
#include "esp_task_wdt.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

#include <string.h>

static const char *TAG = "GAME_GESTURE";

enum {
  DEMO_OFF = 0,
  DEMO_MOVE,
  DEMO_END,
  DEMO_LAMP,
  DEMO_COLOR,
  DEMO_PAIR,
  DEMO_CLOSE
};

/* Lesson line, not a saved game. Both sides castle, then the a-pawn promotes.
 * {from_row, from_col, to_row, to_col, kind}: 0 move, 1 castle, 2 promote.
 * Castle stores the king squares; the rook is drawn with it. row 0 = rank 1.
 */
enum { DEMO_KIND_MOVE = 0, DEMO_KIND_CASTLE = 1, DEMO_KIND_PROMOTE = 2 };

static const uint8_t k_demo_game[][5] = {
    {1, 4, 3, 4, DEMO_KIND_MOVE},    /* e2 e4 */
    {6, 4, 4, 4, DEMO_KIND_MOVE},    /* e7 e5 */
    {0, 6, 2, 5, DEMO_KIND_MOVE},    /* g1 f3 */
    {7, 1, 5, 2, DEMO_KIND_MOVE},    /* b8 c6 */
    {0, 5, 3, 2, DEMO_KIND_MOVE},    /* f1 c4 */
    {7, 5, 4, 2, DEMO_KIND_MOVE},    /* f8 c5 */
    {0, 4, 0, 6, DEMO_KIND_CASTLE},  /* white O-O */
    {7, 6, 5, 5, DEMO_KIND_MOVE},    /* g8 f6 */
    {1, 3, 2, 3, DEMO_KIND_MOVE},    /* d2 d3 */
    {7, 4, 7, 6, DEMO_KIND_CASTLE},  /* black O-O */
    {0, 1, 2, 2, DEMO_KIND_MOVE},    /* b1 c3 */
    {6, 3, 5, 3, DEMO_KIND_MOVE},    /* d7 d6 */
    {1, 0, 3, 0, DEMO_KIND_MOVE},    /* a2 a4 */
    {6, 0, 4, 0, DEMO_KIND_MOVE},    /* a7 a5 */
    {1, 1, 3, 1, DEMO_KIND_MOVE},    /* b2 b4 */
    {4, 0, 3, 1, DEMO_KIND_MOVE},    /* a5xb4 */
    {3, 0, 4, 0, DEMO_KIND_MOVE},    /* a4 a5 */
    {7, 2, 5, 4, DEMO_KIND_MOVE},    /* c8 e6 */
    {4, 0, 5, 0, DEMO_KIND_MOVE},    /* a5 a6 */
    {7, 3, 6, 3, DEMO_KIND_MOVE},    /* d8 d7 */
    {5, 0, 6, 0, DEMO_KIND_MOVE},    /* a6 a7 */
    {7, 0, 7, 1, DEMO_KIND_MOVE},    /* a8 b8 */
    {6, 0, 7, 0, DEMO_KIND_PROMOTE}, /* a7 a8=Q */
    {7, 0, 6, 1, DEMO_KIND_MOVE},    /* Qa8xb7 */
};

static uint8_t s_demo_phase;
static uint8_t s_demo_color;
static uint8_t s_demo_ply;
static bool s_demo_sent;
static TickType_t s_demo_until;

static const uint8_t k_demo_colors[][3] = {
    {255, 0, 0},   /* red */
    {0, 255, 0},   /* green */
    {0, 0, 255},   /* blue */
    {255, 255, 0}, /* yellow */
};

/** @brief Show stop leds. @note Called from `game_task`. */
static void demo_show_stop_leds(void) {
  led_gesture_stop_pair_pulse(false);
  game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_LAMP, 0, 0, 0, 0);
}

/** @brief Play move. @note Called from `game_task`. */
static void demo_play_move(uint8_t from_row, uint8_t from_col, uint8_t to_row,
                           uint8_t to_col) {
  static uint8_t to_led;
  to_led = chess_pos_to_led_index(to_row, to_col);
  game_led_flush();
  game_event_post_board_anim(GAME_EVT_ANIM_MOVE_PATH,
                             chess_pos_to_led_index(from_row, from_col), to_led);
}

/* King and rook travel together. King squares only; rook is derived. */
static void demo_play_castle(uint8_t row, uint8_t from_col, uint8_t to_col) {
  static uint8_t king_to;
  king_to = chess_pos_to_led_index(row, to_col);
  game_led_flush();
  game_event_post_board_anim(GAME_EVT_ANIM_CASTLE,
                             chess_pos_to_led_index(row, from_col), king_to);
}

/** @brief Play promote. @note Called from `game_task`. */
static void demo_play_promote(uint8_t row, uint8_t col) {
  game_led_flush();
  game_event_post_board_anim(GAME_EVT_ANIM_PROMOTE,
                             chess_pos_to_led_index(row, col), 0);
}

/** @brief Play end. @note Called from `game_task`. */
static void demo_play_end(void) {
  game_led_flush();
  game_event_post_game_end(chess_pos_to_led_index(6, 1), 0);
}

/** @brief Paint . @note Called from `game_task`. */
static void demo_paint(uint8_t index) {
  game_led_flush();
  game_event_post_led_ctrl(GAME_EVT_CTRL_LAMP, 1, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_HA_COLOR, k_demo_colors[index][0],
                           k_demo_colors[index][1], k_demo_colors[index][2],
                           255);
}

/** @brief Helper `demo_wave`. @note Called from `game_task`. */
static bool demo_wave(bool inward, uint8_t index) {
  uint32_t color = ((uint32_t)k_demo_colors[index][0] << 16) |
                   ((uint32_t)k_demo_colors[index][1] << 8) |
                   (uint32_t)k_demo_colors[index][2];
  uint32_t colors[64];
  for (int i = 0; i < 64; i++) {
    colors[i] = inward ? 0 : color;
  }
  return led_gesture_start_wave(colors, inward, color);
}

/** @brief Show tick. @note Called from `game_task`. */
static void demo_show_tick(void) {
  if (s_demo_phase == DEMO_OFF) {
    return;
  }
  TickType_t now = xTaskGetTickCount();
  switch (s_demo_phase) {
  case DEMO_MOVE:
    if ((int32_t)(now - s_demo_until) < 0) {
      break;
    }
    game_event_post_led_ctrl(GAME_EVT_CTRL_LAMP, 0, 0, 0, 0);
    if (s_demo_ply >= (uint8_t)(sizeof(k_demo_game) / sizeof(k_demo_game[0]))) {
      s_demo_sent = false;
      s_demo_phase = DEMO_END;
      break;
    }
    {
      const uint8_t *step = k_demo_game[s_demo_ply];
      uint32_t hold_ms = 1100;
      if (step[4] == DEMO_KIND_CASTLE) {
        demo_play_castle(step[0], step[1], step[3]);
        hold_ms = 1600;
      } else if (step[4] == DEMO_KIND_PROMOTE) {
        demo_play_move(step[0], step[1], step[2], step[3]);
        demo_play_promote(step[2], step[3]);
        hold_ms = 3400;
      } else {
        demo_play_move(step[0], step[1], step[2], step[3]);
      }
      s_demo_ply++;
      s_demo_until = xTaskGetTickCount() + pdMS_TO_TICKS(hold_ms);
    }
    break;
  case DEMO_END:
    if (!s_demo_sent) {
      demo_play_end();
      s_demo_sent = true;
      s_demo_until = now + pdMS_TO_TICKS(5500);
      break;
    }
    if ((int32_t)(now - s_demo_until) < 0) {
      break;
    }
    game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);
    s_demo_sent = false;
    s_demo_phase = DEMO_LAMP;
    break;
  case DEMO_LAMP:
    if (!s_demo_sent) {
      if (!demo_wave(false, 0)) {
        break;
      }
      s_demo_sent = true;
      break;
    }
    if (led_gesture_anim_busy()) {
      break;
    }
    (void)led_gesture_take_result();
    demo_paint(0);
    s_demo_color = 1;
    s_demo_sent = false;
    s_demo_until = now + pdMS_TO_TICKS(1500);
    s_demo_phase = DEMO_COLOR;
    break;
  case DEMO_COLOR:
    if ((int32_t)(now - s_demo_until) < 0) {
      break;
    }
    if (s_demo_color < (uint8_t)(sizeof(k_demo_colors) / sizeof(k_demo_colors[0]))) {
      demo_paint(s_demo_color);
      s_demo_color++;
      s_demo_until = now + pdMS_TO_TICKS(1500);
      break;
    }
    if (!led_gesture_start_pair_pulse()) {
      break;
    }
    s_demo_until = now + pdMS_TO_TICKS(3500);
    s_demo_phase = DEMO_PAIR;
    break;
  case DEMO_PAIR:
    if ((int32_t)(now - s_demo_until) < 0) {
      break;
    }
    led_gesture_stop_pair_pulse(true);
    s_demo_sent = false;
    s_demo_phase = DEMO_CLOSE;
    break;
  case DEMO_CLOSE:
    if (!s_demo_sent) {
      if (!demo_wave(true, (uint8_t)(sizeof(k_demo_colors) / sizeof(k_demo_colors[0]) - 1))) {
        break;
      }
      s_demo_sent = true;
      break;
    }
    if (led_gesture_anim_busy()) {
      break;
    }
    (void)led_gesture_take_result();
    game_event_post_led_ctrl(GAME_EVT_CTRL_LAMP, 0, 0, 0, 0);
    s_demo_sent = false;
    s_demo_ply = 0;
    s_demo_until = 0;
    s_demo_phase = DEMO_MOVE;
    break;
  default:
    s_demo_phase = DEMO_OFF;
    break;
  }
}

void game_demo_show_set(bool on) {
  if (!on) {
    if (s_demo_phase == DEMO_OFF) {
      return;
    }
    s_demo_phase = DEMO_OFF;
    s_demo_sent = false;
    demo_show_stop_leds();
    ESP_LOGI(TAG, "demo show off");
    return;
  }
  if (s_demo_phase != DEMO_OFF) {
    return;
  }
  game_gesture_cancel_new_game_dwell();
  demo_show_stop_leds();
  s_demo_sent = false;
  s_demo_color = 0;
  s_demo_ply = 0;
  s_demo_until = 0;
  s_demo_phase = DEMO_MOVE;
  ESP_LOGI(TAG, "demo show on");
}

bool game_demo_show_active(void) { return s_demo_phase != DEMO_OFF; }

#if CONFIG_CHESS_GESTURE_BUTTON

#include "driver/gpio.h"
#include "esp_sleep.h"
#include "esp_system.h"
#include "esp_wifi.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "soc/soc_caps.h"

static bool s_new_game_after_boot;
static bool s_wave_wait;
static bool s_opening_wave;
static bool s_pair_pulse_on;
static volatile bool s_lamp_wave_req;
static volatile bool s_off_wave_req;
static uint32_t s_off_cover;
static ha_mode_t s_pending_mode;
static bool s_pending_lamp_off;

/* One-shot handoff: sweep cycle ended, game start waits 600 ms on the game task. */
#define NEW_GAME_DWELL_US (600LL * 1000LL)
static esp_timer_handle_t s_dwell_timer;
static volatile uint32_t s_dwell_seq;
static volatile uint32_t s_dwell_expect;
static volatile uint32_t s_dwell_due;
static bool s_drop_snake_done;

/** @brief Helper `new_game_dwell_cb`. @note Called from `game_task`. */
static void new_game_dwell_cb(void *arg) {
  uint32_t expect = s_dwell_expect;
  (void)arg;
  if (expect != 0 && expect == s_dwell_seq) {
    s_dwell_due = expect;
  }
}

/** @brief Helper `new_game_dwell_ensure`. @note Called from `game_task`. */
static void new_game_dwell_ensure(void) {
  if (s_dwell_timer != NULL) {
    return;
  }
  const esp_timer_create_args_t args = {
      .callback = &new_game_dwell_cb,
      .name = "ng_dwell",
  };
  if (esp_timer_create(&args, &s_dwell_timer) != ESP_OK) {
    s_dwell_timer = NULL;
    ESP_LOGE(TAG, "new-game dwell timer create failed");
  }
}

/** @brief Helper `new_game_dwell_cancel`. @note Called from `game_task`. */
static void new_game_dwell_cancel(void) {
  uint32_t seq = s_dwell_seq + 1u;
  if (seq == 0u) {
    seq = 1u;
  }
  s_dwell_seq = seq;
  s_dwell_expect = 0;
  s_dwell_due = 0;
  if (s_dwell_timer != NULL) {
    (void)esp_timer_stop(s_dwell_timer);
  }
}

/** @brief Helper `new_game_dwell_arm`. @note Called from `game_task`. */
static void new_game_dwell_arm(void) {
  uint32_t seq = s_dwell_seq + 1u;
  new_game_dwell_ensure();
  if (seq == 0u) {
    seq = 1u;
  }
  s_dwell_seq = seq;
  s_dwell_due = 0;
  s_dwell_expect = 0;
  if (s_dwell_timer == NULL) {
    return;
  }
  (void)esp_timer_stop(s_dwell_timer);
  s_dwell_expect = seq;
  if (esp_timer_start_once(s_dwell_timer, NEW_GAME_DWELL_US) != ESP_OK) {
    s_dwell_expect = 0;
    ESP_LOGE(TAG, "new-game dwell timer start failed");
  }
}

/** @brief Helper `new_game_dwell_take`. @note Called from `game_task`. */
static bool new_game_dwell_take(void) {
  uint32_t due = s_dwell_due;
  if (due == 0u || due != s_dwell_seq || due != s_dwell_expect) {
    return false;
  }
  s_dwell_due = 0;
  s_dwell_expect = 0;
  return true;
}

void game_gesture_cancel_new_game_dwell(void) {
  s_new_game_after_boot = false;
  new_game_dwell_cancel();
  if (led_gesture_snake_active()) {
    s_drop_snake_done = true;
  }
}

/** @brief Helper `new_game_dwell_watch`. @note Called from `game_task`. */
static void new_game_dwell_watch(void) {
  if (s_dwell_expect == 0u && !s_new_game_after_boot) {
    return;
  }
  if (game_demo_show_active() ||
      (led_gesture_anim_busy() && !led_gesture_snake_active())) {
    s_new_game_after_boot = false;
    new_game_dwell_cancel();
  } else if (led_gesture_snake_active() &&
             (s_dwell_expect != 0u || s_new_game_after_boot)) {
    /* A new sweep replaced the cycle that armed this dwell. */
    s_new_game_after_boot = false;
    new_game_dwell_cancel();
  }
}

/** @brief Commit sweep new game. @note Called from `game_task`. */
static void commit_sweep_new_game(void) {
  if (ha_light_get_mode() == HA_MODE_HA) {
    (void)ha_light_request_mode(HA_MODE_GAME);
  }
  ESP_LOGI(TAG, "[STAGING] new game after sweep dwell");
  game_event_post_led_ctrl(GAME_EVT_CTRL_ARM_HANDOVER, 0, 0, 0, 0);
  game_apply_board_gesture_new_game_time();
  game_start_new_game();
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
  if (current_game_state == GAME_STATE_WAITING_FOR_BOARD_SETUP) {
    game_hall_restore_guide_force_resync();
    game_hall_restore_guide_sync();
  }
#endif
}

/** @brief Helper `rgb_of`. @note Called from `game_task`. */
static uint32_t rgb_of(uint8_t r, uint8_t g, uint8_t b) {
  return ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}

/** @brief Fill checker. @note Called from `game_task`. */
static void fill_checker(uint32_t out[64]) {
  for (uint8_t row = 0; row < 8; row++) {
    for (uint8_t col = 0; col < 8; col++) {
      uint32_t color = ((row + col) & 1u) ? 0xFFFFFFu : 0u;
      out[(row << 3) | col] = color;
    }
  }
}

/** @brief Fill game colors. @note Called from `game_task`. */
static void fill_game_colors(uint32_t out[64]) {
  /* Quiet board only. Movable-piece yellow, lift highlights, and destination
   * greens belong to the game LED refresh after the wave commits. */
  if (!game_active) {
    fill_checker(out);
    return;
  }
  memset(out, 0, 64 * sizeof(uint32_t));
}

/** @brief Helper `lamp_rgb_from`. @note Called from `game_task`. */
static uint32_t lamp_rgb_from(uint8_t r, uint8_t g, uint8_t b, uint8_t bright) {
  uint8_t cr = 0, cg = 0, cb = 0;
  led_correct_sk6812(r, g, b, bright, &cr, &cg, &cb);
  return rgb_of(cr, cg, cb);
}

/** @brief Helper `lamp_rgb`. @note Called from `game_task`. */
static uint32_t lamp_rgb(void) {
  uint8_t r = 255, g = 255, b = 255, bright = 255;
  bool on = true;
  ha_light_get_state(&r, &g, &b, &bright, &on);
  if (!on || (r | g | b) == 0) {
    return 0;
  }
  return lamp_rgb_from(r, g, b, bright);
}

/** Color the board spreads when the game switches into the lamp. */
static uint32_t lamp_rgb_entering(void) {
  uint32_t now = lamp_rgb();
  if (now != 0) {
    return now;
  }
  uint8_t r = 255, g = 255, b = 255, bright = 255;
  ha_light_last_lit_color(&r, &g, &b, &bright);
  return lamp_rgb_from(r, g, b, bright);
}

/** @brief Fill mode colors. @note Called from `game_task`. */
static void fill_mode_colors(ha_mode_t mode, uint32_t out[64]) {
  if (mode == HA_MODE_HA) {
    uint32_t color = lamp_rgb_entering();
    for (int i = 0; i < 64; i++) {
      out[i] = color;
    }
    return;
  }
  fill_game_colors(out);
}

/** @brief Helper `gesture_power_off`. @note Called from `game_task`. */
static void gesture_power_off(void) {
  gpio_num_t pin = (gpio_num_t)CONFIG_CHESS_GESTURE_BUTTON_GPIO;
  game_led_flush();
  game_event_post_led_ctrl(GAME_EVT_CTRL_BLACKOUT, 0, 0, 0, 0);
  ha_light_persist_mode();

  /* The hold that finished the chase must be released first, otherwise a
   * level-low wake fires immediately. */
  while (led_gesture_button_down()) {
    (void)esp_task_wdt_reset();
    game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));
  }
  game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));

  gpio_wakeup_disable(pin);
  gpio_wakeup_enable(pin, GPIO_INTR_LOW_LEVEL);
  if ((int)BUTTON_RESET != (int)pin &&
      !chess_gpio_pin_is_stm32_nrst_output((int)BUTTON_RESET)) {
    gpio_wakeup_disable(BUTTON_RESET);
    gpio_wakeup_enable(BUTTON_RESET, GPIO_INTR_LOW_LEVEL);
  }
  esp_sleep_enable_gpio_wakeup();

#if ((SOC_GPIO_DEEP_SLEEP_WAKE_VALID_GPIO_MASK) & \
     (1ULL << CONFIG_CHESS_GESTURE_BUTTON_GPIO))
  ESP_LOGI(TAG, "[STAGING] power off: deep sleep, wake GPIO%d low",
           CONFIG_CHESS_GESTURE_BUTTON_GPIO);
  esp_deep_sleep_enable_gpio_wakeup(1ULL << CONFIG_CHESS_GESTURE_BUTTON_GPIO,
                                    ESP_GPIO_WAKEUP_GPIO_LOW);
  esp_deep_sleep_start();
#else
  /* ESP32-C6 deep-sleep GPIO wake is only GPIO0-7. IO23 is not one of them
   * (and GPIO7 is the LED data pin). The 5 V rail has no load switch, so
   * "off" is LEDs dark plus light sleep. The next press wakes the CPU and
   * esp_restart() boots like a power-on. USB power stays connected. */
  ESP_LOGI(TAG,
           "[STAGING] power off: light sleep (GPIO%d cannot deep-sleep-wake), "
           "USB 5 V stays on",
           CONFIG_CHESS_GESTURE_BUTTON_GPIO);
  (void)esp_wifi_stop();
  esp_err_t sl = esp_light_sleep_start();
  /* USB-Serial/JTAG wakes light sleep at once while the button is still
   * released. That used to fall through into esp_restart(), so "off" never
   * stuck and the next press was not a power-on. */
  bool button_woke = (sl == ESP_OK && led_gesture_button_down());
  if (!button_woke) {
    if (sl != ESP_OK) {
      ESP_LOGW(TAG, "light sleep rejected (%s) — staying dark until SW1",
               esp_err_to_name(sl));
    } else {
      ESP_LOGW(TAG, "spurious wake — staying dark until SW1");
    }
    gpio_wakeup_disable(pin);
    for (;;) {
      (void)esp_task_wdt_reset();
      if (led_gesture_button_down()) {
        game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));
        if (led_gesture_button_down()) {
          while (led_gesture_button_down()) {
            (void)esp_task_wdt_reset();
            game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));
          }
          game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));
          ESP_LOGI(TAG, "[STAGING] power on from GPIO%d, restart",
                   CONFIG_CHESS_GESTURE_BUTTON_GPIO);
          esp_restart();
        }
      }
      game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));
    }
  }
  while (led_gesture_button_down()) {
    (void)esp_task_wdt_reset();
    game_led_flush(); vTaskDelay(pdMS_TO_TICKS(25));
  }
  ESP_LOGI(TAG, "[STAGING] wake on GPIO%d, restarting as power-on",
           CONFIG_CHESS_GESTURE_BUTTON_GPIO);
  esp_restart();
#endif
}

/** @brief Begin mode wave. @note Called from `game_task`. */
static bool gesture_begin_mode_wave(ha_mode_t next) {
  uint32_t colors[64];
  s_new_game_after_boot = false;
  new_game_dwell_cancel();
  /* Opening spreads the last lamp color. Closing shrinks that same color. */
  bool inward = (next == HA_MODE_GAME);
  uint32_t lamp = inward ? lamp_rgb() : lamp_rgb_entering();
  fill_mode_colors(next, colors);
  if (!led_gesture_start_wave(colors, inward, lamp)) {
    return false;
  }
  s_pending_mode = next;
  s_pending_lamp_off = false;
  s_opening_wave = false;
  s_wave_wait = true;
  ESP_LOGI(TAG, "[STAGING] wave preview %s -> %s (commit after cover)",
           next == HA_MODE_HA ? "game" : "lamp",
           next == HA_MODE_HA ? "lamp" : "game");
  return true;
}

void game_gesture_release_lamp_hold(void) {
  bool lamp_wave = s_wave_wait &&
                   (s_pending_lamp_off || s_pending_mode == HA_MODE_HA);
  s_off_wave_req = false;
  s_lamp_wave_req = false;
  s_pending_lamp_off = false;
  if (lamp_wave) {
    s_wave_wait = false;
    s_pending_mode = HA_MODE_GAME;
  }
}

void game_gesture_request_lamp_wave(void) {
  if (s_wave_wait && s_pending_mode == HA_MODE_HA) {
    return;
  }
  s_off_wave_req = false;
  s_lamp_wave_req = true;
}

void game_gesture_request_lamp_off_wave(void) {
  if (s_wave_wait) {
    return;
  }
  uint8_t r = 255, g = 255, b = 255, bright = 255;
  bool on = true;
  ha_light_get_state(&r, &g, &b, &bright, &on);
  uint8_t cr = 0, cg = 0, cb = 0;
  led_correct_sk6812(r, g, b, bright, &cr, &cg, &cb);
  s_off_cover = rgb_of(cr, cg, cb);
  s_lamp_wave_req = false;
  s_off_wave_req = true;
}

/** @brief Helper `gesture_in_puzzle`. @note Called from `game_task`. */
static bool gesture_in_puzzle(void) {
  return game_is_puzzle_active() || game_is_puzzle_setup_active();
}

/** @brief Helper `gesture_next_puzzle`. @note Called from `game_task`. */
static void gesture_next_puzzle(void) {
  uint8_t id = (*game_state_puzzle_active_id()) != 0 ? (*game_state_puzzle_active_id()) : (*game_state_puzzle_setup_id());
  uint8_t next = 1;
  if (id >= 1 && id < 5) {
    next = (uint8_t)(id + 1);
  }
  if (!game_puzzle_start(next)) {
    ESP_LOGW(TAG, "next puzzle %u did not start", (unsigned)next);
  }
}

/** @brief Begin opening. @note Called from `game_task`. */
static void gesture_begin_opening(void) {
  uint32_t colors[64];
  s_new_game_after_boot = false;
  new_game_dwell_cancel();
  for (int i = 0; i < 64; i++) {
    uint8_t t = (uint8_t)((i * 255) / 63);
    colors[i] = ((uint32_t)(40 + t / 4) << 16) | ((uint32_t)(80 + t / 3) << 8) |
                (uint32_t)(180 + t / 5);
  }
  if (led_gesture_start_wave(colors, false, 0x2864C8u)) {
    s_opening_wave = true;
    s_wave_wait = true;
    return;
  }
  (void)game_opening_ensure_and_start();
}

/** @brief Helper `handle_event`. @note Called from `game_task`. */
static void handle_event(gesture_event_t ev) {
  if (gesture_in_puzzle() && ev == GESTURE_SNAKE_START) {
    s_new_game_after_boot = false;
    new_game_dwell_cancel();
    gesture_next_puzzle();
    return;
  }
  if (gesture_in_puzzle() && ev == GESTURE_COLOR) {
    gesture_begin_opening();
    return;
  }
  if (ev == GESTURE_DEMO) {
    game_demo_show_set(!game_demo_show_active());
    return;
  }
  if (game_demo_show_active() && ev != GESTURE_NONE) {
    game_demo_show_set(false);
    return;
  }
  if (ev == GESTURE_SHUTDOWN_START) {
    /* Button task already started this. A second start after the player lets
     * go replays the symbol and then powers off. */
    game_gesture_cancel_new_game_dwell();
    if (!led_gesture_anim_busy() && button_gesture_is_down()) {
      if (!led_gesture_start_shutdown()) {
        ESP_LOGW(TAG, "shutdown did not start");
      }
    }
    return;
  }
  if (ev == GESTURE_SNAKE_START) {
    /* Button task already started this. A second start after release would
     * play the sweep again. Drop any dwell from the previous cycle. */
    s_drop_snake_done = false;
    s_new_game_after_boot = false;
    new_game_dwell_cancel();
    if (!led_gesture_anim_busy() && button_gesture_is_down()) {
      if (!led_gesture_start_snake()) {
        ESP_LOGW(TAG, "snake did not start");
      }
    }
    return;
  }
  if (led_gesture_anim_busy() && ev != GESTURE_NONE && ev != GESTURE_PAIR) {
    ESP_LOGI(TAG, "[STAGING] gesture dropped, animation busy");
    return;
  }
  switch (ev) {
  case GESTURE_TOGGLE: {
    if (hall_magnet_bench_active()) {
      hall_magnet_bench_capture();
      break;
    }
    /* One click while pairing is open closes the window. The lamp wave must
     * not start, or it fights the blue pulse. */
    if (ble_task_pairing_window_is_open() &&
        ble_task_claim_pairing_success()) {
      ESP_LOGI(TAG, "[STAGING] single click closes pairing");
      ble_task_publish_pairing_result(false);
      ble_task_finish_pairing_window();
      break;
    }
    if (ha_light_get_mode() == HA_MODE_HA) {
      uint8_t r = 0, g = 0, b = 0, bright = 255;
      bool on = true;
      ha_light_get_state(&r, &g, &b, &bright, &on);
      if (on) {
        game_gesture_request_lamp_off_wave();
      } else if (!gesture_begin_mode_wave(HA_MODE_HA)) {
        ESP_LOGW(TAG, "wave did not start");
        return;
      }
      break;
    }
    if (!gesture_begin_mode_wave(HA_MODE_HA)) {
      ESP_LOGW(TAG, "wave did not start");
      return;
    }
    break;
  }
  case GESTURE_COLOR: {
    if (ha_light_get_mode() != HA_MODE_HA) {
      ESP_LOGI(TAG, "[STAGING] double click ignored outside lamp");
      break;
    }
    static const uint8_t k_lamp_colors[][3] = {
        {255, 255, 255}, /* daylight white */
        {255, 214, 170}, /* warm white */
        {0, 0, 255},     /* blue */
        {255, 0, 0},     /* red */
    };
    uint8_t r = 0, g = 0, b = 0, bright = 255;
    bool on = true;
    ha_light_get_state(&r, &g, &b, &bright, &on);
    unsigned next = 0;
    for (unsigned i = 0; i < 4u; i++) {
      if (r == k_lamp_colors[i][0] && g == k_lamp_colors[i][1] &&
          b == k_lamp_colors[i][2]) {
        next = (i + 1u) % 4u;
        break;
      }
    }
    if (!ha_light_request_web_lamp(true, k_lamp_colors[next][0],
                                   k_lamp_colors[next][1],
                                   k_lamp_colors[next][2])) {
      ESP_LOGW(TAG, "lamp color queue full");
      break;
    }
    ESP_LOGI(TAG, "[STAGING] lamp color %u RGB(%u,%u,%u)", next,
             k_lamp_colors[next][0], k_lamp_colors[next][1],
             k_lamp_colors[next][2]);
    break;
  }
  case GESTURE_PAIR:
    ble_task_request_pairing();
    break;
  case GESTURE_SNAKE_START:
    if (!led_gesture_start_snake()) {
      ESP_LOGW(TAG, "snake did not start");
    }
    break;
  case GESTURE_SHUTDOWN_START:
    if (!led_gesture_start_shutdown()) {
      ESP_LOGW(TAG, "shutdown chase did not start");
    }
    break;
  case GESTURE_NONE:
  default:
    break;
  }
}

/** @brief Helper `handle_result`. @note Called from `game_task`. */
static void handle_result(led_gesture_result_t result) {
  switch (result) {
  case LED_GESTURE_WAVE_DONE:
    if (!s_wave_wait) {
      break;
    }
    s_wave_wait = false;
    if (s_opening_wave) {
      s_opening_wave = false;
      (void)game_opening_ensure_and_start();
      break;
    }
    if (s_pending_lamp_off) {
      s_pending_lamp_off = false;
      if (!ha_light_request_lamp_off()) {
        ESP_LOGW(TAG, "lamp off commit queue full");
      } else {
        ESP_LOGI(TAG, "[STAGING] lamp off committed (waiting for lift)");
      }
      break;
    }
    if (!ha_light_request_mode(s_pending_mode)) {
      ESP_LOGW(TAG, "mode commit queue full");
    } else {
      ESP_LOGI(TAG, "[STAGING] mode committed: %s",
               s_pending_mode == HA_MODE_HA ? "lamp" : "game");
    }
    break;
  case LED_GESTURE_SNAKE_DONE:
    if (s_drop_snake_done) {
      s_drop_snake_done = false;
      ESP_LOGI(TAG, "[STAGING] sweep finished after game already started");
      break;
    }
    if (!button_gesture_is_down()) {
      ESP_LOGI(TAG, "[STAGING] snake ended after release, no new game");
      break;
    }
    ESP_LOGI(TAG, "[STAGING] new-game sweep finished, dwell 2000 ms");
    new_game_dwell_arm();
    break;
  case LED_GESTURE_SNAKE_CANCELLED:
    s_drop_snake_done = false;
    s_new_game_after_boot = false;
    new_game_dwell_cancel();
    ESP_LOGI(TAG, "[STAGING] new game cancelled");
    break;
  case LED_GESTURE_SHUTDOWN_DONE:
    gesture_power_off();
    break;
  case LED_GESTURE_SHUTDOWN_CANCELLED:
    ESP_LOGI(TAG, "[STAGING] power off cancelled");
    break;
  case LED_GESTURE_PULSE_DONE:
  case LED_GESTURE_HALL_REST_DONE:
  case LED_GESTURE_RESULT_NONE:
  default:
    break;
  }
}

void game_gesture_poll(void) {
  if (s_off_wave_req || s_lamp_wave_req) {
    s_new_game_after_boot = false;
    new_game_dwell_cancel();
  }
  new_game_dwell_watch();
  if (new_game_dwell_take()) {
    /* Demo, wave, or shutdown owns the board: the dwell must not start a game. */
    bool board_taken = game_demo_show_active() ||
                       (led_gesture_anim_busy() && !led_gesture_snake_active());
    if (board_taken) {
      ESP_LOGI(TAG, "[STAGING] new-game dwell dropped, board taken");
    } else if (game_led_boot_active()) {
      s_new_game_after_boot = true;
      ESP_LOGI(TAG, "[STAGING] new game waits until boot animation ends");
    } else {
      commit_sweep_new_game();
    }
  }
  if (s_new_game_after_boot && !game_led_boot_active()) {
    s_new_game_after_boot = false;
    ESP_LOGI(TAG, "[STAGING] deferred new game after boot");
    game_apply_board_gesture_new_game_time();
    game_start_new_game();
#if CONFIG_CHESS_MATRIX_INPUT_I2C_HALL
    if (current_game_state == GAME_STATE_WAITING_FOR_BOARD_SETUP) {
      game_hall_restore_guide_stop_leds();
      game_hall_restore_guide_force_resync();
    } else if (!game_hall_restore_guide_show_opening()) {
      game_hall_restore_guide_stop_leds();
      game_policy_highlight_movable_if_enabled();
    }
#endif
  }
  if (s_off_wave_req && !s_wave_wait && !led_gesture_anim_busy()) {
    s_off_wave_req = false;
    if (game_demo_show_active()) {
      game_demo_show_set(false);
    }
    uint32_t colors[64] = {0};
    if (s_off_cover != 0 &&
        led_gesture_start_wave(colors, true, s_off_cover)) {
      s_pending_mode = HA_MODE_HA;
      s_pending_lamp_off = true;
      s_opening_wave = false;
      s_wave_wait = true;
      ESP_LOGI(TAG, "[STAGING] lamp off wave");
    } else {
      ESP_LOGW(TAG, "lamp off wave did not start");
      (void)ha_light_request_lamp_off();
    }
  }
  if (s_lamp_wave_req && !s_wave_wait && !led_gesture_anim_busy()) {
    s_lamp_wave_req = false;
    if (game_demo_show_active()) {
      game_demo_show_set(false);
    }
    if (!gesture_begin_mode_wave(HA_MODE_HA)) {
      ESP_LOGW(TAG, "lamp wave did not start");
      (void)ha_light_request_mode(HA_MODE_HA);
    }
  }
  QueueHandle_t q = button_gesture_queue();
  /* The button task already started this sweep and left the hold in the
   * queue. Reading that event only after the sweep goes idle plays it again. */
  if (q != NULL && !s_wave_wait) {
    gesture_event_t ev;
    if (xQueuePeek(q, &ev, 0) == pdTRUE) {
      bool take = !led_gesture_anim_busy() ||
                  ev == GESTURE_PAIR ||
                  (ev == GESTURE_SNAKE_START && led_gesture_snake_active());
      if (take && xQueueReceive(q, &ev, 0) == pdTRUE) {
        handle_event(ev);
      }
    }
  }
  {
    bool want_pulse = ble_task_pairing_pulse_wanted();
    if (want_pulse != s_pair_pulse_on) {
      if (want_pulse) {
        if (game_demo_show_active()) {
          game_demo_show_set(false);
        }
        (void)led_gesture_start_pair_pulse();
        ESP_LOGI(TAG, "[STAGING] pairing pulse on");
      } else {
        bool paired = false;
        if (!ble_task_take_pairing_result(&paired)) {
          paired = false;
        }
        led_gesture_stop_pair_pulse(paired);
        ESP_LOGI(TAG, "[STAGING] pairing pulse off (%s)",
                 paired ? "ok" : "fail");
      }
      s_pair_pulse_on = want_pulse;
    }
  }
  demo_show_tick();
  handle_result(led_gesture_take_result());
}

#else /* !CONFIG_CHESS_GESTURE_BUTTON */

void game_gesture_request_lamp_wave(void) {
  (void)ha_light_request_mode(HA_MODE_HA);
}

void game_gesture_request_lamp_off_wave(void) {
  (void)ha_light_request_mode(HA_MODE_HA);
}

void game_gesture_release_lamp_hold(void) {
  if (ha_light_get_mode() == HA_MODE_HA) {
    (void)ha_light_request_mode(HA_MODE_GAME);
  }
}

void game_gesture_poll(void) {
  demo_show_tick();
  (void)led_gesture_take_result();
}

void game_gesture_cancel_new_game_dwell(void) {}

#endif
