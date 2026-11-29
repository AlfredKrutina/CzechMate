import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/models/game_status_models.dart';
import '../../core/utils/board_setup_fen_steps.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../setup/board_setup_wizard_screen.dart';
import 'opening_catalog_repository.dart';
import 'opening_common_mistake.dart';
import 'opening_feedback_l10n.dart';
import 'opening_led_guide.dart';
import 'opening_lesson_board.dart';
import 'opening_progress_repository.dart';
import 'opening_rationale.dart';
import 'opening_virtual_line.dart';
import 'opening_walkthrough.dart';

/// Opening trainer screen is a full-screen route.
///
/// Extends `ConsumerStatefulWidget`. Public operations include
/// `OpeningTrainerScreen`, `isDrillLike`, `createState`. The paired state is
/// created by `createState` and disposed with the element.
class OpeningTrainerScreen extends ConsumerStatefulWidget {
  /// Creates a `OpeningTrainerScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [lineId],
  /// [mode], [opponentMode].
  const OpeningTrainerScreen({
    super.key,
    required this.lineId,
    this.mode = 'learn',
    this.opponentMode = 'physical',
  });

  /// The line ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String lineId;
  /// The mode.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String mode;
  /// The opponent mode.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String opponentMode;

  /// The is drill like.
  ///
  /// Returns `bool`.
  bool get isDrillLike => mode == 'drill' || mode == 'timed' || mode == 'mirror';

  /// Creates the mutable state paired with this widget.
  ///
  /// Returns `ConsumerState<OpeningTrainerScreen>`.
  @override
  ConsumerState<OpeningTrainerScreen> createState() =>
      _OpeningTrainerScreenState();
}

class _OpeningTrainerScreenState extends ConsumerState<OpeningTrainerScreen> {
  OpeningLine? _line;
  String? _error;
  bool _busy = false;
  String _feedback = 'none';
  int _playerPly = 0;
  int _playerTotal = 0;
  int _drillErrors = 0;
  int _timedSecondsLeft = 90;
  bool _timedExpired = false;
  bool _progressSaved = false;
  bool _setupWizardInFlight = false;
  bool _hintUsed = false;
  String? _sentStepKey;
  int _seenWrong = 0;
  Timer? _countdownTimer;
  OpeningVirtualLine? _virtual;

  static const _timedLimitSec = 90;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  bool _isCs() {
    if (!mounted) return true;
    return Localizations.localeOf(context).languageCode.startsWith('cs');
  }

