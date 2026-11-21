import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_navigation.dart';
import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/theme/app_motion.dart';
import '../../core/widgets/animated_linear_busy_strip.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/constants/app_environment.dart';
import '../../core/utils/puzzle_uci.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../../core/services/prefs_repository.dart';
import '../../l10n/app_localizations.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../game/board/chess_board_widget.dart';
import '../game/state/game_ui_notifier.dart';
import '../setup/board_setup_wizard_screen.dart';
import 'bundled_puzzles.dart';
import 'puzzle_service.dart';

enum _DailyOverflowAction {
  loadBoard,
  setupWizard,
  addToLibrary,
  openLichess,
  refreshDaily,
  copyFen,
}

/// Puzzle library item.
///
/// Public operations include `PuzzleLibraryItem`, `toJson`,
/// `PuzzleLibraryItem.fromJson`.
class PuzzleLibraryItem {
  /// Creates a `PuzzleLibraryItem`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [id], [title],
  /// [fen], [solution], [themes], [rating], and 1 more arguments.
  PuzzleLibraryItem({
    required this.id,
    required this.title,
    required this.fen,
    this.solution = const [],
    this.themes = const [],
    this.rating,
    this.lineKind,
  });

  /// The ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String id;
  /// The title.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String title;
  /// The FEN.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String fen;
  /// The solution.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> solution;
  /// The themes.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> themes;
  /// The rating.
  ///
  /// Final field. The value is fixed after initialization. Type `int?`.
  final int? rating;

  /// `lichess` keeps the raw daily FEN (opponent setup move is solution[0]).
  /// `player` is already the solver-to-move position.
  final String? lineKind;

  /// Serializes this value into a JSON-compatible map.
  ///
  /// Returns `Map<String, dynamic>`.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'fen': fen,
        'solution': solution,
        'themes': themes,
        'rating': rating,
        if (lineKind != null) 'lineKind': lineKind,
      };

  /// Creates `PuzzleLibraryItem` with `PuzzleLibraryItem.fromJson`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes [j].
  factory PuzzleLibraryItem.fromJson(Map<String, dynamic> j) {
    return PuzzleLibraryItem(
      id: j['id'] as String? ?? '',
      title: j['title'] as String? ?? 'Puzzle',
      fen: j['fen'] as String? ?? '',
      solution: (j['solution'] as List<dynamic>?)?.map((e) => '$e').toList() ??
          const [],
      themes: (j['themes'] as List<dynamic>?)?.map((e) => '$e').toList() ??
          const [],
      rating: (j['rating'] as num?)?.toInt(),
      lineKind: j['lineKind'] as String?,
    );
  }
}

List<PuzzleLibraryItem> _decodeLibrary(String? raw) {
  if (raw == null || raw.trim().isEmpty) return [];
  try {
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) =>
            PuzzleLibraryItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  } catch (_) {
    return [];
  }
}

String _encodeLibrary(List<PuzzleLibraryItem> items) =>
    jsonEncode(items.map((e) => e.toJson()).toList());

class _TrainingPick {
  _TrainingPick({
    required this.title,
    required this.fen,
    this.solution = const [],
    this.lineKind,
    this.rating,
    this.bundled,
  });
  final String title;
  final String fen;
  final List<String> solution;
  final String? lineKind;
  final int? rating;
  final BundledPuzzleItem? bundled;

  String displayTitle(AppLocalizations l10n) =>
      bundled != null ? bundled!.localizedTitle(l10n) : title;
}

String _sideToMove(AppLocalizations l10n, String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  if (parts.length >= 2) {
    return parts[1] == 'b'
        ? l10n.puzzleSideBlackMove
        : l10n.puzzleSideWhiteMove;
  }
  return l10n.puzzleSideUnknown;
}

String _copyFenLabel(AppLocalizations l10n) =>
    l10n.localeName.startsWith('cs') ? 'Kopírovat FEN' : 'Copy FEN';

String _fenCopiedLabel(AppLocalizations l10n) =>
    l10n.localeName.startsWith('cs') ? 'FEN zkopírováno.' : 'FEN copied.';

String _fenPlacement(String fen) {
  final head = fen.trim().split(RegExp(r'\s+'));
  return head.isEmpty ? '' : head.first.toLowerCase();
}

