import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/analysis/move_evaluation.dart';
import '../../core/localization/locale_bridge.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/utils/fen_from_board.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import 'move_quality.dart';

/// State value for the move eval state.
///
/// Public operations include `MoveEvalState`, `copyWith`.
class MoveEvalState {
  /// Creates a `MoveEvalState`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [entries],
  /// [lastMessage], [lastGrade], [lastBusy].
  const MoveEvalState({
    this.entries = const [],
    this.lastMessage,
    this.lastGrade,
    this.lastBusy = false,
    this.lastEvalWhitePawns,
    this.lastQuality,
  });

  /// The entries.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<MoveEvalHistoryEntry>`.
  final List<MoveEvalHistoryEntry> entries;
  /// The last message.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? lastMessage;
  /// The last grade.
  ///
  /// Final field. The value is fixed after initialization. Type `MoveGrade?`.
  final MoveGrade? lastGrade;
  /// The last busy.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool lastBusy;

  /// Last position eval from White's side. Kept while the next probe runs.
  final double? lastEvalWhitePawns;

  /// Quality of the last finished ply. Null while waiting for the first score.
  final MoveQuality? lastQuality;

  /// Returns a copy with the given fields replaced.
  ///
  /// Takes [entries], [lastMessage], [lastGrade], [lastBusy], [clearLast]. Returns
  /// `MoveEvalState`.
  MoveEvalState copyWith({
    List<MoveEvalHistoryEntry>? entries,
    String? lastMessage,
    MoveGrade? lastGrade,
    bool? lastBusy,
    double? lastEvalWhitePawns,
    MoveQuality? lastQuality,
    bool setReading = false,
    bool clearLast = false,
  }) {
    return MoveEvalState(
      entries: entries ?? this.entries,
      lastMessage: clearLast ? null : (lastMessage ?? this.lastMessage),
      lastGrade: clearLast ? null : (lastGrade ?? this.lastGrade),
      lastBusy: lastBusy ?? this.lastBusy,
      lastEvalWhitePawns: clearLast
          ? null
          : (setReading ? lastEvalWhitePawns : (lastEvalWhitePawns ?? this.lastEvalWhitePawns)),
      lastQuality: clearLast
          ? null
          : (setReading ? lastQuality : (lastQuality ?? this.lastQuality)),
    );
  }
}

/// The move eval notifier provider.
///
/// Final field. The value is fixed after initialization. State notifier provider of
/// `MoveEvalNotifier` exposing `MoveEvalState`. Created once per container and
/// disposed with it.
final moveEvalNotifierProvider = StateNotifierProvider<MoveEvalNotifier, MoveEvalState>((ref) {
  return MoveEvalNotifier(ref);
});

/// Riverpod notifier for the move eval.
///
/// Extends `StateNotifier<MoveEvalState>`. Public operations include
/// `MoveEvalNotifier`, `clearHistory`. Assigning `state` notifies listeners. The
/// notifier is disposed with its provider.
class MoveEvalNotifier extends StateNotifier<MoveEvalState> {
  /// Creates a `MoveEvalNotifier`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [MoveEvalState].
  MoveEvalNotifier(this._ref) : super(const MoveEvalState()) {
    // Without immediate exit, `_prevSnap` will remain null until the first session change —
    // then the first move on the board comes with `prevSnap == null` and eval is skipped (including demo).
    _ref.listen<BoardSessionState>(
      boardSessionNotifierProvider,
      _onSession,
      fireImmediately: true,
    );
  }

  final Ref _ref;
  int _taskGen = 0;
  GameSnapshot? _prevSnap;

  /// Clears history.
  ///
  /// Synchronous. Publishes a new state value to listeners.
  void clearHistory() {
    _prevSnap = null;
    state = const MoveEvalState();
  }

  void _onSession(BoardSessionState? prev, BoardSessionState next) {
    final cur = next.snapshot;
    if (cur == null) {
      if (state.lastBusy) state = state.copyWith(lastBusy: false);
      return;
    }
    final prevSnap = _prevSnap;
    _prevSnap = cur;

    final emptied = cur.history.moves.isEmpty && (prevSnap?.history.moves.isNotEmpty ?? false);
    final shorter = prevSnap != null && cur.history.moves.length < prevSnap.history.moves.length;
    final counterReset = cur.status.moveCount == 0 && (prevSnap?.status.moveCount ?? 0) > 0;
    if (emptied || shorter || counterReset) {
      state = const MoveEvalState();
    }

    if (!_ref.read(prefsRepositoryProvider).moveEvaluationEnabled) return;
    if (prevSnap == null) return;

    final newLen = cur.history.moves.length;
    final oldLen = prevSnap.history.moves.length;
    if (newLen != oldLen + 1) return;

    final last = cur.history.moves.last;
    final pf = last.from;
    final pt = last.to;
    if (pf == null || pt == null) return;

    final gen = ++_taskGen;
    unawaited(_runMoveEvaluation(gen, previous: prevSnap, current: cur, playedFrom: pf, playedTo: pt));
  }

