/// Endgame theme cases.
///
/// Values: `basicMate`, `pawn`, `rook`, `minor`.
enum EndgameTheme { basicMate, pawn, rook, minor }

/// Endgame goal cases.
///
/// Values: `win`, `draw`.
enum EndgameGoal { win, draw }

/// Endgame color cases.
///
/// Values: `white`, `black`.
enum EndgameColor { white, black }

/// One endgame lesson: start position, goal, LED squares, engine strength.
class EndgamePosition {
  /// Creates a `EndgamePosition`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [id], [theme],
  /// [difficulty], [nameCs], [nameEn], [startFen], and 6 more arguments.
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

  /// The ID.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String id;
  /// The theme.
  ///
  /// Final field. The value is fixed after initialization. Type `EndgameTheme`.
  final EndgameTheme theme;
  /// The difficulty.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int difficulty;
  /// The name cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String nameCs;
  /// The name en.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String nameEn;
  /// The start FEN.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String startFen;
  /// The player color.
  ///
  /// Final field. The value is fixed after initialization. Type `EndgameColor`.
  final EndgameColor playerColor;
  /// The goal.
  ///
  /// Final field. The value is fixed after initialization. Type `EndgameGoal`.
  final EndgameGoal goal;
  /// The key squares.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> keySquares;
  /// The card cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String cardCs;
  /// The card en.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String cardEn;
  /// The stockfish Elo.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int stockfishElo;

  /// Names.
  ///
  /// Takes [locale]. Returns `String`.
  String name(String locale) => locale.startsWith('cs') ? nameCs : nameEn;

  /// Builds a card for.
  ///
  /// Takes [locale]. Returns `String`.
  String card(String locale) => locale.startsWith('cs') ? cardCs : cardEn;

