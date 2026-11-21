/**
 * @file power_guard.h
 * @brief Brownout streak that can cap LED brightness at half.
 * @details After more than three brownouts in a row, LED output is half of
 * the brightness the rest of the firmware asked for. A real power-on clears
 * the cap. Call power_guard_on_boot() once from app_main before any LED write.
 * The flag is read-only afterward and has no mutex.
 */
#pragma once

#include "esp_system.h"
#include <stdbool.h>
#include <stdint.h>

/**
 * @brief Load the streak and update it from this reset reason.
 * @param[in] reason Reset reason from esp_reset_reason().
 * @note Call once from app_main, before tasks that read the cap. A failed
 * NVS open leaves the cap off and is not retried this boot.
 */
void power_guard_on_boot(esp_reset_reason_t reason);

/**
 * @brief Whether LED output is capped at half brightness.
 * @return true after more than three brownouts in a row, until power-on.
 * @note Read-only after boot. No mutex.
 */
bool power_guard_output_half(void);

/**
 * @brief Brightness scale to apply on top of the requested level.
 * @return 50 while the cap is on, otherwise 100.
 * @note Read-only after boot. No mutex.
 */
uint8_t power_guard_scale_percent(void);

/**
 * @brief Brownouts in a row since the last power-on or other reset.
 * @return Streak count, saturating at 255.
 */
uint8_t power_guard_brownout_streak(void);

/**
 * @brief Brownouts recorded across boots.
 * @return Total count, saturating at 65535. Not cleared by power-on.
 */
uint16_t power_guard_brownout_total(void);
