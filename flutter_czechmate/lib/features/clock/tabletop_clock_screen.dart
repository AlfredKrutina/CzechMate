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
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';

/// Screen wakelock. The default talks to [WakelockPlus]; tests inject a fake.
abstract class TabletopWakelock {
  const TabletopWakelock();

  Future<void> enable();

  Future<void> disable();
}

/// Enables the real wakelock and swallows missing plugins (tests, desktop).
class WakelockPlusGate extends TabletopWakelock {
  const WakelockPlusGate();

  @override
  Future<void> enable() => _guard(WakelockPlus.enable);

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
  const TabletopClockFeed({
    required this.whiteMs,
    required this.blackMs,
    required this.whiteToMove,
    required this.moveCount,
    required this.connected,
    required this.paused,
    required this.expired,
    required this.ticking,
  });

  final int whiteMs;
  final int blackMs;
  final bool whiteToMove;
  final int moveCount;
  final bool connected;
  final bool paused;
  final bool expired;
  final bool ticking;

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
      other.ticking == ticking;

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

/// Clock sample from a [GameStatus] and the optional millisecond timer.
///
/// Timer milliseconds win over `white_time` / `black_time` (those are seconds).
/// The side to move prefers the timer when the board sent one, otherwise
/// [GameStatus.currentPlayer].
TabletopClockFeed? tabletopFeedFromStatus({
  GameStatus? status,
  BoardTimerState? timer,
  bool connected = false,
}) {
  if (status == null && timer == null) return null;
  final whiteMs = timer != null
      ? timer.whiteTimeMs
      : (status!.whiteTime ?? 0) * 1000;
  final blackMs = timer != null
      ? timer.blackTimeMs
      : (status!.blackTime ?? 0) * 1000;
  final whiteToMove = timer?.isWhiteTurn ??
      status!.currentPlayer.toLowerCase().startsWith('w');
  final paused = timer?.gamePaused ??
      status!.gameState.toLowerCase() == 'paused';
  final expired = timer?.timeExpired ?? false;
  final finished = status?.isGameFinished ?? false;
  final ticking = timer != null
      ? timer.timerRunning && !timer.gamePaused && !timer.timeExpired
      : status!.isTimerRunning && !paused && !finished;
  return TabletopClockFeed(
    whiteMs: math.max(0, whiteMs),
    blackMs: math.max(0, blackMs),
    whiteToMove: whiteToMove,
    moveCount: status?.moveCount ?? timer?.totalMoves ?? 0,
    connected: connected,
    paused: paused,
    expired: expired,
    ticking: ticking && !finished,
  );
}

/// Live sample from [BoardSessionNotifier]'s state.
TabletopClockFeed? tabletopFeedFromSession(BoardSessionState session) {
  return tabletopFeedFromStatus(
    status: session.snapshot?.status,
    timer: session.timer ?? session.snapshot?.clock,
    connected: session.transport != BoardTransport.none,
  );
}

/// Full-screen split clock for the phone lying next to the board.
///
/// Pass [status] / [timer] to follow a snapshot, leave both null with
/// [offline] false to watch [boardSessionNotifierProvider], or set [offline]
/// for a standalone clock with no board.
class TabletopClockScreen extends StatelessWidget {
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
  });

  final bool offline;
  final GameStatus? status;
  final BoardTimerState? timer;
  final bool boardConnected;
  final Duration initialWhite;
  final Duration initialBlack;
  final bool whiteStarts;
  final bool initiallyRunning;
  final VoidCallback? onBack;
  final TabletopWakelock wakelock;

  bool get _followSession => !offline && status == null && timer == null;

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
  });

  final Duration initialWhite;
  final Duration initialBlack;
  final bool whiteStarts;
  final bool initiallyRunning;
  final VoidCallback? onBack;
  final TabletopWakelock wakelock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = tabletopFeedFromSession(ref.watch(boardSessionNotifierProvider));
    return _TabletopClock(
      feed: feed,
      initialWhite: initialWhite,
      initialBlack: initialBlack,
      whiteStarts: whiteStarts,
      initiallyRunning: initiallyRunning,
      onBack: onBack,
      wakelock: wakelock,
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
    this.onPauseChanged,
  });

  final TabletopClockFeed? feed;
  final Duration initialWhite;
  final Duration initialBlack;
  final bool whiteStarts;
  final bool initiallyRunning;
  final VoidCallback? onBack;
  final TabletopWakelock wakelock;
  final Future<void> Function(bool paused)? onPauseChanged;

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

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _ticker = createTicker(_onTick);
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
    _whiteMs = math.max(0, widget.initialWhite.inMilliseconds);
    _blackMs = math.max(0, widget.initialBlack.inMilliseconds);
    _whiteActive = widget.whiteStarts;
    _paused = !widget.initiallyRunning;
    _boardTicking = true;
    _expired = false;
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

  void _applyFeed(TabletopClockFeed feed) {
    final advanced = _hasBoardSample &&
        (feed.moveCount != _moveCount || feed.whiteToMove != _boardTurn);
    _hasBoardSample = true;
    _boardTurn = feed.whiteToMove;
    _whiteMs = math.max(0, feed.whiteMs);
    _blackMs = math.max(0, feed.blackMs);
    _elapsed = Duration.zero;
    if (_ticker.isActive) _ticker.stop();
    _connected = feed.connected;
    _expired = feed.expired;
    _boardTicking = feed.ticking && !feed.expired;
    _moveCount = feed.moveCount;
    if (!_holdingTurn || advanced) {
      _whiteActive = feed.whiteToMove;
      _holdingTurn = false;
    }
    if (_pauseHold == null) {
      _paused = feed.paused;
    } else if (feed.paused == _pauseHold) {
      _pauseHold = null;
    }
    if (_displayMs(_whiteActive) >= 10000) _lowTimeHapticSent = false;
  }

  bool get _counting =>
      !_paused && !_expired && _boardTicking && _storedActiveMs > 0;

  int get _storedActiveMs => _whiteActive ? _whiteMs : _blackMs;

  int _displayMs(bool white) {
    var ms = white ? _whiteMs : _blackMs;
    if (white == _whiteActive && !_paused && !_expired && _boardTicking) {
      ms -= _elapsed.inMilliseconds;
    }
    return math.max(0, ms);
  }

  void _syncTicker() {
    if (!_counting) {
      if (_ticker.isActive) _ticker.stop();
      return;
    }
    if (!_ticker.isActive) _ticker.start();
  }

  void _commitElapsed() {
    if (!_paused && !_expired && _boardTicking && _elapsed > Duration.zero) {
      final delta = _elapsed.inMilliseconds;
      if (_whiteActive) {
        _whiteMs = math.max(0, _whiteMs - delta);
      } else {
        _blackMs = math.max(0, _blackMs - delta);
      }
    }
    _elapsed = Duration.zero;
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

  @override
  Widget build(BuildContext context) {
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
      IconButton(
        key: const Key('tabletop-back'),
        tooltip: l10n.gameReturnLive,
        onPressed: _back,
        icon: const Icon(Icons.grid_view_rounded),
      ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        border: Border.symmetric(
          vertical: landscape ? BorderSide(color: hairline) : BorderSide.none,
          horizontal: landscape ? BorderSide.none : BorderSide(color: hairline),
        ),
      ),
      child: SizedBox(
        width: landscape ? 76 : double.infinity,
        height: landscape ? double.infinity : 64,
        child: Flex(
          direction: landscape ? Axis.vertical : Axis.horizontal,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: children,
        ),
      ),
    );
  }
}
