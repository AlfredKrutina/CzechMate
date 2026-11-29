import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/localization/context_l10n.dart';
import '../../core/models/board_timer_state.dart';
import '../../core/models/game_status_models.dart';
import '../../core/theme/app_theme.dart';
import '../analysis/move_eval_notifier.dart';
import '../analysis/move_eval_slot.dart';
import '../analysis/move_quality.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../game/widgets/launcher_copy.dart';

/// Screen wakelock. The default talks to [WakelockPlus]; tests inject a fake.
abstract class TabletopWakelock {
  /// Creates a `TabletopWakelock`.
  ///
  /// Can be a compile-time constant when every argument is constant.
  const TabletopWakelock();

  /// Enables.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller.
  Future<void> enable();

  /// Disables.
  ///
  /// Returns `Future<void>`. Asynchronous. The future completes when the work
  /// finishes, and uncaught errors propagate to the caller.
  Future<void> disable();
}

/// Enables the real wakelock and swallows missing plugins (tests, desktop).
class WakelockPlusGate extends TabletopWakelock {
  /// Creates a `WakelockPlusGate`.
  ///
  /// Can be a compile-time constant when every argument is constant.
  const WakelockPlusGate();

  /// Enables.
  /// finishes, and uncaught errors propagate to the caller.
  @override
  Future<void> enable() => _guard(WakelockPlus.enable);

  /// Disables.
  /// finishes, and uncaught errors propagate to the caller.
  @override
  Future<void> disable() => _guard(WakelockPlus.disable);

  Future<void> _guard(Future<void> Function() op) async {
    try {
      await op();
    } catch (error) {
      debugPrint('tabletop wakelock skipped: $error');
    }
  }
}

/// How loud the remaining time should look.
enum TabletopPressure { calm, amber, crimson }

/// One sample of the clock, either from the board or from an offline game.
@immutable
class TabletopClockFeed {
  /// Creates a `TabletopClockFeed`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [whiteMs],
  /// [blackMs], [whiteToMove], [moveCount], [connected], [paused], and 3 more
  /// arguments.
  const TabletopClockFeed({
    required this.whiteMs,
    required this.blackMs,
    required this.whiteToMove,
    required this.moveCount,
    required this.connected,
    required this.paused,
    required this.expired,
    required this.ticking,
    this.sampledAt,
    this.timeControlEnabled = true,
    this.recoveryPause = false,
  });

  /// The white in milliseconds.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int whiteMs;
  /// The black in milliseconds.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int blackMs;
  /// The white to move.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool whiteToMove;
  /// The move count.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int moveCount;
  /// The connected.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool connected;
  /// The paused.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool paused;
  /// The expired.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool expired;
  /// The ticking.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool ticking;

  /// Wall time of the board sample. Local tenths count down from here.
  final DateTime? sampledAt;

  /// False when the board has no time control, so `0:00.0` is not a flag.
  final bool timeControlEnabled;

  /// `error_recovery` / `paused_by_error_recovery` holds the clock.
  final bool recoveryPause;

  @override
  bool operator ==(Object other) =>
      other is TabletopClockFeed &&
      other.whiteMs == whiteMs &&
      other.blackMs == blackMs &&
      other.whiteToMove == whiteToMove &&
      other.moveCount == moveCount &&
      other.connected == connected &&
      other.paused == paused &&
      other.expired == expired &&
      other.ticking == ticking &&
      other.timeControlEnabled == timeControlEnabled &&
      other.recoveryPause == recoveryPause;

  /// The hash code.
  ///
  /// Returns `int`.
  @override
  int get hashCode => Object.hash(
        whiteMs,
        blackMs,
        whiteToMove,
        moveCount,
        connected,
        paused,
        expired,
        ticking,
        timeControlEnabled,
        recoveryPause,
      );
}

/// Amber below 30 s, crimson below 10 s. Exact thresholds stay calm / amber.
TabletopPressure tabletopPressureForMs(int ms) {
  final clamped = math.max(0, ms);
  if (clamped < 10000) return TabletopPressure.crimson;
  if (clamped < 30000) return TabletopPressure.amber;
  return TabletopPressure.calm;
}

