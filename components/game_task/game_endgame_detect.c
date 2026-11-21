/**
 * @file game_endgame_detect.c
 * @brief Check, stalemate, draw detection, and end-game condition analysis.
 *
 * @details game_task component. Runs in `game_task` unless a function note says otherwise. Other tasks take `game_mutex` before reading session globals. LED changes are game events, not WS2812 writes. Check, stalemate, draw detection, and end-game condition analysis.
 */

#include "game_task.h"
#include "game_board_core.h"
#include "game_board_machine.h"
#include "game_snapshot.h"
#include "game_squares_guard.h"
#include "position.h"

#include "../../timer_system/include/timer_system.h"

#include "esp_log.h"

#include <inttypes.h>

static const char *TAG = "GAME_ENDGAME";

// ============================================================================
// END-GAME DETECTION
// ============================================================================

/**
 * @brief Check if king is in check
 * @param player Player to check
 * @return true if king is in check
 */
bool game_is_king_in_check(player_t player) {
  // Find king position
  int king_row = -1, king_col = -1;
  piece_t king_piece =
      (player == PLAYER_WHITE) ? PIECE_WHITE_KING : PIECE_BLACK_KING;

  for (int row = 0; row < 8; row++) {
    for (int col = 0; col < 8; col++) {
      if (game_get_piece(row, col) == king_piece) {
        king_row = row;
        king_col = col;
        break;
      }
    }
    if (king_row != -1)
      break;
  }

  if (king_row == -1)
    return false; // King not found

  // Check if any opponent piece can capture the king
  piece_t opponent_pieces_start =
      (player == PLAYER_WHITE) ? PIECE_BLACK_PAWN : PIECE_WHITE_PAWN;
  piece_t opponent_pieces_end =
      (player == PLAYER_WHITE) ? PIECE_BLACK_KING : PIECE_WHITE_KING;

  for (int row = 0; row < 8; row++) {
    for (int col = 0; col < 8; col++) {
      piece_t piece = game_get_piece(row, col);
      if (piece >= opponent_pieces_start && piece <= opponent_pieces_end) {
        // Create temporary move to check if it can capture king
        chess_move_t temp_move = {.from_row = row,
                                  .from_col = col,
                                  .to_row = king_row,
                                  .to_col = king_col,
                                  .piece = piece,
                                  .captured_piece = king_piece,
                                  .timestamp = 0};

        // Check if this move is valid (would capture king)
        if (game_validate_piece_move_enhanced(&temp_move, piece) ==
            MOVE_ERROR_NONE) {
          return true; // King is in check
        }
      }
    }
  }

  return false;
}

/**
 * @brief Check if player has any legal moves (optimized version)
 * @param player Player to check
 * @return true if player has legal moves
 */
bool game_has_legal_moves(player_t player) {
  // Use existing move generation system instead of brute force
  uint32_t moves_count = game_generate_legal_moves(player);

  return (moves_count > 0);
}

/**
 * @brief Check if current position has insufficient material for checkmate
 * @return true if insufficient material (draw)
 */
/**
 * @brief Check if piece belongs to opponent
 */
bool game_is_enemy_piece(piece_t piece, player_t player) {
  if (piece == PIECE_EMPTY)
    return false;
  return (player == PLAYER_WHITE) ? game_is_black_piece(piece)
                                  : game_is_white_piece(piece);
}

