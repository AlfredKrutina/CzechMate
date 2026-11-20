import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_navigation.dart';
import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/board_timer_state.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/models/puzzle_challenge_state.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/board_action_feedback.dart';
import '../../core/utils/fen_from_board.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/matrix_guard_banner.dart';
import '../../core/widgets/network_status_banners.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/widgets/session_error_panel.dart';
import '../../l10n/app_localizations.dart';
import '../analysis/move_eval_notifier.dart';
import '../board_ui/board_ui_mapper.dart';
import '../board_ui/board_ui_state.dart';
import '../clock/tabletop_clock_screen.dart';
import '../coach/ai_coach_sheet.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../share/share_from_snapshot.dart';
import 'board/board_view.dart';
import 'controls/game_more_sheet.dart';
import 'controls/player_clock.dart';
import 'controls/resign_action.dart';
import 'widgets/focus_game_dock.dart';
import 'widgets/game_launcher.dart';
import 'widgets/launcher_copy.dart';
import 'widgets/time_control_picker.dart';
import 'live_activity_session_listener.dart';
import 'report/game_end_report_screen.dart';
import 'state/game_ui_notifier.dart';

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

ConnectionTier connectionTierOf(BoardSessionState s) {
  if (s.transport == BoardTransport.none) return ConnectionTier.offline;
  if (s.busy) return ConnectionTier.connecting;
  if (s.transport == BoardTransport.mock) return ConnectionTier.live;

  final transportSessionAlive = s.pollingActive ||
      (s.transport == BoardTransport.ble && s.bleGattConnected);
  if (!transportSessionAlive) return ConnectionTier.offline;

  final staleLimit = s.transport == BoardTransport.ble
      ? const Duration(seconds: 300)
      : const Duration(seconds: 55);
  final now = DateTime.now();
  final last = _lastVerifiedBoardInteraction(s);

  if (last != null) {
    if (now.difference(last) <= staleLimit) return ConnectionTier.live;
    if (s.transport == BoardTransport.ble && s.bleGattConnected) {
      return ConnectionTier.live;
    }
    return ConnectionTier.offline;
  }

  final started = s.transportStartedAt;
  if (started != null &&
      now.difference(started) <= const Duration(seconds: 55)) {
    return ConnectionTier.connecting;
  }
  if (s.transport == BoardTransport.ble && s.bleGattConnected) {
    return ConnectionTier.live;
  }
  return ConnectionTier.offline;
}

