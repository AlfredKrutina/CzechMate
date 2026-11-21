/**
 * @file game_led_direct.c
 * @brief Legacy LED entry points; drawing is via game events in led_task.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Legacy LED entry points; drawing is via game events in led_task.
 */

#include "game_task.h"
#include "game_led_direct.h"
#include "game_led_direct.h"
#include "game_board_core.h"
#include "game_policy.h"
#include "game_board_machine.h"
#include "game_snapshot.h"
#include "game_squares_guard.h"
#include "game_events.h"
#include "game_gesture.h"
#include "led_mapping.h"
#include "../led_task/include/led_task.h"
#include "../ha_light_task/include/ha_light_task.h"
#include "esp_log.h"
#include "esp_timer.h"
#include <string.h>

static const char *TAG = "GAME_LED_DIRECT";

static bool s_frame_open;
static bool s_wake_pending;
static bool s_frame_patch;
static uint16_t s_frame_fade;
static game_evt_hint_pixel_t s_frame_px[64];
static uint8_t s_frame_n;
static game_evt_breathe_t s_frame_br[GAME_EVT_BREATHE_MAX];
static uint8_t s_frame_bn;
static game_evt_hint_pixel_t s_acc[64];
static uint8_t s_acc_n;

static bool s_coach_on;
static uint8_t s_coach_from = 255;
static uint8_t s_coach_to = 255;
static game_led_guide_info_t s_guide;
static portMUX_TYPE s_guide_mux = portMUX_INITIALIZER_UNLOCKED;
static bool s_flash_on;
static uint32_t s_flash_until_ms;
static void (*s_flash_then)(void);

#define BOARD_FLASH_MS 300U

void game_board_flash(uint8_t r, uint8_t g, uint8_t b, void (*then)(void)) {
  uint8_t row;
  uint8_t col;
  s_flash_then = then;
  s_flash_until_ms = (uint32_t)(esp_timer_get_time() / 1000) + BOARD_FLASH_MS;
  s_flash_on = true;
  game_led_frame_begin(0, false);
  for (row = 0; row < 8; row++) {
    for (col = 0; col < 8; col++) {
      game_led_frame_sq(row, col, r, g, b);
    }
  }
  game_led_frame_end();
}

bool game_board_flash_active(void) { return s_flash_on; }

void game_board_flash_poll(void) {
  void (*then)(void);
  uint32_t now_ms;
  if (!s_flash_on) {
    return;
  }
  now_ms = (uint32_t)(esp_timer_get_time() / 1000);
  if ((int32_t)(now_ms - s_flash_until_ms) < 0) {
    return;
  }
  s_flash_on = false;
  then = s_flash_then;
  s_flash_then = NULL;
  if (then != NULL) {
    then();
  }
}

/** @brief Helper `guide_store`. @note Called from `game_task`. */
static void guide_store(const game_led_guide_info_t *info) {
  portENTER_CRITICAL(&s_guide_mux);
  s_guide = *info;
  portEXIT_CRITICAL(&s_guide_mux);
}

void game_led_guide_clear(void) {
  game_led_guide_info_t empty = {0};
  empty.from_sq = 255;
  empty.to_sq = 255;
  guide_store(&empty);
}

bool game_led_guide_info(game_led_guide_info_t *out) {
  if (out == NULL) {
    return false;
  }
  portENTER_CRITICAL(&s_guide_mux);
  *out = s_guide;
  portEXIT_CRITICAL(&s_guide_mux);
  return out->active;
}

