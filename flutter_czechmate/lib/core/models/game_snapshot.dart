import 'board_timer_state.dart';
import 'game_status_models.dart';

/// One board snapshot from HTTP, BLE, or the WebSocket.
///
/// Mirrors iOS `GameSnapshot`. [board] row 0 is rank 8 in the app's normal
/// orientation. The same type also carries a firmware-export flip; see
/// [normalizingBoardRowsFromFirmwareExportIfNeeded].
class GameSnapshot {
  /// [clock] and [gameId] may be absent. Other fields are required.
  const GameSnapshot({
    this.stateVersion,
    required this.board,
    required this.timestamp,
    required this.status,
    required this.history,
    required this.captured,
    this.clock,
    this.gameId,
  });

  /// Monotonic board revision. Null on firmware that does not send it.
  final int? stateVersion;

  /// 8×8 piece letters. Row 0 is rank 8 after normalization. Empty string is an empty square.
  final List<List<String>> board;

  /// Firmware timestamp in milliseconds. Zero when the JSON omitted it.
  final int timestamp;

  /// Game flags, lift state, and error state.
  final GameStatus status;

  /// Moves in play order. May be empty.
  final GameMoveHistory history;

  /// Pieces each side has taken.
  final CapturedPieces captured;

  /// Clock block, or null when the snapshot has no `clock` object.
  final BoardTimerState? clock;

  /// Firmware game id, when present.
  final String? gameId;

  /// Quoted [stateVersion] for an HTTP `If-None-Match` header, or null.
  String? get etagTag =>
      stateVersion != null ? '"$stateVersion"' : null;

  /// Copy with [newStatus]. Other fields are shared, not deep-copied.
  GameSnapshot replacingStatus(GameStatus newStatus) {
    return GameSnapshot(
      stateVersion: stateVersion,
      board: board,
      timestamp: timestamp,
      status: newStatus,
      history: history,
      captured: captured,
      clock: clock,
      gameId: gameId,
    );
  }

  /// Flips [board] vertically when the white king is on a lower row than the black king.
  ///
  /// Returns `this` when the board is not 8×8 or either king is missing.
  /// History, captures, and the clock are not remapped. The lifted-piece row
  /// is mirrored. This instance method hides the same-named extension in
  /// `game_snapshot_codec.dart`. Synchronous.
  GameSnapshot normalizingBoardRowsFromFirmwareExportIfNeeded() {
    if (!_boardAppearsFirmwareWhiteNearRowZero(board)) return this;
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

  static bool _boardAppearsFirmwareWhiteNearRowZero(List<List<String>> board) {
    if (board.length != 8) return false;
    int? whiteKingRow;
    int? blackKingRow;
    for (int r = 0; r < 8; r++) {
      if (board[r].length != 8) return false;
      for (int c = 0; c < 8; c++) {
        final raw = board[r][c].trim();
        if (raw.isEmpty) continue;
        final ch = raw[0];
        if (ch == 'K') whiteKingRow = r;
        if (ch == 'k') blackKingRow = r;
      }
    }
    if (whiteKingRow != null && blackKingRow != null) {
      return whiteKingRow < blackKingRow;
    }
    return false;
  }

  /// Parses a snapshot object.
  ///
  /// Missing `status`, `history`, and `captured` become empty objects. Missing
  /// `board` becomes an empty list, which later orientation checks reject.
  /// A `board` row that is not a JSON array throws. `game_id` must be a
  /// string or null; a number throws. `timestamp` and `state_version` accept
  /// any [num].
  factory GameSnapshot.fromJson(Map<String, dynamic> json) {
    final rawBoard = json['board'] as List<dynamic>? ?? [];
    BoardTimerState? clock;
    final clockRaw = json['clock'];
    if (clockRaw is Map) {
      clock = BoardTimerState.fromJson(Map<String, dynamic>.from(clockRaw));
    }
    return GameSnapshot(
      stateVersion: (json['state_version'] as num?)?.toInt(),
      board: rawBoard
          .map((row) => (row as List<dynamic>).map((c) => '$c').toList())
          .toList(),
      timestamp: (json['timestamp'] as num?)?.toInt() ?? 0,
      status: GameStatus.fromJson(
        Map<String, dynamic>.from(json['status'] as Map? ?? const {}),
      ),
      history: GameMoveHistory.fromJson(
        Map<String, dynamic>.from(json['history'] as Map? ?? const {}),
      ),
      captured: CapturedPieces.fromJson(
        Map<String, dynamic>.from(json['captured'] as Map? ?? const {}),
      ),
      clock: clock,
      gameId: json['game_id'] as String?,
    );
  }
}

/// Move list inside a [GameSnapshot].
class GameMoveHistory {
  /// [moves] is in play order and may be empty.
  const GameMoveHistory({required this.moves});

  /// Played moves. Index 0 is White's first move when the list follows the game.
  final List<GameHistoryMove> moves;

  /// Reads `moves`. A missing list is empty. A non-object entry throws.
  factory GameMoveHistory.fromJson(Map<String, dynamic> json) {
    final raw = json['moves'] as List<dynamic>? ?? [];
    return GameMoveHistory(
      moves: raw
          .map((e) => GameHistoryMove.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}

/// One ply stored on the board.
class GameHistoryMove {
  /// Every field is optional. Older firmware omits SAN and timestamps.
  const GameHistoryMove({
    this.from,
    this.to,
    this.piece,
    this.timestamp,
    this.san,
  });

  /// Origin square, such as `e2`. Not validated.
  final String? from;

  /// Destination square, such as `e4`. Not validated.
  final String? to;

  /// Piece letter. Case denotes color when the firmware sends FEN letters.
  final String? piece;

  /// Milliseconds since boot (`esp_timer_get_time() / 1000`), or null.
  final int? timestamp;

  /// Standard algebraic notation, when the firmware computed it.
  final String? san;

  /// Reads `from`, `to`, `piece`, `timestamp`, and `san`.
  ///
  /// String fields throw if the JSON type is not a string. `timestamp`
  /// accepts any [num] and otherwise becomes null.
  factory GameHistoryMove.fromJson(Map<String, dynamic> json) {
    return GameHistoryMove(
      from: json['from'] as String?,
      to: json['to'] as String?,
      piece: json['piece'] as String?,
      timestamp: (json['timestamp'] as num?)?.toInt(),
      san: json['san'] as String?,
    );
  }
}

/// Pieces removed from the board, grouped by the side that captured them.
class CapturedPieces {
  /// Both lists are required and may be empty.
  const CapturedPieces({
    required this.whiteCaptured,
    required this.blackCaptured,
  });

  /// Piece letters White has captured (black pieces).
  final List<String> whiteCaptured;

  /// Piece letters Black has captured (white pieces).
  final List<String> blackCaptured;

  /// Reads `white_captured` and `black_captured`. Missing lists are empty.
  ///
  /// Elements are stringified with `'$e'`, so numbers become their decimal text.
  factory CapturedPieces.fromJson(Map<String, dynamic> json) {
    return CapturedPieces(
      whiteCaptured:
          (json['white_captured'] as List<dynamic>?)?.map((e) => '$e').toList() ??
              const [],
      blackCaptured:
          (json['black_captured'] as List<dynamic>?)?.map((e) => '$e').toList() ??
              const [],
    );
  }
}
