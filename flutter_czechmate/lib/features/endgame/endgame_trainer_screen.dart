import 'dart:async';

import 'package:chess/chess.dart' as ch;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/game_status_models.dart';
import '../../core/utils/fen_board_parser.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../board_ui/board_ui_state.dart';
import '../connection/board_session_notifier.dart';
import '../game/board/board_view.dart';
import 'endgame_catalog.dart';
import 'endgame_progress_repository.dart';
import 'endgame_signals.dart';
import 'endgame_trainer_session.dart';

/// Endgame trainer screen is a full-screen route.
///
/// Extends `ConsumerStatefulWidget`. Public operations include
/// `EndgameTrainerScreen`, `createState`. The paired state is created by
/// `createState` and disposed with the element.
class EndgameTrainerScreen extends ConsumerStatefulWidget {
  /// Creates a `EndgameTrainerScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key],
  /// [positionId].
  const EndgameTrainerScreen({
    super.key,
    required this.positionId,
    this.initialPhase,
  });

  /// The position ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String positionId;

  /// Skips the walk-up when a test opens the screen already finished.
  final EndgamePhase? initialPhase;

  /// Creates the mutable state paired with this widget.
  ///
  /// Returns `ConsumerState<EndgameTrainerScreen>`.
  @override
  ConsumerState<EndgameTrainerScreen> createState() =>
      _EndgameTrainerScreenState();
}

class _EndgameTrainerScreenState extends ConsumerState<EndgameTrainerScreen> {
  EndgameTrainerSession? _session;
  bool _busy = false;
  bool _engineBusy = false;
  String? _engineFen;
  String? _hintFrom;
  String? _hintTo;
  String? _localFen;
  bool _manualSetupConfirmed = false;

  bool get _cs =>
      mounted && Localizations.localeOf(context).languageCode.startsWith('cs');

