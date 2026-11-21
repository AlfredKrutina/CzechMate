import 'dart:convert';

import '../models/game_snapshot.dart';
import 'game_json_repair.dart';

/// Decodes a board snapshot JSON string and normalizes its row orientation.
///
/// Mirrors iOS `GameSnapshot+BoardNormalization`. Repair, parse, and the
/// row flip all run synchronously on the caller.
class GameSnapshotCodec {
  /// Parses [raw] into a [GameSnapshot].
  ///
  /// Runs [GameJsonRepair.repairStatusString], then `jsonDecode`. Throws
  /// [FormatException] when the top-level JSON value is not an object, and
  /// whatever `jsonDecode` or [GameSnapshot.fromJson] throws for malformed
  /// input. On success the status absorbs root-level contract fields and
  /// the board is passed through
  /// [GameSnapshotBoardNormalization.normalizingBoardRowsFromFirmwareExportIfNeeded].
  static GameSnapshot decodeRepairingAndNormalizing(String raw) {
    final repaired = GameJsonRepair.repairStatusString(raw);
    final decoded = jsonDecode(repaired);
    if (decoded is! Map) {
      throw const FormatException('snapshot is not a JSON object');
    }
    final map = Map<String, dynamic>.from(decoded);
    final snap = GameSnapshot.fromJson(map);
    final merged = snap.replacingStatus(snap.status.absorbingRootContract(map));
    return merged.normalizingBoardRowsFromFirmwareExportIfNeeded();
  }

  /// UTF-8 decodes [bytes] and forwards them to [decodeRepairingAndNormalizing].
  ///
  /// Invalid UTF-8 throws [FormatException] from `utf8.decode`.
  static GameSnapshot decodeBytes(List<int> bytes) {
    return decodeRepairingAndNormalizing(utf8.decode(bytes));
  }
}

/// Vertical board-orientation fix for firmware exports.
extension GameSnapshotBoardNormalization on GameSnapshot {
  /// Flips [GameSnapshot.board] vertically when it looks firmware-oriented.
  ///
  /// Uses [boardAppearsFirmwareWhiteNearRowZero]. When that is false, returns
  /// `this`. When it is true, rows are reversed, the lifted-piece row is
  /// mirrored, and history, captured pieces, and the clock are copied
  /// unchanged. Synchronous and does not throw.
  GameSnapshot normalizingBoardRowsFromFirmwareExportIfNeeded() {
    if (!boardAppearsFirmwareWhiteNearRowZero(board)) return this;
    final flipped = board.reversed.toList();
    final newStatus = status.withPieceLiftedRowMirroredVertically();
    return GameSnapshot(
      stateVersion: stateVersion,
      board: flipped,
      timestamp: timestamp,
      status: newStatus,
      history: history,
      captured: captured,
      clock: clock,
      gameId: gameId,
    );
  }
}

/// True when the white king sits on a lower row index than the black king.
///
/// Expects eight rows of eight cells. Empty or non-8×8 boards return false.
/// The scan keeps the last `K` and `k` it sees. Both kings must be present.
/// A true result is the signal used to vertically flip a firmware export
/// where white sits near row 0. A position in the app's normal orientation
/// (row 0 = rank 8) also returns true whenever the white king has crossed
/// above the black king.
bool boardAppearsFirmwareWhiteNearRowZero(List<List<String>> board) {
  if (board.length != 8) return false;
  int? whiteKingRow;
  int? blackKingRow;
  for (var r = 0; r < 8; r++) {
    if (board[r].length != 8) return false;
    for (var c = 0; c < 8; c++) {
      final raw = board[r][c].trim();
      if (raw.isEmpty) continue;
      final ch = raw.codeUnitAt(0);
      if (ch == 75 /* K */) whiteKingRow = r;
      if (ch == 107 /* k */) blackKingRow = r;
    }
  }
  final wr = whiteKingRow;
  final br = blackKingRow;
  if (wr == null || br == null) return false;
  return wr < br;
}