void game_led_guide_squares(const char *kind, const char *message_key,
                            const game_led_guide_sq_t *sq, uint8_t count) {
  game_led_guide_info_t info = {0};
  uint8_t i;
  if (!s_frame_open || sq == NULL || count == 0) {
    return;
  }
  info.active = true;
  info.from_sq = 255;
  info.to_sq = 255;
  if (kind != NULL) {
    strncpy(info.kind, kind, sizeof(info.kind) - 1);
  }
  if (message_key != NULL) {
    strncpy(info.message_key, message_key, sizeof(info.message_key) - 1);
  }
  for (i = 0; i < count; i++) {
    uint8_t row;
    uint8_t col;
    if (sq[i].square >= 64) {
      continue;
    }
    row = (uint8_t)(sq[i].square / 8u);
    col = (uint8_t)(sq[i].square % 8u);
    if (sq[i].breathe) {
      game_led_frame_breathe(row, col, sq[i].r, sq[i].g, sq[i].b,
                             GAME_EVT_BREATHE_SQ, sq[i].floor, 0, 0);
    } else {
      game_led_frame_sq(row, col, sq[i].r, sq[i].g, sq[i].b);
    }
    if (sq[i].role == GAME_LED_GUIDE_SOURCE && info.from_sq == 255) {
      info.from_sq = sq[i].square;
    } else if (sq[i].role == GAME_LED_GUIDE_TARGET && info.to_sq == 255) {
      info.to_sq = sq[i].square;
    } else if ((sq[i].role == GAME_LED_GUIDE_ZONE ||
                sq[i].role == GAME_LED_GUIDE_SETUP ||
                sq[i].role == GAME_LED_GUIDE_ERROR) &&
               info.zone_n < 8) {
      info.zone[info.zone_n++] = sq[i].square;
    }
  }
  guide_store(&info);
}

void game_coach_hint_clear(void) {
  s_coach_on = false;
  s_coach_from = 255;
  s_coach_to = 255;
  game_led_guide_clear();
}

bool game_coach_hint_is_set(void) { return s_coach_on; }

void game_coach_hint_paint(void) {
  if (!s_coach_on || !s_frame_open) {
    return;
  }
  /* Same pair as the app coach: from #5B8DEF, to #3DDC97.
   * Held until a move, game_reset_game, or hint_clear. */
  if (s_coach_from < 64) {
    game_led_frame_sq((uint8_t)(s_coach_from / 8u), (uint8_t)(s_coach_from % 8u),
                      91, 141, 239);
  }
  if (s_coach_to < 64) {
    game_led_frame_sq((uint8_t)(s_coach_to / 8u), (uint8_t)(s_coach_to % 8u),
                      61, 220, 151);
  }
}

void game_led_wake_commit_pending(void) {
  if (!s_wake_pending) {
    return;
  }
  s_wake_pending = false;
  game_event_post_led_ctrl(GAME_EVT_CTRL_FORCE_UPDATE, 0, 0, 0, 0);
}

void game_led_wake_for_lift(void) {
  uint8_t r = 0;
  uint8_t g = 0;
  uint8_t b = 0;
  uint8_t bright = 255;
  bool on = true;

  if (ha_light_get_mode() != HA_MODE_HA) {
    return;
  }
  ha_light_get_state(&r, &g, &b, &bright, &on);
  if (on) {
    return;
  }
  /* Lamp-off holds the strip dark. Release it for the whole lift, not a timer. */
  game_led_wake_output();
}

void game_led_wake_output(void) {
  uint8_t r = 0;
  uint8_t g = 0;
  uint8_t b = 0;
  uint8_t bright = 255;
  bool on = true;

  game_gesture_release_lamp_hold();
  led_set_forced_blackout(false);
  led_set_lamp_hold(false);
  led_release_direct_hold();
  game_event_post_led_ctrl(GAME_EVT_CTRL_STOP_ENDGAME, 0, 0, 0, 0);
  game_event_post_led_ctrl(GAME_EVT_CTRL_LAMP, 0, 0, 0, 0);

  ha_light_get_state(&r, &g, &b, &bright, &on);
  if (ha_light_get_mode() != HA_MODE_GAME || !on) {
    (void)ha_light_request_mode(HA_MODE_GAME);
  }
  /* Lamp level 0 is a temporary blackout. Game pixels use the 0-100 scale. */
  if (bright == 0) {
    led_set_brightness_global(100);
  }
  s_wake_pending = true;
  ESP_LOGI(TAG, "LED wake (on=%d bright=%u)", on ? 1 : 0, (unsigned)bright);
}

void game_led_flush(void) {
  uint8_t n;
  if (s_frame_open || s_acc_n == 0) {
    return;
  }
  n = s_acc_n;
  s_acc_n = 0;
  game_event_post_pixels(s_acc, n, NULL, 0, 0, false, 255U);
  game_led_wake_commit_pending();
}

