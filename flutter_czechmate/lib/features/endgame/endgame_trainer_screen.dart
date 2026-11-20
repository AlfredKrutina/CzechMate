import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../connection/board_session_notifier.dart';
import 'endgame_catalog.dart';
import 'endgame_progress_repository.dart';
import 'endgame_signals.dart';
import 'endgame_trainer_session.dart';

class EndgameTrainerScreen extends ConsumerStatefulWidget {
  const EndgameTrainerScreen({super.key, required this.positionId});

  final String positionId;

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

  bool get _cs =>
      mounted && Localizations.localeOf(context).languageCode.startsWith('cs');

  @override
  void initState() {
    super.initState();
    final position = EndgameCatalog.byId(widget.positionId);
    if (position == null) return;
    final session = EndgameTrainerSession(position);
    session.begin();
    _session = session;
    unawaited(_send(session.commands.last));
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFromBoard());
  }

  Future<void> _send(Map<String, dynamic> command) async {
    try {
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .postTrainingCommand(command);
    } catch (e) {
      if (!mounted) return;
      showGlassSnackBar(context, e.toString());
    }
  }

  void _syncFromBoard() {
    final session = _session;
    if (session == null || !mounted) return;
    final status = ref.read(boardSessionNotifierProvider).snapshot?.status;
    final diff = status?.setupDiff;
    if (session.phase == EndgamePhase.setupRequired && diff != null) {
      session.onSetupDiff(missing: diff.missing, extra: diff.extra);
    }
    if (session.phase == EndgamePhase.playing && status?.fen != null) {
      final fen = status!.fen!;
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
      } else {
        unawaited(_maybeEngine(fen, status.currentPlayer));
      }
    }
    setState(() {});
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
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .postRemoteMove(move.from, move.to);
      final led = session.playingHint(from: move.from, to: move.to);
      if (led != null) await _send(led);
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
    setState(() {});
    final status = ref.read(boardSessionNotifierProvider).snapshot?.status;
    final fen = status?.fen;
    if (fen != null) {
      await _maybeEngine(fen, status?.currentPlayer ?? '');
    }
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
    final diff = ref.watch(boardSessionNotifierProvider).snapshot?.status.setupDiff;
    final missing = diff?.missing ?? const <String>[];
    final extra = diff?.extra ?? const <String>[];
    final position = session.position;

    return Scaffold(
      appBar: AppBar(title: Text(position.name(locale))),
      body: desktopFormDetailBody(
        Padding(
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
              const SizedBox(height: 16),
              if (session.phase == EndgamePhase.setupRequired) ...[
                Text(
                  _cs
                      ? 'Rozestav figury podle LED. Barva a dáma vůči králi se nekontrolují.'
                      : 'Set the pieces from the LEDs. Color and queen-versus-king are not checked.',
                ),
                const SizedBox(height: 12),
                Text(_cs ? 'Doplnit: ${missing.isEmpty ? '—' : missing.join(', ')}' : 'Place: ${missing.isEmpty ? '—' : missing.join(', ')}'),
                Text(_cs ? 'Uvolnit: ${extra.isEmpty ? '—' : extra.join(', ')}' : 'Clear: ${extra.isEmpty ? '—' : extra.join(', ')}'),
                const SizedBox(height: 12),
                if (diff == null)
                  OutlinedButton(
                    onPressed: () {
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
              if (session.phase == EndgamePhase.finished)
                Text(
                  _cs ? 'Cíl splněn.' : 'Goal reached.',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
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