class GameScreen extends ConsumerStatefulWidget {
  const GameScreen({super.key});

  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen> {
  bool _hintBusy = false;
  bool _engineBusy = false;
  String? _engineSeenKey;
  GameLaunchConfig _launch = const GameLaunchConfig();

  Future<void> _requestHint(
      BoardSessionState session, GameUiNotifier uiN) async {
    final snap = session.snapshot;
    if (snap == null || _hintBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _hintBusy = true);
    try {
      final prefs = ref.read(prefsRepositoryProvider);
      final depth = prefs.hintDepth.clamp(1, 18);
      final fen = fenFromSnapshot(snap);
      final best = await ref
          .read(stockfishApiClientProvider)
          .fetchBestMove(fen, depth: depth);
      uiN.showHintOverlay(best.from, best.to);
      if (session.transport == BoardTransport.wifi ||
          session.transport == BoardTransport.ble) {
        await ref
            .read(boardSessionNotifierProvider.notifier)
            .postHintMove(from: best.from, to: best.to);
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        l10n.gameHintFailed(userFacingErrorSummary(l10n, e)),
        errorStyle: true,
      );
    } finally {
      if (mounted) setState(() => _hintBusy = false);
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
      showAppSnackBar(
        context,
        context.l10n.newGameConnectFirstSnack,
        errorStyle: true,
      );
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
      showAppSnackBar(
        context,
        context.l10n.newGameErrorSnack(userFacingErrorSummary(context.l10n, e)),
        errorStyle: true,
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
    await runBoardCommandWithSnackBar(
      context,
      () => ref.read(boardSessionNotifierProvider.notifier).postUndo(),
    );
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
    await runBoardCommandWithSnackBar(
      context,
      () => ref.read(boardSessionNotifierProvider.notifier).postDraw(),
      successMessage: LauncherCopy.of(context).drawSent,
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
    final key = '${snap.history.moves.length}|${snap.status.currentPlayer}';
    if (_engineSeenKey == key) return;
    _engineBusy = true;
    _engineSeenKey = key;
    try {
      final depth = math
          .max(2, math.min(12, ((config.stockfishElo - 400) / 200).round()));
      final best = await ref.read(stockfishApiClientProvider).fetchBestMove(
            fenFromSnapshot(snap),
            depth: depth,
          );
      if (!mounted) return;
      await ref.read(boardSessionNotifierProvider.notifier).postRemoteMove(
            best.from,
            best.to,
          );
    } catch (e) {
      _engineSeenKey = null;
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.l10n.gameHintFailed(userFacingErrorSummary(context.l10n, e)),
        errorStyle: true,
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

    ref.listen(moveEvalNotifierProvider, (prev, next) {
      if (!ref.read(prefsRepositoryProvider).moveEvaluationEnabled) return;
      if (next.lastBusy) return;
      final msg = next.lastMessage;
      if (msg == null || msg.isEmpty) return;
      final completedRun = prev?.lastBusy == true && next.lastBusy == false;
      final newText = prev?.lastMessage != next.lastMessage;
      if (!completedRun && !newText) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        showAppSnackBar(context, msg, duration: const Duration(seconds: 6));
      });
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
    final session = ref.watch(boardSessionNotifierProvider);
    final tier = connectionTierOf(session);
    final hasBoard = session.snapshot != null;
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
            final strip = _StatusStrip(
              session: session,
              tier: tier,
              hintBusy: _hintBusy,
              onHint: () => _requestHint(
                session,
                ref.read(gameUiNotifierProvider.notifier),
              ),
              onMore: () => showGameMoreSheet(context),
            );
            final stripOnTop = !landscape || !hasBoard;

            return Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const LiveActivitySessionListener(),
                    if (stripOnTop) strip,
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
                                strip: stripOnTop ? null : strip,
                              )
                            : _EmptyBoardState(
                                key: const ValueKey('empty'),
                                busy: session.busy,
                                onPlay: _openLauncher,
                              ),
                      ),
                    ),
                    if (hasBoard && finished && session.snapshot != null)
                      _ShareResultBar(
                        onPressed: () => _openShare(session.snapshot!),
                      ),
                    if (hasBoard)
                      FocusGameDock(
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
                          final timer =
                              session.snapshot?.clock ?? session.timer;
                          final paused = timer?.gamePaused ?? false;
                          final commands =
                              ref.read(boardSessionNotifierProvider.notifier);
                          unawaited(runBoardCommandWithSnackBar(
                            context,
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
                  right: 4,
                  top: 52,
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

/// One quiet row: connection glyph, time control, then pause / hint / more as
/// icons. Status text stays behind a tap.
class _StatusStrip extends ConsumerWidget {
  const _StatusStrip({
    required this.session,
    required this.tier,
    required this.hintBusy,
    required this.onHint,
    required this.onMore,
  });

  final BoardSessionState session;
  final ConnectionTier tier;
  final bool hintBusy;
  final VoidCallback onHint;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final snap = session.snapshot;
    final BoardTimerState? timer = snap?.clock ?? session.timer;
    final connected = tier == ConnectionTier.live;
    final paused = timer?.gamePaused ?? false;
    final canToggleClock = connected &&
        timer != null &&
        timer.isTimeControlEnabled &&
        snap?.status.isGameFinished != true &&
        !timer.timeExpired;
    final sessionN = ref.read(boardSessionNotifierProvider.notifier);
    final fade = AppMotion.resolve(context, AppMotion.crossFade);

    final timeControl = (timer != null && timer.isTimeControlEnabled)
        ? '${(timer.config.initialTimeMs / 60000).round()}+${(timer.config.incrementMs / 1000).round()}'
        : null;

    Widget iconAction({
      required String tooltip,
      required Widget icon,
      required VoidCallback? onPressed,
    }) {
      return PressableScale(
        pressedScale: 0.88,
        enabled: onPressed != null,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: icon,
        ),
      );
    }

    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            Flexible(
              child: _ConnectionButton(session: session, tier: tier),
            ),
            if (snap?.status.matrixGuardActive == true)
              iconAction(
                tooltip: l10n.gameMatrixGuardTitle,
                onPressed: () {
                  final shot = snap;
                  if (shot == null) return;
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => Dialog(
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      child: MatrixGuardBanner(snapshot: shot),
                    ),
                  );
                },
                icon: Icon(Icons.grid_on_outlined, color: cs.error),
              ),
            if (timeControl != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  timeControl,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            const Spacer(),
            if (snap != null) ...[
              iconAction(
                tooltip: paused ? l10n.gameBarResume : l10n.gamePauseClock,
                onPressed: canToggleClock
                    ? () => runBoardCommandWithSnackBar(
                          context,
                          paused
                              ? sessionN.postTimerResume
                              : sessionN.postTimerPause,
                        )
                    : null,
                icon: AnimatedSwitcher(
                  duration: fade,
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.8, end: 1.0).animate(a),
                      child: c,
                    ),
                  ),
                  child: Icon(
                    paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    key: ValueKey(paused),
                  ),
                ),
              ),
              iconAction(
                tooltip: l10n.gameHint,
                onPressed: hintBusy ? null : onHint,
                icon: AnimatedSwitcher(
                  duration: fade,
                  child: hintBusy
                      ? SizedBox(
                          key: const ValueKey('busy'),
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: l10n.gameHintThinking,
                          ),
                        )
                      : const Icon(
                          Icons.lightbulb_outline_rounded,
                          key: ValueKey('idle'),
                        ),
                ),
              ),
              iconAction(
                tooltip: l10n.gameBarMore,
                onPressed: onMore,
                icon: const Icon(Icons.more_horiz_rounded),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Transport glyph only. Status text opens after a tap so the strip does not
/// reflow the board.
class _ConnectionButton extends ConsumerWidget {
  const _ConnectionButton({required this.session, required this.tier});

  final BoardSessionState session;
  final ConnectionTier tier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final none = session.transport == BoardTransport.none;
    final demo = session.transport == BoardTransport.mock;
    final error = session.lastError;
    final (IconData icon, Color color, String? word) = switch (tier) {
      ConnectionTier.connecting => (
          Icons.sync_rounded,
          cs.onSurfaceVariant,
          l10n.gameTopConnecting,
        ),
      ConnectionTier.offline when none && error == null => (
          Icons.link_off_rounded,
          cs.onSurfaceVariant,
          null,
        ),
      ConnectionTier.offline => (
          Icons.link_off_rounded,
          cs.error,
          l10n.gameTopNotResponding,
        ),
      ConnectionTier.live => (
          switch (session.transport) {
            BoardTransport.wifi => Icons.wifi_rounded,
            BoardTransport.ble => Icons.bluetooth_rounded,
            _ => Icons.smart_toy_outlined,
          },
          error == null ? cs.onSurfaceVariant : cs.error,
          null,
        ),
    };

    final tooltip = [
      if (demo) l10n.uiDemo,
      word,
      if (error != null) l10n.lastErrorTitle,
      l10n.gameTopBoardTooltip,
    ].whereType<String>().join(' · ');

    return Tooltip(
      message: tooltip,
      child: PressableScale(
        pressedScale: 0.94,
        child: TextButton(
          onPressed: () => _onPressed(context, ref, word: word, error: error),
          style: TextButton.styleFrom(
            foregroundColor: color,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: AnimatedSwitcher(
            duration: AppMotion.resolve(context, AppMotion.crossFade),
            switchInCurve: AppMotion.standardCurve,
            switchOutCurve: AppMotion.reverseCurve,
            child: Icon(icon, key: ValueKey(icon), size: 20, color: color),
          ),
        ),
      ),
    );
  }

  void _onPressed(
    BuildContext context,
    WidgetRef ref, {
    required String? word,
    required Object? error,
  }) {
    final quiet = tier == ConnectionTier.live && error == null;
    if (quiet || (word == null && error == null)) {
      pushBoardDiscoveryRoute(context);
      return;
    }

    final l10n = context.l10n;
    final devMode = ref.read(prefsRepositoryProvider).developerModeUnlocked;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(word ?? l10n.lastErrorTitle),
        content: error == null
            ? null
            : SizedBox(
                width: math.min(420, MediaQuery.sizeOf(ctx).width - 96),
                child: SessionErrorPanel(
                  error: error,
                  title: l10n.lastErrorTitle,
                  devMode: devMode,
                  compact: true,
                ),
              ),
        actions: [
          if (error != null)
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                ref.read(boardSessionNotifierProvider.notifier).refreshNow();
              },
              child: Text(l10n.uiRetry),
            ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              pushBoardDiscoveryRoute(context);
            },
            child: Text(l10n.gameFindBoard),
          ),
        ],
      ),
    );
  }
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
  final timer = snap.clock ?? session.timer;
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: SizedBox(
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
      ),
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
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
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
                  PressableScale(
                    enabled: !busy,
                    child: FilledButton.icon(
                      onPressed:
                          busy ? null : () => pushBoardDiscoveryRoute(context),
                      icon: AnimatedSwitcher(
                        duration:
                            AppMotion.resolve(context, AppMotion.crossFade),
                        child: busy
                            ? const SizedBox(
                                key: ValueKey('busy'),
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.bluetooth_searching,
                                key: ValueKey('idle')),
                      ),
                      label: Text(
                          busy ? l10n.gameTopConnecting : l10n.gameFindBoard),
                    ),
                  ),
                  const SizedBox(height: 12),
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
    this.strip,
  });

  final BoardSessionState session;
  final ConnectionTier tier;
  final bool landscape;
  final Widget? strip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(gameUiNotifierProvider);
    final snap = session.snapshot;
    final status = snap?.status;
    final timer = snap?.clock ?? session.timer;
    final connected = tier == ConnectionTier.live;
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

    Widget clockColumn() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (strip != null) strip!,
          if (puzzle != null) ...[
            _PuzzleStrip(puzzle: puzzle),
            const Spacer(),
          ] else ...[
            Expanded(
              child: PlayerClock(
                face: faceFor(!bottomIsWhite),
                compact: true,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: PlayerClock(
                face: faceFor(bottomIsWhite),
                compact: true,
              ),
            ),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        if (landscape) {
          final byWidth = math.min(
            c.maxWidth * 0.55,
            math.max(0.0, c.maxWidth - 16),
          );
          final fitted = math.max(
            200.0,
            math.min(c.maxHeight - 16, byWidth),
          );
          final natural = math.min(
            math.max(200.0, byWidth),
            math.max(0.0, c.maxWidth - 16),
          );
          final overflows = natural + 16 > c.maxHeight;
          final side = overflows ? natural : fitted;
          final row = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              board(side),
              const SizedBox(width: 16),
              Expanded(child: clockColumn()),
            ],
          );
          return SafeArea(
            top: false,
            left: false,
            child: overflows
                ? SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
                    child: SizedBox(height: side, child: row),
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
                    child: row,
                  ),
          );
        }

        final viewport = c.maxHeight.isFinite ? c.maxHeight : 0.0;
        final side = math.max(
          0.0,
          math.min(c.maxWidth, 720.0) - 24,
        );
        // Clocks use minHeight 112; reserve a little more so a flagged label
        // does not overflow the fitted layout.
        const clockReserve = 144.0;
        final headerReserve = puzzle != null ? 120.0 : clockReserve;
        final tailReserve = puzzle != null ? 0.0 : clockReserve;
        final needed = headerReserve + 8 + side + (tailReserve == 0 ? 0 : 8 + tailReserve) + 8;
        final overflows = needed > viewport;

        final column = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: overflows || puzzle != null
              ? MainAxisAlignment.start
              : MainAxisAlignment.spaceBetween,
          children: [
            if (puzzle != null)
              _PuzzleStrip(puzzle: puzzle)
            else
              PlayerClock(face: faceFor(!bottomIsWhite)),
            const SizedBox(height: 8),
            if (!overflows && puzzle != null)
              Expanded(child: Center(child: board(side)))
            else
              Center(child: board(side)),
            if (puzzle == null) ...[
              const SizedBox(height: 8),
              PlayerClock(face: faceFor(bottomIsWhite)),
            ],
          ],
        );

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: overflows
                ? SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: column,
                  )
                : SizedBox(
                    height: viewport,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: column,
                    ),
                  ),
          ),
        );
      },
    );
  }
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
      showAppSnackBar(context, msg, errorStyle: true);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: SizedBox(
        width: side,
        height: side,
        child: RepaintBoundary(
          child: BoardView(
            state: board,
            onSquareTap: (_) => uiN.noteBoardSquareTap(),
            onPromotionSelect: (letter) {
              final pending = ref.read(gameUiNotifierProvider);
              if (pending.pendingPromotionFrom != null) {
                unawaited(uiN.completePromotion(letter, snack));
                return;
              }
              unawaited(runBoardCommandWithSnackBar(
                context,
                () => ref.read(boardSessionNotifierProvider.notifier).postPromotionChoice(
                      letter,
                      square: board.promotionSquare,
                    ),
              ));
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