void game_led_frame_begin(uint16_t fade_ms, bool patch) {
  game_led_flush();
  s_frame_open = true;
  s_frame_patch = patch;
  s_frame_fade = fade_ms;
  s_frame_n = 0;
  s_frame_bn = 0;
}

bool game_led_frame_is_open(void) { return s_frame_open; }

void game_led_frame_sq(uint8_t row, uint8_t col, uint8_t r, uint8_t g,
                       uint8_t b) {
  if (row >= 8 || col >= 8) {
    return;
  }
  if (!s_frame_open) {
    if (s_acc_n >= 64) {
      game_led_flush();
    }
    s_acc[s_acc_n].square = (uint8_t)(row * 8u + col);
    s_acc[s_acc_n].r = r;
    s_acc[s_acc_n].g = g;
    s_acc[s_acc_n].b = b;
    s_acc_n++;
    return;
  }
  if (s_frame_n >= 64) {
    return;
  }
  s_frame_px[s_frame_n].square = (uint8_t)(row * 8u + col);
  s_frame_px[s_frame_n].r = r;
  s_frame_px[s_frame_n].g = g;
  s_frame_px[s_frame_n].b = b;
  s_frame_n++;
}

void game_led_frame_breathe(uint8_t row, uint8_t col, uint8_t r, uint8_t g,
                            uint8_t b, uint8_t mode, uint8_t floor,
                            uint16_t period_ms, uint16_t phase_ms) {
  game_evt_breathe_t br;
  if (row >= 8 || col >= 8) {
    return;
  }
  br.square = (uint8_t)(row * 8u + col);
  br.r = r;
  br.g = g;
  br.b = b;
  br.mode = mode;
  br.floor = floor;
  br.period_ms = period_ms;
  br.phase_ms = phase_ms;
  if (!s_frame_open) {
    game_event_post_pixels(NULL, 0, &br, 1, 0, true, 255U);
    return;
  }
  if (s_frame_bn >= GAME_EVT_BREATHE_MAX) {
    return;
  }
  s_frame_br[s_frame_bn++] = br;
}

void game_led_frame_end(void) {
  if (!s_frame_open) {
    return;
  }
  s_frame_open = false;
  game_event_post_pixels(s_frame_px, s_frame_n, s_frame_br, s_frame_bn,
                         s_frame_fade, s_frame_patch, 255U);
  game_led_wake_commit_pending();
}

void game_led_clear_board(void) {
  game_led_flush();
  game_event_post_hints_clear();
}

void game_led_paint_led(uint8_t led, uint8_t r, uint8_t g, uint8_t b) {
  uint8_t row = 0;
  uint8_t col = 0;
  if (led >= 64U) {
    return;
  }
  led_index_to_chess_pos(led, &row, &col);
  game_led_frame_sq(row, col, r, g, b);
}

void game_show_move_direct(uint8_t from_row, uint8_t from_col, uint8_t to_row,
                           uint8_t to_col) {
  uint8_t from = (uint8_t)(from_row * 8u + from_col);
  uint8_t to = (uint8_t)(to_row * 8u + to_col);
  game_event_post_move_accepted(from, to);
  ESP_LOGD(TAG, "move hint event %u->%u", (unsigned)from, (unsigned)to);
}

void game_show_piece_lift_direct(uint8_t row, uint8_t col) {
  game_event_publish_lift_hints((uint8_t)(row * 8u + col));
}

void game_show_error_direct(uint8_t row, uint8_t col) {
  game_event_post_move_rejected((uint8_t)(row * 8u + col), false);
}

void game_clear_highlights_direct(void) {
  game_event_post_hints_clear();
}

void game_show_state_direct(piece_t *board) {
  (void)board;
}

void game_show_check_direct(uint8_t king_row, uint8_t king_col) {
  game_event_post_check((uint8_t)(king_row * 8u + king_col));
}

void game_show_invalid_move_error(uint8_t from_row, uint8_t from_col,
                                  uint8_t to_row, uint8_t to_col) {
  (void)from_row;
  (void)from_col;
  game_event_post_move_rejected((uint8_t)(to_row * 8u + to_col), false);
}

void game_show_button_error(uint8_t button_id) {
  (void)button_id;
}

