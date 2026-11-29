import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_navigation.dart';
import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/board_timer_state.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/models/puzzle_challenge_state.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/fen_from_board.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/network_status_banners.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../l10n/app_localizations.dart';
import '../analysis/move_eval_notifier.dart';
import '../analysis/move_eval_slot.dart';
import '../analysis/move_quality.dart';
import '../board_ui/board_ui_mapper.dart';
import '../board_ui/board_ui_state.dart';
import '../clock/tabletop_clock_screen.dart';
import '../shell/status_pill.dart';
import '../coach/ai_coach_sheet.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../share/share_from_snapshot.dart';
import 'board/board_view.dart';
import 'controls/player_clock.dart';
import 'controls/same_time_rematch.dart';
import 'controls/resign_action.dart';
import 'widgets/focus_game_dock.dart';
import 'widgets/game_launcher.dart';
import 'widgets/launcher_copy.dart';
import 'widgets/time_control_picker.dart';
import 'live_activity_session_listener.dart';
import 'report/game_end_report_screen.dart';
import 'state/game_ui_notifier.dart';

/// Connection tier cases.
///
/// Values: `live`, `connecting`, `offline`.
enum ConnectionTier { live, connecting, offline }

DateTime? _lastVerifiedBoardInteraction(BoardSessionState s) {
  if (s.transport == BoardTransport.wifi) {
    final snap = s.snapshotReceivedAt;
    final poll = s.lastSuccessfulPoll;
    if (snap != null && poll != null) {
      return snap.isAfter(poll) ? snap : poll;
    }
    return snap ?? poll;
  }
  return s.snapshotReceivedAt;
}

/// Connections tier of.
///
/// Takes [s]. Returns `ConnectionTier`. Returns immediately when `s.transport ==
/// BoardTransport.none`. Returns immediately when `s.busy`.
ConnectionTier connectionTierOf(BoardSessionState s) {
  if (s.transport == BoardTransport.mock) return ConnectionTier.live;

  // `/ws` and an open Wi-Fi channel are a live session even when HTTP
  // polling is off. BLE GATT counts the same way.
  final transportSessionAlive = s.pollingActive ||
      s.webSocketActive ||
      s.wifiChannelActive ||
      (s.transport == BoardTransport.ble && s.bleGattConnected);

  if (s.transport == BoardTransport.none && !transportSessionAlive) {
    return ConnectionTier.offline;
  }
  // Busy without a channel is the initial connect. A channel that is already
  // up (or a fresh sample during /ws <-> BLE) must stay live.
  if (s.busy && !transportSessionAlive) return ConnectionTier.connecting;
  if (!transportSessionAlive) {
    final last = _lastVerifiedBoardInteraction(s);
    final switching = s.transport == BoardTransport.wifi ||
        s.transport == BoardTransport.ble;
    if (switching &&
        last != null &&
        DateTime.now().difference(last) <= const Duration(seconds: 8)) {
      return ConnectionTier.live;
    }
    return ConnectionTier.offline;
  }

  final staleLimit = s.transport == BoardTransport.ble
      ? const Duration(seconds: 300)
      : const Duration(seconds: 55);
  final now = DateTime.now();
  final last = _lastVerifiedBoardInteraction(s);

  if (last != null) {
    if (now.difference(last) <= staleLimit) return ConnectionTier.live;
    if (s.webSocketActive) return ConnectionTier.live;
    return ConnectionTier.offline;
  }

  final started = s.transportStartedAt;
  if (started != null &&
      now.difference(started) <= const Duration(seconds: 55)) {
    return ConnectionTier.connecting;
  }
  if (transportSessionAlive && s.transport != BoardTransport.ble) {
    return ConnectionTier.live;
  }
  return ConnectionTier.offline;
}

/// Heartbeat timer first; the snapshot clock is only a fallback.
BoardTimerState? liveBoardTimer(BoardSessionState session) =>
    session.timer ?? session.snapshot?.clock;