/// `m:ss` above 20 s, `m:ss.t` below (`0:14.8`). Hours use `h:mm:ss`.
String formatTabletopMs(int ms) {
  final clamped = math.max(0, ms);
  if (clamped < 20000) {
    final tenths = clamped ~/ 100;
    final minutes = tenths ~/ 600;
    final seconds = (tenths ~/ 10) % 60;
    final tenth = tenths % 10;
    return '$minutes:${seconds.toString().padLeft(2, '0')}.$tenth';
  }
  final totalSeconds = clamped ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

/// Time since the last board sample: age already elapsed when the sample was
/// applied, plus frames since that anchor. Frame time is what `pump` advances.
Duration tabletopElapsed({
  required Duration frameNow,
  required Duration anchorFrame,
  required Duration sampleLag,
}) {
  final frameDelta = frameNow - anchorFrame;
  final elapsed = sampleLag + (frameDelta.isNegative ? Duration.zero : frameDelta);
  return elapsed.isNegative ? Duration.zero : elapsed;
}

/// Remaining time after [elapsed]. Paused and idle clocks stay on [sampleMs].
int interpolateTabletopMs({
  required int sampleMs,
  required Duration elapsed,
  required bool counting,
}) {
  final base = math.max(0, sampleMs);
  if (!counting) return base;
  final delta = elapsed.inMilliseconds;
  if (delta <= 0) return base;
  return math.max(0, base - delta);
}

/// Clock sample from a [GameStatus] and the optional millisecond timer.
///
/// Remaining time comes only from [timer]. `white_time` / `black_time` on the
/// status are accumulated think time (`white_time_total`), not time left.
/// Until a timer or snapshot clock arrives the feed stays at 0 with
/// [TabletopClockFeed.timeControlEnabled] false. The side to move prefers the
/// timer when the board sent one, otherwise [GameStatus.currentPlayer].
TabletopClockFeed? tabletopFeedFromStatus({
  GameStatus? status,
  BoardTimerState? timer,
  bool connected = false,
  DateTime? sampledAt,
}) {
  if (status == null && timer == null) return null;
  final whiteMs = timer?.whiteTimeMs ?? 0;
  final blackMs = timer?.blackTimeMs ?? 0;
  final whiteToMove = timer?.isWhiteTurn ??
      status!.currentPlayer.toLowerCase().startsWith('w');
  final paused = timer?.gamePaused ??
      status!.gameState.toLowerCase() == 'paused';
  final expired = timer?.timeExpired ?? false;
  final finished = status?.isGameFinished ?? false;
  final gameState = status?.gameState.toLowerCase() ?? '';
  final recovery = status?.boardRuntime == BoardRuntimeState.errorRecovery ||
      status?.isErrorRecoveryActive == true ||
      gameState.contains('error_recovery');
  final enabled = timer?.isTimeControlEnabled ?? false;
  final ticking = timer != null
      ? timer.timerRunning && !timer.gamePaused && !timer.timeExpired && !recovery
      : status!.isTimerRunning && !paused && !finished && !recovery;
  return TabletopClockFeed(
    whiteMs: math.max(0, whiteMs),
    blackMs: math.max(0, blackMs),
    whiteToMove: whiteToMove,
      moveCount: math.max(
        status?.moveCount ?? 0,
        timer?.totalMoves ?? 0,
      ),
    connected: connected,
    paused: paused || recovery,
    expired: expired && !recovery,
    ticking: ticking && !finished,
    sampledAt: sampledAt,
    timeControlEnabled: enabled,
    recoveryPause: recovery,
  );
}

/// Live sample from [BoardSessionNotifier]'s state.
TabletopClockFeed? tabletopFeedFromSession(BoardSessionState session) {
  return tabletopFeedFromStatus(
    status: session.snapshot?.status,
    timer: session.timer ?? session.snapshot?.clock,
    connected: session.transport != BoardTransport.none,
    sampledAt: session.snapshotReceivedAt,
  );
}

/// Full-screen split clock for the phone lying next to the board.
///
/// Pass [status] / [timer] to follow a snapshot, leave both null with
/// [offline] false to watch [boardSessionNotifierProvider], or set [offline]
/// for a standalone clock with no board.
class TabletopClockScreen extends StatelessWidget {
  /// Creates a `TabletopClockScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [offline],
  /// [status], [timer], [boardConnected], [initialWhite], and 5 more arguments.
  const TabletopClockScreen({
    super.key,
    this.offline = false,
    this.status,
    this.timer,
    this.boardConnected = false,
    this.initialWhite = const Duration(minutes: 5),
    this.initialBlack = const Duration(minutes: 5),
    this.whiteStarts = true,
    this.initiallyRunning = true,
    this.onBack,
    this.wakelock = const WakelockPlusGate(),
    this.evalLabelOverride,
  });

  /// The offline.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool offline;
  /// The status.
  ///
  /// Final field. The value is fixed after initialization. Type `GameStatus?`.
  final GameStatus? status;
  /// The timer.
  ///
  /// Final field. The value is fixed after initialization. Type `BoardTimerState?`.
  final BoardTimerState? timer;
  /// The board connected.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool boardConnected;
  /// The initial white.
  ///
  /// Final field. The value is fixed after initialization. Type `Duration`.
  final Duration initialWhite;
  /// The initial black.
  ///
  /// Final field. The value is fixed after initialization. Type `Duration`.
  final Duration initialBlack;
  /// The white starts.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool whiteStarts;
  /// The initially running.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool initiallyRunning;
  /// The on back.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onBack;
  /// The wakelock.
  ///
  /// Final field. The value is fixed after initialization. Type `TabletopWakelock`.
  final TabletopWakelock wakelock;

  /// Replaces the live evaluation line. Tests use this to pin the slot text.
  final String? evalLabelOverride;

  bool get _followSession => !offline && status == null && timer == null;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    if (_followSession) {
      return _BoardLinkedTabletop(
        initialWhite: initialWhite,
        initialBlack: initialBlack,
        whiteStarts: whiteStarts,
        initiallyRunning: initiallyRunning,
        onBack: onBack,
        wakelock: wakelock,
        evalLabelOverride: evalLabelOverride,
      );
    }
    final feed = (status != null || timer != null)
        ? tabletopFeedFromStatus(
            status: status,
            timer: timer,
            connected: boardConnected,
          )
        : null;
    return _TabletopClock(
      feed: feed,
      initialWhite: initialWhite,
      initialBlack: initialBlack,
      whiteStarts: whiteStarts,
      initiallyRunning: initiallyRunning,
      onBack: onBack,
      wakelock: wakelock,
      evalLabel: evalLabelOverride ?? '—',
    );
  }
}

