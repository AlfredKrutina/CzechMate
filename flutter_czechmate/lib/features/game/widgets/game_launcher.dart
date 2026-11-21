import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/glass_surface.dart';
import '../../../core/widgets/pressable_scale.dart';
import 'launcher_copy.dart';
import 'time_control_picker.dart';

/// How the next game should be started from the play tab.
enum GameLaunchMode { overTheBoard, stockfish, lichess }

/// Last-used or in-progress launch settings. Presentational only.
@immutable
class GameLaunchConfig {
  /// Creates a `GameLaunchConfig`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [overTheBoard],
  /// [time], [tabletopClock], [stockfishElo], [playAsWhite], [lichessSignedIn], and
  /// 1 more arguments.
  const GameLaunchConfig({
    this.mode = GameLaunchMode.overTheBoard,
    this.time = TimeControlChoice.blitz5Plus0,
    this.tabletopClock = false,
    this.stockfishElo = 1400,
    this.playAsWhite = true,
    this.lichessSignedIn = false,
    this.lichessUsername,
  });

  /// The mode.
  ///
  /// Final field. The value is fixed after initialization. Type `GameLaunchMode`.
  final GameLaunchMode mode;
  /// The time.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `TimeControlChoice`.
  final TimeControlChoice time;
  /// The tabletop clock.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool tabletopClock;
  /// The stockfish Elo.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int stockfishElo;
  /// The play as white.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool playAsWhite;
  /// The lichess signed in.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool lichessSignedIn;
  /// The lichess username.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? lichessUsername;

  static const Object _unset = Object();

  /// Returns a copy with the given fields replaced.
  ///
  /// Takes [mode], [time], [tabletopClock], [stockfishElo], [playAsWhite],
  /// [lichessSignedIn], and 1 more arguments. Returns `GameLaunchConfig`.
  GameLaunchConfig copyWith({
    GameLaunchMode? mode,
    TimeControlChoice? time,
    bool? tabletopClock,
    int? stockfishElo,
    bool? playAsWhite,
    bool? lichessSignedIn,
    Object? lichessUsername = _unset,
  }) {
    return GameLaunchConfig(
      mode: mode ?? this.mode,
      time: time ?? this.time,
      tabletopClock: tabletopClock ?? this.tabletopClock,
      stockfishElo: (stockfishElo ?? this.stockfishElo).clamp(400, 2800),
      playAsWhite: playAsWhite ?? this.playAsWhite,
      lichessSignedIn: lichessSignedIn ?? this.lichessSignedIn,
      lichessUsername: identical(lichessUsername, _unset)
          ? this.lichessUsername
          : lichessUsername as String?,
    );
  }
}

/// Snapshot shown on the continue-game card. Clocks are already formatted.
@immutable
class ActiveGamePreview {
  /// Creates a `ActiveGamePreview`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [fen],
  /// [whiteToMove], [ply], [whiteClock], [blackClock].
  const ActiveGamePreview({
    this.fen,
    this.whiteToMove = true,
    this.ply = 0,
    this.whiteClock,
    this.blackClock,
  });

  /// The FEN.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? fen;
  /// The white to move.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool whiteToMove;
  /// The ply.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int ply;
  /// The white clock.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? whiteClock;
  /// The black clock.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? blackClock;
}

/// Play tab launcher: continue, one-tap last settings, and mode setup.
class GameLauncher extends StatefulWidget {
  /// Creates a `GameLauncher`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key],
  /// [initialConfig], [lastConfig], [hasActiveGame], [activePreview], [onContinue],
  /// and 5 more arguments.
  const GameLauncher({
    super.key,
    this.initialConfig = const GameLaunchConfig(),
    this.lastConfig,
    this.hasActiveGame = false,
    this.activePreview,
    this.onContinue,
    this.onQuickStart,
    this.onStart,
    this.onChanged,
    this.onLichessAccount,
    this.scrollController,
  });

  /// The initial config.
  ///
  /// Final field. The value is fixed after initialization. Type `GameLaunchConfig`.
  final GameLaunchConfig initialConfig;
  /// The last config.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `GameLaunchConfig?`.
  final GameLaunchConfig? lastConfig;
  /// The has active game.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool hasActiveGame;
  /// The active preview.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ActiveGamePreview?`.
  final ActiveGamePreview? activePreview;
  /// The on continue.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onContinue;
  /// The on quick start.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ValueChanged<GameLaunchConfig>?`.
  final ValueChanged<GameLaunchConfig>? onQuickStart;
  /// The on start.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ValueChanged<GameLaunchConfig>?`.
  final ValueChanged<GameLaunchConfig>? onStart;
  /// The on changed.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ValueChanged<GameLaunchConfig>?`.
  final ValueChanged<GameLaunchConfig>? onChanged;
  /// The on lichess account.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onLichessAccount;
  /// The scroll controller.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ScrollController?`.
  final ScrollController? scrollController;

  /// Creates the mutable state paired with this widget.
  @override
  State<GameLauncher> createState() => _GameLauncherState();
}