  Future<void> _runMoveEvaluation(
    int gen, {
    required GameSnapshot previous,
    required GameSnapshot current,
    required String playedFrom,
    required String playedTo,
  }) async {
    state = state.copyWith(lastBusy: true);
    try {
      final prefs = _ref.read(prefsRepositoryProvider);
      final l10n = appStringsForPrefs(prefs);
      final fenBefore = fenFromSnapshot(previous);
      final fenAfter = fenFromSnapshot(current);
      final hint = prefs.hintDepth;
      final depth = hint.clamp(12, 18);
      final client = _ref.read(stockfishApiClientProvider);

      final bestLine = await client.fetchBestMove(fenBefore, depth: depth);
      if (gen != _taskGen) {
        state = state.copyWith(lastBusy: false);
        return;
      }

      final played = MoveEvaluation.normalizeUci(playedFrom, playedTo);
      final bestUci = MoveEvaluation.normalizeUci(bestLine.from, bestLine.to);
      final eb = bestLine.evalPawns != null ? MoveEvaluation.evalToWhitePerspective(fenBefore, bestLine.evalPawns!) : null;

      final afterProbe = await client.fetchBestMove(fenAfter, depth: depth);
      if (gen != _taskGen) {
        state = state.copyWith(lastBusy: false);
        return;
      }

      final ea = afterProbe.evalPawns != null ? MoveEvaluation.evalToWhitePerspective(fenAfter, afterProbe.evalPawns!) : null;
      final idx = current.history.moves.length;

      if (played == bestUci) {
        final msg = l10n.moveEvalExcellentBest;
        _record(idx, ea, MoveGrade.best, 0);
        state = state.copyWith(lastMessage: msg, lastGrade: MoveGrade.best, lastBusy: false);
        return;
      }

      final bestFmt = '${bestLine.from}-${bestLine.to}';
      final ev = MoveEvaluation.classify(
        playedFrom: playedFrom,
        playedTo: playedTo,
        bestFrom: bestLine.from,
        bestTo: bestLine.to,
        evalBeforeWhite: eb,
        evalAfterWhite: ea,
        moveIndex1Based: idx,
        bestMoveFormatted: bestFmt,
        l10n: l10n,
      );

      double? lossPawns;
      if (eb != null && ea != null) {
        final whiteJustMoved = (idx - 1) % 2 == 0;
        var scoreDrop = whiteJustMoved ? (eb - ea) : (ea - eb);
        if (scoreDrop < 0) scoreDrop = 0;
        lossPawns = scoreDrop;
      }

      _record(idx, ea, ev.grade, lossPawns);
      state = state.copyWith(lastMessage: ev.message, lastGrade: ev.grade, lastBusy: false);
    } catch (e) {
      if (gen != _taskGen) return;
      final l10n = appStringsForPrefs(_ref.read(prefsRepositoryProvider));
      state = state.copyWith(
        lastMessage: l10n.moveEvalFailed(userFacingErrorSummary(l10n, e)),
        lastGrade: MoveGrade.error,
        lastBusy: false,
      );
    }
  }

  void _record(int moveIndex1Based, double? evalWhitePawns, MoveGrade grade, double? lossPawns) {
    final list = [...state.entries]..removeWhere((e) => e.moveIndex1Based == moveIndex1Based);
    list.add(MoveEvalHistoryEntry(
      moveIndex1Based: moveIndex1Based,
      evalWhitePawns: evalWhitePawns,
      grade: grade,
      lossPawns: lossPawns,
    ));
    list.sort((a, b) => a.moveIndex1Based.compareTo(b.moveIndex1Based));
    while (list.length > 400) {
      list.removeAt(0);
    }
    state = state.copyWith(
      entries: list,
      lastEvalWhitePawns: evalWhitePawns,
      lastQuality: MoveQualityScale.fromGrade(grade),
      setReading: true,
    );
  }
}