class _BoardLinkedTabletop extends ConsumerWidget {
  const _BoardLinkedTabletop({
    required this.initialWhite,
    required this.initialBlack,
    required this.whiteStarts,
    required this.initiallyRunning,
    required this.onBack,
    required this.wakelock,
    this.evalLabelOverride,
  });

  final Duration initialWhite;
  final Duration initialBlack;
  final bool whiteStarts;
  final bool initiallyRunning;
  final VoidCallback? onBack;
  final TabletopWakelock wakelock;
  final String? evalLabelOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = tabletopFeedFromSession(ref.watch(boardSessionNotifierProvider));
    final eval = ref.watch(moveEvalNotifierProvider);
    final liveLabel = moveEvalSlotLabel(eval, context.l10n);
    final liveColor = eval.lastQuality == null
        ? null
        : MoveQualityScale.color(eval.lastQuality!);
    return _TabletopClock(
      feed: feed,
      initialWhite: initialWhite,
      initialBlack: initialBlack,
      whiteStarts: whiteStarts,
      initiallyRunning: initiallyRunning,
      onBack: onBack,
      wakelock: wakelock,
      evalLabel: evalLabelOverride ?? liveLabel,
      evalColor: liveColor,
      onApplyTime: (type, {int? minutes, int? increment}) {
        return ref
            .read(boardSessionNotifierProvider.notifier)
            .startNewGameWithTimeControl(
              type: type,
              customMinutes: minutes,
              customIncrement: increment,
            );
      },
      onPauseChanged: (paused) {
        if (!context.mounted) return Future<void>.value();
        final notifier = ref.read(boardSessionNotifierProvider.notifier);
        return paused ? notifier.postTimerPause() : notifier.postTimerResume();
      },
    );
  }
}

