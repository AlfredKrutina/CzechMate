/**
 * @file hall_presence.h
 * @brief Per-square Hall occupancy debounce.
 * @details Pure state machine. The caller owns hall_presence_state_t and must
 * not share one state across tasks without a lock. Energies are raw front-end
 * counts. step() is called once per square per scan from the squares task.
 */
#ifndef HALL_PRESENCE_H
#define HALL_PRESENCE_H

#include <stdbool.h>
#include <stdint.h>

#define HALL_PRESENCE_STABLE_MS           250
#define HALL_PRESENCE_CYCLE_MS            25
#define HALL_PRESENCE_STABLE_SCANS        (HALL_PRESENCE_STABLE_MS / HALL_PRESENCE_CYCLE_MS)
#define HALL_PRESENCE_LIFT_CONFIRM_SCANS  2
#define HALL_PRESENCE_REOCCUPY_ENERGY     18000
#define HALL_PRESENCE_REOCCUPY_SCANS      4

/** Provisional until hardware traces confirm lift-empty crosstalk. */
#define HALL_LIFT_REARM_MARGIN            3500
/** Upper bound on re-arm threshold so a seated pawn (~60k+) always clears. */
#define HALL_LIFT_REARM_CAP               50000
/** Crosstalk hover band only — do not fold a seated piece into vacant peak. */
#define HALL_LIFT_VACANT_PEAK_TRACK_MAX   22500
/** Stop peak-based re-arm after this long vacant under lift_block (safety net). */
#define HALL_LIFT_REARM_MAX_MS            2000
#define HALL_LIFT_REARM_MAX_SCANS         (HALL_LIFT_REARM_MAX_MS / HALL_PRESENCE_CYCLE_MS)

#ifndef HALL_LIFT_HYSTERESIS
#define HALL_LIFT_HYSTERESIS              0
#endif

typedef struct {
    bool occupied;            /**< Debounced piece present. */
    bool reported;            /**< Occupancy already published upstream. */
    bool lift_block;          /**< Hold vacant until re-arm conditions pass. */
    bool piece_is_none;       /**< Expected piece type is empty. */
    uint8_t prove_scans;      /**< Scans still required to prove a change. */
    uint8_t vacant_scans;     /**< Consecutive vacant scans. */
    uint8_t stable_scans;     /**< Consecutive scans in the current state. */
    uint8_t mask_scans;       /**< Scans left in the post-lift mask. */
    int32_t lift_vacant_peak; /**< Highest energy seen while vacant. */
    bool lift_ctx_fresh;      /**< Context sample is from this lift. */
    uint16_t lift_block_scans; /**< Scans spent in lift_block. */
} hall_presence_state_t;

typedef struct {
    int32_t energy;
    int32_t ctx_energy;
    bool ctx_valid;
    bool ctx_low;
    bool fringe_veto;
    bool royal;
} hall_presence_inputs_t;

typedef struct {
    bool above;
    bool sensor_present;
    bool present;
} hall_presence_result_t;

/**
 * @brief Clear one square's debounce state to vacant.
 * @param[out] st State to reset. NULL is ignored.
 * @note No lock. The caller owns @p st.
 */
void hall_presence_reset_state(hall_presence_state_t *st);

/**
 * @brief Remember that a lift was published, so re-arm can start.
 * @param[in,out] st Square state. NULL is ignored.
 */
void hall_presence_note_published_lift(hall_presence_state_t *st);

/**
 * @brief Advance one square by one scan.
 * @param[in] in Energies and context for this scan. Not NULL.
 * @param[in,out] st Debounce state owned by the caller.
 * @param[out] out Occupancy result for this scan.
 * @note Squares task. No lock and no I2C. One call per square per scan.
 */
void hall_presence_step(const hall_presence_inputs_t *in,
                        hall_presence_state_t *st,
                        hall_presence_result_t *out);

#endif
