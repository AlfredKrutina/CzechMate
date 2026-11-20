import 'dart:async';
import 'dart:math' as math;

import 'package:chess/chess.dart' as ch;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/board_styles.dart';
import '../../../core/localization/locale_bridge.dart';
import '../../../core/models/game_snapshot.dart';
import '../../../core/constants/app_environment.dart';
import '../../../core/models/game_status_models.dart';
import '../../../core/models/puzzle_challenge_state.dart';
import '../../../core/utils/puzzle_uci.dart';
import '../../../core/services/board_api_exception.dart';
import '../../../core/services/mock_board_simulator.dart';
import '../../../core/utils/fen_board_parser.dart';
import '../../../core/utils/fen_from_board.dart';
import '../../connection/board_session_notifier.dart';
import '../../connection/board_session_state.dart';
import 'game_ui_state.dart';

import '../../../app_providers.dart';
import '../../../core/utils/user_facing_error_message.dart';
import '../../../l10n/app_localizations.dart';

final gameUiNotifierProvider =
    StateNotifierProvider<GameUiNotifier, GameUiState>((ref) {
  final prefs = ref.read(prefsRepositoryProvider);
  // Coordinates are always on, the board is never zoomed and there is a single layout.
  return GameUiNotifier(
    ref,
    prefs.boardFlipped,
    true,
    prefs.remoteMovesEnabled,
    offeredBoardStyle(prefs.boardStyleRaw),
    1.0,
    prefs.moveAnimationsEnabled,
    layoutMode: 'standard',
    hintDepth: prefs.hintDepth,
    moveEvaluationEnabled: prefs.moveEvaluationEnabled,
    learningMode: prefs.learningModeEnabled,
  );
});

class GameUiNotifier extends StateNotifier<GameUiState> {
  GameUiNotifier(
    this._ref,
    bool flipped,
    bool coords,
    bool remote,
    String style,
    double zoom,
    bool anims, {
    String layoutMode = 'standard',
    int hintDepth = 10,
    bool moveEvaluationEnabled = false,
    bool learningMode = false,
  }) : super(GameUiState(
          boardFlipped: flipped,
          showCoordinates: coords,
          remoteMovesEnabled: remote,
          boardStyleRaw: style,
          boardZoomStorage: zoom,
          moveAnimationsEnabled: anims,
          layoutMode: layoutMode,
          hintDepth: hintDepth,
          moveEvaluationEnabled: moveEvaluationEnabled,
          learningMode: learningMode,
        )) {
    _ref.listen<BoardSessionState>(boardSessionNotifierProvider, (prev, next) {
      _ingestBoardPuzzle(next.snapshot?.status.puzzle);
    });
  }

  final Ref _ref;

  AppLocalizations get _l10n =>
      appStringsForPrefs(_ref.read(prefsRepositoryProvider));

  Timer? _transientTimer;
  Timer? _invalidDestinationPulseTimer;
  Timer? _hintTimer;
  Timer? _puzzleTintTimer;
  ch.Chess? _sandboxChess;
  String? _remoteFrom;

  /// Blocks sandbox moves while puzzle success/failure animation and reset run (allows clean retries).
  bool _puzzleFeedbackBusy = false;
  bool _boardPuzzleArmed = false;
  int? _boardPuzzleSession;
  String? _boardPuzzleEvent;
  bool _boardEloRecorded = false;

  @override
  void dispose() {
    _transientTimer?.cancel();
    _invalidDestinationPulseTimer?.cancel();
    _hintTimer?.cancel();
    _puzzleTintTimer?.cancel();
    super.dispose();
  }

  void _moveFeedback({
    bool invalid = false,
    bool successMove = false,
    bool selectionTap = false,
  }) {
    final p = _ref.read(prefsRepositoryProvider);
    if (!p.hapticsEnabled && !p.soundEffectsEnabled) return;
    if (p.hapticsEnabled) {
      if (invalid) {
        HapticFeedback.heavyImpact();
      } else if (successMove) {
        HapticFeedback.lightImpact();
      } else if (selectionTap) {
        HapticFeedback.selectionClick();
      }
    }
    if (p.soundEffectsEnabled) {
      if (invalid) {
        SystemSound.play(SystemSoundType.alert);
      } else if (successMove || selectionTap) {
        SystemSound.play(SystemSoundType.click);
      }
    }
  }

  void toggleControlPanelExpanded() {
    state =
        state.copyWith(isControlPanelExpanded: !state.isControlPanelExpanded);
  }

  void setControlPanelExpanded(bool expanded) {
    if (state.isControlPanelExpanded == expanded) return;
    state = state.copyWith(isControlPanelExpanded: expanded);
  }