class _TabletopClock extends StatefulWidget {
  const _TabletopClock({
    required this.feed,
    required this.initialWhite,
    required this.initialBlack,
    required this.whiteStarts,
    required this.initiallyRunning,
    required this.onBack,
    required this.wakelock,
    required this.evalLabel,
    this.evalColor,
    this.onPauseChanged,
    this.onApplyTime,
  });

  final TabletopClockFeed? feed;
  final Duration initialWhite;
  final Duration initialBlack;
  final bool whiteStarts;
  final bool initiallyRunning;
  final VoidCallback? onBack;
  final TabletopWakelock wakelock;
  final String evalLabel;
  final Color? evalColor;
  final Future<void> Function(bool paused)? onPauseChanged;

  /// Sends a time control to the board. Null on a standalone clock.
  final Future<void> Function(
    int type, {
    int? minutes,
    int? increment,
  })? onApplyTime;

  @override
  State<_TabletopClock> createState() => _TabletopClockState();
}

class _TabletopClockState extends State<_TabletopClock>
    with TickerProviderStateMixin {
  static const _crimson = Color(0xFF8E1528);
  static const _crimsonHot = Color(0xFFC7364A);
  static const _inactiveOpacity = 0.58;

  late final Ticker _ticker;
  late final AnimationController _pulse;
  Duration _elapsed = Duration.zero;
  Duration _anchorFrame = Duration.zero;
  Duration _sampleLag = Duration.zero;

  late int _whiteMs;
  late int _blackMs;
  late bool _whiteActive;
  late bool _paused;
  bool _boardTicking = true;
  bool _expired = false;
  bool _connected = false;
  int _moveCount = 0;
  bool _holdingTurn = false;
  bool _hasBoardSample = false;
  bool _boardTurn = true;
  bool? _pauseHold;
  bool _lowTimeHapticSent = false;
  bool _wantPulse = false;
  bool _pulseQueued = false;
  late bool _manualTouch;
  bool _timeControlEnabled = true;
  bool _recoveryPause = false;
  String _preset = '5+0';
  int _customMinutes = 10;
  int _customIncrement = 0;
  String? _setupError;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _ticker = createTicker(_onTick);
    _manualTouch = widget.feed == null;
    _timeControlEnabled = widget.initialWhite > Duration.zero ||
        widget.initialBlack > Duration.zero;
    _whiteMs = math.max(0, widget.initialWhite.inMilliseconds);
    _blackMs = math.max(0, widget.initialBlack.inMilliseconds);
    _whiteActive = widget.whiteStarts;
    _paused = !widget.initiallyRunning;
    final feed = widget.feed;
    if (feed != null) _applyFeed(feed);
    _syncTicker();
    unawaited(_setWakelock(true));
  }

  @override
  void didUpdateWidget(covariant _TabletopClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final feed = widget.feed;
    if (feed != oldWidget.feed) {
      if (feed == null) {
        _connected = false;
        _boardTicking = false;
        if (_ticker.isActive) _ticker.stop();
      } else {
        _applyFeed(feed);
      }
    } else if (feed == null && _offlineSeedChanged(oldWidget)) {
      _reseedOffline();
    }
    _syncTicker();
  }

  bool _offlineSeedChanged(_TabletopClock oldWidget) {
    return widget.initialWhite != oldWidget.initialWhite ||
        widget.initialBlack != oldWidget.initialBlack ||
        widget.whiteStarts != oldWidget.whiteStarts ||
        widget.initiallyRunning != oldWidget.initiallyRunning;
  }

  void _reseedOffline() {
    if (_ticker.isActive) _ticker.stop();
    _elapsed = Duration.zero;
    _anchorFrame = Duration.zero;
    _sampleLag = Duration.zero;
    _whiteMs = math.max(0, widget.initialWhite.inMilliseconds);
    _blackMs = math.max(0, widget.initialBlack.inMilliseconds);
    _whiteActive = widget.whiteStarts;
    _paused = !widget.initiallyRunning;
    _boardTicking = true;
    _expired = false;
    _timeControlEnabled = widget.initialWhite > Duration.zero ||
        widget.initialBlack > Duration.zero;
    _recoveryPause = false;
    _connected = false;
    _moveCount = 0;
    _holdingTurn = false;
    _hasBoardSample = false;
    _pauseHold = null;
    _lowTimeHapticSent = false;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _pulse.dispose();
    unawaited(_setWakelock(false));
    super.dispose();
  }

  Future<void> _setWakelock(bool enabled) async {
    try {
      if (enabled) {
        await widget.wakelock.enable();
      } else {
        await widget.wakelock.disable();
      }
    } catch (error) {
      debugPrint('tabletop wakelock skipped: $error');
    }
  }

  bool get _manualRunning =>
      _manualTouch && !_paused && !_expired && _timeControlEnabled && !_showSetup;

  bool get _showRecoveryWarning => _recoveryPause && !_manualRunning;

  void _applyFeed(TabletopClockFeed feed) {
    if (_manualRunning) {
      _connected = feed.connected;
      _recoveryPause = feed.recoveryPause;
      _moveCount = feed.moveCount;
      _boardTicking = true;
      if (_displayMs(_whiteActive) >= 10000) _lowTimeHapticSent = false;
      return;
    }
    final advanced = _hasBoardSample &&
        (feed.moveCount != _moveCount || feed.whiteToMove != _boardTurn);
    final samePhase = _hasBoardSample &&
        feed.ticking == _boardTicking &&
        feed.paused == _paused &&
        feed.whiteToMove == _boardTurn &&
        feed.expired == _expired;
    final driftMs = _hasBoardSample ? _sampleDriftMs(feed) : 1 << 30;
    final keepLocal = samePhase && driftMs < 250;

    _hasBoardSample = true;
    _boardTurn = feed.whiteToMove;
    _connected = feed.connected;
    _timeControlEnabled = feed.timeControlEnabled;
    _recoveryPause = feed.recoveryPause;
    _expired = feed.expired && !feed.recoveryPause;
    _boardTicking = feed.ticking && !feed.expired && !feed.recoveryPause;
    _moveCount = feed.moveCount;
    if (!keepLocal) {
      _whiteMs = math.max(0, feed.whiteMs);
      _blackMs = math.max(0, feed.blackMs);
      // Current ticker frame, not Duration.zero. Zeroing elapsed restarts
      // the ticker and subtracts sample lag a second time.
      _anchorFrame = _elapsed;
      _sampleLag = _lagSince(feed.sampledAt);
    }
    if (!_holdingTurn || advanced) {
      _whiteActive = feed.whiteToMove;
      _holdingTurn = false;
    }
    if (feed.recoveryPause && !_manualTouch) {
      _paused = true;
      _pauseHold = null;
    } else if (_pauseHold == null) {
      _paused = feed.paused;
    } else if (feed.paused == _pauseHold) {
      _pauseHold = null;
    }
    if (_displayMs(_whiteActive) >= 10000) _lowTimeHapticSent = false;
  }

  int _sampleDriftMs(TabletopClockFeed feed) {
    final whiteSample = feed.whiteMs < 0 ? 0 : feed.whiteMs;
    final blackSample = feed.blackMs < 0 ? 0 : feed.blackMs;
    final whiteDrift = (_displayMs(true) - whiteSample).abs();
    final blackDrift = (_displayMs(false) - blackSample).abs();
    return whiteDrift > blackDrift ? whiteDrift : blackDrift;
  }

  bool get _counting =>
      !_paused && !_expired && _boardTicking && _storedActiveMs > 0;

  int get _storedActiveMs => _whiteActive ? _whiteMs : _blackMs;

  Duration _lagSince(DateTime? sampledAt) {
    if (sampledAt == null) return Duration.zero;
    final lateBy = DateTime.now().difference(sampledAt);
    return lateBy.isNegative ? Duration.zero : lateBy;
  }

  Duration _shownElapsed() {
    return tabletopElapsed(
      frameNow: _elapsed,
      anchorFrame: _anchorFrame,
      sampleLag: _sampleLag,
    );
  }

  int _displayMs(bool white) {
    return interpolateTabletopMs(
      sampleMs: white ? _whiteMs : _blackMs,
      elapsed: _shownElapsed(),
      counting: white == _whiteActive && _counting,
    );
  }

  void _syncTicker() {
    if (!_counting) {
      if (_ticker.isActive) _ticker.stop();
      return;
    }
    if (!_ticker.isActive) {
      _elapsed = Duration.zero;
      _anchorFrame = Duration.zero;
      _ticker.start();
    }
  }

  void _commitElapsed() {
    if (!_paused && !_expired && _boardTicking && _shownElapsed() > Duration.zero) {
      final delta = _shownElapsed().inMilliseconds;
      if (_whiteActive) {
        _whiteMs = math.max(0, _whiteMs - delta);
      } else {
        _blackMs = math.max(0, _blackMs - delta);
      }
    }
    _elapsed = Duration.zero;
    _anchorFrame = Duration.zero;
    _sampleLag = Duration.zero;
    if (_ticker.isActive) _ticker.stop();
  }

  void _onTick(Duration elapsed) {
    final previous = _displayMs(_whiteActive);
    _elapsed = elapsed;
    final next = _displayMs(_whiteActive);
    if (next == 0) {
      _commitElapsed();
      if (!mounted) return;
      setState(() => _expired = true);
      _syncTicker();
      return;
    }
    if (!_lowTimeHapticSent && previous >= 10000 && next < 10000) {
      _lowTimeHapticSent = true;
      _haptic();
    }
    final crossedTenth = previous ~/ 100 != next ~/ 100;
    final crossedPressure =
        tabletopPressureForMs(previous) != tabletopPressureForMs(next);
    if ((crossedTenth || crossedPressure) && mounted) setState(() {});
  }

  void _haptic() {
    try {
      HapticFeedback.mediumImpact();
    } catch (error) {
      debugPrint('tabletop haptic skipped: $error');
    }
  }

  /// Tap means that side has moved: the opponent's clock starts.
  void _onHalfTap(bool whiteHalf) {
    if (!_manualTouch || _showSetup) return;
    _commitElapsed();
    setState(() {
      _whiteActive = !whiteHalf;
      _holdingTurn = true;
      _expired = false;
    });
    _haptic();
    _syncTicker();
  }

  Future<void> _togglePause() async {
    _commitElapsed();
    final next = !_paused;
    setState(() {
      _paused = next;
      _pauseHold = next;
      if (_manualTouch && !next) _boardTicking = true;
    });
    _syncTicker();
    final callback = widget.onPauseChanged;
    if (callback == null) return;
    try {
      await callback(next);
    } catch (error) {
      debugPrint('tabletop pause command failed: $error');
    }
  }

  void _back() {
    final custom = widget.onBack;
    if (custom != null) {
      custom();
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _schedulePulse(bool pulse) {
    _wantPulse = pulse;
    if (pulse == _pulse.isAnimating || _pulseQueued) return;
    _pulseQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pulseQueued = false;
      if (!mounted || _wantPulse == _pulse.isAnimating) return;
      if (_wantPulse) {
        _pulse.repeat(reverse: true);
      } else {
        _pulse.stop();
      }
    });
  }

  bool get _showSetup =>
      !_expired && !_timeControlEnabled && _whiteMs == 0 && _blackMs == 0;

  ({int type, int minutes, int increment, bool custom}) _presetSpec() {
    return switch (_preset) {
      '1+0' => (type: 1, minutes: 1, increment: 0, custom: false),
      '3+0' => (type: 4, minutes: 3, increment: 0, custom: false),
      '5+0' => (type: 6, minutes: 5, increment: 0, custom: false),
      '10+0' => (type: 8, minutes: 10, increment: 0, custom: false),
      '15+10' => (type: 10, minutes: 15, increment: 10, custom: false),
      _ => (
          type: 14,
          minutes: _customMinutes,
          increment: _customIncrement,
          custom: true,
        ),
    };
  }

  Future<void> _pickCustom() async {
    final minutes = TextEditingController(text: '$_customMinutes');
    final increment = TextEditingController(text: '$_customIncrement');
    final copy = LauncherCopy.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(copy.custom),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: minutes,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: copy.minutes),
            ),
            TextField(
              controller: increment,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: copy.increment),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(copy.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(copy.startClock),
          ),
        ],
      ),
    );
    final nextMinutes = int.tryParse(minutes.text.trim()) ?? _customMinutes;
    final nextIncrement = int.tryParse(increment.text.trim()) ?? _customIncrement;
    minutes.dispose();
    increment.dispose();
    if (ok != true || !mounted) return;
    setState(() {
      _preset = 'custom';
      _customMinutes = nextMinutes.clamp(1, 180);
      _customIncrement = nextIncrement.clamp(0, 60);
    });
  }

  Future<void> _startChosenControl() async {
    final spec = _presetSpec();
    final apply = widget.onApplyTime;
    if (apply != null) {
      try {
        await apply(
          spec.type,
          minutes: spec.custom ? spec.minutes : null,
          increment: spec.custom ? spec.increment : null,
        );
      } catch (error) {
        if (!mounted) return;
        setState(() => _setupError = '$error');
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _whiteMs = spec.minutes * 60000;
      _blackMs = spec.minutes * 60000;
      _timeControlEnabled = true;
      _expired = false;
      _paused = false;
      _pauseHold = false;
      _boardTicking = true;
      _whiteActive = true;
      if (_ticker.isActive) _ticker.stop();
      _elapsed = Duration.zero;
      _anchorFrame = Duration.zero;
      _sampleLag = Duration.zero;
      _setupError = null;
    });
    _syncTicker();
  }

  @override
  Widget build(BuildContext context) {
    if (_showSetup) return _setupScaffold();
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final activePressure = tabletopPressureForMs(_displayMs(_whiteActive));
    _schedulePulse(
      !reduce && _counting && activePressure == TabletopPressure.crimson,
    );
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Flex(
          key: Key(landscape ? 'tabletop-split-row' : 'tabletop-split-column'),
          direction: landscape ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _half(white: true)),
            _bar(landscape),
            Expanded(child: _half(white: false)),
          ],
        ),
      ),
    );
  }

  Widget _half({required bool white}) {
    final ms = _displayMs(white);
    final active = white == _whiteActive;
    final pressure = tabletopPressureForMs(ms);
    final tokens = ClockTokens.of(context);
    final l10n = context.l10n;
    final time = formatTabletopMs(ms);
    final fg = switch (pressure) {
      TabletopPressure.calm =>
        active ? tokens.activeForeground : tokens.idleForeground,
      TabletopPressure.amber => tokens.lowForeground,
      TabletopPressure.crimson => const Color(0xFFFFF6F4),
    };
    final baseBg = switch (pressure) {
      TabletopPressure.calm =>
        active ? tokens.activeBackground : tokens.idleBackground,
      TabletopPressure.amber => tokens.lowBackground,
      TabletopPressure.crimson => _crimson,
    };
    final side = white ? 'white' : 'black';
    final label = white ? l10n.clockWhite : l10n.clockBlack;
    final content = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          style: TextStyle(
            color: fg.withValues(alpha: 0.75),
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            time,
            style: TextStyle(
              color: fg,
              fontSize: 120,
              height: 1,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (active) SizedBox.shrink(key: Key('tabletop-active-$side')),
      ],
    );

    Widget plate(Color color) {
      return ColoredBox(
        color: color,
        child: Center(child: content),
      );
    }

    final pulsing = active &&
        pressure == TabletopPressure.crimson &&
        _counting &&
        !MediaQuery.disableAnimationsOf(context);

    final face = pulsing
        ? AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              final t = Curves.easeInOut.transform(_pulse.value);
              return plate(Color.lerp(_crimson, _crimsonHot, t)!);
            },
          )
        : plate(baseBg);

    return GestureDetector(
      key: Key('tabletop-$side'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _onHalfTap(white),
      child: RotatedBox(
        quarterTurns: white ? 2 : 0,
        child: Opacity(
          key: active ? null : Key('tabletop-dim-$side'),
          opacity: active ? 1 : _inactiveOpacity,
          child: KeyedSubtree(
            key: ValueKey('tabletop-pressure-$side-${pressure.name}'),
            child: face,
          ),
        ),
      ),
    );
  }

  Widget _setupScaffold() {
    final copy = LauncherCopy.of(context);
    final scheme = Theme.of(context).colorScheme;
    const presets = ['1+0', '3+0', '5+0', '10+0', '15+10'];
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  key: const Key('tabletop-back'),
                  tooltip: context.l10n.gameReturnLive,
                  onPressed: _back,
                  icon: const Icon(Icons.grid_view_rounded),
                ),
              ),
              if (_showRecoveryWarning) _recoveryLine(),
              const Spacer(),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final label in presets) _presetChip(label),
                  _presetChip(
                    copy.custom,
                    value: 'custom',
                    onTap: () => unawaited(_pickCustom()),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _modeSwitch(compact: false),
              if (_setupError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _setupError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.error),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('tabletop-start'),
                onPressed: () => unawaited(_startChosenControl()),
                child: Text(copy.startClock),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _presetChip(String label, {String? value, VoidCallback? onTap}) {
    final id = value ?? label;
    return ChoiceChip(
      label: Text(label),
      selected: _preset == id,
      onSelected: (_) {
        if (onTap != null) {
          onTap();
          return;
        }
        setState(() => _preset = id);
      },
    );
  }

  Widget _recoveryLine() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        LauncherCopy.of(context).timePausedReturnPiece,
        key: const ValueKey('tabletop-recovery'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: AppPalette.recovery,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }

  Widget _modeSwitch({required bool compact}) {
    final copy = LauncherCopy.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget choice({
      required bool manual,
      required String label,
      required String keyName,
    }) {
      final selected = _manualTouch == manual;
      return Expanded(
        child: TextButton(
          key: Key(keyName),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            backgroundColor: selected ? scheme.primaryContainer : null,
            foregroundColor:
                selected ? scheme.onPrimaryContainer : scheme.onSurface,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => setState(() => _manualTouch = manual),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              fontSize: compact ? 11 : 13,
              fontWeight: FontWeight.w700,
              height: 1.05,
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        choice(
          manual: false,
          label: copy.clockAutoBoard,
          keyName: 'tabletop-mode-auto',
        ),
        choice(
          manual: true,
          label: copy.clockManualTouch,
          keyName: 'tabletop-mode-manual',
        ),
      ],
    );
  }

  Widget _bar(bool landscape) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final hairline = AppPalette.hairline(Theme.of(context).brightness);
    final children = <Widget>[
      IconButton(
        key: const Key('tabletop-pause'),
        tooltip: _paused ? l10n.gameBarResume : l10n.gameBarPause,
        onPressed: _togglePause,
        icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
      ),
      Icon(
        _connected ? Icons.link_rounded : Icons.link_off_rounded,
        key: const Key('tabletop-connection'),
        color: _connected ? AppPalette.emerald : AppPalette.offline,
        semanticLabel:
            _connected ? l10n.gameConnectionTooltip : l10n.clockOffline,
      ),
      Tooltip(
        message: l10n.gameHistory,
        child: Text(
          '$_moveCount',
          key: const Key('tabletop-moves'),
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      SizedBox(
        key: const Key('tabletop-eval-slot'),
        width: landscape ? 96 : 112,
        height: 28,
        child: StableEvalReadout(
          label: widget.evalLabel,
          color: widget.evalColor,
          centered: true,
          scaleDown: true,
          height: 28,
        ),
      ),
      IconButton(
        key: const Key('tabletop-back'),
        tooltip: l10n.gameReturnLive,
        onPressed: _back,
        icon: const Icon(Icons.grid_view_rounded),
      ),
    ];
    final controls = Flex(
      direction: landscape ? Axis.vertical : Axis.horizontal,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: children,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border.symmetric(
          vertical: landscape ? BorderSide(color: hairline) : BorderSide.none,
          horizontal: landscape ? BorderSide.none : BorderSide(color: hairline),
        ),
      ),
      child: SizedBox(
        width: landscape ? 128 : double.infinity,
        height: landscape ? double.infinity : (_showRecoveryWarning ? 148 : 112),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            children: [
              if (_showRecoveryWarning) _recoveryLine(),
              _modeSwitch(compact: landscape),
              if (landscape) Expanded(child: controls) else SizedBox(height: 48, child: controls),
            ],
          ),
        ),
      ),
    );
  }
}