bool game_is_insufficient_material(void) {
  int white_pieces = 0, black_pieces = 0;
  int white_minors = 0, black_minors = 0; // Knights and bishops
  bool white_has_bishop = false, black_has_bishop = false;
  bool white_has_knight = false, black_has_knight = false;
  bool white_bishop_color = false,
       black_bishop_color = false; // false = light, true = dark

  // Count pieces and analyze material
  for (int row = 0; row < 8; row++) {
    for (int col = 0; col < 8; col++) {
      piece_t piece = game_get_piece(row, col);

      switch (piece) {
      case PIECE_WHITE_PAWN:
      case PIECE_WHITE_ROOK:
      case PIECE_WHITE_QUEEN:
        white_pieces++;
        break;
      case PIECE_WHITE_BISHOP:
        white_pieces++;
        white_minors++;
        white_has_bishop = true;
        white_bishop_color = ((row + col) % 2 == 0); // Light squares = false
        break;
      case PIECE_WHITE_KNIGHT:
        white_pieces++;
        white_minors++;
        white_has_knight = true;
        break;
      case PIECE_BLACK_PAWN:
      case PIECE_BLACK_ROOK:
      case PIECE_BLACK_QUEEN:
        black_pieces++;
        break;
      case PIECE_BLACK_BISHOP:
        black_pieces++;
        black_minors++;
        black_has_bishop = true;
        black_bishop_color = ((row + col) % 2 == 0); // Light squares = false
        break;
      case PIECE_BLACK_KNIGHT:
        black_pieces++;
        black_minors++;
        black_has_knight = true;
        break;
      default:
        break;
      }
    }
  }

  // King vs King - always insufficient
  if (white_pieces == 0 && black_pieces == 0) {
    return true;
  }

  /* King + minor (knight or bishop) vs king. A queen, rook, or pawn
   * increments the piece count without counting as a minor, so K+Q vs K
   * stays a win. */
  if ((white_pieces == 1 && black_pieces == 0 && white_minors == 1) ||
      (white_pieces == 0 && black_pieces == 1 && black_minors == 1)) {
    return true;
  }

  // King + Bishop vs King + Bishop (same color) - insufficient
  if (white_pieces == 1 && black_pieces == 1 && white_has_bishop &&
      black_has_bishop && white_bishop_color == black_bishop_color) {
    return true;
  }

  // King + Knight vs King + Knight - insufficient
  if (white_pieces == 1 && black_pieces == 1 && white_has_knight &&
      black_has_knight) {
    return true;
  }

  /* King + 2 knights vs king. Bishop+knight can mate, so a bishop excludes it. */
  if ((white_pieces == 2 && black_pieces == 0 && white_minors == 2 &&
       white_has_knight && !white_has_bishop) ||
      (white_pieces == 0 && black_pieces == 2 && black_minors == 2 &&
       black_has_knight && !black_has_bishop)) {
    return true;
  }

  return false; // Sufficient material for checkmate
}

/**
 * @brief Checks the conditions for ending the game (check, stalemate, draw)
 *
 * @return GAME_STATE_FINISHED if game finished, GAME_STATE_ACTIVE if
 * continues
 *
 * @details
 * The function checks all possible ways to end the game:
 *
 * Win conditions:
 * - Chess: king in chess && makes valid moves
 *
 * Draw conditions:
 * - Stalemate: the king is NOT in check && makes valid moves
 * - 50-Move Rule: 100 halfmoves without a capture or a pawn move
 * - Threefold Repetition: the same position is repeated 3 times
 * - Insufficient Material: insufficient material for mat
 *
 * Take function:
 * - Updates statistics
 * - Stops the timer
 * - Generates an endgame report
 * - Distinguishes types of chess (en passant, castling, promotion, discovered)
 *
 * @note Fixed in v2.4.1:
 * - BUG #13: 50-Move Rule now checks for >= 100 counters (50 moves per side)
 * - Original check >= 50 was bad (half count)
 */