  Future<void> setLearningMode(bool v) async {
    await _ref.read(prefsRepositoryProvider).setLearningModeEnabled(v);
    state = state.copyWith(learningMode: v);
  }

  Future<void> setMoveEvaluationEnabled(bool v) async {
    await _ref.read(prefsRepositoryProvider).setMoveEvaluationEnabled(v);
    state = state.copyWith(moveEvaluationEnabled: v);
  }

  Future<void> setHintDepthApp(int d) async {
    final v = d.clamp(1, 18);
    await _ref.read(prefsRepositoryProvider).setHintDepth(v);
    state = state.copyWith(hintDepth: v);
  }

  void showTransientBoardMessage(String message) {
    _transientTimer?.cancel();
    state = state.copyWith(transientBoardMessage: message);
    _transientTimer = Timer(const Duration(seconds: 4), () {
      state = state.copyWith(clearTransient: true);
    });
  }

  void _startInvalidDestinationPulse(String square) {
    _invalidDestinationPulseTimer?.cancel();
    var ticks = 0;
    state = state.copyWith(
      invalidDestinationPulseSquare: square.trim().toLowerCase(),
      invalidDestinationPulseLit: true,
    );
    // Short feedback (~0.8 s) — previously 10×300 ms seemed unnecessarily long.
    _invalidDestinationPulseTimer =
        Timer.periodic(const Duration(milliseconds: 200), (t) {
      ticks++;
      final on = ticks.isOdd;
      state = state.copyWith(invalidDestinationPulseLit: on);
      if (ticks >= 4) {
        t.cancel();
        state = state.copyWith(clearInvalidDestinationPulse: true);
      }
    });
  }

  String _messageForRemoteReject(RemoteMoveReject r) {
    switch (r) {
      case RemoteMoveReject.finished:
        return _l10n.gameRemoteGameFinished;
      case RemoteMoveReject.badFen:
        return _l10n.gameRemotePositionError;
      case RemoteMoveReject.wrongTurn:
        return _l10n.gameRemoteWrongTurnSnack;
      case RemoteMoveReject.illegal:
        return _l10n.gameSandboxIllegalMove;
    }
  }

  void showHintOverlay(String from, String to) {
    _hintTimer?.cancel();
    state = state.copyWith(
      hintFrom: from.toLowerCase(),
      hintTo: to.toLowerCase(),
      clearSelection: true,
    );
    _hintTimer = Timer(const Duration(seconds: 4), () {
      state = state.copyWith(clearHint: true);
    });
  }

  void sandboxUndo() {
    if (_puzzleFeedbackBusy) return;
    final chess = _sandboxChess;
    if (chess == null || state.sandboxUndoStack.isEmpty) return;
    final stack = List<String>.from(state.sandboxUndoStack);
    final prev = stack.removeLast();
    if (!chess.load(prev)) return;
    final puzzle = state.puzzleChallenge;
    final PuzzleChallengeState? nextChallenge = puzzle == null
        ? null
        : (puzzle.playedUci.isEmpty
            ? puzzle
            : puzzle.copyWith(
                playedUci:
                    puzzle.playedUci.sublist(0, puzzle.playedUci.length - 1),
              ));
    state = state.copyWith(
      sandboxFenOverride: chess.generate_fen(),
      sandboxUndoStack: stack,
      sandboxUndoCount: stack.length,
      clearSelection: true,
      clearMessage: true,
      puzzleChallenge: nextChallenge,
    );
  }

  Future<void> exitSandboxAndRefresh() async {
    exitSandbox();
    await _ref.read(boardSessionNotifierProvider.notifier).refreshNow();
  }

  void toggleFlip() {
    final next = !state.boardFlipped;
    state = state.copyWith(boardFlipped: next);
    _ref.read(prefsRepositoryProvider).setBoardFlipped(next);
  }

  /// Alias matching iOS parity naming used in SettingsScreen.
  void toggleFlipped() => toggleFlip();

  void toggleCoordinates() {
    final next = !state.showCoordinates;
    state = state.copyWith(showCoordinates: next);
    _ref.read(prefsRepositoryProvider).setShowCoordinates(next);
  }

  void toggleRemoteMoves() {
    final next = !state.remoteMovesEnabled;
    state = state.copyWith(remoteMovesEnabled: next);
    _ref.read(prefsRepositoryProvider).setRemoteMovesEnabled(next);
  }

  void toggleMoveAnimations() {
    final next = !state.moveAnimationsEnabled;
    state = state.copyWith(moveAnimationsEnabled: next);
    _ref.read(prefsRepositoryProvider).setMoveAnimationsEnabled(next);
  }

