/// Eight firmware `board_state` values. Anything else maps to [idle].
enum BoardState {
  idle,
  setupRequired,
  playing,
  tutorial,
  errorRecovery,
  promotionPending,
  paused,
  finished,
}

/// Which side sits at the bottom of a 2D board. [BoardUiState.flipped] is the
/// same fact for widgets that only need a boolean.
enum BoardOrientation { white, black }

/// Last played move, algebraic squares (`e2`, `e4`).
class BoardLastMove {
  const BoardLastMove({required this.from, required this.to});

  final String from;
  final String to;
}

/// LED / lesson guide copied from firmware `guide`.
class GuideOverlay {
  const GuideOverlay({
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
}

/// Best-effort `error_state`. [piece] is null when the board omits it.
class ErrorOverlay {
  const ErrorOverlay({
    this.active = false,
    this.invalidPos,
    this.originalPos,
    this.piece,
    this.errorCount = 0,
  });

  final bool active;
  final String? invalidPos;
  final String? originalPos;
  final String? piece;
  final int errorCount;
}

/// Occupancy delta versus the expected FEN. Hall sensors do not know piece type.
class SetupDiff {
  const SetupDiff({
    this.missing = const [],
    this.extra = const [],
  });

  final List<String> missing;
  final List<String> extra;
}

/// Immutable picture of the board. A future 2.5D/3D view can read this and the
/// same callbacks without touching game logic.
class BoardUiState {
  const BoardUiState({
    this.fen = '',
    this.boardState = BoardState.idle,
    this.liftedSquare,
    this.lastMove,
    this.guideOverlay,
    this.errorOverlay = const ErrorOverlay(),
    this.setupDiff = const SetupDiff(),
    this.flipped = false,
    this.orientation = BoardOrientation.white,
    this.evaluation,
    this.whiteTimeMs = 0,
    this.blackTimeMs = 0,
    this.capturedWhite = const [],
    this.capturedBlack = const [],
    this.promotionSquare,
  });

  /// Authoritative FEN (`position_to_fen`), or a placement built from `board`.
  final String fen;
  final BoardState boardState;

  /// Algebraic square of `piece_lifted`, when a piece is actually lifted.
  final String? liftedSquare;
  final BoardLastMove? lastMove;
  final GuideOverlay? guideOverlay;
  final ErrorOverlay errorOverlay;
  final SetupDiff setupDiff;

  /// True when black sits at the bottom.
  final bool flipped;
  final BoardOrientation orientation;

  /// Engine evaluation in pawns. Null until a coach/engine fills it in.
  final double? evaluation;
  final int whiteTimeMs;
  final int blackTimeMs;

  /// Pieces taken by white, then by black (snapshot `white_captured` / `black_captured`).
  final List<String> capturedWhite;
  final List<String> capturedBlack;

  /// Square waiting for a promotion choice. Set only in [BoardState.promotionPending].
  final String? promotionSquare;
}
