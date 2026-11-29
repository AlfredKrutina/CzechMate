// Parity with GameStatus.swift / BoardHTTPModels — JSON ze snapshot.status.

class GameEndStatus {
  const GameEndStatus({
    required this.ended,
    this.reason,
    this.winner,
    this.loser,
  });

  final bool ended;
  final String? reason;
  final String? winner;
  final String? loser;

  factory GameEndStatus.fromJson(Map<String, dynamic> json) {
    return GameEndStatus(
      ended: json['ended'] as bool? ?? false,
      reason: json['reason'] as String?,
      winner: json['winner'] as String?,
      loser: json['loser'] as String?,
    );
  }
}

class PieceLifted {
  const PieceLifted({
    required this.lifted,
    required this.row,
    required this.col,
    required this.piece,
    required this.notation,
  });

  final bool lifted;
  final int row;
  final int col;
  final String piece;
  final String notation;

  factory PieceLifted.fromJson(Map<String, dynamic> json) {
    return PieceLifted(
      lifted: json['lifted'] as bool? ?? false,
      row: (json['row'] as num?)?.toInt() ?? 0,
      col: (json['col'] as num?)?.toInt() ?? 0,
      piece: json['piece'] as String? ?? '',
      notation: json['notation'] as String? ?? '',
    );
  }

  PieceLifted copyWith({
    bool? lifted,
    int? row,
    int? col,
    String? piece,
    String? notation,
  }) {
    return PieceLifted(
      lifted: lifted ?? this.lifted,
      row: row ?? this.row,
      col: col ?? this.col,
      piece: piece ?? this.piece,
      notation: notation ?? this.notation,
    );
  }
}

class ErrorStateJson {
  const ErrorStateJson({
    required this.active,
    this.invalidPos,
    this.originalPos,
    this.errorCount,
    this.piece,
    this.pausedByErrorRecovery,
  });

  final bool active;
  final String? invalidPos;
  final String? originalPos;
  final int? errorCount;

  /// Best-effort piece from `chess_core` or the last known move.
  /// Null when the board omits it or sends `""` (ambiguous multi-square restore).
  final String? piece;

  /// Firmware `paused_by_error_recovery` on `error_state` or the timer JSON.
  /// Null when the frame omits the key.
  final bool? pausedByErrorRecovery;

  factory ErrorStateJson.fromJson(Map<String, dynamic> json) {
    return ErrorStateJson(
      active: json['active'] as bool? ?? false,
      invalidPos: json['invalid_pos'] as String?,
      originalPos: json['original_pos'] as String?,
      errorCount: (json['error_count'] as num?)?.toInt(),
      piece: optionalStatusPiece(json['piece']),
      pausedByErrorRecovery: readPausedByErrorRecovery(json),
    );
  }

  ErrorStateJson withPiece(String? piece) {
    return ErrorStateJson(
      active: active,
      invalidPos: invalidPos,
      originalPos: originalPos,
      errorCount: errorCount,
      piece: piece,
      pausedByErrorRecovery: pausedByErrorRecovery,
    );
  }

  ErrorStateJson withPausedByErrorRecovery(bool? pausedByErrorRecovery) {
    return ErrorStateJson(
      active: active,
      invalidPos: invalidPos,
      originalPos: originalPos,
      errorCount: errorCount,
      piece: piece,
      pausedByErrorRecovery: pausedByErrorRecovery,
    );
  }
}

/// Eight wire values from firmware `board_state`, plus [unknown] for anything else.
enum BoardRuntimeState {
  idle,
  setupRequired,
  playing,
  tutorial,
  errorRecovery,
  promotionPending,
  paused,
  finished,
  unknown;

  static BoardRuntimeState parse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'idle':
        return BoardRuntimeState.idle;
      case 'setup_required':
        return BoardRuntimeState.setupRequired;
      case 'playing':
        return BoardRuntimeState.playing;
      case 'tutorial':
        return BoardRuntimeState.tutorial;
      case 'error_recovery':
        return BoardRuntimeState.errorRecovery;
      case 'promotion_pending':
        return BoardRuntimeState.promotionPending;
      case 'paused':
        return BoardRuntimeState.paused;
      case 'finished':
        return BoardRuntimeState.finished;
      default:
        return BoardRuntimeState.unknown;
    }
  }
}

