enum EndgameTheme { basicMate, pawn, rook, minor }

enum EndgameGoal { win, draw }

enum EndgameColor { white, black }

/// One endgame lesson: start position, goal, LED squares, engine strength.
class EndgamePosition {
  const EndgamePosition({
    required this.id,
    required this.theme,
    required this.difficulty,
    required this.nameCs,
    required this.nameEn,
    required this.startFen,
    required this.playerColor,
    required this.goal,
    required this.keySquares,
    required this.cardCs,
    required this.cardEn,
    required this.stockfishElo,
  });

  final String id;
  final EndgameTheme theme;
  final int difficulty;
  final String nameCs;
  final String nameEn;
  final String startFen;
  final EndgameColor playerColor;
  final EndgameGoal goal;
  final List<String> keySquares;
  final String cardCs;
  final String cardEn;
  final int stockfishElo;

  String name(String locale) => locale.startsWith('cs') ? nameCs : nameEn;

  String card(String locale) => locale.startsWith('cs') ? cardCs : cardEn;

  bool get playerWhite => playerColor == EndgameColor.white;

  /// Depth passed to the existing Stockfish client. Elo is the lesson recommendation.
  int get stockfishDepth {
    final elo = stockfishElo;
    if (elo <= 600) return 6;
    if (elo <= 900) return 8;
    if (elo <= 1200) return 10;
    if (elo <= 1500) return 12;
    if (elo <= 1800) return 14;
    return 16;
  }
}

abstract final class EndgameCatalog {
  static const positions = <EndgamePosition>[
    EndgamePosition(
      id: 'mate_queen',
      theme: EndgameTheme.basicMate,
      difficulty: 1,
      nameCs: 'Dáma a král',
      nameEn: 'Queen and king',
      startFen: '4k3/8/8/8/8/8/8/3QK3 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['d7', 'e7', 'f7', 'd8', 'e8', 'f8'],
      cardCs: 'Odstřihni krále dámou na řadu a králem ho dotlač k okraji.',
      cardEn: 'Cut the king off with the queen, then drive it to the edge.',
      stockfishElo: 600,
    ),
    EndgamePosition(
      id: 'mate_rook',
      theme: EndgameTheme.basicMate,
      difficulty: 1,
      nameCs: 'Věž a král',
      nameEn: 'Rook and king',
      startFen: '4k3/8/8/8/8/8/8/R3K3 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['a8', 'h8', 'e7', 'a7'],
      cardCs: 'Věž drží řadu, král jde naproti. Mat je na okraji.',
      cardEn: 'The rook holds a rank, the king steps opposite. Mate is on the edge.',
      stockfishElo: 800,
    ),
    EndgamePosition(
      id: 'mate_two_bishops',
      theme: EndgameTheme.basicMate,
      difficulty: 2,
      nameCs: 'Dva střelci',
      nameEn: 'Two bishops',
      startFen: '4k3/8/8/8/8/8/8/2B1KB2 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['a8', 'h1', 'c7', 'f7'],
      cardCs: 'Střelci tvoří plot. Mat patří do rohu, ne na okraj uprostřed.',
      cardEn: 'The bishops form a fence. Mate belongs in a corner, not mid-edge.',
      stockfishElo: 1100,
    ),
    EndgamePosition(
      id: 'pawn_opposition',
      theme: EndgameTheme.pawn,
      difficulty: 2,
      nameCs: 'Opozice králů',
      nameEn: 'King opposition',
      startFen: '8/4k3/8/4K3/4P3/8/8/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['d6', 'e6', 'f6'],
      cardCs: 'Získej opozici a klíčová pole d6, e6 a f6 před pěšcem.',
      cardEn: 'Take the opposition and the key squares d6, e6 and f6 in front of the pawn.',
      stockfishElo: 1200,
    ),
    EndgamePosition(
      id: 'pawn_square',
      theme: EndgameTheme.pawn,
      difficulty: 1,
      nameCs: 'Pravidlo čtverce',
      nameEn: 'Rule of the square',
      startFen: '8/5k2/8/8/P7/8/8/4K3 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['a4', 'b5', 'c6', 'd7', 'e8'],
      cardCs: 'Král mimo čtverec pěšce a8–e8–e4–a4 nestihne proměnu.',
      cardEn: 'A king outside the pawn’s square a8–e8–e4–a4 cannot catch the pawn.',
      stockfishElo: 700,
    ),
    EndgamePosition(
      id: 'pawn_key_squares',
      theme: EndgameTheme.pawn,
      difficulty: 2,
      nameCs: 'Klíčová pole',
      nameEn: 'Key squares',
      startFen: '8/8/8/4P3/4K3/8/4k3/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['d6', 'e6', 'f6'],
      cardCs: 'Král, který stoupne na d6, e6 nebo f6, pěšce protlačí.',
      cardEn: 'A king that steps onto d6, e6 or f6 pushes the pawn through.',
      stockfishElo: 1300,
    ),
    EndgamePosition(
      id: 'rook_lucena',
      theme: EndgameTheme.rook,
      difficulty: 3,
      nameCs: 'Lucenova pozice',
      nameEn: 'Lucena position',
      startFen: '1k6/1P6/1K6/8/8/8/2R5/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['c4', 'c5', 'c8', 'a8'],
      cardCs: 'Postav most: věž na c-sloupec, král uhne a pěšec se promění.',
      cardEn: 'Build the bridge: rook to the c-file, the king steps aside, the pawn promotes.',
      stockfishElo: 1700,
    ),
    EndgamePosition(
      id: 'rook_philidor',
      theme: EndgameTheme.rook,
      difficulty: 3,
      nameCs: 'Philidorova obrana',
      nameEn: 'Philidor defence',
      startFen: '4k3/8/4r3/4P3/4K3/8/8/4R3 b - - 0 1',
      playerColor: EndgameColor.black,
      goal: EndgameGoal.draw,
      keySquares: ['e6', 'd6', 'f6', 'e8'],
      cardCs: 'Drž věž na 6. řadě. Král soupeře nesmí dopředu.',
      cardEn: 'Keep the rook on the 6th rank. The enemy king must not step forward.',
      stockfishElo: 1500,
    ),
    EndgamePosition(
      id: 'minor_bishop_knight',
      theme: EndgameTheme.minor,
      difficulty: 2,
      nameCs: 'Střelec proti jezdci',
      nameEn: 'Bishop versus knight',
      startFen: '8/2k5/8/2n5/8/2B5/4K3/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.draw,
      keySquares: ['d4', 'e4', 'c4', 'd5'],
      cardCs: 'Bez pěšců je střelec proti jezdci remíza. Drž krále u středu.',
      cardEn: 'With no pawns, bishop versus knight is a draw. Keep the king central.',
      stockfishElo: 1000,
    ),
    EndgamePosition(
      id: 'minor_bad_bishop',
      theme: EndgameTheme.minor,
      difficulty: 2,
      nameCs: 'Špatný střelec',
      nameEn: 'Bad bishop',
      startFen: '8/8/4k3/4p3/4P3/5B2/8/4K3 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.draw,
      keySquares: ['d4', 'f4', 'd5', 'f5'],
      cardCs: 'Střelec stojí na barvě vlastního pěšce a neútočí na soupeřovu základnu.',
      cardEn: 'The bishop sits on the color of its own pawn and does not attack the enemy base.',
      stockfishElo: 1400,
    ),
  ];

  static EndgamePosition? byId(String id) {
    for (final position in positions) {
      if (position.id == id) return position;
    }
    return null;
  }

  static List<EndgamePosition> byTheme(EndgameTheme theme) =>
      positions.where((position) => position.theme == theme).toList();
}
