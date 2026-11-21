import '../../../core/models/puzzle_challenge_state.dart';

/// Phase 3.3 / 3.6+ — Full GameUiState with transient messages, invalid-move flash,
/// layout mode, sandbox undo stack.
class GameUiState {
  /// Creates a `GameUiState`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [false],
  /// [showCoordinates], [sandboxMode], [remoteMovesEnabled], [selectedSquare],
  /// [sandboxFenOverride], and 24 more arguments.
  const GameUiState({
    this.boardFlipped = false,
    this.showCoordinates = true,
    this.sandboxMode = false,
    this.remoteMovesEnabled = false,
    this.selectedSquare,
    this.sandboxFenOverride,
    this.sandboxMessage,
    this.pendingPromotionFrom,
    this.pendingPromotionTo,
    this.historyReviewMoveIndex,
    this.boardStyleRaw = 'wooden',
    this.boardZoomStorage = 1.0,
    this.moveAnimationsEnabled = true,
    // Phase 3.3 — transient board message (auto-dismiss 4s)
    this.transientBoardMessage,
    // Remote invalid destination: red pulsing on the destination field (application / API error).
    this.invalidDestinationPulseSquare,
    this.invalidDestinationPulseLit = false,
    // Hint overlay on board
    this.hintFrom,
    this.hintTo,
    // Phase 4F — game layout mode
    this.layoutMode = 'standard',
    // Phase 3 — sandbox undo stack
    this.sandboxUndoStack = const [],
    this.sandboxUndoCount = 0,
    // Phase 4F — move evaluation & hint depth (app-side, merged into NVS on POST)
    this.moveEvaluationEnabled = false,
    this.hintDepth = 10,
    // Phase 4F — control panel expanded state
    this.isControlPanelExpanded = true,
    // Phase 5 — learning mode
    this.learningMode = false,
    this.puzzleChallenge,
    this.puzzleBoardTint = 0,
    this.puzzleBoardTintGreen = false,
    this.puzzleSnackText,
    this.puzzleCelebrationEloDelta,
  });

  /// The board flipped.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool boardFlipped;
  /// The show coordinates.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool showCoordinates;
  /// The sandbox mode.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool sandboxMode;
  /// The remote moves enabled.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool remoteMovesEnabled;
  /// The selected square.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? selectedSquare;
  /// The sandbox FEN override.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? sandboxFenOverride;
  /// The sandbox message.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? sandboxMessage;
  /// The pending promotion from.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? pendingPromotionFrom;
  /// The pending promotion to.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? pendingPromotionTo;
  /// The history review move index.
  ///
  /// Final field. The value is fixed after initialization. Type `int?`.
  final int? historyReviewMoveIndex;
  /// The board style raw.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String boardStyleRaw;
  /// The board zoom storage.
  ///
  /// Final field. The value is fixed after initialization. Type `double`.
  final double boardZoomStorage;
  /// The move animations enabled.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool moveAnimationsEnabled;
  /// The transient board message.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? transientBoardMessage;
  /// The invalid destination pulse square.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? invalidDestinationPulseSquare;
  /// The invalid destination pulse lit.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool invalidDestinationPulseLit;
  /// The hint from.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? hintFrom;
  /// The hint to.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? hintTo;
  /// The layout mode.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String layoutMode;
  /// The sandbox undo stack.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> sandboxUndoStack; // list of FEN snapshots for undo
  /// The sandbox undo count.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int sandboxUndoCount;
  /// The move evaluation enabled.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool moveEvaluationEnabled;
  /// The hint depth.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int hintDepth;
  /// The is control panel expanded.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool isControlPanelExpanded;
  /// The learning mode.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool learningMode;
  /// The puzzle challenge.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `PuzzleChallengeState?`.
  final PuzzleChallengeState? puzzleChallenge;

  /// 0 = no overlap; 0–1 color pulse strength (puzzle feedback).
  final double puzzleBoardTint;
  /// The puzzle board tint green.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool puzzleBoardTintGreen;

  /// One time message for SnackBar (puzzle success/failure), clears when displayed.
  final String? puzzleSnackText;

  /// After solving the puzzle: positive number = delta Elo; The UI displays the celebration and then calls [clearPuzzleCelebration].
  final int? puzzleCelebrationEloDelta;