/// Occupancy delta vs the expected FEN. Hall sensors do not identify piece type.
class SetupDiffJson {
  const SetupDiffJson({
    this.missing = const [],
    this.extra = const [],
  });

  final List<String> missing;
  final List<String> extra;

  static SetupDiffJson? tryParse(Object? raw) {
    if (raw is! Map) return null;
    return SetupDiffJson(
      missing: statusSquares(raw['missing']),
      extra: statusSquares(raw['extra']),
    );
  }
}

/// LED / lesson guide. [kind] stays a string so newer firmware kinds still parse.
class BoardGuideJson {
  const BoardGuideJson({
    required this.kind,
    this.from,
    this.to,
    this.zone = const [],
    this.messageKey,
  });

  final String kind;
  final String? from;
  final String? to;
  final List<String> zone;
  final String? messageKey;

  static BoardGuideJson? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = (raw['kind'] as String?)?.trim() ?? '';
    final from = optionalStatusSquare(raw['from']);
    final to = optionalStatusSquare(raw['to']);
    final zone = statusSquares(raw['zone']);
    final key = (raw['message_key'] as String?)?.trim();
    if (kind.isEmpty && from == null && to == null && zone.isEmpty &&
        (key == null || key.isEmpty)) {
      return null;
    }
    return BoardGuideJson(
      kind: kind,
      from: from,
      to: to,
      zone: zone,
      messageKey: (key == null || key.isEmpty) ? null : key,
    );
  }
}

class RestoreStateJson {
  const RestoreStateJson({
    this.snapshotLoaded,
    this.snapshotFallbackUsed,
    this.snapshotRestoreFailed,
    this.snapshotSaveFailed,
    this.resyncRequired,
    this.bootNewGameTriggered,
  });

  final bool? snapshotLoaded;
  final bool? snapshotFallbackUsed;
  final bool? snapshotRestoreFailed;
  final bool? snapshotSaveFailed;
  final bool? resyncRequired;
  final bool? bootNewGameTriggered;

  factory RestoreStateJson.fromJson(Map<String, dynamic> json) {
    return RestoreStateJson(
      snapshotLoaded: json['snapshot_loaded'] as bool?,
      snapshotFallbackUsed: json['snapshot_fallback_used'] as bool?,
      snapshotRestoreFailed: json['snapshot_restore_failed'] as bool?,
      snapshotSaveFailed: json['snapshot_save_failed'] as bool?,
      resyncRequired: json['resync_required'] as bool?,
      bootNewGameTriggered: json['boot_new_game_triggered'] as bool?,
    );
  }
}

class PuzzleStatusJson {
  const PuzzleStatusJson({
    this.active,
    this.setupActive,
    this.setupId,
    this.physicalMatch,
    this.fen,
    this.id,
    this.difficulty,
    this.title,
    this.teaser,
    this.feedback,
    this.message,
    this.plyIndex,
    this.plyTotal,
    this.expectedFrom,
    this.expectedTo,
    this.awaitingOpponent,
    this.lastUci,
    this.session,
    this.solved,
    this.syncHold,
  });

  final bool? active;
  final bool? setupActive;
  final int? setupId;
  final bool? physicalMatch;
  final String? fen;
  final int? id;
  final int? difficulty;
  final String? title;
  final String? teaser;
  final String? feedback;
  final String? message;
  final int? plyIndex;
  final int? plyTotal;
  final String? expectedFrom;
  final String? expectedTo;
  final bool? awaitingOpponent;
  final String? lastUci;
  final int? session;
  final bool? solved;
  final bool? syncHold;

  factory PuzzleStatusJson.fromJson(Map<String, dynamic> json) {
    return PuzzleStatusJson(
      active: json['active'] as bool?,
      setupActive: json['setup_active'] as bool?,
      setupId: (json['setup_id'] as num?)?.toInt(),
      physicalMatch: json['physical_match'] as bool?,
      fen: json['fen'] as String?,
      id: (json['id'] as num?)?.toInt(),
      difficulty: (json['difficulty'] as num?)?.toInt(),
      title: json['title'] as String?,
      teaser: json['teaser'] as String?,
      feedback: json['feedback'] as String?,
      message: json['message'] as String?,
      plyIndex: (json['ply_index'] as num?)?.toInt(),
      plyTotal: (json['ply_total'] as num?)?.toInt(),
      expectedFrom: json['expected_from'] as String?,
      expectedTo: json['expected_to'] as String?,
      awaitingOpponent: json['awaiting_opponent'] as bool?,
      lastUci: json['last_uci'] as String?,
      session: (json['session'] as num?)?.toInt(),
      solved: json['solved'] as bool?,
      syncHold: json['sync_hold'] as bool?,
    );
  }
}