const _puzzleThemeEn = <String, String>{
  'advancedPawn': 'Advanced pawn',
  'advantage': 'Advantage',
  'anastasiaMate': 'Anastasia mate',
  'arabianMate': 'Arabian mate',
  'attackingF2F7': 'Attack on f2/f7',
  'attraction': 'Attraction',
  'backRankMate': 'Back-rank mate',
  'bishopEndgame': 'Bishop endgame',
  'bodenMate': 'Boden mate',
  'capturingDefender': 'Capturing defender',
  'castling': 'Castling',
  'clearance': 'Clearance',
  'crushing': 'Crushing',
  'defensiveMove': 'Defensive move',
  'deflection': 'Deflection',
  'discoveredAttack': 'Discovered attack',
  'doubleBishopMate': 'Double bishop mate',
  'doubleCheck': 'Double check',
  'dovetailMate': 'Dovetail mate',
  'enPassant': 'En passant',
  'equality': 'Equality',
  'exposedKing': 'Exposed king',
  'hangingPiece': 'Hanging piece',
  'hookMate': 'Hook mate',
  'interference': 'Interference',
  'intermezzo': 'Intermezzo',
  'knightEndgame': 'Knight endgame',
  'long': 'Long',
  'master': 'Master',
  'masterVsMaster': 'Master vs master',
  'mateIn2': 'Mate in 2',
  'mateIn3': 'Mate in 3',
  'mateIn4': 'Mate in 4',
  'mateIn5': 'Mate in 5',
  'oneMove': 'One move',
  'pawnEndgame': 'Pawn endgame',
  'pin': 'Pin',
  'promotion': 'Promotion',
  'queenEndgame': 'Queen endgame',
  'queenRookEndgame': 'Queen and rook endgame',
  'queensideAttack': 'Queenside attack',
  'quietMove': 'Quiet move',
  'rookEndgame': 'Rook endgame',
  'sacrifice': 'Sacrifice',
  'short': 'Short',
  'skewer': 'Skewer',
  'smotheredMate': 'Smothered mate',
  'superGM': 'Super GM',
  'trappedPiece': 'Trapped piece',
  'underPromotion': 'Underpromotion',
  'veryLong': 'Very long',
  'xRayAttack': 'X-ray attack',
  'zugzwang': 'Zugzwang',
};

const _puzzleThemeCs = <String, String>{
  'advancedPawn': 'Volný pěšec',
  'advantage': 'Výhoda',
  'anastasiaMate': 'Anastáziin mat',
  'arabianMate': 'Arabský mat',
  'attackingF2F7': 'Útok na f2/f7',
  'attraction': 'Přilákání',
  'backRankMate': 'Mat na poslední řadě',
  'bishopEndgame': 'Střelcová koncovka',
  'bodenMate': 'Bodenův mat',
  'capturingDefender': 'Braní obránce',
  'castling': 'Rošáda',
  'clearance': 'Uvolnění',
  'crushing': 'Drtivá výhoda',
  'defensiveMove': 'Obranný tah',
  'deflection': 'Odlákání',
  'discoveredAttack': 'Odtažný útok',
  'doubleBishopMate': 'Mat dvěma střelci',
  'doubleCheck': 'Dvojšach',
  'dovetailMate': 'Holubička',
  'enPassant': 'Braní mimochodem',
  'equality': 'Rovnováha',
  'exposedKing': 'Obnažený král',
  'hangingPiece': 'Visící figura',
  'hookMate': 'Hákový mat',
  'interference': 'Přerušení',
  'intermezzo': 'Mezivklad',
  'knightEndgame': 'Jezdcová koncovka',
  'long': 'Dlouhá',
  'master': 'Mistr',
  'masterVsMaster': 'Mistr proti mistrovi',
  'mateIn2': 'Mat 2. tahem',
  'mateIn3': 'Mat 3. tahem',
  'mateIn4': 'Mat 4. tahem',
  'mateIn5': 'Mat 5. tahem',
  'oneMove': 'Jeden tah',
  'pawnEndgame': 'Pěšcová koncovka',
  'pin': 'Vazba',
  'promotion': 'Proměna',
  'queenEndgame': 'Dámská koncovka',
  'queenRookEndgame': 'Dáma a věž',
  'queensideAttack': 'Útok na dámském křídle',
  'quietMove': 'Tichý tah',
  'rookEndgame': 'Věžová koncovka',
  'sacrifice': 'Oběť',
  'short': 'Krátká',
  'skewer': 'Špíz',
  'smotheredMate': 'Dušený mat',
  'superGM': 'Super GM',
  'trappedPiece': 'Chycená figura',
  'underPromotion': 'Podproměna',
  'veryLong': 'Velmi dlouhá',
  'xRayAttack': 'Rentgen',
  'zugzwang': 'Zugzwang',
};

String _localizedPuzzleTheme(AppLocalizations l10n, String raw) {
  switch (raw) {
    case 'mateIn1':
      return l10n.puzzleThemeMateIn1;
    case 'endgame':
      return l10n.puzzleThemeEndgame;
    case 'advancedPawn':
      return l10n.puzzleThemeAdvancedPawn;
    case 'opening':
      return l10n.puzzleThemeOpening;
    case 'kingsideAttack':
      return l10n.puzzleThemeKingsideAttack;
    case 'middlegame':
      return l10n.puzzleThemeMiddlegame;
    case 'tactic':
      return l10n.puzzleThemeTactic;
    case 'mate':
      return l10n.puzzleThemeMate;
    case 'fork':
      return l10n.puzzleThemeFork;
    case 'mix':
    case 'mixed':
      return l10n.puzzleThemeMixed;
  }
  final cs = l10n.localeName.startsWith('cs');
  final table = cs ? _puzzleThemeCs : _puzzleThemeEn;
  final known = table[raw];
  if (known != null) return known;
  return raw;
}