  /// The player white.
  ///
  /// Returns `bool`.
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

/// Endgame catalog.
///
/// Public operations include `byId`, `byTheme`.
abstract final class EndgameCatalog {
  /// The positions.
  ///
  /// Compile-time constant.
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
    EndgamePosition(
      id: 'mate_bishops_corner',
      theme: EndgameTheme.basicMate,
      difficulty: 3,
      nameCs: 'Střelci do rohu',
      nameEn: 'Bishops to the corner',
      startFen: '8/8/8/4k3/8/4K3/2B2B2/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['d4', 'd3', 'g3', 'd6', 'f6', 'a8', 'h8', 'h1'],
      cardCs:
          'Střelci z c2 a f2 drží sousední diagonály a král stojí v opozici. Plot posuň o pole (Bd3, Bg3 nebo Bd4) a krále z e5 zužuj k okraji. Mat je jen v rohu a8, h8, a1 nebo h1; uprostřed okraje je pat.',
      cardEn:
          'The bishops on c2 and f2 hold neighbouring diagonals and the king stands in opposition. Step the fence one square (Bd3, Bg3 or Bd4) and squeeze the king from e5 to the edge. Mate exists only in a corner (a8, h8, a1 or h1); mid-edge is stalemate.',
      stockfishElo: 1400,
    ),
    EndgamePosition(
      id: 'queen_vs_rook_pawn',
      theme: EndgameTheme.basicMate,
      difficulty: 5,
      nameCs: 'Dáma proti věži a pěšci',
      nameEn: 'Queen versus rook and pawn',
      startFen: '8/8/3k4/3p4/3r4/8/2Q1K3/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['c5', 'd3', 'c4', 'e3', 'd5', 'c6'],
      cardCs:
          'Dámu postav na c5 nebo d3, ať drží pěšce d5 a bere králi pole c5, e5 a c7. Králem jdi na d3 a c4. Pěšce neber, dokud ho nehlídá jen věž; pak matuješ dámou.',
      cardEn:
          'Put the queen on c5 or d3 so it fixes the d5-pawn and takes c5, e5 and c7 from the king. Walk the king to d3 and c4. Do not capture the pawn until only the rook defends it; then mate with the queen.',
      stockfishElo: 2200,
    ),
    EndgamePosition(
      id: 'pawn_two_vs_one',
      theme: EndgameTheme.pawn,
      difficulty: 4,
      nameCs: 'Dva pěšci proti jednomu',
      nameEn: 'Two pawns versus one',
      startFen: '8/8/4k3/8/1pP5/1P2K3/8/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['d4', 'c5', 'c4', 'd5', 'b4'],
      cardCs:
          'Volný pěšec c4 váže černého krále. Zahraj Kd4, po Kd6 c5+ a po Kc6 Kc4. Černý je v zugzwangu: odejde-li král z c6, padne b4.',
      cardEn:
          'The passed c4-pawn ties the black king down. Play Kd4, meet Kd6 with c5+, and after Kc6 play Kc4. Black is in zugzwang: if the king leaves c6, b4 falls.',
      stockfishElo: 1600,
    ),
    EndgamePosition(
      id: 'rook_lucena_bridge',
      theme: EndgameTheme.rook,
      difficulty: 5,
      nameCs: 'Lucena: stavění mostu',
      nameEn: 'Lucena: building a bridge',
      startFen: '1K1k4/1P6/8/8/8/8/r7/2R5 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['d1', 'd4', 'c7', 'b6', 'c6', 'b5', 'b4'],
      cardCs:
          'Zahraj Rd1+ a Rd4. Král jde z b8 na c7 a po šachu na b6, c6 a b5. Most uzavře Rb4: věž přeruší šach po b-sloupci a pěšec b7 se promění.',
      cardEn:
          'Play Rd1+ and Rd4. The king walks from b8 to c7, then to b6, c6 and b5 under check. Rb4 finishes the bridge: the rook blocks the b-file check and the b7-pawn promotes.',
      stockfishElo: 2000,
    ),
    EndgamePosition(
      id: 'rook_philidor_sixth',
      theme: EndgameTheme.rook,
      difficulty: 4,
      nameCs: 'Philidor: šestá řada',
      nameEn: 'Philidor: the sixth rank',
      startFen: '4k3/8/r7/4P3/4K3/8/8/3R4 b - - 0 1',
      playerColor: EndgameColor.black,
      goal: EndgameGoal.draw,
      keySquares: ['a6', 'd6', 'f6', 'e8', 'a1'],
      cardCs:
          'Drž věž na 6. řadě (a6), ať bílý král nevstoupí na d6, e6 ani f6. Až pěšec vstoupí na e6, převeď věž na a1 a šachuj z dlouhé strany. Král zůstává před pěšcem na e8.',
      cardEn:
          'Keep the rook on the 6th rank (a6) so the white king cannot step to d6, e6 or f6. When the pawn reaches e6, swing the rook to a1 and check from the long side. The king stays in front of the pawn on e8.',
      stockfishElo: 1800,
    ),
    EndgamePosition(
      id: 'rook_distant_passer',
      theme: EndgameTheme.rook,
      difficulty: 4,
      nameCs: 'Vzdálený volný pěšec',
      nameEn: 'Distant passed pawn',
      startFen: 'r5k1/5p1p/6p1/8/P7/6P1/5P1P/R5K1 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['a5', 'a6', 'a7', 'a8', 'e2', 'd3'],
      cardCs:
          'Věž nech za volným pěšcem na a1 a postupuj a5–a7. Krále veď přes f1 a e2 na dámské křídlo. Čtyři proti třem na jednom křídle bývají remíza; rozhoduje vzdálený volný pěšec.',
      cardEn:
          'Leave the rook behind the passed pawn on a1 and push a5–a7. Bring the king via f1 and e2 to the queenside. Four versus three on one wing is usually a draw; the distant passed pawn decides.',
      stockfishElo: 1900,
    ),
    EndgamePosition(
      id: 'minor_good_knight',
      theme: EndgameTheme.minor,
      difficulty: 4,
      nameCs: 'Dobrý jezdec',
      nameEn: 'Good knight, bad bishop',
      startFen: '8/2b5/1k6/p1p1p3/P1P1P3/8/3NK3/8 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['f3', 'f4', 'f5', 'e6', 'd5', 'e5'],
      cardCs:
          'Pěšci a5, c5 a e5 stojí na barvě střelce, bílé pěšce a4, c4 a e4 neuhlídá. Jezdec jde z d2 na f3 proti e5, král přes f2 a g3 na f5. Král na b6 nepokryje e5 i dámské křídlo.',
      cardEn:
          'The pawns on a5, c5 and e5 stand on the bishop’s colour, so it cannot touch the white pawns on a4, c4 and e4. The knight goes from d2 to f3 against e5, the king via f2 and g3 to f5. The king on b6 cannot cover e5 and the queenside.',
      stockfishElo: 1800,
    ),
    EndgamePosition(
      id: 'minor_opposite_bishops',
      theme: EndgameTheme.minor,
      difficulty: 4,
      nameCs: 'Různobarevní střelci',
      nameEn: 'Opposite-coloured bishops',
      startFen: '8/5kb1/6p1/5p1p/5P2/6P1/4B3/6K1 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.draw,
      keySquares: ['e2', 'h5', 'g2', 'f1', 'g1', 'f3'],
      cardCs:
          'Pěšci jsou na jednom křídle a střelci různobarevní: i o pěšce je to remíza. Střelce nech na úhlopříčce e2–h5 a pěšce h5 neber. Král drží g1, g2 a f1.',
      cardEn:
          'The pawns are on one wing and the bishops are opposite colours: a pawn down is still a draw. Keep the bishop on the e2–h5 diagonal and do not capture the h5-pawn. The king holds g1, g2 and f1.',
      stockfishElo: 1700,
    ),
    EndgamePosition(
      id: 'minor_same_bishops',
      theme: EndgameTheme.minor,
      difficulty: 4,
      nameCs: 'Stejnobarevní střelci',
      nameEn: 'Same-coloured bishops',
      startFen: '8/6k1/4b1p1/5p2/P6P/6P1/5P2/4KB2 w - - 0 1',
      playerColor: EndgameColor.white,
      goal: EndgameGoal.win,
      keySquares: ['a5', 'a6', 'h5', 'h6', 'c4', 'g4'],
      cardCs:
          'Stejnobarevní střelci uhlídají jen pěšce své barvy. a4 je světlý a h4 tmavý, střelec na e6 zastaví jen jeden. Tlač a5 i h5; král podpoří toho, kterého střelec opustí.',
      cardEn:
          'Same-coloured bishops can stop only a pawn on their colour. a4 is light and h4 is dark, so the bishop on e6 stops just one of them. Push both a5 and h5; the king supports whichever pawn the bishop leaves.',
      stockfishElo: 1900,
    ),
  ];

  /// Every lesson, in catalog order.
  static List<EndgamePosition> get all => positions;

  /// The lesson after [id], wrapping to the first. Null when [id] is unknown
  /// or the catalog has a single lesson.
  static String? nextId(String id) {
    final index = positions.indexWhere((position) => position.id == id);
    if (index < 0 || positions.length < 2) return null;
    return positions[(index + 1) % positions.length].id;
  }

  /// Bies ID.
  ///
  /// Takes [id]. Returns `EndgamePosition?`. Returns immediately when `position.id
  /// == id`.
  static EndgamePosition? byId(String id) {
    for (final position in positions) {
      if (position.id == id) return position;
    }
    return null;
  }

  /// Bies theme.
  ///
  /// Returns `List<EndgamePosition>`.
  static List<EndgamePosition> byTheme(EndgameTheme theme) =>
      positions.where((position) => position.theme == theme).toList();
}