void game_show_castling_guidance(uint8_t king_row, uint8_t king_col,
                                 uint8_t rook_row, uint8_t rook_col,
                                 bool is_kingside) {
  (void)king_row;
  (void)king_col;
  (void)rook_row;
  (void)rook_col;
  (void)is_kingside;
}

void game_show_checkmate_direct(uint8_t king_row, uint8_t king_col) {
  game_event_post_game_end((uint8_t)(king_row * 8u + king_col), 0);
}

void game_show_promotion_direct(uint8_t row, uint8_t col) {
  (void)row;
  (void)col;
}

/** @brief Paint sq. @note Called from `game_task`. */
static void paint_sq(uint8_t sq, uint8_t r, uint8_t g, uint8_t b) {
  if (sq >= 64) {
    return;
  }
  game_led_frame_sq((uint8_t)(sq / 8u), (uint8_t)(sq % 8u), r, g, b);
}

void game_process_web_hint(const game_cmd_t *cmd) {
  if (cmd == NULL) {
    return;
  }
  game_led_wake_output();
  const bool tutorial_step = cmd->kind == GCMD_TUTORIAL_STEP;
  if (cmd->u.hint.clear) {
    game_coach_hint_clear();
  } else if (!tutorial_step && cmd->u.hint.from_sq >= 64 &&
             cmd->u.hint.to_sq >= 64) {
    game_coach_hint_clear();
  } else {
    s_coach_on = true;
    s_coach_from = cmd->u.hint.from_sq;
    s_coach_to = cmd->u.hint.to_sq;
    {
      game_led_guide_info_t info = {0};
      info.active = true;
      info.from_sq = s_coach_from;
      info.to_sq = s_coach_to;
      info.zone_n = cmd->u.hint.zone_n > 8 ? 8 : cmd->u.hint.zone_n;
      if (info.zone_n > 0) {
        memcpy(info.zone, cmd->u.hint.zone, info.zone_n);
      }
      if (tutorial_step) {
        strncpy(info.kind, "tutorial", sizeof(info.kind) - 1);
        if (cmd->u.hint.message_key[0] != '\0') {
          strncpy(info.message_key, cmd->u.hint.message_key,
                  sizeof(info.message_key) - 1);
        } else {
          strncpy(info.message_key, "guide.tutorial",
                  sizeof(info.message_key) - 1);
        }
      } else {
        strncpy(info.kind, "hint", sizeof(info.kind) - 1);
        strncpy(info.message_key, "guide.hint", sizeof(info.message_key) - 1);
      }
      guide_store(&info);
    }
  }
  /* Tutorial steps must light even while the board is in tutorial mode,
   * where the idle-board painter bails out. */
  if (tutorial_step) {
    uint8_t zi;
    game_led_frame_begin(GAME_EVT_HINT_FADE_MS, false);
    paint_sq(cmd->u.hint.from_sq, 255, 255, 0);
    paint_sq(cmd->u.hint.to_sq, 0, 255, 0);
    for (zi = 0; zi < cmd->u.hint.zone_n && zi < 8; zi++) {
      paint_sq(cmd->u.hint.zone[zi], 40, 80, 255);
    }
    game_led_frame_end();
    return;
  }
  if (game_is_puzzle_active() && !game_is_puzzle_setup_active() &&
      !game_puzzle_sync_hold()) {
    game_puzzle_refresh_play_leds();
    return;
  }
  if (game_is_puzzle_setup_active()) {
    if (!cmd->u.hint.clear && s_coach_on) {
      game_led_frame_begin(GAME_EVT_HINT_FADE_MS, true);
      game_coach_hint_paint();
      game_led_frame_end();
    } else {
      game_led_wake_commit_pending();
    }
    return;
  }
  game_policy_refresh_idle_board_leds();
  game_led_wake_commit_pending();
}

void game_show_castling_direct(uint8_t king_from_row, uint8_t king_from_col,
                               uint8_t king_to_row, uint8_t king_to_col,
                               uint8_t rook_from_row, uint8_t rook_from_col,
                               uint8_t rook_to_row, uint8_t rook_to_col) {
  (void)king_from_row;
  (void)king_from_col;
  (void)king_to_row;
  (void)king_to_col;
  (void)rook_from_row;
  (void)rook_from_col;
  (void)rook_to_row;
  (void)rook_to_col;
}
