import '../../core/models/board_timer_state.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/models/game_status_models.dart';
import '../../core/utils/board_algebraic.dart';
import '../../core/utils/fen_board_parser.dart';
import '../../core/utils/fen_from_board.dart';
import 'board_ui_state.dart';

/// Pure mapping from a board snapshot onto [BoardUiState].
abstract final class BoardUiMapper {
  /// Froms snapshot.
  ///
  /// Takes [snapshot], [false], [evaluation]. Returns `BoardUiState`.
  static BoardUiState fromSnapshot(
    GameSnapshot snapshot, {
    bool flipped = false,
    double? evaluation,
  }) {
    return fromStatus(
      snapshot.status,
      board: snapshot.board,
      history: snapshot.history,
      captured: snapshot.captured,
      clock: snapshot.clock,
      flipped: flipped,
      evaluation: evaluation,
    );
  }

  /// [board] is the normalized matrix (row 0 = rank 8). Used only when
  /// [GameStatus.fen] is missing.
  static BoardUiState fromStatus(
    GameStatus status, {
    List<List<String>>? board,
    GameMoveHistory? history,
    CapturedPieces? captured,
    BoardTimerState? clock,
    bool flipped = false,
    double? evaluation,
  }) {
    final fen = _fen(status, board);
    final lastMove = _lastMove(history);
    return BoardUiState(
      fen: fen,
      boardState: _boardState(status.boardRuntime),
      liftedSquare: _liftedSquare(status.pieceLifted),
      lastMove: lastMove,
      guideOverlay: _guide(status.guide),
      errorOverlay: _error(status.errorState),
      setupDiff: _setup(status.setupDiff),
      flipped: flipped,
      orientation: flipped ? BoardOrientation.black : BoardOrientation.white,
      evaluation: evaluation,
      whiteTimeMs: clock?.whiteTimeMs ?? (status.whiteTime ?? 0) * 1000,
      blackTimeMs: clock?.blackTimeMs ?? (status.blackTime ?? 0) * 1000,
      capturedWhite: List<String>.unmodifiable(
        captured?.whiteCaptured ?? const [],
      ),
      capturedBlack: List<String>.unmodifiable(
        captured?.blackCaptured ?? const [],
      ),
      promotionSquare: _promotionSquare(status.boardRuntime, lastMove, fen),
    );
  }

  static String _fen(GameStatus status, List<List<String>>? board) {
    final real = status.fen?.trim();
    if (real != null && real.isNotEmpty) return real;
    if (board == null ||
        board.length != 8 ||
        board.any((row) => row.length != 8)) {
      return '';
    }
    return fenFromSnapshot(
      GameSnapshot(
        board: board,
        timestamp: 0,
        status: status,
        history: const GameMoveHistory(moves: []),
        captured: const CapturedPieces(whiteCaptured: [], blackCaptured: []),
      ),
    );
  }

  static BoardState _boardState(BoardRuntimeState runtime) {
    switch (runtime) {
      case BoardRuntimeState.idle:
      case BoardRuntimeState.unknown:
        return BoardState.idle;
      case BoardRuntimeState.setupRequired:
        return BoardState.setupRequired;
      case BoardRuntimeState.playing:
        return BoardState.playing;
      case BoardRuntimeState.tutorial:
        return BoardState.tutorial;
      case BoardRuntimeState.errorRecovery:
        return BoardState.errorRecovery;
      case BoardRuntimeState.promotionPending:
        return BoardState.promotionPending;
      case BoardRuntimeState.paused:
        return BoardState.paused;
      case BoardRuntimeState.finished:
        return BoardState.finished;
    }
  }

  /// Prefer `notation`. Row 0 is rank 8 after the firmware row mirror.
  static String? _liftedSquare(PieceLifted? piece) {
    if (piece == null || !piece.lifted) return null;
    final noted = optionalStatusSquare(piece.notation);
    if (noted != null) return noted;
    if (piece.row < 0 || piece.row > 7 || piece.col < 0 || piece.col > 7) {
      return null;
    }
    return '${kFiles[piece.col]}${8 - piece.row}';
  }

  static BoardLastMove? _lastMove(GameMoveHistory? history) {
    final moves = history?.moves;
    if (moves == null || moves.isEmpty) return null;
    for (var i = moves.length - 1; i >= 0; i--) {
      final from = optionalStatusSquare(moves[i].from);
      final to = optionalStatusSquare(moves[i].to);
      if (from != null && to != null) {
        return BoardLastMove(from: from, to: to);
      }
    }
    return null;
  }

  static GuideOverlay? _guide(BoardGuideJson? guide) {
    if (guide == null) return null;
    return GuideOverlay(
      kind: guide.kind,
      from: optionalStatusSquare(guide.from),
      to: optionalStatusSquare(guide.to),
      zone: _squares(guide.zone),
      messageKey: guide.messageKey,
    );
  }

  static ErrorOverlay _error(ErrorStateJson? error) {
    if (error == null) return const ErrorOverlay();
    return ErrorOverlay(
      active: error.active,
      invalidPos: optionalStatusSquare(error.invalidPos),
      originalPos: optionalStatusSquare(error.originalPos),
      piece: error.piece,
      errorCount: error.errorCount ?? 0,
    );
  }

  static SetupDiff _setup(SetupDiffJson? diff) {
    if (diff == null) return const SetupDiff();
    return SetupDiff(
      missing: _squares(diff.missing),
      extra: _squares(diff.extra),
    );
  }

  static List<String> _squares(List<String> raw) {
    return List<String>.unmodifiable([
      for (final square in raw)
        if (optionalStatusSquare(square) case final parsed?) parsed,
    ]);
  }

  static String? _promotionSquare(
    BoardRuntimeState runtime,
    BoardLastMove? lastMove,
    String fen,
  ) {
    if (runtime != BoardRuntimeState.promotionPending) return null;
    final to = lastMove?.to;
    if (to != null && (to.endsWith('8') || to.endsWith('1'))) return to;
    final matrix = boardFromPlacementFen(fen);
    for (var col = 0; col < 8; col++) {
      if (matrix[0][col] == 'P') return '${kFiles[col]}8';
      if (matrix[7][col] == 'p') return '${kFiles[col]}1';
    }
    return to;
  }
}