Widget _puzzleBoardPreview(BuildContext context, String fen,
    {double maxSide = 420}) {
  final side =
      min(MediaQuery.sizeOf(context).width - 48, maxSide).clamp(160.0, maxSide);
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Center(
      child: SizedBox(
        width: side,
        child: FenBoardPreview(fen: fen),
      ),
    ),
  );
}

Widget _themeChips(BuildContext context, List<String> themes) {
  if (themes.isEmpty) return const SizedBox.shrink();
  final l10n = context.l10n;
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    children: themes.map((t) {
      return Chip(
        label: Text(_localizedPuzzleTheme(l10n, t)),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
    }).toList(),
  );
}

/// Parity iOS `PuzzleView` — Daily (Lichess), Library (prefs), Training (built-in + mix).
class PuzzleScreen extends ConsumerStatefulWidget {
  /// Creates a `PuzzleScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key],
  /// [initialTab].
  const PuzzleScreen({super.key, this.initialTab = 0});

  /// 0 daily, 1 library, 2 timed training.
  final int initialTab;

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends ConsumerState<PuzzleScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  DailyPuzzle? _daily;
  bool _dailyBusy = false;
  String? _dailyErr;
  bool _librarySavedBanner = false;
  String? _libraryRemovingId;
  String? _appliedFenKey;
  String? _appliedFen;
  final _libTitle = TextEditingController();
  final _rnd = Random();
  Timer? _trainingTimer;
  int _trainingRoundSec = 120;
  int _trainingRemaining = 0;
  _TrainingPick? _trainingPick;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _tabs.addListener(() {
      if (_tabs.indexIsChanging) return;
      if (mounted) setState(() {});
      if (_tabs.index != 2) _stopTrainingIfActive();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDaily());
  }

  @override
  void dispose() {
    _trainingTimer?.cancel();
    _tabs.dispose();
    _libTitle.dispose();
    super.dispose();
  }

  Future<void> _loadDaily() async {
    setState(() {
      _dailyBusy = true;
      _dailyErr = null;
      _appliedFenKey = null;
      _appliedFen = null;
    });
    try {
      final p = await PuzzleService.fetchDaily();
      if (mounted) setState(() => _daily = p);
    } catch (e) {
      if (!mounted) return;
      final strings = AppLocalizations.of(context)!;
      setState(() => _dailyErr = userFacingErrorSummary(strings, e));
    } finally {
      if (mounted) setState(() => _dailyBusy = false);
    }
  }

  Future<void> _openLichess() async {
    final u = Uri.parse('https://lichess.org/training/daily');
    if (await canLaunchUrl(u)) {
      await launchUrl(u, mode: LaunchMode.externalApplication);
    }
  }

  List<PuzzleLibraryItem> _library(PrefsRepository p) =>
      _decodeLibrary(p.puzzleLibraryJson);

  List<_TrainingPick> _trainingPool(PrefsRepository p) {
    final mode = p.puzzleTrainingPoolMode;
    final bundled = bundledPuzzleCatalog
        .map((b) => _TrainingPick(
              title: b.title,
              fen: b.fen,
              solution: b.solution,
              lineKind: 'player',
              bundled: b,
            ))
        .toList();
    final lib = _library(p)
        .map((x) => _TrainingPick(
              title: x.title,
              fen: x.fen,
              solution: x.solution,
              lineKind: x.lineKind,
              rating: x.rating,
            ))
        .toList();
    switch (mode) {
      case 'bundledOnly':
        return bundled;
      case 'libraryOnly':
        return lib;
      default:
        return [...bundled, ...lib];
    }
  }

  void _stopTrainingRound() {
    _trainingTimer?.cancel();
    _trainingTimer = null;
    if (mounted) setState(() => _trainingRemaining = 0);
  }

  void _stopTrainingIfActive() {
    if (_trainingRemaining > 0 || _trainingTimer != null) {
      _stopTrainingRound();
    }
  }