  void _startTimedCountdown() {
    if (widget.mode != 'timed') return;
    _countdownTimer?.cancel();
    _timedSecondsLeft = _timedLimitSec;
    _timedExpired = false;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_feedback == 'complete') {
        t.cancel();
        return;
      }
      setState(() {
        _timedSecondsLeft--;
        if (_timedSecondsLeft <= 0) {
          _timedExpired = true;
          t.cancel();
        }
      });
      if (_timedExpired) {
        showGlassSnackBar(
          context,
          _isCs() ? 'Čas vypršel' : 'Time is up',
        );
        _cancel();
      }
    });
  }

  Future<void> _saveProgressIfNeeded() async {
    if (_progressSaved || _feedback != 'complete') return;
    _progressSaved = true;
    await ref.read(openingProgressRepositoryProvider).recordCompletion(
          lineId: widget.lineId,
          mode: widget.mode,
          drillErrors: _drillErrors,
          timedSuccess: widget.mode != 'timed' || !_timedExpired,
          hintUsed: _hintUsed,
        );
  }

  Future<void> _sendTutorial(OpeningTutorialCommand step) async {
    final key = '${step.messageKey}:${step.from}${step.to}';
    if (_sentStepKey == key) return;
    _sentStepKey = key;
    try {
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .postTrainingCommand(step.toJson());
    } catch (_) {}
  }

  void _pushGuidedStep(OpeningTrainingStatusJson opening) {
    if (widget.isDrillLike || _feedback == 'complete') return;
    if (_feedback == 'wrong' ||
        _feedback == 'illegal' ||
        _feedback == 'mistake_hint') {
      return;
    }
    final line = _line;
    final ply = opening.plyIndex;
    if (line == null || ply == null) return;
    final step = OpeningWalkthrough.stepFor(
      line: line,
      ply: ply,
      guided: true,
      hint: false,
    );
    if (step == null) return;
    unawaited(_sendTutorial(step));
  }

  Future<void> _load() async {
    try {
      final line = await OpeningCatalogRepository().findById(widget.lineId);
      if (!mounted) return;
      if (line == null) {
        setState(() => _error = _isCs() ? 'Linie nenalezena' : 'Opening not found');
        return;
      }
      setState(() {
        _line = line;
        _playerTotal = line.playerPlyIndices.length;
      });
      await _startLesson(line);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  bool _screenPlay() {
    if (widget.opponentMode == 'virtual') return true;
    return ref.read(boardSessionNotifierProvider).transport == BoardTransport.none;
  }

  void _armVirtual(OpeningLine line) {
    _virtual = OpeningVirtualLine(line);
    _feedback = _virtual!.feedback;
    _playerPly = 0;
  }

  void _onVirtualMove(String from, String to) {
    final virtual = _virtual;
    if (virtual == null || virtual.complete) return;
    virtual.play(from, to);
    final line = _line;
    setState(() {
      _feedback = virtual.feedback;
      if (line != null) {
        _playerPly = line.playerPlyIndices.where((index) => index < virtual.ply).length;
      }
    });
    if (virtual.complete) unawaited(_saveProgressIfNeeded());
  }

  Future<void> _startLesson(OpeningLine line) async {
    final screenPlay = _screenPlay();
    if (screenPlay) _armVirtual(line);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .postOpeningAction(line.toStartPayload(
            mode: widget.mode,
            opponentMode: widget.opponentMode,
          ));
      final opening = ref
          .read(boardSessionNotifierProvider)
          .snapshot
          ?.status
          .openingTraining;
      if (opening?.setupPhase == true && !screenPlay) {
        if (mounted) {
          showGlassSnackBar(
            context,
            _isCs()
                ? 'Deska nesedí se startovní pozicí — nastav figurky'
                : 'Board does not match the start — set up the pieces',
          );
        }
        return;
      }
      _startTimedCountdown();
      if (mounted) {
        final msg = screenPlay
            ? context.l10n.openingPlayOnScreen
            : switch (widget.mode) {
          'drill' => _isCs()
              ? 'Drill — táhni bez komentářů v textu'
              : 'Drill — play without move comments',
          'timed' => _isCs()
              ? 'Na čas $_timedLimitSec s — začni!'
              : 'Timed $_timedLimitSec s — go!',
          _ => _isCs() ? 'Lekce spuštěna — táhni na desce' : 'Lesson started — play on the board',
        };
        showGlassSnackBar(context, msg);
      }
    } catch (e) {
      if (screenPlay) return;
      if (mounted) {
        setState(() => _error = userFacingErrorSummary(context.l10n, e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSetupWizard(OpeningLine line) async {
    if (_setupWizardInFlight || !mounted) return;
    _setupWizardInFlight = true;
    final useStandard =
        line.startFen.trim() == BoardSetupFenSteps.standardStartFen;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => BoardSetupWizardScreen(
            kind: useStandard
                ? BoardSetupWizardKind.standardStart
                : BoardSetupWizardKind.fenGuided,
            targetFen: useStandard ? null : line.startFen,
            loadFenWhenDone: !useStandard,
          ),
        ),
      );
      if (!mounted) return;
      await _startLesson(line);
    } finally {
      _setupWizardInFlight = false;
    }
  }

  Future<void> _hint() async {
    final line = _line;
    if (line != null) {
      final indices = line.playerPlyIndices;
      final ply = _playerPly >= 0 && _playerPly < indices.length
          ? indices[_playerPly]
          : null;
      if (ply != null) {
        if (widget.isDrillLike) _hintUsed = true;
        _sentStepKey = null;
        final step = OpeningWalkthrough.stepFor(
          line: line,
          ply: ply,
          guided: !widget.isDrillLike,
          hint: true,
        );
        if (step != null) {
          await _sendTutorial(step);
          return;
        }
      }
    }
  }

  Future<void> _cancel() async {
    _countdownTimer?.cancel();
    final n = ref.read(boardSessionNotifierProvider.notifier);
    await n.postOpeningRaw({'action': 'cancel'});
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _checkpointAck() async {
    final n = ref.read(boardSessionNotifierProvider.notifier);
    try {
      await n.postOpeningRaw({'action': 'checkpoint_ack'});
      if (mounted) {
        showGlassSnackBar(
          context,
          _isCs() ? 'Deska srovnaná — pokračuj' : 'Board synced — continue',
        );
      }
    } catch (e) {
      if (mounted) {
        showGlassSnackBar(
          context,
          _isCs()
              ? 'Deska ještě nesedí — uprav figurky podle návodu'
              : 'Board still mismatched — adjust pieces per guide',
        );
      }
    }
  }

  static String _squareFromIndex(int index) {
    final col = index % 8;
    final row = index ~/ 8;
    return '${String.fromCharCode(97 + col)}${row + 1}';
  }

  List<String> _checkpointDiffSquares({
    required List<int>? matrix,
    required List<int>? expected,
  }) {
    if (matrix == null ||
        expected == null ||
        matrix.length < 64 ||
        expected.length < 64) {
      return const [];
    }
    final out = <String>[];
    for (var i = 0; i < 64; i++) {
      if (matrix[i] != expected[i]) {
        out.add(_squareFromIndex(i));
      }
    }
    return out;
  }

  List<String> _checkpointMismatches({
    required List<int>? matrix,
    required List<int>? expected,
  }) {
    if (matrix == null ||
        expected == null ||
        matrix.length < 64 ||
        expected.length < 64) {
      return const [];
    }
    final out = <String>[];
    for (var i = 0; i < 64; i++) {
      if (matrix[i] != expected[i]) {
        final sq = _squareFromIndex(i);
        if (expected[i] == 1 && matrix[i] == 0) {
          out.add(_isCs() ? 'Polož figurku na $sq' : 'Place a piece on $sq');
        } else if (expected[i] == 0 && matrix[i] == 1) {
          out.add(_isCs() ? 'Zvedni figurku z $sq' : 'Remove piece from $sq');
        } else {
          out.add(_isCs() ? 'Uprav pole $sq' : 'Fix square $sq');
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).languageCode;
    final session = ref.watch(boardSessionNotifierProvider);
    final opening = session.snapshot?.status.openingTraining;
    final matrix = session.snapshot?.status.matrixOccupied;
    final screenPlay = _screenPlay();
    if (screenPlay && _virtual == null && _line != null) {
      final pending = _line!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _virtual != null) return;
        setState(() => _armVirtual(pending));
      });
    }
    if (opening != null && !screenPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final prevFeedback = _feedback;
        setState(() {
          final wrong = opening.wrongMoveCount;
          if (wrong != null && wrong > _seenWrong) {
            _drillErrors += wrong - _seenWrong;
            _seenWrong = wrong;
          } else if (wrong == null &&
              (opening.feedback == 'wrong' || opening.feedback == 'illegal') &&
              prevFeedback != opening.feedback) {
            _drillErrors++;
          }
          _feedback = opening.feedback ?? 'none';
          _playerPly = opening.playerPlyIndex ?? 0;
          _playerTotal = opening.playerPlyTotal ?? _playerTotal;
        });
        if (_feedback == 'complete' && prevFeedback != 'complete') {
          await _saveProgressIfNeeded();
        }
        if (opening.setupPhase == true &&
            opening.active != true &&
            _line != null &&
            !_setupWizardInFlight) {
          unawaited(_openSetupWizard(_line!));
        }
        _pushGuidedStep(opening);
      });
    }

    final isSetupPhase = opening?.setupPhase == true && opening?.active != true;
    final isOpponentTurn = _feedback == 'opponent_turn' ||
        opening?.awaitingOpponentPhysical == true;
    final isMistakeHint = _feedback == 'mistake_hint';
    final isCheckpoint =
        _feedback == 'checkpoint' || opening?.awaitingCheckpointAck == true;
    final physicalSynced = opening?.physicalSynced == true;
    final mismatches = isCheckpoint
        ? _checkpointMismatches(
            matrix: matrix,
            expected: opening?.checkpointExpectedOccupied,
          )
        : const <String>[];
    final checkpointSquares = isCheckpoint
        ? _checkpointDiffSquares(
            matrix: matrix,
            expected: opening?.checkpointExpectedOccupied,
          )
        : const <String>[];

    final line = _line;
    final guidePly = opening?.plyIndex;
    final plyGuide = line != null && guidePly != null
        ? OpeningLedGuide.of(line.id, guidePly)
        : null;
    final stepComment = line?.commentForPlayerPly(_playerPly, locale);
    final opponentComment = line?.commentForOpponentPly(opening?.plyIndex, locale);
    final showOpponentComment = !widget.isDrillLike &&
        isOpponentTurn &&
        widget.opponentMode == 'physical' &&
        opponentComment != null &&
        opponentComment.isNotEmpty;
    final idea = line?.ideaForLocale(locale);
    final showRationale = !widget.isDrillLike &&
        _playerPly == 0 &&
        line?.rationale != null;
    final modeLabel = OpeningFeedbackL10n.modeLabel(locale, widget.mode);
    final squares = OpeningFeedbackL10n.moveSquares(
      expectedFrom: opening?.expectedFrom,
      expectedTo: opening?.expectedTo,
      lineUci: line?.lineUci ?? const [],
      playerPlyIndices: line?.playerPlyIndices ?? const [],
      playerPlyIndex: _playerPly,
      statusPly: opening?.plyIndex,
      opponentTurn: isOpponentTurn,
    );
    var from = squares.from;
    var to = squares.to;
    final expected = screenPlay ? _virtual?.expectedUci : null;
    if (expected != null && expected.length >= 4) {
      from = expected.substring(0, 2);
      to = expected.substring(2, 4);
    }
    final instruction = OpeningFeedbackL10n.moveLabel(
      locale: locale,
      playerPlyIndex: _playerPly,
      playerPlyTotal: _playerTotal,
      from: from,
      to: to,
      feedback: _feedback,
      drillLike: widget.isDrillLike,
      isSetupPhase: isSetupPhase,
      isCheckpoint: isCheckpoint,
      physicalSynced: physicalSynced,
      mismatchCount: mismatches.length,
      physicalMatch: opening?.physicalMatch ?? true,
      opponentMode: widget.opponentMode,
    );
    final opponentHint =
        OpeningFeedbackL10n.opponentModeHint(locale, widget.opponentMode);
    final mistakeHint = openingCommonMistakeHint(
      mistakes: line?.commonMistakes ?? const [],
      plyIndex: opening?.plyIndex,
      lastWrongUci: opening?.lastWrongUci,
      locale: locale,
    );
    final showMistakePedagogy = (_feedback == 'wrong' || _feedback == 'illegal') &&
        mistakeHint != null &&
        mistakeHint.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(line?.nameForLocale(locale) ?? l10n.learnAppBarTitle),
        actions: [
          if (widget.mode == 'timed')
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Text(
                  '${_timedSecondsLeft}s',
                  style: TextStyle(
                    color: _timedSecondsLeft <= 10
                        ? Theme.of(context).colorScheme.error
                        : null,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          IconButton(onPressed: _busy ? null : _cancel, icon: const Icon(Icons.close)),
        ],
      ),
      body: desktopFormDetailBody(
        Padding(
          padding: const EdgeInsets.all(16),
          child: line == null
              ? (_error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    )
                  : const Center(child: CircularProgressIndicator()))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null) ...[
                      Material(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onErrorContainer,
                                      ),
                                ),
                              ),
                              TextButton(
                                onPressed: _busy ? null : () => _startLesson(line),
                                child: Text(
                                  _isCs() ? 'Zkusit znovu' : 'Retry',
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => setState(() => _error = null),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      'ECO ${line.eco} · ${line.side.toLowerCase() == 'black' ? (_isCs() ? 'Černé' : 'Black') : (_isCs() ? 'Bílé' : 'White')} · $modeLabel',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                        OpeningLessonBoardPreview(
                          line: line,
                          hintFrom: from.isEmpty ? null : from,
                          hintTo: to.isEmpty ? null : to,
                          checkpointSquares: checkpointSquares,
                          fenOverride: screenPlay ? _virtual?.chess.fen : null,
                          onVirtualMove: screenPlay && _feedback != 'complete'
                              ? _onVirtualMove
                              : null,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          instruction,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        if (showMistakePedagogy) ...[
                          const SizedBox(height: 8),
                          Text(
                            mistakeHint,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.tertiary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                        if (widget.isDrillLike &&
                            (_feedback == 'wrong' || _feedback == 'illegal')) ...[
                          const SizedBox(height: 8),
                          Text(
                            _isCs()
                                ? 'Špatný tah — vrať figuru a zkus znovu, nebo si vezmi nápovědu.'
                                : 'Wrong move — take it back and try again, or take the hint.',
                          ),
                        ],
                        if (showOpponentComment) ...[
                          const SizedBox(height: 8),
                          Text(
                            opponentComment,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.secondary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                        if (!widget.isDrillLike && idea != null && idea.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(idea, style: Theme.of(context).textTheme.bodyLarge),
                        ],
                        if (!widget.isDrillLike && plyGuide != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            '${plyGuide.san} — ${plyGuide.why(locale)}',
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ],
                        if (showRationale) ...[
                          const SizedBox(height: 8),
                          OpeningRationalePanel(
                            rationale: line.rationale!,
                            locale: locale,
                            compact: true,
                          ),
                        ],
                        if (!widget.isDrillLike &&
                            _playerPly > 0 &&
                            stepComment != null &&
                            stepComment.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            stepComment,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                          ),
                        ],
                        if (widget.isDrillLike) ...[
                          const SizedBox(height: 8),
                          Text(_isCs() ? 'Chyby: $_drillErrors' : 'Errors: $_drillErrors'),
                        ],
                        const SizedBox(height: 16),
                        LinearProgressIndicator(
                          value: _playerTotal == 0
                              ? null
                              : (_playerPly + 1) / _playerTotal,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _isCs()
                              ? 'Tah hráče ${_playerPly + 1} / $_playerTotal'
                              : 'Your move ${_playerPly + 1} / $_playerTotal',
                        ),
                        if (opening?.wrongMoveCount != null &&
                            opening!.wrongMoveCount! > 0)
                          Text(
                            _isCs()
                                ? 'Špatné pokusy: ${opening.wrongMoveCount}'
                                : 'Wrong attempts: ${opening.wrongMoveCount}',
                          ),
                        if (isOpponentTurn && opponentHint != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            opponentHint,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        if (isSetupPhase) ...[
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: (_busy || _setupWizardInFlight)
                                ? null
                                : () => _openSetupWizard(line),
                            child: Text(_isCs() ? 'Nastavit desku' : 'Set up board'),
                          ),
                        ],
                        if (isMistakeHint) ...[
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _busy ? null : _hint,
                            child: Text(_isCs() ? 'Zobrazit tah na LED' : 'Show move on LED'),
                          ),
                        ],
                        if (isCheckpoint) ...[
                          const SizedBox(height: 16),
                          if (mismatches.isEmpty && !physicalSynced)
                            Text(_isCs() ? 'Načítám stav matice…' : 'Loading matrix state…')
                          else if (mismatches.isEmpty)
                            Text(
                              _isCs() ? 'Deska sedí — můžeš pokračovat.' : 'Board matches — you can continue.',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            )
                          else
                            ...mismatches.take(8).map(
                                  (m) => Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.circle, size: 8),
                                        const SizedBox(width: 8),
                                        Expanded(child: Text(m)),
                                      ],
                                    ),
                                  ),
                                ),
                        ],
                        const Spacer(),
                        if (isCheckpoint)
                          FilledButton(
                            onPressed: (_busy || !physicalSynced) ? null : _checkpointAck,
                            child: Text(
                              physicalSynced
                                  ? (_isCs() ? 'Deska srovnaná — pokračovat' : 'Synced — continue')
                                  : (_isCs()
                                      ? 'Nejdřív srovnej desku (${mismatches.length} rozdílů)'
                                      : 'Sync board first (${mismatches.length} diffs)'),
                            ),
                          ),
                        const SizedBox(height: 8),
                        if (!isCheckpoint &&
                            !isSetupPhase &&
                            !isMistakeHint &&
                            !isOpponentTurn &&
                            _feedback != 'complete')
                          OutlinedButton(
                            onPressed: _busy ? null : _hint,
                            child: Text(
                              widget.isDrillLike
                                  ? (_isCs() ? 'Nápověda' : 'Hint')
                                  : (_isCs() ? 'Znovu rozsvítit tah' : 'Show the move again'),
                            ),
                          ),
                        if (_feedback == 'complete' && widget.isDrillLike)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              _isCs()
                                  ? 'Mastery ${OpeningMastery.percent(errors: _drillErrors, hinted: _hintUsed)} %'
                                  : 'Mastery ${OpeningMastery.percent(errors: _drillErrors, hinted: _hintUsed)}%',
                            ),
                          ),
                        if (_feedback == 'complete')
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: FilledButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: Text(_isCs() ? 'Hotovo' : 'Done'),
                            ),
                          ),
                      ],
                    ),
        ),
      ),
    );
  }
}
