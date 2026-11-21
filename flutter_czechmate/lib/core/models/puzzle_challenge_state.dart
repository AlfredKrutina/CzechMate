/// Puzzle being played in the sandbox, checked against a reference UCI line.
///
/// The line is solver-first (solver, opponent, solver, …), as published by
/// Lichess and the local puzzle library.
class PuzzleChallengeState {
  /// [playedUci] defaults to empty. [rating] is optional metadata.
  const PuzzleChallengeState({
    required this.title,
    required this.startFen,
    required this.solutionUci,
    this.playedUci = const [],
    this.rating,
  });

  /// Human-readable puzzle title. Not localized here.
  final String title;

  /// FEN before the first move of the line.
  final String startFen;

  /// Full reference line, solver moves on even indexes.
  final List<String> solutionUci;

  /// UCI moves already entered on the board, in order.
  final List<String> playedUci;

  /// Puzzle rating when the source provided one.
  final int? rating;

  /// True when [solutionUci] is non-empty and moves can be checked.
  bool get hasVerifier => solutionUci.isNotEmpty;

  /// Solver moves in a solver-first line (solver, opponent, solver…).
  int get solverPlies =>
      solutionUci.isEmpty ? 0 : (solutionUci.length + 1) ~/ 2;

  /// Alias of [solverPlies]. Kept so call sites can talk about the target length.
  int get targetPlies => solverPlies;

  /// Copy with a replaced [playedUci]. Other fields are kept.
  ///
  /// Passing null keeps the current played line. Does not validate that the
  /// line is legal or a prefix of [solutionUci].
  PuzzleChallengeState copyWith({
    List<String>? playedUci,
  }) {
    return PuzzleChallengeState(
      title: title,
      startFen: startFen,
      solutionUci: solutionUci,
      playedUci: playedUci ?? this.playedUci,
      rating: rating,
    );
  }
}