  void setBoardStyle(String style) {
    state = state.copyWith(boardStyleRaw: style);
    _ref.read(prefsRepositoryProvider).setBoardStyleRaw(style);
  }

  void setBoardZoom(double zoom) {
    final z = zoom.clamp(0.7, 1.5);
    state = state.copyWith(boardZoomStorage: z);
    _ref.read(prefsRepositoryProvider).setBoardZoomStorage(z);
  }

  void setLayoutMode(String mode) {
    final m = mode == 'wide' ? 'standard' : mode;
    state = state.copyWith(layoutMode: m);
    _ref.read(prefsRepositoryProvider).setLayoutMode(m);
  }

  /// iOS Parity "Restore Default Board View".
  Future<void> resetBoardDisplayDefaults() async {
    final p = _ref.read(prefsRepositoryProvider);
    await p.setBoardStyleRaw('wooden');
    await p.setLayoutMode('standard');
    await p.setBoardZoomStorage(1.0);
    await p.setBoardFlipped(false);
    await p.setShowCoordinates(true);
    await p.setMoveAnimationsEnabled(true);
    state = state.copyWith(
      boardStyleRaw: 'wooden',
      layoutMode: 'standard',
      boardZoomStorage: 1.0,
      boardFlipped: false,
      showCoordinates: true,
      moveAnimationsEnabled: true,
    );
  }

  void enterSandbox(GameSnapshot? snap) {
    // Conflict with double selection (remote) / history preview — otherwise the sandbox shows the wrong position.
    _remoteFrom = null;
    state = state.copyWith(
      sandboxMode: true,
      clearPuzzleChallenge: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
      clearMessage: true,
      clearHistoryIndex: true,
      clearPromotion: true,
      clearSelection: true,
    );
    if (snap != null) {
      _loadSandbox(snap);
      return;
    }
    final chess = ch.Chess();
    _sandboxChess = chess;
    state = state.copyWith(
      sandboxFenOverride: chess.generate_fen(),
      clearSelection: true,
      sandboxUndoStack: const [],
      sandboxUndoCount: 0,
    );
  }

  /// Parity `loadPuzzlePosition(fromFEN:)` — sandboxed puzzle preview from any FEN.
  void enterSandboxFromCustomFen(String fenRaw) {
    final fen = fenRaw.trim();
    if (fen.isEmpty) return;
    _remoteFrom = null;
    state = state.copyWith(
      sandboxMode: true,
      clearPuzzleChallenge: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
      clearMessage: true,
      clearHistoryIndex: true,
      clearPromotion: true,
      clearSelection: true,
    );
    final chess = ch.Chess();
    if (!chess.load(fen)) {
      state = state.copyWith(sandboxMessage: _l10n.gameSandboxCouldNotLoadFen);
      return;
    }
    _sandboxChess = chess;
    state = state.copyWith(
      sandboxFenOverride: chess.generate_fen(),
      clearMessage: true,
      clearSelection: true,
      sandboxUndoStack: const [],
      sandboxUndoCount: 0,
    );
  }

  void exitSandbox() {
    _puzzleTintTimer?.cancel();
    _sandboxChess = null;
    _remoteFrom = null;
    state = state.copyWith(
      sandboxMode: false,
      clearPuzzleChallenge: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
      clearSelection: true,
      clearSandboxFen: true,
      clearPromotion: true,
      clearMessage: true,
      clearHint: true,
      clearHistoryIndex: true,
      sandboxUndoStack: const [],
      sandboxUndoCount: 0,
    );
  }

  /// From the puzzle / sandbox back to the live game according to the snapshot (e.g. after "Try on the screen").
  Future<void> returnToLiveGame() async {
    final cancelBoard = _boardPuzzleArmed;
    _boardPuzzleArmed = false;
    exitSandbox();
    if (cancelBoard) {
      try {
        await _ref.read(boardSessionNotifierProvider.notifier).cancelPuzzle();
      } catch (_) {}
    }
    await _ref.read(boardSessionNotifierProvider.notifier).refreshNow();
  }

  /// Puzzle without evaluation — just closes the check, the position remains.
  void exitPuzzleChallenge() {
    _puzzleTintTimer?.cancel();
    if (_boardPuzzleArmed) {
      _boardPuzzleArmed = false;
      unawaited(
        _ref.read(boardSessionNotifierProvider.notifier).cancelPuzzle(),
      );
    }
    state = state.copyWith(
      clearPuzzleChallenge: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
    );
  }

