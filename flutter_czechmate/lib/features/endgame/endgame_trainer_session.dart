import 'endgame_catalog.dart';

enum EndgamePhase { setupRequired, strategy, playing, finished }

/// Three-phase endgame flow. Occupancy only: Hall sensors do not know color.
class EndgameTrainerSession {
  EndgameTrainerSession(this.position);

  final EndgamePosition position;
  EndgamePhase phase = EndgamePhase.setupRequired;
  final List<Map<String, dynamic>> commands = [];
  bool zoneRevealed = false;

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

  void beginSharpPlay() {
    if (phase != EndgamePhase.strategy) return;
    phase = EndgamePhase.playing;
  }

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
    };
    final code = codes[position.id] ?? 'eg';
    return 'e.$code.$suffix';
  }
}
