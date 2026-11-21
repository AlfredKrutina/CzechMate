import 'endgame_catalog.dart';

/// Endgame phase cases.
///
/// Values: `setupRequired`, `strategy`, `playing`, `finished`.
enum EndgamePhase { setupRequired, strategy, playing, finished }

/// Three-phase endgame flow. Occupancy only: Hall sensors do not know color.
class EndgameTrainerSession {
  /// Creates a `EndgameTrainerSession`.
  ///
  /// Arguments declared with `this.` are stored on the new instance. Takes
  /// [position].
  EndgameTrainerSession(this.position);

  /// The position.
  ///
  /// Final field. The value is fixed after initialization. Type `EndgamePosition`.
  final EndgamePosition position;
  /// The phase.
  ///
  /// Mutable field. Assigning it does not by itself rebuild a widget. Type
  /// `EndgamePhase`.
  EndgamePhase phase = EndgamePhase.setupRequired;
  /// The commands.
  ///
  /// Final field. The value is fixed after initialization. Type `List<Map<String,
  /// dynamic>>`.
  final List<Map<String, dynamic>> commands = [];
  /// The zone revealed.
  ///
  /// Mutable field. Assigning it does not by itself rebuild a widget. Type `bool`.
  bool zoneRevealed = false;

  /// Begins.
  ///
  /// Synchronous.
  void begin() {
    phase = EndgamePhase.setupRequired;
    zoneRevealed = false;
    commands.add({
      'cmd': 'new_game_fen',
      'fen': position.startFen,
    });
  }

  /// [missing] and [extra] are occupancy squares from `setup_diff`.
  /// Empty lists mean the pieces sit on the right squares, so phase 2 starts.
  void onSetupDiff({
    required List<String> missing,
    required List<String> extra,
  }) {
    if (phase != EndgamePhase.setupRequired) return;
    if (missing.isEmpty && extra.isEmpty) {
      phase = EndgamePhase.strategy;
    }
  }

  /// Reveals key squares.
  ///
  /// Returns `Map<String, dynamic>?`. Returns immediately when `phase !=
  /// EndgamePhase.strategy`.
  Map<String, dynamic>? revealKeySquares() {
    if (phase != EndgamePhase.strategy) return null;
    zoneRevealed = true;
    final command = <String, dynamic>{
      'cmd': 'tutorial_step',
      'zone': position.keySquares,
      'message_key': _key('zone'),
    };
    commands.add(command);
    return command;
  }

  /// Begins sharp play.
  ///
  /// Synchronous. Returns immediately when `phase != EndgamePhase.strategy`.
  void beginSharpPlay() {
    if (phase != EndgamePhase.strategy) return;
    phase = EndgamePhase.playing;
  }

  /// Playings hint.
  ///
  /// Takes [from], [to]. Returns `Map<String, dynamic>?`. Returns immediately when
  /// `phase != EndgamePhase.playing`.
  Map<String, dynamic>? playingHint({String? from, String? to}) {
    if (phase != EndgamePhase.playing) return null;
    final command = <String, dynamic>{
      'cmd': 'tutorial_step',
      'zone': position.keySquares,
      'message_key': _key('hint'),
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
    };
    commands.add(command);
    return command;
  }

  /// Win wants mate or promotion. Draw wants a drawn position.
  bool applyOutcome({
    required bool mate,
    required bool promotion,
    required bool draw,
  }) {
    if (phase != EndgamePhase.playing) return false;
    final success = position.goal == EndgameGoal.win
        ? (mate || promotion)
        : draw;
    if (!success) return false;
    phase = EndgamePhase.finished;
    return true;
  }

  String _key(String suffix) {
    const codes = {
      'mate_queen': 'mq',
      'mate_rook': 'mr',
      'mate_two_bishops': 'mb',
      'pawn_opposition': 'op',
      'pawn_square': 'sq',
      'pawn_key_squares': 'ks',
      'rook_lucena': 'lu',
      'rook_philidor': 'ph',
      'minor_bishop_knight': 'bn',
      'minor_bad_bishop': 'bb',
      'mate_bishops_corner': 'bc',
      'queen_vs_rook_pawn': 'qr',
      'pawn_two_vs_one': 'pp',
      'rook_lucena_bridge': 'lb',
      'rook_philidor_sixth': 'ps',
      'rook_distant_passer': 'dp',
      'minor_good_knight': 'gn',
      'minor_opposite_bishops': 'ob',
      'minor_same_bishops': 'sb',
    };
    final code = codes[position.id] ?? 'eg';
    return 'e.$code.$suffix';
  }
}