game_state_t game_check_end_game_conditions(void) {
  const position_t *logic = game_logic_position();
  bool use_core = (logic != NULL && logic->side == (uint8_t)current_player);
  position_status_t st = use_core ? position_status(logic) : (position_status_t){0};
  bool in_check = use_core ? st.in_check : game_is_king_in_check(current_player);
  bool has_moves = use_core ? (!st.checkmate && !st.stalemate)
                            : game_has_legal_moves(current_player);

  if (in_check && !has_moves) {
    // Checkmate - determine the type according to the last move
    (*game_state_game_result()) = GAME_STATE_FINISHED;
    (*game_state_current_result_type()) = (current_player == PLAYER_WHITE) ? RESULT_BLACK_WINS
                                                           : RESULT_WHITE_WINS;

    // Distinguish the type of chess according to the last move
    switch ((*game_state_last_move_type())) {
    case LAST_MOVE_EN_PASSANT:
      (*game_state_current_endgame_reason()) = ENDGAME_REASON_CHECKMATE_EN_PASSANT;
      ESP_LOGI(TAG, "🎯 CHECKMATE BY EN PASSANT! %s wins in %" PRIu32 " moves!",
               (current_player == PLAYER_WHITE) ? "Black" : "White",
               move_count);
      break;
    case LAST_MOVE_CASTLING:
      (*game_state_current_endgame_reason()) = ENDGAME_REASON_CHECKMATE_CASTLING;
      ESP_LOGI(TAG, "🎯 CHECKMATE BY CASTLING! %s wins in %" PRIu32 " moves!",
               (current_player == PLAYER_WHITE) ? "Black" : "White",
               move_count);
      break;
    case LAST_MOVE_PROMOTION:
      (*game_state_current_endgame_reason()) = ENDGAME_REASON_CHECKMATE_PROMOTION;
      ESP_LOGI(TAG, "🎯 CHECKMATE BY PROMOTION! %s wins in %" PRIu32 " moves!",
               (current_player == PLAYER_WHITE) ? "Black" : "White",
               move_count);
      break;
    case LAST_MOVE_DISCOVERED:
      (*game_state_current_endgame_reason()) = ENDGAME_REASON_CHECKMATE_DISCOVERED;
      ESP_LOGI(
          TAG,
          "🎯 CHECKMATE BY DISCOVERED CHECK! %s wins in %" PRIu32 " moves!",
          (current_player == PLAYER_WHITE) ? "Black" : "White", move_count);
      break;
    default:
      (*game_state_current_endgame_reason()) = ENDGAME_REASON_CHECKMATE;
      ESP_LOGI(TAG, "🎯 CHECKMATE! %s wins in %" PRIu32 " moves!",
               (current_player == PLAYER_WHITE) ? "Black" : "White",
               move_count);
      break;
    }

    game_update_endgame_statistics((*game_state_current_result_type()));
    (*game_state_endgame_report_requested()) = true; // Report request

    // Stop timer (game over)
    timer_pause();

    // UNIFIED VICTORY ANIMATION
    // Checkmate = Victory for current_player (who delivered mate? No wait.)
    // Logic: if current_player is in check & no moves, they LOST.
    // Winner is the OPPONENT.
    player_t winner =
        (current_player == PLAYER_WHITE) ? PLAYER_BLACK : PLAYER_WHITE;
    game_trigger_victory_animation(winner);

    return GAME_STATE_FINISHED;
  } else if (!in_check && !has_moves) {
    // Stalemate
    (*game_state_game_result()) = GAME_STATE_FINISHED;
    (*game_state_current_result_type()) = RESULT_DRAW_STALEMATE;
    (*game_state_current_endgame_reason()) = ENDGAME_REASON_STALEMATE; // Mark as stalemate
    game_update_endgame_statistics((*game_state_current_result_type()));
    (*game_state_endgame_report_requested()) = true; // Report request

    // Stop timer (game over)
    timer_pause();
    game_cmd_reply("Stalemate. The game is drawn.", false, NULL);
    game_trigger_victory_animation(current_player);

    ESP_LOGI(TAG, "🤝 STALEMATE! Game drawn in %" PRIu32 " moves", move_count);
    return GAME_STATE_FINISHED;
  }

  // BUG #13: Check for draw conditions
  // 50-move rule: 50 full moves = 100 half-moves/ply
  // moves_without_capture counts half moves so >= 100
  if (st.fifty_move || game_get_fifty_move_counter() >= 100) {
    (*game_state_game_result()) = GAME_STATE_FINISHED;
    (*game_state_current_result_type()) = RESULT_DRAW_50_MOVE;
    (*game_state_current_endgame_reason()) =
        ENDGAME_REASON_50_MOVE; // Mark as 50-move rule
    game_update_endgame_statistics((*game_state_current_result_type()));
    (*game_state_endgame_report_requested()) = true; // Report request

    // Stop timer (game over)
    timer_pause();
    game_cmd_reply("Draw by the 50-move rule.", false, NULL);
    game_trigger_victory_animation(current_player);

    ESP_LOGI(TAG, "🤝 DRAW! 50 moves without capture (50-move rule)");
    return GAME_STATE_FINISHED;
  }

  if (st.repetition || game_is_position_repeated()) {
    (*game_state_game_result()) = GAME_STATE_FINISHED;
    (*game_state_current_result_type()) = RESULT_DRAW_REPETITION;
    (*game_state_current_endgame_reason()) =
        ENDGAME_REASON_REPETITION; // Mark as threefold repetition
    game_update_endgame_statistics((*game_state_current_result_type()));
    (*game_state_endgame_report_requested()) = true; // Report request

    // Stop timer (game over)
    timer_pause();
    game_cmd_reply("Draw by repetition.", false, NULL);
    game_trigger_victory_animation(current_player);

    ESP_LOGI(TAG, "🤝 DRAW! Position repeated (draw by repetition)");
    return GAME_STATE_FINISHED;
  }

  // Check for insufficient material
  if (st.insufficient_material || game_is_insufficient_material()) {
    (*game_state_game_result()) = GAME_STATE_FINISHED;
    (*game_state_current_result_type()) = RESULT_DRAW_INSUFFICIENT;
    (*game_state_current_endgame_reason()) =
        ENDGAME_REASON_INSUFFICIENT; // Mark as insufficient material
    game_update_endgame_statistics((*game_state_current_result_type()));
    (*game_state_endgame_report_requested()) = true; // Report request

    // Stop timer (game over)
    timer_pause();
    game_cmd_reply("Draw by insufficient material.", false, NULL);
    game_trigger_victory_animation(current_player);

    ESP_LOGI(TAG, "🤝 DRAW! Insufficient material to checkmate");
    return GAME_STATE_FINISHED;
  }

  return GAME_STATE_ACTIVE;
}