  void clearPuzzleSnack() {
    if (state.puzzleSnackText == null) return;
    state = state.copyWith(clearPuzzleSnack: true);
  }

  void clearPuzzleCelebration() {
    if (state.puzzleCelebrationEloDelta == null) return;
    state = state.copyWith(clearPuzzleCelebration: true);
  }

  /// Loads the position and turns on the solution check according to the UCI line (empty = sandbox only).
  void enterPuzzleChallenge({
    required String fen,
    required String title,
    required List<String> solutionUci,
    int? rating,
  }) {
    final fenTrim = fen.trim();
    if (fenTrim.isEmpty) return;
    if (_boardPuzzleArmed) {
      _boardPuzzleArmed = false;
      unawaited(
        _ref.read(boardSessionNotifierProvider.notifier).cancelPuzzle(),
      );
    }
    _remoteFrom = null;
    _puzzleTintTimer?.cancel();
    state = state.copyWith(
      sandboxMode: true,
      clearMessage: true,
      clearHistoryIndex: true,
      clearPromotion: true,
      clearSelection: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
    );
    final chess = ch.Chess();
    if (!chess.load(fenTrim)) {
      state = state.copyWith(sandboxMessage: _l10n.gameSandboxCouldNotLoadFen);
      return;
    }
    _sandboxChess = chess;
    final normalized = solutionUci
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    final challenge = PuzzleChallengeState(
      title: title,
      startFen: chess.generate_fen(),
      solutionUci: normalized,
      rating: rating,
    );
    state = state.copyWith(
      puzzleChallenge: challenge,
      sandboxFenOverride: chess.generate_fen(),
      sandboxUndoStack: const [],
      sandboxUndoCount: 0,
      clearSelection: true,
      puzzleBoardTint: 0,
    );
  }

  Future<void> toggleSandbox(GameSnapshot? snap) async {
    if (state.sandboxMode) {
      exitSandbox();
      await _ref.read(boardSessionNotifierProvider.notifier).refreshNow();
    } else {
      enterSandbox(snap);
    }
  }

  void setHistoryReviewIndex(int? index, GameSnapshot? snap) {
    _remoteFrom = null;
    if (index == null ||
        snap == null ||
        index < 0 ||
        index >= snap.history.moves.length) {
      state = state.copyWith(clearHistoryIndex: true, clearSelection: true);
      return;
    }
    state = state.copyWith(historyReviewMoveIndex: index, clearSelection: true);
  }

  void _loadSandbox(GameSnapshot snap) {
    final fen = fenFromSnapshot(snap);
    final chess = ch.Chess();
    if (!chess.load(fen)) {
      state = state.copyWith(sandboxMessage: _l10n.gameSandboxCouldNotLoadFen);
      return;
    }
    _sandboxChess = chess;
    state = state.copyWith(
      clearPuzzleChallenge: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
      sandboxFenOverride: chess.generate_fen(),
      clearMessage: true,
      clearSelection: true,
      sandboxUndoStack: const [],
      sandboxUndoCount: 0,
    );
  }

  /// Live-board puzzle. The screen shows the board, not a second sandbox.
  void armBoardPuzzle({
    required String fen,
    required String title,
    required List<String> solutionUci,
    int? rating,
  }) {
    _puzzleTintTimer?.cancel();
    _sandboxChess = null;
    _remoteFrom = null;
    _boardPuzzleArmed = solutionUci.isNotEmpty;
    _boardPuzzleSession = null;
    _boardPuzzleEvent = null;
    _boardEloRecorded = false;
    final chess = ch.Chess();
    if (!chess.load(fen.trim())) {
      state = state.copyWith(sandboxMessage: _l10n.gameSandboxCouldNotLoadFen);
      return;
    }
    state = state.copyWith(
      sandboxMode: false,
      clearSandboxFen: true,
      clearSelection: true,
      clearMessage: true,
      clearPuzzleTint: true,
      clearPuzzleSnack: true,
      clearPuzzleCelebration: true,
      puzzleChallenge: solutionUci.isEmpty
          ? null
          : PuzzleChallengeState(
              title: title,
              startFen: chess.generate_fen(),
              solutionUci: solutionUci,
              rating: rating,
            ),
      clearPuzzleChallenge: solutionUci.isEmpty,
    );
  }