class _GameLauncherState extends State<GameLauncher> {
  late GameLaunchConfig _config;

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
  }

  void _update(GameLaunchConfig next) {
    setState(() => _config = next);
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final copy = LauncherCopy.of(context);
    final theme = Theme.of(context);
    final last = widget.lastConfig;

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        if (widget.hasActiveGame)
          _ContinueCard(
            copy: copy,
            preview: widget.activePreview,
            onTap: widget.onContinue == null
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    widget.onContinue!();
                  },
          ),
        if (last != null && widget.onQuickStart != null) ...[
          const SizedBox(height: 12),
          PressableScale(
            child: FilledButton.icon(
              onPressed: () {
                HapticFeedback.mediumImpact();
                widget.onQuickStart!(last);
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(
                '${copy.playLast} · ${last.time.display(copy)}',
                style: AppType.tabular(
                  theme.textTheme.labelLarge ?? const TextStyle(),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Text(copy.mode, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _modeTile(
              context,
              mode: GameLaunchMode.overTheBoard,
              label: copy.overTheBoard,
              icon: Icons.grid_on_rounded,
            ),
            const SizedBox(width: 8),
            _modeTile(
              context,
              mode: GameLaunchMode.stockfish,
              label: copy.stockfish,
              icon: Icons.smart_toy_outlined,
            ),
            const SizedBox(width: 8),
            _modeTile(
              context,
              mode: GameLaunchMode.lichess,
              label: copy.lichess,
              icon: Icons.public_rounded,
            ),
          ],
        ),
        const SizedBox(height: 16),
        ..._modeBody(context, copy),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: widget.onStart == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  widget.onStart!(_config);
                },
          child: Text(copy.start),
        ),
      ],
    );
  }

  List<Widget> _modeBody(BuildContext context, LauncherCopy copy) {
    final theme = Theme.of(context);
    final time = <Widget>[
      Text(copy.time, style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      TimeControlPicker(
        value: _config.time,
        onChanged: (time) => _update(_config.copyWith(time: time)),
      ),
    ];

    switch (_config.mode) {
      case GameLaunchMode.overTheBoard:
        return [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(copy.tabletopClock),
            subtitle: Text(copy.tabletopClockHint),
            value: _config.tabletopClock,
            onChanged: (enabled) {
              HapticFeedback.selectionClick();
              _update(_config.copyWith(tabletopClock: enabled));
            },
          ),
          ...time,
        ];
      case GameLaunchMode.stockfish:
        return [
          Text(copy.yourColor, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment<bool>(
                value: true,
                label: Text(copy.white),
                icon: const Icon(Icons.circle_outlined),
              ),
              ButtonSegment<bool>(
                value: false,
                label: Text(copy.black),
                icon: const Icon(Icons.circle),
              ),
            ],
            selected: {_config.playAsWhite},
            onSelectionChanged: (selection) {
              HapticFeedback.selectionClick();
              _update(_config.copyWith(playAsWhite: selection.first));
            },
          ),
          const SizedBox(height: 16),
          StockfishEloSlider(
            elo: _config.stockfishElo,
            onChanged: (elo) => _update(_config.copyWith(stockfishElo: elo)),
          ),
          const SizedBox(height: 16),
          ...time,
        ];
      case GameLaunchMode.lichess:
        return [
          _LichessAccountRow(
            copy: copy,
            signedIn: _config.lichessSignedIn,
            username: _config.lichessUsername,
            onAccount: widget.onLichessAccount,
          ),
          const SizedBox(height: 16),
          ...time,
        ];
    }
  }

  Widget _modeTile(
    BuildContext context, {
    required GameLaunchMode mode,
    required String label,
    required IconData icon,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = _config.mode == mode;
    return Expanded(
      child: PressableScale(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () {
              HapticFeedback.selectionClick();
              _update(_config.copyWith(mode: mode));
            },
            child: GlassSurface(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              borderRadius: const BorderRadius.all(Radius.circular(22)),
              tint: selected ? cs.primary.withValues(alpha: 0.18) : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    color: selected ? cs.primary : cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? cs.primary : cs.onSurface,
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

/// Continuous 400–2800 Elo slider with a readable strength band.
class StockfishEloSlider extends StatelessWidget {
  /// Creates a `StockfishEloSlider`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [elo],
  /// [onChanged].
  const StockfishEloSlider({
    super.key,
    required this.elo,
    required this.onChanged,
  });

  /// The Elo.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int elo;
  /// The on changed.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ValueChanged<int>`.
  final ValueChanged<int> onChanged;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    final copy = LauncherCopy.of(context);
    final theme = Theme.of(context);
    final shown = elo.clamp(400, 2800);
    return GlassSurface(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(copy.strength, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(
            '$shown',
            key: const Key('stockfish-elo-readout'),
            style: AppType.tabular(
              (theme.textTheme.headlineMedium ?? const TextStyle()).copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            copy.eloBand(shown),
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          Slider(
            key: const Key('stockfish-elo-slider'),
            min: 400,
            max: 2800,
            value: shown.toDouble(),
            semanticFormatterCallback: (value) => value.round().toString(),
            onChanged: (value) {
              HapticFeedback.selectionClick();
              onChanged(value.round().clamp(400, 2800));
            },
          ),
        ],
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.copy,
    required this.preview,
    required this.onTap,
  });

  final LauncherCopy copy;
  final ActiveGamePreview? preview;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final clocks = preview;
    final whiteClock = clocks?.whiteClock;
    final blackClock = clocks?.blackClock;
    return PressableScale(
      enabled: onTap != null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: GlassSurface(
            key: const Key('continue-game-card'),
            padding: const EdgeInsets.all(18),
            tint: cs.primary.withValues(alpha: 0.14),
            child: Row(
              children: [
                _FenThumb(fen: preview?.fen),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        copy.continueGame,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (preview != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          copy.moveLine(
                            whiteToMove: preview!.whiteToMove,
                            ply: preview!.ply,
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (whiteClock != null && blackClock != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '$whiteClock  –  $blackClock',
                          style: AppType.tabular(
                            (theme.textTheme.titleMedium ?? const TextStyle())
                                .copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: cs.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FenThumb extends StatelessWidget {
  const _FenThumb({required this.fen});

  final String? fen;

  @override
  Widget build(BuildContext context) {
    final squares = fen == null ? null : _fenSquares(fen!);
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 72,
        height: 72,
        child: squares == null
            ? ColoredBox(
                color: cs.surfaceContainerHigh,
                child: Icon(Icons.grid_on_rounded, color: cs.primary),
              )
            : Column(
                children: [
                  for (var rank = 0; rank < 8; rank++)
                    Expanded(
                      child: Row(
                        children: [
                          for (var file = 0; file < 8; file++)
                            Expanded(
                              child: ColoredBox(
                                color: (rank + file).isEven
                                    ? cs.surfaceContainerHighest
                                    : cs.surfaceContainerLow,
                                child: _pieceGlyph(
                                  squares[rank * 8 + file],
                                  cs,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

Widget _pieceGlyph(String piece, ColorScheme cs) {
  if (piece.isEmpty) return const SizedBox.shrink();
  return FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      piece,
      style: TextStyle(
        fontSize: 8,
        height: 1,
        fontWeight: FontWeight.w700,
        color: _isWhitePiece(piece) ? cs.onSurface : cs.primary,
      ),
    ),
  );
}

bool _isWhitePiece(String piece) {
  if (piece.isEmpty) return true;
  final code = piece.codeUnitAt(0);
  return code >= 65 && code <= 90;
}

List<String>? _fenSquares(String fen) {
  final ranks = fen.split(' ').first.split('/');
  if (ranks.length != 8) return null;
  final squares = <String>[];
  for (final rank in ranks) {
    var count = 0;
    for (final code in rank.codeUnits) {
      final char = String.fromCharCode(code);
      final empty = int.tryParse(char);
      if (empty != null) {
        for (var i = 0; i < empty; i++) {
          squares.add('');
        }
        count += empty;
      } else {
        squares.add(char);
        count += 1;
      }
    }
    if (count != 8) return null;
  }
  if (squares.length != 64) return null;
  return squares;
}

class _LichessAccountRow extends StatelessWidget {
  const _LichessAccountRow({
    required this.copy,
    required this.signedIn,
    required this.username,
    required this.onAccount,
  });

  final LauncherCopy copy;
  final bool signedIn;
  final String? username;
  final VoidCallback? onAccount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final status = signedIn
        ? (username == null || username!.isEmpty
            ? copy.accountConnected
            : username!)
        : copy.accountSignedOut;
    return GlassSurface(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      child: Row(
        children: [
          Icon(
            signedIn ? Icons.verified_rounded : Icons.person_outline,
            color: signedIn ? cs.primary : cs.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(copy.account, style: theme.textTheme.labelMedium),
                Text(
                  status,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (!signedIn && onAccount != null)
            TextButton(onPressed: onAccount, child: Text(copy.signIn)),
        ],
      ),
    );
  }
}

/// Glass sheet that returns the config the player confirmed.
Future<GameLaunchConfig?> showGameLauncherSheet(
  BuildContext context, {
  GameLaunchConfig initialConfig = const GameLaunchConfig(),
  GameLaunchConfig? lastConfig,
  bool hasActiveGame = false,
  ActiveGamePreview? activePreview,
  VoidCallback? onContinue,
  VoidCallback? onLichessAccount,
}) {
  return showModalBottomSheet<GameLaunchConfig>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final height = MediaQuery.sizeOf(sheetContext).height * 0.92;
      return SizedBox(
        height: height,
        child: GameLauncher(
          initialConfig: initialConfig,
          lastConfig: lastConfig,
          hasActiveGame: hasActiveGame,
          activePreview: activePreview,
          onLichessAccount: onLichessAccount,
          onContinue: onContinue == null
              ? null
              : () {
                  Navigator.of(sheetContext).pop();
                  onContinue();
                },
          onQuickStart: (config) => Navigator.of(sheetContext).pop(config),
          onStart: (config) => Navigator.of(sheetContext).pop(config),
        ),
      );
    },
  );
}