class OpeningTrainingStatusJson {
  const OpeningTrainingStatusJson({
    this.active,
    this.setupPhase,
    this.opponentMode,
    this.awaitingOpponentPhysical,
    this.feedback,
    this.playerPlyIndex,
    this.playerPlyTotal,
    this.expectedFrom,
    this.expectedTo,
    this.awaitingCheckpointAck,
    this.physicalSynced,
    this.physicalMatch,
    this.wrongMoveCount,
    this.plyIndex,
    this.lastWrongUci,
    this.checkpointExpectedOccupied,
  });

  final bool? active;
  final bool? setupPhase;
  final String? opponentMode;
  final bool? awaitingOpponentPhysical;
  final String? feedback;
  final int? playerPlyIndex;
  final int? playerPlyTotal;
  final int? plyIndex;
  final String? expectedFrom;
  final String? expectedTo;
  final String? lastWrongUci;
  final bool? awaitingCheckpointAck;
  final bool? physicalSynced;
  final bool? physicalMatch;
  final int? wrongMoveCount;
  final List<int>? checkpointExpectedOccupied;

  factory OpeningTrainingStatusJson.fromJson(Map<String, dynamic> json) {
    return OpeningTrainingStatusJson(
      active: json['active'] as bool?,
      setupPhase: json['setup_phase'] as bool?,
      opponentMode: json['opponent_mode'] as String?,
      awaitingOpponentPhysical: json['awaiting_opponent_physical'] as bool?,
      feedback: json['feedback'] as String?,
      playerPlyIndex: (json['player_ply_index'] as num?)?.toInt(),
      playerPlyTotal: (json['player_ply_total'] as num?)?.toInt(),
      plyIndex: (json['ply_index'] as num?)?.toInt(),
      expectedFrom: json['expected_from'] as String?,
      expectedTo: json['expected_to'] as String?,
      lastWrongUci: json['last_wrong_uci'] as String?,
      awaitingCheckpointAck: json['awaiting_checkpoint_ack'] as bool?,
      physicalSynced: json['physical_synced'] as bool?,
      physicalMatch: json['physical_match'] as bool?,
      wrongMoveCount: (json['wrong_move_count'] as num?)?.toInt(),
      checkpointExpectedOccupied:
          (json['checkpoint_expected_occupied'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList(),
    );
  }
}

class GameStatus {
  const GameStatus({
    required this.gameState,
    required this.currentPlayer,
    required this.moveCount,
    this.whiteTime,
    this.blackTime,
    required this.inCheck,
    this.checkmate,
    this.stalemate,
    this.webLocked,
    this.internetConnected,
    this.brightness,
    this.castlingInProgress,
    this.gameEnd,
    this.pieceLifted,
    this.errorState,
    this.restoreState,
    this.boardSetupTutorial,
    this.puzzle,
    this.openingTraining,
    this.guidedCaptureHintsEnabled,
    this.ledGuidanceLevel,
    this.boardNewGameMode,
    this.boardNewGameTc,
    this.matrixGuardActive,
    this.matrixGuardConflicts,
    this.matrixGuardLiftedLow,
    this.matrixGuardLiftedHigh,
    this.matrixGuardDroppedLow,
    this.matrixGuardDroppedHigh,
    this.lightMode,
    this.lightState,
    this.lightR,
    this.lightG,
    this.lightB,
    this.autoLampTimeoutSec,
    this.chessHintLimit,
    this.matrixOccupied,
    this.powerLimit,
    this.powerScale,
    this.powerBrownoutStreak,
    this.powerBrownoutTotal,
    this.fen,
    this.boardState = '',
    this.boardStateExplicit = false,
    this.setupDiff,
    this.guide,
  });

  final String gameState;
  final String currentPlayer;
  final int moveCount;
  final int? whiteTime;
  final int? blackTime;
  final bool inCheck;
  final bool? checkmate;
  final bool? stalemate;
  final bool? webLocked;
  final bool? internetConnected;
  final int? brightness;
  final bool? castlingInProgress;
  final GameEndStatus? gameEnd;
  final PieceLifted? pieceLifted;
  final ErrorStateJson? errorState;
  final RestoreStateJson? restoreState;
  final bool? boardSetupTutorial;
  final PuzzleStatusJson? puzzle;
  final OpeningTrainingStatusJson? openingTraining;
  final bool? guidedCaptureHintsEnabled;
  final int? ledGuidanceLevel;

  /// `board_new_game_mode`: 0 no clock, 1 last started game, 2 fixed tempo.
  final int? boardNewGameMode;

  /// `board_new_game_tc` firmware time-control type used when mode is 2.
  final int? boardNewGameTc;
  final bool? matrixGuardActive;
  final int? matrixGuardConflicts;
  final int? matrixGuardLiftedLow;
  final int? matrixGuardLiftedHigh;
  final int? matrixGuardDroppedLow;
  final int? matrixGuardDroppedHigh;
  final String? lightMode;
  final bool? lightState;
  final int? lightR;
  final int? lightG;
  final int? lightB;
  final int? autoLampTimeoutSec;
  final int? chessHintLimit;
  final List<int>? matrixOccupied;
  final bool? powerLimit;
  final int? powerScale;
  final int? powerBrownoutStreak;
  final int? powerBrownoutTotal;

  /// Authoritative FEN from `position_to_fen`. Null on firmware that only sends `board`.
  final String? fen;

  /// Wire `board_state`, or a legacy mapping from `game_state` when the field is absent.
  final String boardState;

  /// True when this snapshot contained a non-empty `board_state` (status or root).
  final bool boardStateExplicit;

  final SetupDiffJson? setupDiff;
  final BoardGuideJson? guide;

  BoardRuntimeState get boardRuntime {
    final raw = boardState.trim().isNotEmpty
        ? boardState
        : legacyBoardStateWire(
            gameState: gameState,
            errorActive: errorState?.active == true,
          );
    return BoardRuntimeState.parse(raw);
  }

  bool get isTimerRunning {
    final s = gameState.toLowerCase();
    return s == 'active' || s == 'playing';
  }

  bool get isGameFinished {
    final s = gameState.toLowerCase();
    if (s == 'finished') return true;
    return gameEnd?.ended == true;
  }

  bool get isErrorRecoveryActive => errorState?.active == true;

  /// Clock held by error recovery. From `error_state` or a nested `timer`.
  bool? get pausedByErrorRecovery => errorState?.pausedByErrorRecovery;

  factory GameStatus.fromJson(Map<String, dynamic> json) {
    var error = json['error_state'] is Map
        ? ErrorStateJson.fromJson(
            Map<String, dynamic>.from(json['error_state'] as Map),
          )
        : null;
    final paused = readPausedByErrorRecovery(json);
    if (paused != null && error?.pausedByErrorRecovery == null) {
      error = (error ?? const ErrorStateJson(active: false))
          .withPausedByErrorRecovery(paused);
    }
    final rawBoard = json['board_state'];
    final explicitBoard = rawBoard is String ? rawBoard.trim() : '';
    final explicit = explicitBoard.isNotEmpty;
    return GameStatus(
      gameState: json['game_state'] as String? ?? '',
      currentPlayer: json['current_player'] as String? ?? 'White',
      moveCount: (json['move_count'] as num?)?.toInt() ?? 0,
      whiteTime: (json['white_time'] as num?)?.toInt(),
      blackTime: (json['black_time'] as num?)?.toInt(),
      inCheck: json['in_check'] as bool? ?? false,
      checkmate: json['checkmate'] as bool?,
      stalemate: json['stalemate'] as bool?,
      webLocked: json['web_locked'] as bool?,
      internetConnected: json['internet_connected'] as bool?,
      brightness: (json['brightness'] as num?)?.toInt(),
      castlingInProgress: json['castling_in_progress'] as bool?,
      gameEnd: json['game_end'] != null
          ? GameEndStatus.fromJson(
              Map<String, dynamic>.from(json['game_end'] as Map),
            )
          : null,
      pieceLifted: json['piece_lifted'] != null
          ? PieceLifted.fromJson(
              Map<String, dynamic>.from(json['piece_lifted'] as Map),
            )
          : null,
      errorState: error,
      restoreState: json['restore_state'] != null
          ? RestoreStateJson.fromJson(
              Map<String, dynamic>.from(json['restore_state'] as Map),
            )
          : null,
      boardSetupTutorial: json['board_setup_tutorial'] as bool?,
      puzzle: json['puzzle'] != null
          ? PuzzleStatusJson.fromJson(
              Map<String, dynamic>.from(json['puzzle'] as Map),
            )
          : null,
      openingTraining: json['opening_training'] != null
          ? OpeningTrainingStatusJson.fromJson(
              Map<String, dynamic>.from(json['opening_training'] as Map),
            )
          : null,
      guidedCaptureHintsEnabled: json['guided_capture_hints_enabled'] as bool?,
      ledGuidanceLevel: (json['led_guidance_level'] as num?)?.toInt(),
      boardNewGameMode: (json['board_new_game_mode'] as num?)?.toInt(),
      boardNewGameTc: (json['board_new_game_tc'] as num?)?.toInt(),
      matrixGuardActive: json['matrix_guard_active'] as bool?,
      matrixGuardConflicts: (json['matrix_guard_conflicts'] as num?)?.toInt(),
      matrixGuardLiftedLow: (json['matrix_guard_lifted_low'] as num?)?.toInt(),
      matrixGuardLiftedHigh:
          (json['matrix_guard_lifted_high'] as num?)?.toInt(),
      matrixGuardDroppedLow:
          (json['matrix_guard_dropped_low'] as num?)?.toInt(),
      matrixGuardDroppedHigh:
          (json['matrix_guard_dropped_high'] as num?)?.toInt(),
      lightMode: json['light_mode'] as String?,
      lightState: json['light_state'] as bool?,
      lightR: (json['light_r'] as num?)?.toInt(),
      lightG: (json['light_g'] as num?)?.toInt(),
      lightB: (json['light_b'] as num?)?.toInt(),
      autoLampTimeoutSec: (json['auto_lamp_timeout_sec'] as num?)?.toInt(),
      chessHintLimit: (json['chess_hint_limit'] as num?)?.toInt(),
      matrixOccupied: (json['matrix_occupied'] as List<dynamic>?)
          ?.map((e) => (e as num).toInt())
          .toList(),
      powerLimit: json['power_limit'] as bool?,
      powerScale: (json['power_scale'] as num?)?.toInt(),
      powerBrownoutStreak: (json['power_brownout_streak'] as num?)?.toInt(),
      powerBrownoutTotal: (json['power_brownout_total'] as num?)?.toInt(),
      fen: optionalStatusFen(json['fen']),
      boardState: explicit
          ? explicitBoard
          : legacyBoardStateWire(
              gameState: json['game_state'] as String? ?? '',
              errorActive: error?.active == true,
              boardSetupTutorial: json['board_setup_tutorial'] == true,
              puzzleSetup: json['puzzle'] is Map &&
                  (json['puzzle'] as Map)['setup_active'] == true,
              openingSetup: _openingSetup(json['opening_training']),
              openingActive: _openingActive(json['opening_training']),
            ),
      boardStateExplicit: explicit,
      setupDiff: SetupDiffJson.tryParse(json['setup_diff']),
      guide: BoardGuideJson.tryParse(json['guide']),
    );
  }

  /// Merge transient `light_state: false` after HTTP lamp change (Swift parity).
  GameStatus coalescingTransientLampOff(GameStatus previous) {
    if (previous.lightState != true || lightState != false) return this;
    return GameStatus(
      gameState: gameState,
      currentPlayer: currentPlayer,
      moveCount: moveCount,
      whiteTime: whiteTime,
      blackTime: blackTime,
      inCheck: inCheck,
      checkmate: checkmate,
      stalemate: stalemate,
      webLocked: webLocked,
      internetConnected: internetConnected,
      brightness: brightness ?? previous.brightness,
      castlingInProgress: castlingInProgress,
      gameEnd: gameEnd,
      pieceLifted: pieceLifted,
      errorState: errorState,
      restoreState: restoreState,
      boardSetupTutorial: boardSetupTutorial,
      puzzle: puzzle,
      openingTraining: openingTraining,
      guidedCaptureHintsEnabled: guidedCaptureHintsEnabled,
      ledGuidanceLevel: ledGuidanceLevel,
      boardNewGameMode: boardNewGameMode,
      boardNewGameTc: boardNewGameTc,
      matrixGuardActive: matrixGuardActive,
      matrixGuardConflicts: matrixGuardConflicts,
      matrixGuardLiftedLow: matrixGuardLiftedLow,
      matrixGuardLiftedHigh: matrixGuardLiftedHigh,
      matrixGuardDroppedLow: matrixGuardDroppedLow,
      matrixGuardDroppedHigh: matrixGuardDroppedHigh,
      lightMode: lightMode ?? previous.lightMode,
      lightState: true,
      lightR: lightR ?? previous.lightR,
      lightG: lightG ?? previous.lightG,
      lightB: lightB ?? previous.lightB,
      autoLampTimeoutSec: autoLampTimeoutSec ?? previous.autoLampTimeoutSec,
      chessHintLimit: chessHintLimit ?? previous.chessHintLimit,
      matrixOccupied: matrixOccupied ?? previous.matrixOccupied,
      powerLimit: powerLimit ?? previous.powerLimit,
      powerScale: powerScale ?? previous.powerScale,
      powerBrownoutStreak: powerBrownoutStreak ?? previous.powerBrownoutStreak,
      powerBrownoutTotal: powerBrownoutTotal ?? previous.powerBrownoutTotal,
      fen: fen ?? previous.fen,
      boardState:
          boardState.trim().isNotEmpty ? boardState : previous.boardState,
      boardStateExplicit: boardState.trim().isNotEmpty
          ? boardStateExplicit
          : previous.boardStateExplicit,
      setupDiff: setupDiff,
      guide: guide,
    );
  }

  /// After flipping `board` rows MCU→rank8: mirror `piece_lifted.row`.
  GameStatus withPieceLiftedRowMirroredVertically() {
    final pl = pieceLifted;
    if (pl == null || !pl.lifted) return this;
    final mirrored = pl.copyWith(row: 7 - pl.row);
    return copyWithPieceLifted(mirrored);
  }

  GameStatus copyWithPieceLifted(PieceLifted? pl) {
    return _copy(pieceLifted: pl, replacePiece: true);
  }

  /// Local echo after a guidance command, before the next board snapshot.
  GameStatus withLedGuidanceLevel(int level) {
    return _copy(ledGuidanceLevel: level, replaceGuidance: true);
  }

  /// Local echo after the physical-button new-game setting is accepted.
  GameStatus withBoardNewGameConfig({
    required int mode,
    required int timeControlType,
  }) {
    return _copy(
      boardNewGameMode: mode,
      boardNewGameTc: timeControlType,
      replaceBoardNewGame: true,
    );
  }

  GameStatus _copy({
    PieceLifted? pieceLifted,
    bool replacePiece = false,
    int? ledGuidanceLevel,
    bool replaceGuidance = false,
    int? boardNewGameMode,
    int? boardNewGameTc,
    bool replaceBoardNewGame = false,
  }) {
    return GameStatus(
      gameState: gameState,
      currentPlayer: currentPlayer,
      moveCount: moveCount,
      whiteTime: whiteTime,
      blackTime: blackTime,
      inCheck: inCheck,
      checkmate: checkmate,
      stalemate: stalemate,
      webLocked: webLocked,
      internetConnected: internetConnected,
      brightness: brightness,
      castlingInProgress: castlingInProgress,
      gameEnd: gameEnd,
      pieceLifted: replacePiece ? pieceLifted : this.pieceLifted,
      errorState: errorState,
      restoreState: restoreState,
      boardSetupTutorial: boardSetupTutorial,
      puzzle: puzzle,
      openingTraining: openingTraining,
      guidedCaptureHintsEnabled: guidedCaptureHintsEnabled,
      ledGuidanceLevel:
          replaceGuidance ? ledGuidanceLevel : this.ledGuidanceLevel,
      boardNewGameMode:
          replaceBoardNewGame ? boardNewGameMode : this.boardNewGameMode,
      boardNewGameTc:
          replaceBoardNewGame ? boardNewGameTc : this.boardNewGameTc,
      matrixGuardActive: matrixGuardActive,
      matrixGuardConflicts: matrixGuardConflicts,
      matrixGuardLiftedLow: matrixGuardLiftedLow,
      matrixGuardLiftedHigh: matrixGuardLiftedHigh,
      matrixGuardDroppedLow: matrixGuardDroppedLow,
      matrixGuardDroppedHigh: matrixGuardDroppedHigh,
      lightMode: lightMode,
      lightState: lightState,
      lightR: lightR,
      lightG: lightG,
      lightB: lightB,
      autoLampTimeoutSec: autoLampTimeoutSec,
      chessHintLimit: chessHintLimit,
      matrixOccupied: matrixOccupied,
      powerLimit: powerLimit,
      powerScale: powerScale,
      powerBrownoutStreak: powerBrownoutStreak,
      powerBrownoutTotal: powerBrownoutTotal,
      fen: fen,
      boardState: boardState,
      boardStateExplicit: boardStateExplicit,
      setupDiff: setupDiff,
      guide: guide,
    );
  }

  /// Fills contract fields that arrived beside `status` (older or partial frames).
  /// Values already parsed from `status` win.
  GameStatus absorbingRootContract(Map<String, dynamic> root) {
    var nextFen = fen;
    if (nextFen == null || nextFen.isEmpty) {
      nextFen = optionalStatusFen(root['fen']) ?? nextFen;
    }
    var nextBoard = boardState;
    var explicit = boardStateExplicit;
    if (!explicit) {
      final raw = root['board_state'];
      if (raw is String && raw.trim().isNotEmpty) {
        nextBoard = raw.trim();
        explicit = true;
      }
    }
    var nextDiff = setupDiff ?? SetupDiffJson.tryParse(root['setup_diff']);
    var nextGuide = guide ?? BoardGuideJson.tryParse(root['guide']);
    var nextErr = errorState;
    final rootErr = root['error_state'];
    if (rootErr is Map) {
      final piece = optionalStatusPiece(rootErr['piece']);
      if (nextErr == null) {
        nextErr = ErrorStateJson.fromJson(Map<String, dynamic>.from(rootErr));
      } else if ((nextErr.piece == null || nextErr.piece!.isEmpty) &&
          piece != null) {
        nextErr = nextErr.withPiece(piece);
      }
      if (nextErr.pausedByErrorRecovery == null) {
        final paused = readPausedByErrorRecovery(
          Map<String, dynamic>.from(rootErr),
        );
        if (paused != null) {
          nextErr = nextErr.withPausedByErrorRecovery(paused);
        }
      }
    }
    final rootTimer = root['timer'];
    if (rootTimer is Map &&
        (nextErr == null || nextErr.pausedByErrorRecovery == null)) {
      final paused = readPausedByErrorRecovery(
        Map<String, dynamic>.from(rootTimer),
      );
      if (paused != null) {
        nextErr = (nextErr ?? const ErrorStateJson(active: false))
            .withPausedByErrorRecovery(paused);
      }
    }
    if (nextFen == fen &&
        nextBoard == boardState &&
        explicit == boardStateExplicit &&
        identical(nextDiff, setupDiff) &&
        identical(nextGuide, guide) &&
        identical(nextErr, errorState)) {
      return this;
    }
    return GameStatus(
      gameState: gameState,
      currentPlayer: currentPlayer,
      moveCount: moveCount,
      whiteTime: whiteTime,
      blackTime: blackTime,
      inCheck: inCheck,
      checkmate: checkmate,
      stalemate: stalemate,
      webLocked: webLocked,
      internetConnected: internetConnected,
      brightness: brightness,
      castlingInProgress: castlingInProgress,
      gameEnd: gameEnd,
      pieceLifted: pieceLifted,
      errorState: nextErr,
      restoreState: restoreState,
      boardSetupTutorial: boardSetupTutorial,
      puzzle: puzzle,
      openingTraining: openingTraining,
      guidedCaptureHintsEnabled: guidedCaptureHintsEnabled,
      ledGuidanceLevel: ledGuidanceLevel,
      boardNewGameMode: boardNewGameMode,
      boardNewGameTc: boardNewGameTc,
      matrixGuardActive: matrixGuardActive,
      matrixGuardConflicts: matrixGuardConflicts,
      matrixGuardLiftedLow: matrixGuardLiftedLow,
      matrixGuardLiftedHigh: matrixGuardLiftedHigh,
      matrixGuardDroppedLow: matrixGuardDroppedLow,
      matrixGuardDroppedHigh: matrixGuardDroppedHigh,
      lightMode: lightMode,
      lightState: lightState,
      lightR: lightR,
      lightG: lightG,
      lightB: lightB,
      autoLampTimeoutSec: autoLampTimeoutSec,
      chessHintLimit: chessHintLimit,
      matrixOccupied: matrixOccupied,
      powerLimit: powerLimit,
      powerScale: powerScale,
      powerBrownoutStreak: powerBrownoutStreak,
      powerBrownoutTotal: powerBrownoutTotal,
      fen: nextFen,
      boardState: nextBoard,
      boardStateExplicit: explicit,
      setupDiff: nextDiff,
      guide: nextGuide,
    );
  }
}

String? optionalStatusPiece(Object? raw) {
  if (raw is! String) return null;
  final t = raw.trim();
  if (t.isEmpty) return null;
  return t;
}

/// Bool from firmware JSON. Accepts bool, 0/1, and `"true"` / `"false"`.
bool? optionalStatusBool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) {
    if (raw == 1) return true;
    if (raw == 0) return false;
    return null;
  }
  if (raw is String) {
    switch (raw.trim().toLowerCase()) {
      case 'true':
      case '1':
        return true;
      case 'false':
      case '0':
        return false;
    }
  }
  return null;
}