  Future<void> _startTrainingRound(PrefsRepository p) async {
    final pool = _trainingPool(p);
    if (pool.isEmpty) {
      if (mounted) {
        final l10n = context.l10n;
        showAppSnackBar(
          context,
          l10n.puzzlePoolEmptySnack,
          errorStyle: true,
        );
      }
      return;
    }
    _trainingTimer?.cancel();
    await p.incrementPuzzleTrainingSessions();
    final pick = pool[_rnd.nextInt(pool.length)];
    final sec = _trainingRoundSec.clamp(30, 600);
    if (!mounted) return;
    setState(() {
      _trainingPick = pick;
      _trainingRemaining = sec;
    });
    _trainingTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_trainingRemaining <= 1) {
        t.cancel();
        _trainingTimer = null;
        setState(() => _trainingRemaining = 0);
        showAppSnackBar(context, context.l10n.puzzleRoundExpiredSnack);
      } else {
        setState(() => _trainingRemaining--);
      }
    });
  }

  Future<void> _saveLibrary(
      PrefsRepository p, List<PuzzleLibraryItem> items) async {
    await p.setPuzzleLibraryJson(_encodeLibrary(items));
    setState(() {});
  }

  bool _dailyInLibrary(PrefsRepository p, DailyPuzzle d) {
    return _library(p).any((x) => x.id == d.id || x.fen == d.fen);
  }

  Future<void> _addDailyToLibrary(PrefsRepository p, DailyPuzzle d) async {
    final list = [..._library(p)];
    if (list.any((x) => x.id == d.id)) return;
    if (!mounted) return;
    final dailyTitle = context.l10n.puzzleDailyTitle(d.id);
    list.insert(
      0,
      PuzzleLibraryItem(
        id: d.id,
        title: dailyTitle,
        fen: d.fen,
        solution: d.solutionMoves,
        themes: d.themes,
        rating: d.rating,
        lineKind: 'lichess',
      ),
    );
    await _saveLibrary(p, list);
    setState(() => _librarySavedBanner = true);
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _librarySavedBanner) {
        setState(() => _librarySavedBanner = false);
      }
    });
  }

  PuzzlePlayLine? _playLine({
    required String fen,
    required List<String> solution,
    String? lineKind,
  }) {
    return normalizePuzzleLine(
      fen: fen,
      solution: solution,
      kind: puzzleLineKindFor(stored: lineKind, solutionLength: solution.length),
    );
  }

  void _tryPuzzleOnScreen(
    WidgetRef ref, {
    required String fen,
    required String title,
    List<String> solution = const [],
    int? rating,
    String? lineKind,
  }) {
    _stopTrainingIfActive();
    final uiN = ref.read(gameUiNotifierProvider.notifier);
    final line = _playLine(fen: fen, solution: solution, lineKind: lineKind);
    if (line == null) {
      showAppSnackBar(context, context.l10n.gameSandboxCouldNotLoadFen,
          errorStyle: true);
      return;
    }
    if (line.moves.isEmpty) {
      uiN.enterSandboxFromCustomFen(line.startFen);
    } else {
      uiN.enterPuzzleChallenge(
        fen: line.startFen,
        title: title,
        solutionUci: line.moves,
        rating: rating,
      );
    }
    focusPlayTab(ref, context);
  }

  void _openBoardSetupWizard(
    BuildContext context, {
    required String fen,
    List<String> solution = const [],
    String title = '',
    String? lineKind,
    int? rating,
  }) {
    _stopTrainingIfActive();
    final line = _playLine(fen: fen, solution: solution, lineKind: lineKind);
    if (line == null) {
      showAppSnackBar(context, context.l10n.gameSandboxCouldNotLoadFen,
          errorStyle: true);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => BoardSetupWizardScreen(
          kind: BoardSetupWizardKind.fenGuided,
          targetFen: line.startFen,
          loadFenWhenDone: true,
          puzzleSolution: line.moves,
          puzzleTitle: title,
          puzzleRating: rating,
        ),
      ),
    );
  }

  String _shownFen(String sourceFen) {
    if (_appliedFenKey == sourceFen &&
        _appliedFen != null &&
        _appliedFen!.trim().isNotEmpty) {
      return _appliedFen!;
    }
    return sourceFen;
  }

  Future<void> _copyFen(String fen) async {
    final text = fen.trim();
    if (text.isEmpty || !mounted) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showAppSnackBar(context, _fenCopiedLabel(context.l10n));
  }

  Future<void> _sendToBoard(
    WidgetRef ref, {
    required String fen,
    List<String> solution = const [],
    String title = '',
    String? lineKind,
    int? rating,
  }) async {
    _stopTrainingIfActive();
    final session = ref.read(boardSessionNotifierProvider);
    if (session.transport != BoardTransport.wifi &&
        session.transport != BoardTransport.ble) {
      showAppSnackBar(
        context,
        context.l10n.puzzleConnectBoardSnack,
        errorStyle: true,
      );
      return;
    }
    final line = _playLine(fen: fen, solution: solution, lineKind: lineKind);
    if (line == null) {
      showAppSnackBar(context, context.l10n.gameSandboxCouldNotLoadFen,
          errorStyle: true);
      return;
    }
    try {
      await ref.read(boardSessionNotifierProvider.notifier).sendPuzzleToBoard(
            fen: line.startFen,
            solution: line.moves,
            title: title,
          );
      if (!mounted) return;
      ref.read(gameUiNotifierProvider.notifier).armBoardPuzzle(
            fen: line.startFen,
            title: title,
            solutionUci: line.moves,
            rating: rating,
          );
      final ui = ref.read(gameUiNotifierProvider);
      final previewOk = line.moves.isEmpty
          ? ui.sandboxMessage != context.l10n.gameSandboxCouldNotLoadFen
          : _fenPlacement(ui.puzzleChallenge?.startFen ?? '') ==
              _fenPlacement(line.startFen);
      if (!previewOk) {
        showAppSnackBar(
          context,
          context.l10n.gameSandboxCouldNotLoadFen,
          errorStyle: true,
        );
        return;
      }
      setState(() {
        _appliedFenKey = fen;
        _appliedFen = line.startFen;
      });
      if (AppEnvironment.staging) {
        debugPrint(
          '[staging] puzzle sent plies=${line.moves.length} kind=$lineKind',
        );
      }
      if (!mounted) return;
      showAppSnackBar(context, context.l10n.puzzleNewGameSentSnack);
      focusPlayTab(ref, context);
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        showAppSnackBar(
          context,
          userFacingErrorSummary(l10n, e),
          errorStyle: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prefs = ref.watch(prefsRepositoryProvider);
    final session = ref.watch(boardSessionNotifierProvider);
    final gameUi = ref.watch(gameUiNotifierProvider);
    final localPuzzle =
        gameUi.puzzleChallenge != null && gameUi.puzzleChallenge!.hasVerifier;
    final pData = session.snapshot?.status.puzzle;
    final isPuzzleActive = pData?.active == true;
    final boardPuzzleLive =
        isPuzzleActive || pData?.setupActive == true;
    final showPuzzleReturnBar = boardPuzzleLive || localPuzzle;
    final compactDailyOverflow = MediaQuery.sizeOf(context).width < 400 &&
        _tabs.index == 0 &&
        _daily != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(switch (_tabs.index) {
          1 => l10n.trainLibrary,
          2 => l10n.trainTimed,
          _ => l10n.trainDaily,
        }),
        actions: [
          if (_tabs.index == 0 && _daily != null)
            PopupMenuButton<_DailyOverflowAction>(
              tooltip: l10n.puzzleMoreActionsTooltip,
              icon: const Icon(Icons.more_vert),
              onSelected: (action) async {
                final d = _daily!;
                switch (action) {
                  case _DailyOverflowAction.loadBoard:
                    await _sendToBoard(
                      ref,
                      fen: d.fen,
                      solution: d.solutionMoves,
                      title: l10n.puzzleDailySolveTitle,
                      lineKind: 'lichess',
                      rating: d.rating,
                    );
                  case _DailyOverflowAction.setupWizard:
                    if (session.transport == BoardTransport.wifi ||
                        session.transport == BoardTransport.ble) {
                      _openBoardSetupWizard(
                        context,
                        fen: d.fen,
                        solution: d.solutionMoves,
                        title: l10n.puzzleDailySolveTitle,
                        lineKind: 'lichess',
                        rating: d.rating,
                      );
                    }
                  case _DailyOverflowAction.addToLibrary:
                    if (!_dailyInLibrary(prefs, d)) {
                      await _addDailyToLibrary(prefs, d);
                    }
                  case _DailyOverflowAction.openLichess:
                    await _openLichess();
                  case _DailyOverflowAction.refreshDaily:
                    await _loadDaily();
                  case _DailyOverflowAction.copyFen:
                    await _copyFen(_shownFen(d.fen));
                }
              },
              itemBuilder: (ctx) {
                final d = _daily!;
                final inLib = _dailyInLibrary(prefs, d);
                final canWizard = session.transport == BoardTransport.wifi ||
                    session.transport == BoardTransport.ble;
                final copyItem = PopupMenuItem(
                  value: _DailyOverflowAction.copyFen,
                  child: Text(_copyFenLabel(l10n)),
                );
                if (!compactDailyOverflow) return [copyItem];
                return [
                  copyItem,
                  PopupMenuItem(
                    value: _DailyOverflowAction.loadBoard,
                    child: Text(l10n.puzzleLoadToBoard),
                  ),
                  PopupMenuItem(
                    value: _DailyOverflowAction.setupWizard,
                    enabled: canWizard,
                    child: Text(l10n.puzzleSetupWizardShort),
                  ),
                  PopupMenuItem(
                    value: _DailyOverflowAction.addToLibrary,
                    enabled: !inLib,
                    child: Text(
                      inLib
                          ? l10n.puzzleAlreadyInLibrary
                          : l10n.puzzleAddToLibrary,
                    ),
                  ),
                  PopupMenuItem(
                    value: _DailyOverflowAction.openLichess,
                    child: Text(l10n.puzzleOpenLichess),
                  ),
                  PopupMenuItem(
                    value: _DailyOverflowAction.refreshDaily,
                    child: Text(l10n.puzzleRefreshDaily),
                  ),
                ];
              },
            ),
        ],
      ),
      body: TabBarView(
        controller: _tabs,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _dailyTab(context, prefs, session, compactDailyOverflow),
          _libraryTab(context, prefs, session),
          _trainingTab(context, prefs, session),
        ],
      ),
      bottomNavigationBar: showPuzzleReturnBar
          ? Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SafeArea(
                child: ListTile(
                  leading: const Icon(Icons.extension),
                  title: Text(
                    boardPuzzleLive
                        ? (pData?.title ?? l10n.puzzleBoardRiddleTitle)
                        : (gameUi.puzzleChallenge?.title ??
                            l10n.puzzleBoardRiddleTitle),
                  ),
                  subtitle: Text(
                    boardPuzzleLive
                        ? (pData?.message ?? '')
                        : context.l10n.gamePuzzleMovesProgress(
                            gameUi.puzzleChallenge!.playedUci.length,
                            gameUi.puzzleChallenge!.solverPlies,
                          ),
                  ),
                  trailing: boardPuzzleLive
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () => focusPlayTab(ref, context),
                              child: Text(l10n.gameReturnLive),
                            ),
                            TextButton(
                              onPressed: () async {
                                try {
                                  await ref
                                      .read(boardSessionNotifierProvider.notifier)
                                      .cancelPuzzle();
                                } catch (_) {}
                                if (!context.mounted) return;
                                focusPlayTab(ref, context);
                              },
                              child: Text(l10n.commonCancel),
                            ),
                          ],
                        )
                      : TextButton.icon(
                    icon: const Icon(Icons.sports_esports_outlined),
                    label: Text(l10n.gameReturnLive),
                    onPressed: () async {
                      await ref
                          .read(gameUiNotifierProvider.notifier)
                          .returnToLiveGame();
                      if (!context.mounted) return;
                      focusPlayTab(ref, context);
                    },
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _dailyTab(
    BuildContext context,
    PrefsRepository prefs,
    BoardSessionState session,
    bool compactOverflowActions,
  ) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_librarySavedBanner)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: ListTile(title: Text(l10n.puzzleSavedToLibraryBanner)),
          ),
        AnimatedLinearBusyStrip(busy: _dailyBusy),
        if (_dailyErr != null)
          ListTile(
            leading: Icon(Icons.error_outline,
                color: Theme.of(context).colorScheme.error),
            title: Text(l10n.userFacingErrDailyPuzzle),
            subtitle: Text(_dailyErr!),
          ),
        if (_daily != null) ...[
          Row(
            children: [
              if (_daily!.rating != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text('${_daily!.rating}',
                      style: Theme.of(context).textTheme.headlineSmall),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_sideToMove(l10n, _daily!.fen),
                        style: Theme.of(context).textTheme.titleMedium),
                    if (_daily!.solutionMoves.isNotEmpty)
                      Text(
                        l10n.puzzleSolutionMoves(_daily!.solutionMoves.length),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (_daily!.themes.isNotEmpty) _themeChips(context, _daily!.themes),
          _puzzleBoardPreview(context, _shownFen(_daily!.fen)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: PressableScale(
                  child: FilledButton(
                    onPressed: () => _tryPuzzleOnScreen(
                      ref,
                      fen: _daily!.fen,
                      title: l10n.puzzleDailySolveTitle,
                      solution: _daily!.solutionMoves,
                      rating: _daily!.rating,
                      lineKind: 'lichess',
                    ),
                    child: Text(l10n.puzzleTryOnScreen),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PressableScale(
                  child: OutlinedButton(
                    onPressed: () => _sendToBoard(
                      ref,
                      fen: _daily!.fen,
                      solution: _daily!.solutionMoves,
                      title: l10n.puzzleDailySolveTitle,
                      lineKind: 'lichess',
                      rating: _daily!.rating,
                    ),
                    child: Text(l10n.puzzleLoadToBoard),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!compactOverflowActions) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (session.transport == BoardTransport.wifi ||
                            session.transport == BoardTransport.ble)
                        ? () => _openBoardSetupWizard(
                              context,
                              fen: _daily!.fen,
                              solution: _daily!.solutionMoves,
                              title: l10n.puzzleDailySolveTitle,
                              lineKind: 'lichess',
                              rating: _daily!.rating,
                            )
                        : null,
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: Text(l10n.puzzleSetupWizardShort),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: _dailyInLibrary(prefs, _daily!)
                        ? null
                        : () => _addDailyToLibrary(prefs, _daily!),
                    child: Text(_dailyInLibrary(prefs, _daily!)
                        ? l10n.puzzleAlreadyInLibrary
                        : l10n.puzzleAddToLibrary),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _openLichess,
                    icon: const Icon(Icons.open_in_browser, size: 18),
                    label: Text(l10n.puzzleOpenLichess),
                  ),
                ),
              ],
            ),
          ],
        ],
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _dailyBusy ? null : _loadDaily,
          child: Text(
            _daily == null ? l10n.puzzleLoadDaily : l10n.puzzleRefreshDaily,
          ),
        ),
      ],
    );
  }

  Widget _libraryTab(
      BuildContext context, PrefsRepository prefs, BoardSessionState session) {
    final l10n = context.l10n;
    final devMode = ref
            .watch(sharedPreferencesProvider)
            .getBool('czechmate.developerModeUnlocked') ??
        false;
    final fenLive =
        ref.watch(gameUiNotifierProvider.select((s) => s.sandboxFenOverride));
    final items = _library(prefs);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(l10n.puzzleSavePositionTitle,
            style: Theme.of(context).textTheme.titleSmall),
        TextField(
            controller: _libTitle,
            decoration: InputDecoration(
              labelText: l10n.puzzleLibNameLabel,
              border: const OutlineInputBorder(),
            )),
        if (devMode && fenLive != null && fenLive.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            l10n.puzzleLibSavedPositionCaption,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            fenLive.trim(),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: () async {
            final t = _libTitle.text.trim();
            final f = fenLive?.trim() ?? '';
            if (f.isEmpty) {
              if (!context.mounted) return;
              showAppSnackBar(
                context,
                l10n.puzzleSaveNeedPosition,
                errorStyle: true,
              );
              return;
            }
            final list = [
              ...items,
              PuzzleLibraryItem(
                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                  title: t.isEmpty ? l10n.puzzleCustomTitle : t,
                  fen: f)
            ];
            await _saveLibrary(prefs, list);
            _libTitle.clear();
            if (!context.mounted) return;
            showAppSnackBar(context, context.l10n.puzzleSavedSnack);
          },
          child: Text(l10n.puzzleAddToLibrary),
        ),
        const Divider(height: 24),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(l10n.puzzleLibraryEmptyHint),
          )
        else
          ...List.generate(items.length, (i) {
            final it = items[i];
            return AnimatedOpacity(
              opacity: _libraryRemovingId == it.id ? 0 : 1,
              duration: AppMotion.crossFade,
              curve: AppMotion.standardCurve,
              child: Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      title: Text(it.title),
                      subtitle: Text(_sideToMove(l10n, it.fen)),
                      trailing: PopupMenuButton<String>(
                        tooltip: l10n.puzzleMoreActionsTooltip,
                        icon: const Icon(Icons.more_vert),
                        onSelected: (value) {
                          if (value == 'fen') unawaited(_copyFen(it.fen));
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'fen',
                            child: Text(_copyFenLabel(l10n)),
                          ),
                        ],
                      ),
                      onTap: () => _tryPuzzleOnScreen(
                        ref,
                        fen: it.fen,
                        title: it.title,
                        solution: it.solution,
                        rating: it.rating,
                        lineKind: it.lineKind,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: LayoutBuilder(
                        builder: (ctx, bc) {
                          final side =
                              min(bc.maxWidth - 8, 280.0).clamp(140.0, 280.0);
                          return Center(
                            child: SizedBox(
                              width: side,
                              child: FenBoardPreview(fen: it.fen),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (session.transport ==
                                          BoardTransport.wifi ||
                                      session.transport == BoardTransport.ble)
                                  ? () => _openBoardSetupWizard(
                                        context,
                                        fen: it.fen,
                                        solution: it.solution,
                                        title: it.title,
                                        lineKind: it.lineKind,
                                        rating: it.rating,
                                      )
                                  : null,
                              icon: const Icon(Icons.auto_fix_high, size: 18),
                              label: Text(l10n.puzzleSetupOnBoard),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: l10n.puzzleLibraryRemoveConfirm,
                            onPressed: () async {
                              final removeId = it.id;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) {
                                  final cs = Theme.of(ctx).colorScheme;
                                  return AlertDialog(
                                    title: Text(l10n.puzzleLibraryRemoveTitle),
                                    content: Text(
                                      l10n.puzzleLibraryRemoveBody(it.title),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(false),
                                        child: Text(l10n.commonCancel),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(true),
                                        style: TextButton.styleFrom(
                                          foregroundColor: cs.error,
                                        ),
                                        child: Text(
                                            l10n.puzzleLibraryRemoveConfirm),
                                      ),
                                    ],
                                  );
                                },
                              );
                              if (ok != true || !context.mounted) return;
                              setState(() => _libraryRemovingId = removeId);
                              await Future<void>.delayed(AppMotion.crossFade);
                              if (!context.mounted) return;
                              final next = _library(prefs)
                                  .where((x) => x.id != removeId)
                                  .toList();
                              await _saveLibrary(prefs, next);
                              if (mounted) {
                                setState(() => _libraryRemovingId = null);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _trainingTab(
      BuildContext context, PrefsRepository prefs, BoardSessionState session) {
    final l10n = context.l10n;
    final mode = prefs.puzzleTrainingPoolMode;
    final poolN = _trainingPool(prefs).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(l10n.puzzlePoolModeTitle,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        SegmentedButton<String>(
          segments: [
            ButtonSegment<String>(
              value: 'mixed',
              label: Text(l10n.puzzlePoolMixed),
            ),
            ButtonSegment<String>(
              value: 'bundledOnly',
              label: Text(l10n.puzzlePoolBundled),
            ),
            ButtonSegment<String>(
              value: 'libraryOnly',
              label: Text(l10n.puzzlePoolLibrary),
            ),
          ],
          selected: {mode},
          onSelectionChanged: (Set<String> s) async {
            if (s.isEmpty) return;
            await prefs.setPuzzleTrainingPoolMode(s.first);
            setState(() {});
          },
        ),
        const SizedBox(height: 8),
        Text(
          l10n.puzzleTrainingPoolStats(
            poolN,
            prefs.puzzleTrainingSessionsStarted,
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const Divider(height: 24),
        Text(l10n.puzzleTimedRoundTitle,
            style: Theme.of(context).textTheme.titleSmall),
        Text(l10n.puzzleTimedRoundBody,
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('${_trainingRoundSec}s',
                style: Theme.of(context).textTheme.titleMedium),
            Expanded(
              child: Slider(
                value: _trainingRoundSec.toDouble().clamp(30, 600),
                min: 30,
                max: 600,
                divisions: 38,
                label: '${_trainingRoundSec}s',
                onChanged: (v) => setState(
                    () => _trainingRoundSec = v.round().clamp(30, 600)),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: PressableScale(
                child: FilledButton(
                  onPressed: _trainingRemaining > 0
                      ? null
                      : () => _startTrainingRound(prefs),
                  child: Text(l10n.puzzleNewRound),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _trainingRemaining > 0 ? _stopTrainingRound : null,
                child: Text(l10n.puzzleStop),
              ),
            ),
          ],
        ),
        if (_trainingPick != null) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_trainingRemaining > 0)
                    Text(l10n.puzzleRemainingSeconds(_trainingRemaining),
                        style: Theme.of(context).textTheme.headlineSmall),
                  Text(_trainingPick!.displayTitle(l10n),
                      style: Theme.of(context).textTheme.titleMedium),
                  Text(_sideToMove(l10n, _trainingPick!.fen),
                      style: Theme.of(context).textTheme.bodySmall),
                  _puzzleBoardPreview(
                      context, _shownFen(_trainingPick!.fen),
                      maxSide: 360),
                  Align(
                    alignment: Alignment.centerRight,
                    child: PopupMenuButton<String>(
                      tooltip: l10n.puzzleMoreActionsTooltip,
                      icon: const Icon(Icons.more_vert),
                      onSelected: (value) {
                        if (value == 'fen') {
                          unawaited(_copyFen(_shownFen(_trainingPick!.fen)));
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem(
                          value: 'fen',
                          child: Text(_copyFenLabel(l10n)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  PressableScale(
                    child: FilledButton(
                      onPressed: () => _tryPuzzleOnScreen(
                        ref,
                        fen: _trainingPick!.fen,
                        title: _trainingPick!.displayTitle(l10n),
                        solution: _trainingPick!.solution,
                        lineKind: _trainingPick!.lineKind,
                        rating: _trainingPick!.rating,
                      ),
                      child: Text(l10n.puzzleSolveOnScreen),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => _sendToBoard(
                      ref,
                      fen: _trainingPick!.fen,
                      solution: _trainingPick!.solution,
                      title: _trainingPick!.displayTitle(l10n),
                      lineKind: _trainingPick!.lineKind,
                      rating: _trainingPick!.rating,
                    ),
                    child: Text(l10n.puzzleLoadToBoardShort),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: (session.transport == BoardTransport.wifi ||
                            session.transport == BoardTransport.ble)
                        ? () => _openBoardSetupWizard(
                              context,
                              fen: _trainingPick!.fen,
                              solution: _trainingPick!.solution,
                              title: _trainingPick!.displayTitle(l10n),
                              lineKind: _trainingPick!.lineKind,
                              rating: _trainingPick!.rating,
                            )
                        : null,
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: Text(l10n.puzzleSetupWizardShort),
                  ),
                ],
              ),
            ),
          ),
        ],
        const Divider(height: 32),
        Text(l10n.puzzleBundledOfflineTitle,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        for (final b in bundledPuzzleCatalog)
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  title: Text(b.localizedTitle(l10n)),
                  subtitle: Text(b.localizedSubtitle(l10n)),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _tryPuzzleOnScreen(
                    ref,
                    fen: b.fen,
                    title: b.localizedTitle(l10n),
                    solution: b.solution,
                    lineKind: 'player',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: LayoutBuilder(
                    builder: (ctx, bc) {
                      final side =
                          min(bc.maxWidth - 8, 260.0).clamp(140.0, 260.0);
                      return Center(
                        child: SizedBox(
                          width: side,
                          child: FenBoardPreview(fen: b.fen),
                        ),
                      );
                    },
                  ),
                ),
                if (b.themes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: _themeChips(context, b.themes),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: OutlinedButton.icon(
                    onPressed: (session.transport == BoardTransport.wifi ||
                            session.transport == BoardTransport.ble)
                        ? () => _openBoardSetupWizard(
                              context,
                              fen: b.fen,
                              solution: b.solution,
                              title: b.localizedTitle(l10n),
                              lineKind: 'player',
                            )
                        : null,
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: Text(l10n.puzzleSetupWizardLabel),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
