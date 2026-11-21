/**
 * @file led_required_step_guide.h
 * @brief Persistent LED overlay while a mandatory physical step is pending.
 * @details LED-task overlay. apply() copies the plan. yield() only marks the picture dirty so the next tick repaints.
 */

#ifndef LED_REQUIRED_STEP_GUIDE_H
#define LED_REQUIRED_STEP_GUIDE_H

#include "game_events.h"
#include <stdbool.h>
#include <stdint.h>

#define LED_REQUIRED_STEP_MAX_PX GAME_EVT_HINT_MAX

typedef struct {
  bool active; /**< Plan should be painted. */
  uint8_t count; /**< Used entries in px. */
  game_evt_hint_pixel_t px[LED_REQUIRED_STEP_MAX_PX]; /**< Squares and colors. Copied by apply(). */
  uint16_t fade_ms; /**< Fade length. 0 selects the default. */
} led_required_step_plan_t;

/**
 * @brief Copy a mandatory-step plan and paint it when no overlay holds the board.
 * @param[in] plan Caller-owned. NULL or an inactive plan clears the guide.
 * @note LED task. Copies the plan. Must not block.
 */
void led_required_step_guide_apply(const led_required_step_plan_t *plan);
/**
 * @brief Drop the mandatory-step plan. Does not paint squares black.
 */
void led_required_step_guide_clear(void);
/**
 * @brief Whether a mandatory-step plan is stored.
 * @return true while the plan is active.
 */
bool led_required_step_guide_is_active(void);
/**
 * @brief Mark the plan dirty so the next tick paints it again.
 * @note Does not write pixels itself.
 */
void led_required_step_guide_yield(void);
/**
 * @brief Paint a deferred plan once gesture and lamp overlays are idle.
 * @note Call from the LED task tick only. Must not block.
 */
void led_required_step_guide_tick(void);
/**
 * @brief Copy the game-event mirror into the local plan and apply it.
 * @note LED task. Reads the mirror; does not take the game mutex.
 */
void led_required_step_guide_sync_mirror(void);

#endif /* LED_REQUIRED_STEP_GUIDE_H */
