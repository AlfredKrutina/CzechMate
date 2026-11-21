/// Eight firmware `board_state` values. Anything else maps to [idle].
enum BoardState {
  /// The idle value.
  ///
  /// One case of `BoardState`.
  idle,
  /// The setup required value.
  ///
  /// One case of `BoardState`.
  setupRequired,
  /// The playing value.
  ///
  /// One case of `BoardState`.
  playing,
  /// The tutorial value.
  ///
  /// One case of `BoardState`.
  tutorial,
  /// The error recovery value.
  ///
  /// One case of `BoardState`.
  errorRecovery,
  /// The promotion pending value.
  ///
  /// One case of `BoardState`.
  promotionPending,
  /// The paused value.
  ///
  /// One case of `BoardState`.
  paused,
  /// The finished value.
  ///
  /// One case of `BoardState`.
  finished,
}

/// Which side sits at the bottom of a 2D board. [BoardUiState.flipped] is the
/// same fact for widgets that only need a boolean.
enum BoardOrientation { white, black }

/// Last played move, algebraic squares (`e2`, `e4`).
class BoardLastMove {
  /// Creates a `BoardLastMove`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [from], [to].
  const BoardLastMove({required this.from, required this.to});

  /// The from.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String from;
  /// The to.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String to;
}

/// LED / lesson guide copied from firmware `guide`.
class GuideOverlay {
  /// Creates a `GuideOverlay`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [kind], [from],
  /// [to], [zone], [messageKey].
  const GuideOverlay({
    required this.kind,
    this.from,
    this.to,
    this.zone = const [],
    this.messageKey,
  });

  /// The kind.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String kind;
  /// The from.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? from;
  /// The to.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? to;
  /// The zone.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> zone;
  /// The message key.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? messageKey;
}

/// Best-effort `error_state`. [piece] is null when the board omits it.
class ErrorOverlay {
  /// Creates a `ErrorOverlay`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [false],
  /// [invalidPos], [originalPos], [piece], [errorCount].
  const ErrorOverlay({
    this.active = false,
    this.invalidPos,
    this.originalPos,
    this.piece,
    this.errorCount = 0,
  });

  /// The active.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool active;
  /// The invalid pos.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? invalidPos;
  /// The original pos.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? originalPos;
  /// The piece.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? piece;
  /// The error count.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int errorCount;
}

/// Occupancy delta versus the expected FEN. Hall sensors do not know piece type.
class SetupDiff {
  /// Creates a `SetupDiff`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [missing],
  /// [extra].
  const SetupDiff({
    this.missing = const [],
    this.extra = const [],
  });

  /// The missing.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> missing;
  /// The extra.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> extra;
}

/// Immutable picture of the board. A future 2.5D/3D view can read this and the
/// same callbacks without touching game logic.
class BoardUiState {
  /// Creates a `BoardUiState`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [fen],
  /// [boardState], [liftedSquare], [lastMove], [guideOverlay], [errorOverlay], and
  /// 9 more arguments.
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
  /// The board state.
  ///
  /// Final field. The value is fixed after initialization. Type `BoardState`.
  final BoardState boardState;

  /// Algebraic square of `piece_lifted`, when a piece is actually lifted.
  final String? liftedSquare;
  /// The last move.
  ///
  /// Final field. The value is fixed after initialization. Type `BoardLastMove?`.
  final BoardLastMove? lastMove;
  /// The guide overlay.
  ///
  /// Final field. The value is fixed after initialization. Type `GuideOverlay?`.
  final GuideOverlay? guideOverlay;
  /// The error overlay.
  ///
  /// Final field. The value is fixed after initialization. Type `ErrorOverlay`.
  final ErrorOverlay errorOverlay;
  /// The setup diff.
  ///
  /// Final field. The value is fixed after initialization. Type `SetupDiff`.
  final SetupDiff setupDiff;

  /// True when black sits at the bottom.
  final bool flipped;
  /// The orientation.
  ///
  /// Final field. The value is fixed after initialization. Type `BoardOrientation`.
  final BoardOrientation orientation;

  /// Engine evaluation in pawns. Null until a coach/engine fills it in.
  final double? evaluation;
  /// The white time in milliseconds.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int whiteTimeMs;
  /// The black time in milliseconds.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int blackTimeMs;

  /// Pieces taken by white, then by black (snapshot `white_captured` / `black_captured`).
  final List<String> capturedWhite;
  /// The captured black.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> capturedBlack;

  /// Square waiting for a promotion choice. Set only in [BoardState.promotionPending].
  final String? promotionSquare;
}