  /// Returns a copy with the given fields replaced.
  ///
  /// Takes [boardFlipped], [showCoordinates], [sandboxMode], [remoteMovesEnabled],
  /// [selectedSquare], [sandboxFenOverride], and 36 more arguments. Returns
  /// `GameUiState`.
  GameUiState copyWith({
    bool? boardFlipped,
    bool? showCoordinates,
    bool? sandboxMode,
    bool? remoteMovesEnabled,
    String? selectedSquare,
    String? sandboxFenOverride,
    String? sandboxMessage,
    String? pendingPromotionFrom,
    String? pendingPromotionTo,
    int? historyReviewMoveIndex,
    String? boardStyleRaw,
    double? boardZoomStorage,
    bool? moveAnimationsEnabled,
    String? transientBoardMessage,
    String? invalidDestinationPulseSquare,
    bool? invalidDestinationPulseLit,
    String? hintFrom,
    String? hintTo,
    String? layoutMode,
    List<String>? sandboxUndoStack,
    int? sandboxUndoCount,
    bool? moveEvaluationEnabled,
    int? hintDepth,
    bool? isControlPanelExpanded,
    bool? learningMode,
    PuzzleChallengeState? puzzleChallenge,
    bool clearPuzzleChallenge = false,
    double? puzzleBoardTint,
    bool? puzzleBoardTintGreen,
    bool clearPuzzleTint = false,
    String? puzzleSnackText,
    bool clearPuzzleSnack = false,
    int? puzzleCelebrationEloDelta,
    bool clearPuzzleCelebration = false,
    bool clearSelection = false,
    bool clearSandboxFen = false,
    bool clearPromotion = false,
    bool clearMessage = false,
    bool clearHistoryIndex = false,
    bool clearTransient = false,
    bool clearInvalidDestinationPulse = false,
    bool clearHint = false,
  }) {
    return GameUiState(
      boardFlipped: boardFlipped ?? this.boardFlipped,
      showCoordinates: showCoordinates ?? this.showCoordinates,
      sandboxMode: sandboxMode ?? this.sandboxMode,
      remoteMovesEnabled: remoteMovesEnabled ?? this.remoteMovesEnabled,
      selectedSquare:
          clearSelection ? null : (selectedSquare ?? this.selectedSquare),
      sandboxFenOverride: clearSandboxFen
          ? null
          : (sandboxFenOverride ?? this.sandboxFenOverride),
      sandboxMessage:
          clearMessage ? null : (sandboxMessage ?? this.sandboxMessage),
      pendingPromotionFrom: clearPromotion
          ? null
          : (pendingPromotionFrom ?? this.pendingPromotionFrom),
      pendingPromotionTo: clearPromotion
          ? null
          : (pendingPromotionTo ?? this.pendingPromotionTo),
      historyReviewMoveIndex: clearHistoryIndex
          ? null
          : (historyReviewMoveIndex ?? this.historyReviewMoveIndex),
      boardStyleRaw: boardStyleRaw ?? this.boardStyleRaw,
      boardZoomStorage: boardZoomStorage ?? this.boardZoomStorage,
      moveAnimationsEnabled:
          moveAnimationsEnabled ?? this.moveAnimationsEnabled,
      transientBoardMessage: clearTransient
          ? null
          : (transientBoardMessage ?? this.transientBoardMessage),
      invalidDestinationPulseSquare: clearInvalidDestinationPulse
          ? null
          : (invalidDestinationPulseSquare ??
              this.invalidDestinationPulseSquare),
      invalidDestinationPulseLit: clearInvalidDestinationPulse
          ? false
          : (invalidDestinationPulseLit ?? this.invalidDestinationPulseLit),
      hintFrom: clearHint ? null : (hintFrom ?? this.hintFrom),
      hintTo: clearHint ? null : (hintTo ?? this.hintTo),
      layoutMode: layoutMode ?? this.layoutMode,
      sandboxUndoStack: sandboxUndoStack ?? this.sandboxUndoStack,
      sandboxUndoCount: sandboxUndoCount ?? this.sandboxUndoCount,
      moveEvaluationEnabled:
          moveEvaluationEnabled ?? this.moveEvaluationEnabled,
      hintDepth: hintDepth ?? this.hintDepth,
      isControlPanelExpanded:
          isControlPanelExpanded ?? this.isControlPanelExpanded,
      learningMode: learningMode ?? this.learningMode,
      puzzleChallenge: clearPuzzleChallenge
          ? null
          : (puzzleChallenge ?? this.puzzleChallenge),
      puzzleBoardTint:
          clearPuzzleTint ? 0 : (puzzleBoardTint ?? this.puzzleBoardTint),
      puzzleBoardTintGreen: puzzleBoardTintGreen ?? this.puzzleBoardTintGreen,
      puzzleSnackText:
          clearPuzzleSnack ? null : (puzzleSnackText ?? this.puzzleSnackText),
      puzzleCelebrationEloDelta: clearPuzzleCelebration
          ? null
          : (puzzleCelebrationEloDelta ?? this.puzzleCelebrationEloDelta),
    );
  }
}