  void _ingestBoardPuzzle(PuzzleStatusJson? puzzle) {
    if (!_boardPuzzleArmed || puzzle == null) return;
    final session = puzzle.session ?? 0;
    if (session != 0 && session != _boardPuzzleSession) {
      _boardPuzzleSession = session;
      _boardEloRecorded = false;
    }
    final event =
        '$session|${puzzle.feedback}|${puzzle.lastUci}|${puzzle.plyIndex}|${puzzle.solved}|${puzzle.syncHold}';
    if (event == _boardPuzzleEvent) return;
    _boardPuzzleEvent = event;
    if (AppEnvironment.staging) {
      debugPrint('[staging] puzzle status $event');
    }
    final challenge = state.puzzleChallenge;
    if (challenge != null) {
      final done = puzzleSolverMovesDone(
        plyIndex: puzzle.plyIndex ?? 0,
        solved: puzzle.solved == true,
        plyTotal: puzzle.plyTotal ?? challenge.solutionUci.length,
      );
      final played = <String>[];
      for (var i = 0; i < challenge.solutionUci.length; i += 2) {
        if (played.length >= done) break;
        played.add(challenge.solutionUci[i]);
      }
      state = state.copyWith(
        puzzleChallenge: challenge.copyWith(playedUci: played),
      );
    }
    final feedback = puzzle.feedback ?? 'none';
    if (feedback == 'wrong' || feedback == 'illegal') {
      state = state.copyWith(puzzleSnackText: _l10n.puzzleWrongResetting);
      _runTintPulse(false);
    } else if (feedback == 'solved' && !_boardEloRecorded) {
      _boardEloRecorded = true;
      unawaited(_recordBoardPuzzleSolve());
    }
  }

  Future<void> _recordBoardPuzzleSolve() async {
    _runTintPulse(true);
    final prefs = _ref.read(prefsRepositoryProvider);
    final rating = state.puzzleChallenge?.rating;
    final delta = await prefs.applyPuzzleSolveElo(puzzleRating: rating);
    await prefs.recordPuzzleActivity(solved: true);
    _ref.invalidate(prefsRepositoryProvider);
    state = state.copyWith(puzzleCelebrationEloDelta: delta);
  }

  void _notePuzzleMove(String from, String to, String? promotionLower) {
    final puzzle = state.puzzleChallenge;
    if (puzzle == null || !puzzle.hasVerifier) return;
    if (_puzzleFeedbackBusy || _boardPuzzleArmed) return;

    final uci = sandboxMoveToUci(from, to, promotionLower);
    final sol = puzzle.solutionUci;
    final lineIndex = puzzle.playedUci.length * 2;
    if (lineIndex >= sol.length ||
        uci.toLowerCase().trim() != sol[lineIndex].toLowerCase().trim()) {
      state = state.copyWith(
        puzzleChallenge: puzzle.copyWith(
          playedUci: [...puzzle.playedUci, uci],
        ),
      );
      unawaited(_handlePuzzleFailure());
      return;
    }

    final played = [...puzzle.playedUci, uci];
    final chess = _sandboxChess;
    var cursor = lineIndex + 1;
    if (chess != null) {
      while (cursor < sol.length && cursor.isOdd) {
        if (!applyPuzzleUci(chess, sol[cursor])) {
          state = state.copyWith(
            puzzleChallenge: puzzle.copyWith(playedUci: played),
            sandboxFenOverride: chess.generate_fen(),
          );
          unawaited(_handlePuzzleFailure());
          return;
        }
        cursor++;
      }
    }
    state = state.copyWith(
      puzzleChallenge: puzzle.copyWith(playedUci: played),
      sandboxFenOverride: chess?.generate_fen() ?? state.sandboxFenOverride,
    );
    if (cursor >= sol.length) {
      unawaited(_handlePuzzleSuccess());
    }
  }

  void _resetPuzzlePositionOnly() {
    final puzzle = state.puzzleChallenge;
    if (puzzle == null) return;
    final chess = ch.Chess();
    if (!chess.load(puzzle.startFen)) return;
    _sandboxChess = chess;
    state = state.copyWith(
      sandboxFenOverride: chess.generate_fen(),
      puzzleChallenge: puzzle.copyWith(playedUci: const []),
      sandboxUndoStack: const [],
      sandboxUndoCount: 0,
      clearSelection: true,
    );
  }

  void _runTintPulse(bool green) {
    _puzzleTintTimer?.cancel();
    var step = 0;
    const total = 20;
    _puzzleTintTimer = Timer.periodic(const Duration(milliseconds: 40), (t) {
      step++;
      final u = step / total;
      final intensity = math.sin(u * math.pi);
      state = state.copyWith(
        puzzleBoardTint: intensity.clamp(0.0, 1.0),
        puzzleBoardTintGreen: green,
      );
      if (step >= total) {
        t.cancel();
        state = state.copyWith(clearPuzzleTint: true);
      }
    });
  }