/// `paused_by_error_recovery` on an `error_state` object, a timer object,
/// or a status frame that nests either of them. Missing or junk → null.
bool? readPausedByErrorRecovery(Map<String, dynamic> json) {
  final direct = optionalStatusBool(json['paused_by_error_recovery']);
  if (direct != null) return direct;
  final error = json['error_state'];
  if (error is Map) {
    final nested = optionalStatusBool(
      Map<String, dynamic>.from(error)['paused_by_error_recovery'],
    );
    if (nested != null) return nested;
  }
  final timer = json['timer'];
  if (timer is Map) {
    return optionalStatusBool(
      Map<String, dynamic>.from(timer)['paused_by_error_recovery'],
    );
  }
  return null;
}

String? optionalStatusFen(Object? raw) {
  if (raw is! String) return null;
  final t = raw.trim();
  if (t.isEmpty || t.length > 120) return null;
  if (t.contains('"') || t.contains('\n') || t.contains('{')) return null;
  return t;
}

String? optionalStatusSquare(Object? raw) {
  if (raw is! String) return null;
  final t = raw.trim().toLowerCase();
  if (t.length != 2) return null;
  final file = t.codeUnitAt(0);
  final rank = t.codeUnitAt(1);
  if (file < 97 || file > 104 || rank < 49 || rank > 56) return null;
  return t;
}