/// Game screen is a full-screen route.
///
/// Extends `ConsumerStatefulWidget`. Public operations include `GameScreen`,
/// `createState`. The paired state is created by `createState` and disposed with
/// the element.
class GameScreen extends ConsumerStatefulWidget {
  /// Creates a `GameScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const GameScreen({super.key});

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen> {
  bool _hintBusy = false;
  bool _engineBusy = false;
  String? _engineSeenKey;
  GameLaunchConfig _launch = const GameLaunchConfig();
  Timer? _toastTimer;
  String? _toast;
  GameSnapshot? _lastValidSnapshot;

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  void _showErrorToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      setState(() => _toast = null);
    });
  }

  Future<void> _runBoard(Future<void> Function() action, {String? success}) async {
    try {
      await action();
      if (!mounted || success == null) return;
      showAppSnackBar(context, success);
    } catch (e) {
      if (!mounted) return;
      _showErrorToast(
        context.l10n.newGameErrorSnack(userFacingErrorSummary(context.l10n, e)),
      );
    }
  }

  bool _isNetworkHintError(Object e) {
    final s = e.toString();
    return s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('Network is unreachable') ||
        s.contains('ClientException') ||
        s.contains('TimeoutException') ||
        s.contains('timed out');
  }

  Future<void> _requestHint(
      BoardSessionState session, GameUiNotifier uiN) async {
    final snap = session.snapshot;
    if (snap == null || _hintBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _hintBusy = true);
    try {
      final onBoardAp = session.wifiBaseUrl?.contains('192.168.4.') ?? false;
      if (onBoardAp) {
        var online = false;
        try {
          final res = await InternetAddress.lookup('chess-api.com')
              .timeout(const Duration(milliseconds: 800));
          online = res.isNotEmpty && res.first.rawAddress.isNotEmpty;
        } catch (_) {
          online = false;
        }
        if (!online) {
          if (mounted) {
            _showErrorToast(l10n.gameHintWifiNoInternetUseBle);
          }
          return;
        }
      }

      final prefs = ref.read(prefsRepositoryProvider);
      final depth = prefs.hintDepth.clamp(1, 18);
      final fen = fenFromSnapshot(snap);
      final dynamic line;
      try {
        line = await ref
            .read(localChessEngineProvider)
            .bestMove(fen, depth: depth);
      } catch (e) {
        if (!mounted) return;
        if (onBoardAp && _isNetworkHintError(e)) {
          _showErrorToast(l10n.gameHintWifiNoInternetUseBle);
        } else {
          _showErrorToast(l10n.gameHintFailed(userFacingErrorSummary(l10n, e)));
        }
        return;
      }

      uiN.showHintOverlay(line.from, line.to);
      if (mounted) setState(() => _hintBusy = false);

      if (session.transport == BoardTransport.wifi ||
          session.transport == BoardTransport.ble ||
          session.transport == BoardTransport.mock) {
        unawaited(
          ref
              .read(boardSessionNotifierProvider.notifier)
              .postHintMove(from: line.from, to: line.to)
              .catchError((Object _) {
            if (!mounted) return;
            _showErrorToast(l10n.gameHintBoardLedFailed(line.from, line.to));
          }),
        );
      }
    } finally {
      if (mounted && _hintBusy) setState(() => _hintBusy = false);
    }
  }

  Future<void> _openLauncher() async {
    final session = ref.read(boardSessionNotifierProvider);
    final snap = session.snapshot;
    final active = _hasActiveGame(session);
    final config = await showGameLauncherSheet(
      context,
      initialConfig: _launch,
      lastConfig: _launch,
      hasActiveGame: active,
      activePreview: active && snap != null ? _activePreview(session) : null,
      onContinue: () {},
      onLichessAccount: () {
        if (!mounted) return;
        showAppSnackBar(context, LauncherCopy.of(context).lichessUnavailable);
      },
    );
    if (!mounted || config == null) return;
    setState(() => _launch = config);
    if (config.mode == GameLaunchMode.lichess) {
      showAppSnackBar(context, LauncherCopy.of(context).lichessUnavailable);
      return;
    }
    final sessionNow = ref.read(boardSessionNotifierProvider);
    final connected = sessionNow.transport == BoardTransport.wifi ||
        sessionNow.transport == BoardTransport.ble ||
        sessionNow.transport == BoardTransport.mock;
    if (!connected) {
      _showErrorToast(context.l10n.newGameConnectFirstSnack);
      return;
    }
    final time = _firmwareTime(config.time);
    try {
      await ref.read(boardSessionNotifierProvider.notifier).startNewGameWithTimeControl(
            type: time.type,
            customMinutes: time.minutes,
            customIncrement: time.increment,
          );
      final prefs = ref.read(prefsRepositoryProvider);
      if (config.time.isUnlimited) {
        await prefs.setLastNewGameTimeControl('p:noTimeLimit');
      } else {
        final minutes = config.time.baseMinutes ?? 5;
        await prefs.setLastNewGameTimeControl(
          'c:$minutes:${config.time.incrementSeconds}',
        );
      }
      final ui = ref.read(gameUiNotifierProvider);
      if (config.playAsWhite == ui.boardFlipped) {
        ref.read(gameUiNotifierProvider.notifier).toggleFlip();
      }
      _engineSeenKey = null;
      if (!mounted) return;
      showAppSnackBar(context, context.l10n.newGameStartedSnack);
      if (config.tabletopClock) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const TabletopClockScreen(),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showErrorToast(
        context.l10n.newGameErrorSnack(userFacingErrorSummary(context.l10n, e)),
      );
    }
  }

  Future<void> _undo() async {
    final ui = ref.read(gameUiNotifierProvider);
    final uiN = ref.read(gameUiNotifierProvider.notifier);
    final session = ref.read(boardSessionNotifierProvider);
    if (ui.sandboxMode && ui.sandboxUndoStack.isNotEmpty) {
      uiN.sandboxUndo();
      return;
    }
    final review = ui.historyReviewMoveIndex;
    if (review != null) {
      uiN.setHistoryReviewIndex(review <= 0 ? null : review - 1, session.snapshot);
      return;
    }
    if (session.transport == BoardTransport.wifi) {
      if (!mounted) return;
      showAppSnackBar(context, LauncherCopy.of(context).undoOnBoard);
      return;
    }
    await _runBoard(
      () => ref.read(boardSessionNotifierProvider.notifier).postUndo(),
    );
  }

  Future<void> _rematch() async {
    try {
      final started = await startSameTimeRematch(ref);
      if (!mounted) return;
      if (!started) {
        _showErrorToast(context.l10n.newGameConnectFirstSnack);
        return;
      }
      _engineSeenKey = null;
      showAppSnackBar(context, context.l10n.newGameStartedSnack);
    } catch (e) {
      if (!mounted) return;
      _showErrorToast(
        context.l10n.newGameErrorSnack(userFacingErrorSummary(context.l10n, e)),
      );
    }
  }

  Future<void> _offerDraw() async {
    final copy = LauncherCopy.of(context);
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(copy.offerDrawTitle),
        content: Text(copy.offerDrawBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(copy.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(copy.draw),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;
    await _runBoard(
      () => ref.read(boardSessionNotifierProvider.notifier).postDraw(),
      success: LauncherCopy.of(context).drawSent,
    );
  }

  Future<void> _maybeEngineMove() async {
    final config = _launch;
    if (config.mode != GameLaunchMode.stockfish || _engineBusy) return;
    final session = ref.read(boardSessionNotifierProvider);
    final snap = session.snapshot;
    if (snap == null || snap.status.isGameFinished) return;
    if (ref.read(gameUiNotifierProvider).sandboxMode) return;
    final whiteToMove =
        !snap.status.currentPlayer.toLowerCase().startsWith('b');
    if (whiteToMove != !config.playAsWhite) return;
    final key =
        '${snap.history.moves.length}|${snap.status.currentPlayer}|${snap.status.isGameFinished}';
    if (_engineSeenKey == key) return;
    _engineBusy = true;
    _engineSeenKey = key;
    try {
      final depth = math
          .max(2, math.min(12, ((config.stockfishElo - 400) / 200).round()));
      final best = await ref.read(localChessEngineProvider).bestMove(
            fenFromSnapshot(snap),
            depth: depth,
          );
      if (!mounted) return;
      final physical = session.transport != BoardTransport.mock;
      await ref.read(boardSessionNotifierProvider.notifier).postRemoteMove(
            best.from,
            best.to,
            deferred: physical,
          );
    } catch (e) {
      _engineSeenKey = null;
      if (!mounted) return;
      _showErrorToast(
        context.l10n.gameHintFailed(userFacingErrorSummary(context.l10n, e)),
      );
    } finally {
      _engineBusy = false;
    }
  }

  void _openShare(GameSnapshot snap) {
    final evals = ref.read(moveEvalNotifierProvider).entries;
    unawaited(openShareStudio(context, snap, evals: evals));
  }

  void _registerListeners() {
    ref.listen(
        boardSessionNotifierProvider
            .select((s) => s.snapshot?.status.isGameFinished), (prev, next) {
      if (next == true && prev != true) {
        if (!ref.read(prefsRepositoryProvider).endgameReportAutoOpen) return;
        Future.microtask(() {
          if (!mounted) return;
          Navigator.of(context).push(MaterialPageRoute(
              builder: (ctx) => const GameEndReportScreen()));
        });
      }
    });

    ref.listen(boardSessionNotifierProvider, (prev, next) {
      final before = prev?.snapshot?.history.moves.length;
      final afterSnap = next.snapshot;
      if (before == null || afterSnap == null) return;
      final after = afterSnap.history.moves.length;
      if (after != before + 1) return;
      final prefs = ref.read(prefsRepositoryProvider);
      if (!prefs.hapticsEnabled || !prefs.moveConfirmHapticsEnabled) return;
      final sharp = _moveIsSharp(prev?.snapshot, afterSnap);
      if (sharp) {
        AppHaptics.medium();
      } else {
        AppHaptics.selection();
      }
    });

    ref.listen(
      gameUiNotifierProvider.select((s) => s.puzzleSnackText),
      (prev, next) {
        if (next == null || next.isEmpty) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          showAppSnackBar(context, next);
          ref.read(gameUiNotifierProvider.notifier).clearPuzzleSnack();
        });
      },
    );

    ref.listen<int?>(
      gameUiNotifierProvider.select((s) => s.puzzleCelebrationEloDelta),
      (prev, next) {
        if (next == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          final l10n = context.l10n;
          showAppSnackBar(
            context,
            next > 0
                ? l10n.puzzleCelebrationBodyElo(next)
                : l10n.puzzleCelebrationBodyPlain,
          );
          ref.read(gameUiNotifierProvider.notifier).clearPuzzleCelebration();
        });
      },
    );

    ref.listen(
      boardSessionNotifierProvider.select((s) {
        final snap = s.snapshot;
        if (snap == null) return null;
        return '${snap.history.moves.length}|${snap.status.currentPlayer}|${snap.status.isGameFinished}';
      }),
      (prev, next) {
        if (next == null || _launch.mode != GameLaunchMode.stockfish) return;
        unawaited(_maybeEngineMove());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _registerListeners();
    final rawSession = ref.watch(boardSessionNotifierProvider);
    final incoming = rawSession.snapshot;
    final incomingOk = incoming != null && _snapshotHasPosition(incoming);
    if (incomingOk) {
      _lastValidSnapshot = incoming;
    } else if (incoming == null &&
        rawSession.transport == BoardTransport.none &&
        !rawSession.busy &&
        !rawSession.bleGattConnected &&
        !rawSession.webSocketActive &&
        !rawSession.wifiChannelActive &&
        !rawSession.pollingActive) {
      _lastValidSnapshot = null;
    }
    final effectiveSnap = incomingOk ? incoming : _lastValidSnapshot;
    final session = effectiveSnap != null && !identical(rawSession.snapshot, effectiveSnap)
        ? rawSession.copyWith(snapshot: effectiveSnap)
        : rawSession;
    final tier = connectionTierOf(session);
    final hasBoard = effectiveSnap != null;
    final finished = session.snapshot != null && _gameFinished(session.snapshot!);
    final sandbox = ref.watch(
      gameUiNotifierProvider.select((s) => s.sandboxMode),
    );
    final canEnd = resignableSide(session, sandbox: sandbox) != null;
    final fade = AppMotion.resolve(context, AppMotion.crossFade);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final landscape =
                box.maxWidth >= 560 && box.maxWidth > box.maxHeight * 1.2;
            final cs = Theme.of(context).colorScheme;

            return Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LiveActivitySessionListener(),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: fade,
                        switchInCurve: AppMotion.standardCurve,
                        switchOutCurve: AppMotion.reverseCurve,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: ScaleTransition(
                            scale: Tween(begin: 0.98, end: 1.0).animate(anim),
                            child: child,
                          ),
                        ),
                        child: hasBoard
                            ? _TableLayout(
                                key: const ValueKey('table'),
                                session: session,
                                tier: tier,
                                landscape: landscape,
                              )
                            : _EmptyBoardState(
                                key: const ValueKey('empty'),
                                busy: session.busy,
                                onPlay: _openLauncher,
                              ),
                      ),
                    ),
                    if (_toast != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        child: Material(
                          color: cs.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Text(
                              _toast!,
                              key: const ValueKey('game-error-toast'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: cs.onErrorContainer),
                            ),
                          ),
                        ),
                      ),
                    if (hasBoard && finished && session.snapshot != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: SameTimeRematchButton(
                                expand: false,
                                onPressed: () => unawaited(_rematch()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ShareResultBar(
                                onPressed: () => _openShare(session.snapshot!),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (hasBoard)
                      FocusGameDock(
                        hintBusy: _hintBusy,
                        onHint: () => _requestHint(
                          session,
                          ref.read(gameUiNotifierProvider.notifier),
                        ),
                        onUndo: () => unawaited(_undo()),
                        onClockOrRotate: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const TabletopClockScreen(),
                            ),
                          );
                        },
                        onResign: canEnd
                            ? () => unawaited(confirmAndResign(context, ref))
                            : null,
                        onOfferDraw: canEnd ? () => unawaited(_offerDraw()) : null,
                        onPause: () {
                          final timer = liveBoardTimer(session);
                          final paused = timer?.gamePaused ?? false;
                          final commands =
                              ref.read(boardSessionNotifierProvider.notifier);
                          unawaited(_runBoard(
                            paused
                                ? commands.postTimerResume
                                : commands.postTimerPause,
                          ));
                        },
                        onNewGame: () => unawaited(_openLauncher()),
                        onCoach: () => unawaited(
                          showAiCoachChatSheet(context, ref),
                        ),
                      ),
                  ],
                ),
                const Positioned(
                  right: 0,
                  top: 0,
                  child: NetworkStatusBanners(
                    presentation: NetworkBannerPresentation.overlay,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}


bool _moveIsSharp(GameSnapshot? previous, GameSnapshot current) {
  final san = current.history.moves.isEmpty
      ? ''
      : (current.history.moves.last.san ?? '');
  if (san.contains('x') || san.contains('+') || san.contains('#')) return true;
  if (current.status.inCheck) return true;
  final before = (previous?.captured.whiteCaptured.length ?? 0) +
      (previous?.captured.blackCaptured.length ?? 0);
  final after = current.captured.whiteCaptured.length +
      current.captured.blackCaptured.length;
  return after > before;
}

bool _snapshotHasPosition(GameSnapshot snap) {
  final boardOk =
      snap.board.length == 8 && snap.board.every((row) => row.length == 8);
  return boardOk || snap.status.fen?.trim().isNotEmpty == true;
}

bool _gameFinished(GameSnapshot snap) {
  if (snap.status.isGameFinished) return true;
  return BoardUiMapper.fromSnapshot(snap).boardState == BoardState.finished;
}

bool _hasActiveGame(BoardSessionState session) {
  final snap = session.snapshot;
  if (snap == null || _gameFinished(snap)) return false;
  final name = snap.status.gameState.toLowerCase();
  return name == 'active' ||
      name == 'playing' ||
      name == 'paused' ||
      name == 'promotion' ||
      snap.history.moves.isNotEmpty;
}

ActiveGamePreview _activePreview(BoardSessionState session) {
  final snap = session.snapshot!;
  final timer = liveBoardTimer(session);
  String? clock(int ms) {
    if (timer == null || !timer.isTimeControlEnabled) return null;
    final total = (ms ~/ 1000).clamp(0, 24 * 3600);
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  return ActiveGamePreview(
    fen: snap.status.fen ?? fenFromSnapshot(snap),
    whiteToMove: !snap.status.currentPlayer.toLowerCase().startsWith('b'),
    ply: snap.history.moves.length,
    whiteClock: timer == null ? null : clock(timer.whiteTimeMs),
    blackClock: timer == null ? null : clock(timer.blackTimeMs),
  );
}

/// type, int? minutes, int? increment}) _firmwareTime(TimeControlChoice time)`.
({int type, int? minutes, int? increment}) _firmwareTime(TimeControlChoice time) {
  if (time.category == TimeControlCategory.custom) {
    return (
      type: 14,
      minutes: time.baseMinutes ?? 5,
      increment: time.incrementSeconds,
    );
  }
  switch (time.label) {
    case '1+0':
      return (type: 1, minutes: null, increment: null);
    case '2+1':
      return (type: 3, minutes: null, increment: null);
    case '3+0':
      return (type: 4, minutes: null, increment: null);
    case '3+2':
      return (type: 5, minutes: null, increment: null);
    case '5+0':
      return (type: 6, minutes: null, increment: null);
    case '10+0':
      return (type: 8, minutes: null, increment: null);
    case '15+10':
      return (type: 10, minutes: null, increment: null);
    case '30+0':
      return (type: 11, minutes: null, increment: null);
    case TimeControlChoice.unlimitedLabel:
      return (type: 0, minutes: null, increment: null);
    default:
      return (
        type: time.baseMinutes == null ? 0 : 14,
        minutes: time.baseMinutes,
        increment: time.incrementSeconds,
      );
  }
}

BoardUiState _liveBoardUi({
  required GameSnapshot snap,
  required bool flipped,
  String? fenOverride,
  String? promotionSquare,
}) {
  final base = BoardUiMapper.fromSnapshot(snap, flipped: flipped);
  final nextFen = (fenOverride == null || fenOverride.trim().isEmpty)
      ? base.fen
      : fenOverride;
  if (nextFen == base.fen && promotionSquare == null) return base;
  return BoardUiState(
    fen: nextFen,
    boardState: promotionSquare == null
        ? base.boardState
        : BoardState.promotionPending,
    liftedSquare: base.liftedSquare,
    lastMove: base.lastMove,
    guideOverlay: base.guideOverlay,
    errorOverlay: base.errorOverlay,
    setupDiff: base.setupDiff,
    flipped: base.flipped,
    orientation: base.orientation,
    evaluation: base.evaluation,
    whiteTimeMs: base.whiteTimeMs,
    blackTimeMs: base.blackTimeMs,
    capturedWhite: base.capturedWhite,
    capturedBlack: base.capturedBlack,
    promotionSquare: promotionSquare ?? base.promotionSquare,
  );
}

class _ShareResultBar extends StatelessWidget {
  const _ShareResultBar({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      width: double.infinity,
      child: FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: const Icon(Icons.ios_share_rounded),
        label: Text(
          LauncherCopy.of(context).shareResult,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _ConnectActions extends StatelessWidget {
  const _ConnectActions({required this.busy, required this.onPlay});

  final bool busy;
  final Future<void> Function() onPlay;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PressableScale(
          enabled: !busy,
          child: FilledButton.icon(
            onPressed: busy ? null : () => pushBoardDiscoveryRoute(context),
            icon: AnimatedSwitcher(
              duration: AppMotion.resolve(context, AppMotion.crossFade),
              child: busy
                  ? const SizedBox(
                      key: ValueKey('busy'),
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.bluetooth_searching,
                      key: ValueKey('idle'),
                    ),
            ),
            label: Text(busy ? l10n.gameTopConnecting : l10n.gameFindBoard),
          ),
        ),
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: busy ? null : () => unawaited(onPlay()),
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(
            LauncherCopy.of(context).newGame,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _EmptyBoardState extends StatelessWidget {
  const _EmptyBoardState({super.key, required this.busy, required this.onPlay});

  final bool busy;
  final Future<void> Function() onPlay;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0.0, constraints.maxHeight - 48),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainer,
                      borderRadius: BorderRadius.circular(AppTheme.radius + 8),
                    ),
                    child: Icon(Icons.grid_on_rounded,
                        size: 44, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    header: true,
                    child: Text(
                      l10n.uiConnectBoard,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 28),
                  _ConnectActions(busy: busy, onPlay: onPlay),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clock, board, clock in portrait; board beside the strip and two clocks in
/// landscape. The clocks are always visible during a game.
class _TableLayout extends ConsumerWidget {
  const _TableLayout({
    super.key,
    required this.session,
    required this.tier,
    required this.landscape,
  });

  final BoardSessionState session;
  final ConnectionTier tier;
  final bool landscape;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(gameUiNotifierProvider);
    final snap = session.snapshot;
    final status = snap?.status;
    final timer = liveBoardTimer(session);
    // Connecting is a /ws <-> BLE handoff. Keep the clocks running so the
    // board does not flash offline while the position is still on screen.
    final connected = tier != ConnectionTier.offline;
    final finished = status?.isGameFinished == true;
    final whiteToMove =
        !(status?.currentPlayer.toLowerCase().startsWith('b') ?? false);

    ClockFace faceFor(bool white) => resolveClockFace(
          white: white,
          timer: timer,
          connected: connected,
          gameFinished: finished,
          whiteToMoveFallback: whiteToMove,
        );

    final bottomIsWhite = !ui.boardFlipped;
    final pc = ui.puzzleChallenge;
    final puzzle = (pc != null && pc.hasVerifier) ? pc : null;

    Widget board(double side) => SizedBox(
          width: side,
          height: side,
          child: Stack(
            children: [
              _Board(side: side, session: session),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: _BoardNotes(session: session),
              ),
            ],
          ),
        );

    final gameState = status?.gameState.toLowerCase() ?? '';
    final recovery = boardStateOf(snap) == BoardState.errorRecovery ||
        gameState.contains('error_recovery');
    ClockFace shown(bool white) {
      final face = faceFor(white);
      if (!recovery) return face;
      return ClockFace(
        white: face.white,
        state: ClockState.paused,
        remainingMs: face.remainingMs,
        ticking: false,
      );
    }

    List<String> takenBy(bool white) {
      final captured = snap?.captured;
      if (captured == null) return const [];
      return white ? captured.whiteCaptured : captured.blackCaptured;
    }

    void openClock() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const TabletopClockScreen(),
        ),
      );
    }

    final notice = _playNotice(context, snap);
    final eval = ref.watch(moveEvalNotifierProvider);
    final evalLabel = moveEvalSlotLabel(eval, context.l10n);
    final evalColor = eval.lastQuality == null
        ? null
        : MoveQualityScale.color(eval.lastQuality!);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: landscape ? 4 : 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: puzzle == null ? 52 : 0),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6, right: 56),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (puzzle != null) _PuzzleStrip(puzzle: puzzle),
                      if (notice != null) _PlayNotice(text: notice),
                      if (puzzle == null)
                        _SideStrip(
                          face: shown(!bottomIsWhite),
                          captured: takenBy(!bottomIsWhite),
                          onSetTime: openClock,
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, inner) {
                    const readout = 28.0;
                    const barAndGap = 14.0;
                    final side = math.max(
                      0.0,
                      math.min(
                        inner.maxWidth - barAndGap,
                        inner.maxHeight - readout,
                      ),
                    );
                    return Column(
                      children: [
                        StableEvalReadout(
                          key: const Key('game-eval-slot'),
                          label: evalLabel,
                          color: evalColor,
                        ),
                        Expanded(
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                StableEvalBar(
                                  whitePawns: eval.lastEvalWhitePawns,
                                  whiteAtBottom: bottomIsWhite,
                                  height: side,
                                ),
                                const SizedBox(width: 6),
                                board(side),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (puzzle == null)
                _SideStrip(
                  face: shown(bottomIsWhite),
                  captured: takenBy(bottomIsWhite),
                  onSetTime: openClock,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

BoardState? boardStateOf(GameSnapshot? snap) {
  if (snap == null) return null;
  return BoardUiMapper.fromSnapshot(snap).boardState;
}

/// One compact line for `error_recovery` or `setup_required`.
///
/// Same squares, or missing squares, are not phrased as "return the piece
/// from X to X".
String? _playNotice(BuildContext context, GameSnapshot? snap) {
  if (snap == null) return null;
  final state = boardStateOf(snap);
  final gameState = snap.status.gameState.toLowerCase();
  final recovery = state == BoardState.errorRecovery ||
      gameState.contains('error_recovery');
  final setup = state == BoardState.setupRequired ||
      gameState.contains('setup_required');
  if (!recovery && !setup) return null;
  final copy = LauncherCopy.of(context);
  if (!recovery) return copy.alignMarkedSquares;
  final error = snap.status.errorState;
  final invalid = error?.invalidPos?.trim().toLowerCase() ?? '';
  final original = error?.originalPos?.trim().toLowerCase() ?? '';
  if (invalid.isEmpty || original.isEmpty || invalid == original) {
    return copy.alignMarkedSquares;
  }
  return recoveryInstruction(context.l10n, error);
}

class _PlayNotice extends StatelessWidget {
  const _PlayNotice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          key: const ValueKey('error-instruction'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: AppPalette.recovery,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}

class _SideStrip extends StatefulWidget {
  const _SideStrip({
    required this.face,
    required this.captured,
    required this.onSetTime,
  });

  final ClockFace face;
  final List<String> captured;
  final VoidCallback onSetTime;

  @override
  State<_SideStrip> createState() => _SideStripState();
}

class _SideStripState extends State<_SideStrip>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _elapsed = Duration.zero;
  Duration _anchor = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _SideStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.face != widget.face) {
      _retarget(oldWidget.face);
    }
    _sync();
  }

  /// Heartbeats closer than 250 ms keep the local countdown. A larger gap
  /// anchors to the current frame instead of restarting the ticker at zero.
  void _retarget(ClockFace previous) {
    final oldShown = _shownFor(previous);
    final next = widget.face.remainingMs;
    final sameRun = previous.white == widget.face.white &&
        previous.ticking &&
        widget.face.ticking &&
        previous.state == widget.face.state;
    if (sameRun &&
        oldShown != null &&
        next != null &&
        (oldShown - next).abs() < 250) {
      final correction = next - oldShown;
      _anchor = _elapsed - Duration(milliseconds: correction);
      return;
    }
    if (widget.face.ticking && _ticker.isActive) {
      _anchor = _elapsed;
      return;
    }
    _ticker.stop();
    _elapsed = Duration.zero;
    _anchor = Duration.zero;
  }

  void _sync() {
    if (widget.face.ticking) {
      if (!_ticker.isActive) {
        _elapsed = Duration.zero;
        _anchor = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final before = _label(_shown());
    _elapsed = elapsed;
    final ms = _shown();
    if (ms == 0) _ticker.stop();
    if (_label(ms) != before && mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  int? _shown() => _shownFor(widget.face);

  int? _shownFor(ClockFace face) {
    final ms = face.remainingMs;
    if (ms == null || !face.ticking) return ms;
    final late = (_elapsed - _anchor).inMilliseconds;
    return math.max(0, ms - late);
  }

  String _label(int? ms) => ms == null ? '' : formatClockMs(ms);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final face = widget.face;
    final name = face.white ? l10n.clockWhite : l10n.clockBlack;
    final ms = _shown();
    final hasTime = ms != null;
    final onMove = face.state == ClockState.onMove || face.state == ClockState.lowTime;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: face.white ? const Color(0xFFF4F1E8) : const Color(0xFF15171B),
              border: Border.all(color: cs.outline),
            ),
          ),
          const SizedBox(width: 8),
          Text(name, style: theme.textTheme.labelLarge),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              widget.captured.map(_capturedGlyph).where((g) => g.isNotEmpty).join(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, height: 1),
            ),
          ),
          if (hasTime)
            Container(
              height: 24,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _label(ms),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  fontWeight: FontWeight.w700,
                  height: 1,
                  color: face.state == ClockState.lowTime ||
                          face.state == ClockState.flagged
                      ? cs.error
                      : cs.onSurface,
                ),
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onMove)
                  Text(
                    l10n.clockOnMove,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                IconButton(
                  tooltip: l10n.newGameCustomTimeTitle,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  onPressed: widget.onSetTime,
                  icon: Icon(
                    Icons.timer_outlined,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

String _capturedGlyph(String raw) {
  final piece = raw.trim();
  if (piece.isEmpty) return '';
  return switch (piece[0]) {
    'K' => '\u2654',
    'Q' => '\u2655',
    'R' => '\u2656',
    'B' => '\u2657',
    'N' => '\u2658',
    'P' => '\u2659',
    'k' => '\u265A',
    'q' => '\u265B',
    'r' => '\u265C',
    'b' => '\u265D',
    'n' => '\u265E',
    'p' => '\u265F',
    _ => piece[0],
  };
}

class _Board extends ConsumerWidget {
  const _Board({required this.side, required this.session});

  final double side;
  final BoardSessionState session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = session.snapshot;
    if (snap == null) return SizedBox(width: side, height: side);
    final ui = ref.watch(gameUiNotifierProvider);
    final uiN = ref.read(gameUiNotifierProvider.notifier);
    final board = _liveBoardUi(
      snap: snap,
      flipped: ui.boardFlipped,
      fenOverride: uiN.presentationFen(snap),
      promotionSquare: ui.pendingPromotionTo,
    );
    void snack(String msg) {
      if (!context.mounted) return;
      final state = context.findAncestorStateOfType<_GameScreenState>();
      state?._showErrorToast(msg);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: SizedBox(
        width: side,
        height: side,
        child: RepaintBoundary(
          child: BoardView(
            state: board,
            boardStyleRaw: ui.boardStyleRaw,
            hintFrom: ui.hintFrom,
            hintTo: ui.hintTo,
            onSquareTap: (_) => uiN.noteBoardSquareTap(),
            onPromotionSelect: (letter) {
              final pending = ref.read(gameUiNotifierProvider);
              if (pending.pendingPromotionFrom != null) {
                unawaited(uiN.completePromotion(letter, snack));
                return;
              }
              final screen = context.findAncestorStateOfType<_GameScreenState>();
              if (screen != null) {
                unawaited(screen._runBoard(
                  () => ref
                      .read(boardSessionNotifierProvider.notifier)
                      .postPromotionChoice(
                        letter,
                        square: board.promotionSquare,
                      ),
                ));
              }
            },
            onVirtualMove: (from, to) {
              unawaited(uiN.acceptVirtualMove(from, to, session, snack));
            },
          ),
        ),
      ),
    );
  }
}

/// Short-lived notes laid over the bottom edge of the board, so the layout
/// never jumps: preview, history, board messages.
class _BoardNotes extends ConsumerWidget {
  const _BoardNotes({required this.session});

  final BoardSessionState session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(gameUiNotifierProvider);
    final uiN = ref.read(gameUiNotifierProvider.notifier);
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final notes = <Widget>[];

    final puzzleActive = ui.puzzleChallenge?.hasVerifier == true;
    if ((ui.sandboxMode || ui.historyReviewMoveIndex != null) &&
        !puzzleActive) {
      notes.add(_Note(
        icon: ui.sandboxMode ? Icons.visibility_outlined : Icons.history_rounded,
        text: ui.sandboxMode ? l10n.uiPreview : l10n.gameHistory,
        actionTooltip: l10n.gameReturnLive,
        onAction: () {
          if (ui.sandboxMode) {
            uiN.exitSandboxAndRefresh();
          } else {
            uiN.setHistoryReviewIndex(null, session.snapshot);
          }
        },
      ));
    }
    final transient = ui.transientBoardMessage;
    if (transient != null) notes.add(_Note(text: transient));
    final sandboxMsg = ui.sandboxMessage;
    if (sandboxMsg != null) notes.add(_Note(text: sandboxMsg, color: cs.error));

    final duration = AppMotion.resolve(context, AppMotion.stateChange);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppMotion.standardCurve,
      switchOutCurve: AppMotion.reverseCurve,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.15), end: Offset.zero)
              .animate(anim),
          child: child,
        ),
      ),
      child: notes.isEmpty
          ? const SizedBox.shrink(key: ValueKey('none'))
          : Column(
              key: ValueKey(notes.length.toString() +
                  (transient ?? '') +
                  (sandboxMsg ?? '') +
                  ui.sandboxMode.toString() +
                  (ui.historyReviewMoveIndex?.toString() ?? '')),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < notes.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  notes[i],
                ],
              ],
            ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.text,
    this.icon,
    this.color,
    this.actionTooltip,
    this.onAction,
  });

  final String text;
  final IconData? icon;
  final Color? color;
  final String? actionTooltip;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final fg = color ?? cs.onSurface;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: EdgeInsets.fromLTRB(14, 4, onAction == null ? 14 : 2, 4),
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: fg),
              ),
            ),
            if (onAction != null)
              IconButton(
                tooltip: actionTooltip,
                onPressed: onAction,
                icon: const Icon(Icons.undo_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

class _PuzzleStrip extends ConsumerWidget {
  const _PuzzleStrip({required this.puzzle});

  final PuzzleChallengeState puzzle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppTheme.radius + 4),
      ),
      child: Row(
        children: [
          Icon(Icons.extension_outlined, color: cs.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              puzzle.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${puzzle.playedUci.length}/${puzzle.solverPlies}',
            style: theme.textTheme.titleSmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            tooltip: l10n.gameReturnLive,
            onPressed: () =>
                ref.read(gameUiNotifierProvider.notifier).returnToLiveGame(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}