  Future<void> _handlePuzzleSuccess() async {
    if (_puzzleFeedbackBusy) return;
    _puzzleFeedbackBusy = true;
    try {
      _runTintPulse(true);
      final prefs = _ref.read(prefsRepositoryProvider);
      final rating = state.puzzleChallenge?.rating;
      final delta = await prefs.applyPuzzleSolveElo(puzzleRating: rating);
      await prefs.recordPuzzleActivity(solved: true);
      _ref.invalidate(prefsRepositoryProvider);
      state = state.copyWith(puzzleCelebrationEloDelta: delta);
      await Future<void>.delayed(const Duration(milliseconds: 920));
      // Keep puzzleChallenge until user taps „Return to live game“ — HUD must stay after solve.
    } finally {
      _puzzleFeedbackBusy = false;
    }
  }

  Future<void> _handlePuzzleFailure() async {
    if (_puzzleFeedbackBusy) return;
    _puzzleFeedbackBusy = true;
    try {
      state = state.copyWith(
        puzzleSnackText: _l10n.puzzleWrongResetting,
      );
      _runTintPulse(false);
      await _ref
          .read(prefsRepositoryProvider)
          .recordPuzzleActivity(solved: false);
      _ref.invalidate(prefsRepositoryProvider);
      await Future<void>.delayed(const Duration(milliseconds: 720));
      _resetPuzzlePositionOnly();
      showTransientBoardMessage(_l10n.gameSandboxPositionRestored);
    } finally {
      _puzzleFeedbackBusy = false;
    }
  }

  List<List<String>> effectiveBoard(List<List<String>> serverBoard) {
    if (state.sandboxMode && state.sandboxFenOverride != null) {
      return boardFromPlacementFen(state.sandboxFenOverride!.split(' ').first);
    }
    if (state.historyReviewMoveIndex != null && !state.sandboxMode) {
      final snap = _ref.read(boardSessionNotifierProvider).snapshot;
      if (snap != null) {
        final chess = ch.Chess(); // Initial board
        // Start from initial FEN if present, but our ESP only returns moves from start
        // A full robust implementation would start from puzzle/setup FEN if active,
        // but for now we apply standard history index.
        for (int i = 0; i <= state.historyReviewMoveIndex!; i++) {
          final m = snap.history.moves[i];
          if (m.from != null && m.to != null) {
            chess.move({'from': m.from!, 'to': m.to!, 'promotion': 'q'});
          }
        }
        return boardFromPlacementFen(chess.generate_fen().split(' ').first);
      }
    }
    return serverBoard;
  }

  /// FEN to show instead of the live snapshot (sandbox or history review).
  String? presentationFen(GameSnapshot snap) {
    final sandbox = state.sandboxFenOverride?.trim();
    if (state.sandboxMode && sandbox != null && sandbox.isNotEmpty) {
      return sandbox;
    }
    final index = state.historyReviewMoveIndex;
    if (index == null || state.sandboxMode) return null;
    final moves = snap.history.moves;
    if (moves.isEmpty) return null;
    final chess = ch.Chess();
    final last = index.clamp(0, moves.length - 1);
    for (var i = 0; i <= last; i++) {
      final from = moves[i].from;
      final to = moves[i].to;
      if (from == null || to == null) break;
      final ok = chess.move({'from': from, 'to': to, 'promotion': 'q'});
      if (ok != true) break;
    }
    return chess.generate_fen();
  }

  void noteBoardSquareTap() {
    if (state.hintFrom != null || state.hintTo != null) {
      state = state.copyWith(clearHint: true);
    }
  }

  /// [BoardView] already resolved the from-square and the to-square.
  Future<void> acceptVirtualMove(
    String from,
    String to,
    BoardSessionState session,
    void Function(String msg) snack,
  ) async {
    if (state.hintFrom != null || state.hintTo != null) {
      state = state.copyWith(clearHint: true);
    }
    if (state.historyReviewMoveIndex != null && !state.sandboxMode) {
      _remoteFrom = null;
      state = state.copyWith(clearHistoryIndex: true, clearSelection: true);
      return;
    }
    if (state.sandboxMode) {
      _sandboxTap(from, snack);
      if (state.pendingPromotionFrom != null) return;
      if (state.selectedSquare == from) _sandboxTap(to, snack);
      return;
    }
    if (state.remoteMovesEnabled &&
        (session.transport == BoardTransport.wifi ||
            session.transport == BoardTransport.ble ||
            session.transport == BoardTransport.mock)) {
      _remoteFrom = null;
      await _remoteTwoTap(from, snack, session.snapshot);
      if (_remoteFrom == from) {
        await _remoteTwoTap(to, snack, session.snapshot);
      }
    }
  }