List<String> statusSquares(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  for (final item in raw) {
    final sq = optionalStatusSquare(item);
    if (sq != null) out.add(sq);
  }
  return out;
}

bool _openingSetup(Object? raw) {
  if (raw is! Map) return false;
  return raw['setup_phase'] == true || raw['setup_active'] == true;
}

bool _openingActive(Object? raw) {
  if (raw is! Map) return false;
  return raw['active'] == true;
}

/// Maps pre-`board_state` firmware onto the eight wire values.
String legacyBoardStateWire({
  required String gameState,
  required bool errorActive,
  bool boardSetupTutorial = false,
  bool puzzleSetup = false,
  bool openingSetup = false,
  bool openingActive = false,
}) {
  if (errorActive) return 'error_recovery';
  switch (gameState.trim().toLowerCase()) {
    case 'finished':
      return 'finished';
    case 'promotion':
    case 'promotion_pending':
      return 'promotion_pending';
    case 'error':
    case 'error_recovery':
      return 'error_recovery';
    case 'paused':
      return 'paused';
    case 'tutorial':
      return 'tutorial';
    case 'setup':
    case 'setup_required':
    case 'waiting_for_board_setup':
      return 'setup_required';
    case 'active':
    case 'playing':
      return 'playing';
    case 'idle':
    case '':
      if (boardSetupTutorial || openingActive) return 'tutorial';
      if (puzzleSetup || openingSetup) return 'setup_required';
      return 'idle';
    default:
      final parsed = BoardRuntimeState.parse(gameState);
      return parsed == BoardRuntimeState.unknown
          ? gameState.trim()
          : gameState.trim().toLowerCase();
  }
}