  @override
  void initState() {
    super.initState();
    final position = EndgameCatalog.byId(widget.positionId);
    if (position == null) return;
    final session = EndgameTrainerSession(position);
    session.begin();
    if (widget.initialPhase != null) {
      session.phase = widget.initialPhase!;
    }
    _session = session;
    _localFen = position.startFen;
    unawaited(_send(session.commands.last));
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFromBoard());
  }

  Future<void> _send(Map<String, dynamic> command) async {
    try {
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .postTrainingCommand(command);
    } catch (_) {
      // Offline / disconnected training stays functional on screen.
    }
  }

  ({List<String> missing, List<String> extra}) _computeSetupDiff(
    EndgamePosition position,
    GameStatus? status,
  ) {
    final serverDiff = status?.setupDiff;
    if (serverDiff != null &&
        (serverDiff.missing.isNotEmpty || serverDiff.extra.isNotEmpty)) {
      return (missing: serverDiff.missing, extra: serverDiff.extra);
    }
    if (status == null) {
      return (missing: const <String>[], extra: const <String>[]);
    }
    final targetGrid = boardFromPlacementFen(position.startFen);
    List<List<String>>? currentGrid;
    if (status.fen != null && status.fen!.trim().isNotEmpty) {
      currentGrid = boardFromPlacementFen(status.fen!);
    }
    final matrix = status.matrixOccupied;
    if (currentGrid == null && (matrix == null || matrix.length < 64)) {
      return (missing: const <String>[], extra: const <String>[]);
    }
    final missing = <String>[];
    final extra = <String>[];
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        final targetOcc = targetGrid[row][col].isNotEmpty;
        final currentOcc = currentGrid != null
            ? currentGrid[row][col].isNotEmpty
            : matrix![(7 - row) * 8 + col] != 0;
        if (targetOcc == currentOcc) continue;
        final sq = '${String.fromCharCode(97 + col)}${8 - row}';
        if (targetOcc && !currentOcc) {
          missing.add(sq);
        } else {
          extra.add(sq);
        }
      }
    }
    return (missing: missing, extra: extra);
  }

  void _syncFromBoard() {
    final session = _session;
    if (session == null || !mounted) return;
    final status = ref.read(boardSessionNotifierProvider).snapshot?.status;
    final diff = status?.setupDiff;
    if (session.phase == EndgamePhase.setupRequired &&
        !_manualSetupConfirmed &&
        diff != null) {
      session.onSetupDiff(missing: diff.missing, extra: diff.extra);
    }
    if (session.phase == EndgamePhase.playing && status?.fen != null) {
      final local = _localFen ?? session.position.startFen;
      final next = endgameContinuationFen(
        startFen: session.position.startFen,
        localFen: local,
        boardFen: status!.fen!,
      );
      // Ignore a firmware new-game or a stale halfmove clock. Only a real
      // one-ply continuation replaces the line the player is looking at.
      if (next != null && next != local) {
        _localFen = next;
        final side = next.split(RegExp(r'\s+'));
        _evaluateAndMaybeEngine(
          next,
          side.length > 1 && side[1].startsWith('b') ? 'black' : 'white',
        );
      }
    }
    setState(() {});
  }

  void _evaluateAndMaybeEngine(String fen, String currentPlayer) {
    final session = _session;
    if (session == null) return;
    final signals = EndgameSignals.evaluate(
      startFen: session.position.startFen,
      fen: fen,
      playerWhite: session.position.playerWhite,
    );
    final finished = session.applyOutcome(
      mate: signals.mate,
      promotion: signals.promotion,
      draw: signals.draw,
    );
    if (finished) {
      unawaited(
        ref
            .read(endgameProgressRepositoryProvider)
            .markCompleted(session.position.id)
            .then((_) {
          if (!mounted) return;
          ref.read(endgameProgressTickProvider.notifier).state++;
        }),
      );
    } else if (!signals.mate && !signals.draw) {
      unawaited(_maybeEngine(fen, currentPlayer));
    }
  }

  Future<void> _onVirtualMove(String from, String to) async {
    final session = _session;
    if (session == null || session.phase != EndgamePhase.playing) return;
    final currentFen = _localFen ?? session.position.startFen;
    final chess = ch.Chess();
    if (!chess.load(currentFen)) return;
    final moved = chess.move({'from': from, 'to': to, 'promotion': 'q'});
    if (!moved) {
      if (mounted) {
        showGlassSnackBar(
          context,
          _cs ? 'Neplatný tah ($from → $to)' : 'Illegal move ($from → $to)',
        );
      }
      return;
    }
    final nextFen = chess.fen;
    setState(() {
      _localFen = nextFen;
      _hintFrom = null;
      _hintTo = null;
    });
    try {
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .postRemoteMove(from, to);
    } catch (_) {
      // Allow offline virtual play without a connected board.
    }
    _evaluateAndMaybeEngine(
      nextFen,
      chess.turn == ch.Color.WHITE ? 'white' : 'black',
    );
    if (mounted) setState(() {});
  }

  Future<void> _maybeEngine(String fen, String currentPlayer) async {
    final session = _session;
    if (session == null || _engineBusy || _engineFen == fen) return;
    final whiteTurn = currentPlayer.toLowerCase().startsWith('w');
    if (whiteTurn == session.position.playerWhite) return;
    _engineBusy = true;
    _engineFen = fen;
    try {
      final move = await ref.read(stockfishApiClientProvider).fetchBestMove(
            fen,
            depth: session.position.stockfishDepth,
          );
      if (!mounted || _session?.phase != EndgamePhase.playing) return;
      _hintFrom = move.from;
      _hintTo = move.to;
      final chess = ch.Chess();
      if (chess.load(fen)) {
        chess.move({
          'from': move.from,
          'to': move.to,
          'promotion': 'q',
        });
        _localFen = chess.fen;
      }
      try {
        await ref
            .read(boardSessionNotifierProvider.notifier)
            .postRemoteMove(move.from, move.to);
      } catch (_) {}
      final led = session.playingHint(from: move.from, to: move.to);
      if (led != null) await _send(led);
      if (mounted) setState(() {});
    } catch (_) {
      _engineFen = null;
    } finally {
      _engineBusy = false;
    }
  }

  Future<void> _reveal() async {
    final command = _session?.revealKeySquares();
    if (command == null) return;
    setState(() => _busy = true);
    await _send(command);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _play() async {
    final session = _session;
    if (session == null) return;
    session.beginSharpPlay();
    final fen = _localFen ?? session.position.startFen;
    setState(() {});
    final parts = fen.trim().split(RegExp(r'\s+'));
    final side = parts.length > 1 && parts[1].startsWith('b') ? 'black' : 'white';
    await _maybeEngine(fen, side);
  }

  Future<void> _hint() async {
    final command = _session?.playingHint(from: _hintFrom, to: _hintTo);
    if (command == null) return;
    await _send(command);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final locale = Localizations.localeOf(context).languageCode;
    ref.listen(boardSessionNotifierProvider, (previous, next) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncFromBoard());
    });
    if (session == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(_cs ? 'Koncovka nenalezena' : 'Endgame not found')),
      );
    }
    final status = ref.watch(boardSessionNotifierProvider).snapshot?.status;
    final position = session.position;
    final computedDiff = _computeSetupDiff(position, status);
    final missing = computedDiff.missing;
    final extra = computedDiff.extra;
    final boardFen = session.phase == EndgamePhase.playing
        ? (_localFen ?? status?.fen ?? position.startFen)
        : position.startFen;
    final boardUi = BoardUiState(
      fen: boardFen,
      boardState: switch (session.phase) {
        EndgamePhase.setupRequired => BoardState.setupRequired,
        EndgamePhase.strategy => BoardState.tutorial,
        EndgamePhase.playing => BoardState.playing,
        EndgamePhase.finished => BoardState.finished,
      },
      flipped: !position.playerWhite,
      orientation:
          position.playerWhite ? BoardOrientation.white : BoardOrientation.black,
      setupDiff: session.phase == EndgamePhase.setupRequired &&
              (missing.isNotEmpty || extra.isNotEmpty)
          ? SetupDiff(missing: missing, extra: extra)
          : const SetupDiff(),
      guideOverlay: session.phase == EndgamePhase.strategy && session.zoneRevealed
          ? GuideOverlay(kind: 'zone', zone: position.keySquares)
          : null,
    );

    return Scaffold(
      appBar: AppBar(title: Text(position.name(locale))),
      body: desktopFormDetailBody(
        SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _phaseLabel(session.phase),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: switch (session.phase) {
                  EndgamePhase.setupRequired => 0.33,
                  EndgamePhase.strategy => 0.66,
                  EndgamePhase.playing => 0.9,
                  EndgamePhase.finished => 1,
                },
              ),
              const SizedBox(height: 12),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340, maxHeight: 340),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: BoardView(
                      state: boardUi,
                      hintFrom: _hintFrom,
                      hintTo: _hintTo,
                      onVirtualMove: session.phase == EndgamePhase.playing
                          ? (from, to) => unawaited(_onVirtualMove(from, to))
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (session.phase == EndgamePhase.setupRequired) ...[
                Text(
                  _cs
                      ? 'Rozestav figury podle náhledu (a LED na desce). Barva a dáma vůči králi se nekontrolují.'
                      : 'Set the pieces from the preview and LEDs. Color and queen-versus-king are not checked.',
                ),
                const SizedBox(height: 12),
                Text(_cs ? 'Doplnit: ${missing.isEmpty ? '—' : missing.join(', ')}' : 'Place: ${missing.isEmpty ? '—' : missing.join(', ')}'),
                Text(_cs ? 'Uvolnit: ${extra.isEmpty ? '—' : extra.join(', ')}' : 'Clear: ${extra.isEmpty ? '—' : extra.join(', ')}'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    _manualSetupConfirmed = true;
                    session.onSetupDiff(missing: const [], extra: const []);
                    setState(() {});
                  },
                  child: Text(_cs ? 'Pozice sedí' : 'Position matches'),
                ),
              ],
              if (session.phase == EndgamePhase.strategy) ...[
                Text(position.card(locale), style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _reveal,
                  child: Text(_cs ? 'Rozsvítit klíčová pole' : 'Light key squares'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: _play,
                  child: Text(
                    _cs
                        ? 'Hrát proti Stockfishi (${position.stockfishElo})'
                        : 'Play Stockfish (${position.stockfishElo})',
                  ),
                ),
              ],
              if (session.phase == EndgamePhase.playing) ...[
                Text(
                  position.goal == EndgameGoal.win
                      ? (_cs ? 'Dohraj mat nebo proměnu.' : 'Play on to mate or promotion.')
                      : (_cs ? 'Udrž remízu.' : 'Hold the draw.'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _hint,
                  child: Text(_cs ? 'LED nápověda' : 'LED hint'),
                ),
              ],
              if (session.phase == EndgamePhase.finished) ...[
                Text(
                  _cs ? 'Cíl splněn.' : 'Goal reached.',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    key: const Key('endgame-next'),
                    onPressed: () {
                      final next = EndgameCatalog.nextId(widget.positionId);
                      if (next == null) return;
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => EndgameTrainerScreen(positionId: next),
                        ),
                      );
                    },
                    child: Text(context.l10n.endgameNext),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _phaseLabel(EndgamePhase phase) {
    return switch (phase) {
      EndgamePhase.setupRequired => _cs ? '1 · Rozestavení' : '1 · Setup',
      EndgamePhase.strategy => _cs ? '2 · Strategický náhled' : '2 · Strategy',
      EndgamePhase.playing => _cs ? '3 · Proti Stockfishi' : '3 · Versus Stockfish',
      EndgamePhase.finished => _cs ? 'Hotovo' : 'Done',
    };
  }
}