  Future<void> onSquareTapped(
    String algebraic,
    BoardSessionState session,
    void Function(String msg) snack,
  ) async {
    if (state.hintFrom != null || state.hintTo != null) {
      state = state.copyWith(clearHint: true);
    }
    if (state.historyReviewMoveIndex != null && !state.sandboxMode) {
      _remoteFrom = null;
      state = state.copyWith(clearHistoryIndex: true, clearSelection: true);
      return;
    }
    if (state.sandboxMode) {
      _sandboxTap(algebraic, snack);
      return;
    }
    if (state.remoteMovesEnabled &&
        (session.transport == BoardTransport.wifi ||
            session.transport == BoardTransport.ble ||
            session.transport == BoardTransport.mock)) {
      await _remoteTwoTap(algebraic, snack, session.snapshot);
      return;
    }
    if (state.selectedSquare == algebraic) {
      _moveFeedback(selectionTap: true);
      state = state.copyWith(clearSelection: true);
    } else {
      _moveFeedback(selectionTap: true);
      state = state.copyWith(selectedSquare: algebraic);
    }
  }

  Future<void> completePromotion(
      String pieceLower, void Function(String) snack) async {
    final from = state.pendingPromotionFrom;
    final to = state.pendingPromotionTo;
    if (from == null || to == null) return;

    if (state.sandboxMode) {
      final chess = _sandboxChess;
      if (chess == null || _puzzleFeedbackBusy) return;
      final before = chess.generate_fen();
      final ok = chess.move({
        'from': from,
        'to': to,
        'promotion': pieceLower,
      });
      if (!ok) {
        _moveFeedback(invalid: true);
        snack(_l10n.gamePromotionFailedSnack);
      } else {
        _moveFeedback(successMove: true);
        var next = [...state.sandboxUndoStack, before];
        if (next.length > 80) next = next.sublist(next.length - 80);
        state = state.copyWith(
          sandboxFenOverride: chess.generate_fen(),
          sandboxUndoStack: next,
          sandboxUndoCount: next.length,
          clearPromotion: true,
          clearSelection: true,
          clearMessage: true,
        );
        _notePuzzleMove(from, to, pieceLower);
      }
      return;
    }

    final sess = _ref.read(boardSessionNotifierProvider);
    if (!state.remoteMovesEnabled ||
        (sess.transport != BoardTransport.wifi &&
            sess.transport != BoardTransport.ble &&
            sess.transport != BoardTransport.mock)) {
      state = state.copyWith(clearPromotion: true);
      return;
    }

    try {
      final snapPre = sess.snapshot;
      if (snapPre != null) {
        final moveReject = validateRemoteMoveLegality(
          snap: snapPre,
          from: from,
          to: to,
          promotion: pieceLower,
        );
        if (moveReject != null) {
          _moveFeedback(invalid: true);
          final msg = _messageForRemoteReject(moveReject);
          snack(msg);
          _startInvalidDestinationPulse(to);
          state = state.copyWith(clearPromotion: true);
          return;
        }
      }
      await _ref.read(boardSessionNotifierProvider.notifier).postRemoteMove(
            from,
            to,
            promotion: pieceLower,
          );
      _moveFeedback(successMove: true);
      state = state.copyWith(
        clearPromotion: true,
        clearSelection: true,
        clearMessage: true,
      );
    } catch (e) {
      if (e is BoardApiException && e.statusCode == 400) {
        _moveFeedback(invalid: true);
        final msg = e.detail ?? _l10n.gameSandboxIllegalMove;
        snack(msg);
        _startInvalidDestinationPulse(to);
      } else {
        snack(userFacingErrorSummary(_l10n, e));
      }
      state = state.copyWith(clearPromotion: true);
    }
  }

  void _sandboxTap(String algebraic, void Function(String) snack) {
    final chess = _sandboxChess;
    if (_puzzleFeedbackBusy) {
      return;
    }
    if (chess == null) {
      snack(_l10n.gameSandboxLoadPositionFirst);
      return;
    }
    final sel = state.selectedSquare;
    if (sel == null) {
      final piece = chess.get(algebraic);
      if (piece == null) {
        state = state.copyWith(sandboxMessage: _l10n.gameSandboxSelectPiece);
        return;
      }
      if (piece.color != chess.turn) {
        state = state.copyWith(sandboxMessage: _l10n.gameSandboxWrongSide);
        return;
      }
      _moveFeedback(selectionTap: true);
      state = state.copyWith(selectedSquare: algebraic, clearMessage: true);
      return;
    }
    if (sel == algebraic) {
      _moveFeedback(selectionTap: true);
      state = state.copyWith(clearSelection: true, clearMessage: true);
      return;
    }
    if (_needsPromotion(chess, sel, algebraic)) {
      state = state.copyWith(
        pendingPromotionFrom: sel,
        pendingPromotionTo: algebraic,
        clearMessage: true,
      );
      return;
    }
    final before = chess.generate_fen();
    final ok = chess.move({'from': sel, 'to': algebraic});
    if (!ok) {
      _moveFeedback(invalid: true);
      state = state.copyWith(sandboxMessage: _l10n.gameSandboxIllegalMove);
      showTransientBoardMessage(_l10n.gameSandboxIllegalMoveSandbox);
    } else {
      _moveFeedback(successMove: true);
      var next = [...state.sandboxUndoStack, before];
      if (next.length > 80) next = next.sublist(next.length - 80);
      state = state.copyWith(
        sandboxFenOverride: chess.generate_fen(),
        sandboxUndoStack: next,
        sandboxUndoCount: next.length,
        clearSelection: true,
        clearMessage: true,
      );
      _notePuzzleMove(sel, algebraic, null);
    }
  }

  bool _needsPromotion(ch.Chess chess, String from, String to) {
    final piece = chess.get(from);
    if (piece?.type != ch.PieceType.PAWN) return false;
    final toRank = int.tryParse(to.substring(1)) ?? 0;
    return (piece!.color == ch.Color.WHITE && toRank == 8) ||
        (piece.color == ch.Color.BLACK && toRank == 1);
  }

  bool _needsPromotionRemote(GameSnapshot? snap, String from, String to) {
    if (snap == null) return false;
    final chess = ch.Chess();
    if (!chess.load(fenFromSnapshot(snap))) return false;
    return _needsPromotion(chess, from, to);
  }

  /// `null` = selection OK; otherwise reason for snack / transient (remote moves from the application).
  String? _remoteFirstTapReject(GameSnapshot? snap, String algebraic) {
    if (snap == null) return null;
    final chess = ch.Chess();
    if (!chess.load(fenFromSnapshot(snap))) return null;
    final piece = chess.get(algebraic);
    if (piece == null) return 'empty';
    if (piece.color != chess.turn) return 'turn';
    return null;
  }

  Future<void> _remoteTwoTap(
    String algebraic,
    void Function(String) snack,
    GameSnapshot? snap,
  ) async {
    if (_remoteFrom == null) {
      final rej = _remoteFirstTapReject(snap, algebraic);
      if (rej == 'empty') {
        snack(_l10n.gameRemoteEmptySquareSnack);
        return;
      }
      if (rej == 'turn') {
        _moveFeedback(invalid: true);
        snack(_l10n.gameRemoteWrongTurnSnack);
        return;
      }
      _remoteFrom = algebraic;
      _moveFeedback(selectionTap: true);
      state = state.copyWith(selectedSquare: algebraic);
      return;
    }
    final from = _remoteFrom!;
    final to = algebraic;
    // Same field again = deselect (don't send d1→d1 — firmware reports MOVE_ERROR_DESTINATION_OCCUPIED / figure in UI disappears).
    if (from == to) {
      _remoteFrom = null;
      state = state.copyWith(clearSelection: true);
      _moveFeedback(selectionTap: true);
      return;
    }
    if (snap != null && _needsPromotionRemote(snap, from, to)) {
      _remoteFrom = null;
      state = state.copyWith(
        pendingPromotionFrom: from,
        pendingPromotionTo: to,
        clearSelection: true,
      );
      return;
    }
    if (snap != null) {
      final moveReject =
          validateRemoteMoveLegality(snap: snap, from: from, to: to);
      if (moveReject != null) {
        _remoteFrom = null;
        state = state.copyWith(clearSelection: true);
        _moveFeedback(invalid: true);
        final msg = _messageForRemoteReject(moveReject);
        snack(msg);
        _startInvalidDestinationPulse(to);
        return;
      }
    }
    _remoteFrom = null;
    state = state.copyWith(clearSelection: true);
    try {
      await _ref
          .read(boardSessionNotifierProvider.notifier)
          .postRemoteMove(from, to);
      _moveFeedback(successMove: true);
    } catch (e) {
      if (e is BoardApiException && e.statusCode == 400) {
        _moveFeedback(invalid: true);
        _startInvalidDestinationPulse(to);
        final msg = e.detail ?? _l10n.gameSandboxIllegalMove;
        snack(msg);
      } else {
        snack(userFacingErrorSummary(_l10n, e));
      }
    }
  }
}
