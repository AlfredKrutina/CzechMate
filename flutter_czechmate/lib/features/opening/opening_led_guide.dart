import 'opening_catalog_repository.dart';

/// One ply of the core repertoire: SAN, why it is played, LED zone (max 8).
class OpeningPlyGuide {
  /// Creates a `OpeningPlyGuide`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [san], [whyCs],
  /// [whyEn], [zone].
  const OpeningPlyGuide({
    required this.san,
    required this.whyCs,
    required this.whyEn,
    required this.zone,
  });

  /// The san.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String san;
  /// The why cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String whyCs;
  /// The why en.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String whyEn;
  /// The zone.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> zone;

  /// Whies.
  ///
  /// Takes [locale]. Returns `String`.
  String why(String locale) => locale.startsWith('cs') ? whyCs : whyEn;
}

/// Core repertoire from the training plan, layered on the JSON catalog.
abstract final class OpeningLedGuide {
  /// The ids.
  ///
  /// Compile-time constant.
  static const ids = <String>[
    'italian_giuoco_white',
    'ruy_lopez_classical_white',
    'sicilian_odb_black',
    'french_classical_black',
    'caro_kann_classical_black',
    'queens_gambit_white',
    'london_system_white',
    'kings_indian_black',
  ];

  static const _codes = <String, String>{
    'italian_giuoco_white': 'ita',
    'ruy_lopez_classical_white': 'ruy',
    'spanish_berlin_white': 'ber',
    'sicilian_odb_black': 'sic',
    'french_classical_black': 'fre',
    'caro_kann_classical_black': 'ck',
    'queens_gambit_white': 'qg',
    'london_system_white': 'lon',
    'kings_indian_black': 'kid',
  };

  /// Firmware `message_key` is 23 characters plus a terminator.
  static String messageKey(String lineId, int ply) {
    final code = _codes[lineId] ?? 'ln';
    final key = 'o.$code.$ply';
    return key.length <= 23 ? key : key.substring(0, 23);
  }

  /// Ofs.
  ///
  /// Takes [lineId], [ply]. Returns `OpeningPlyGuide?`. Returns immediately when
  /// `row == null || ply < 0 || ply >= row.length`.
  static OpeningPlyGuide? of(String lineId, int ply) {
    final row = _lines[lineId];
    if (row == null || ply < 0 || ply >= row.length) return null;
    return row[ply];
  }

  /// Fors line.
  ///
  /// Takes [id], [ply]. Returns `OpeningPlyGuide?`.
  static OpeningPlyGuide? forLine(OpeningLine line, int ply) => of(line.id, ply);

  static const _lines = <String, List<OpeningPlyGuide>>{
    'italian_giuoco_white': [
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Ovládni centrum pěšcem e4.',
        whyEn: 'Take the center with the e4 pawn.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'e5',
        whyCs: 'Černý drží symetrické centrum.',
        whyEn: 'Black holds a symmetric center.',
        zone: ['e5', 'd4', 'f4'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Jezdec útočí na e5 a uvolní cestu střelci.',
        whyEn: 'The knight attacks e5 and clears the bishop.',
        zone: ['f3', 'e5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Nc6',
        whyCs: 'Jezdec brání e5 a hlídá d4.',
        whyEn: 'The knight defends e5 and watches d4.',
        zone: ['c6', 'e5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Bc4',
        whyCs: 'Střelec míří na slabinu f7.',
        whyEn: 'The bishop eyes the f7 weakness.',
        zone: ['c4', 'f7', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Bc5',
        whyCs: 'Černý střelec odpovídá tlakem na f2.',
        whyEn: 'Black’s bishop answers by eyeing f2.',
        zone: ['c5', 'f2'],
      ),
      OpeningPlyGuide(
        san: 'c3',
        whyCs: 'Připrav d4 a pevné centrum bez ostré teorie.',
        whyEn: 'Prepare d4 and a solid center without sharp theory.',
        zone: ['c3', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Jezdec útočí na e4 a dokončuje rozvoj.',
        whyEn: 'The knight attacks e4 and finishes development.',
        zone: ['f6', 'e4'],
      ),
    ],
    'ruy_lopez_classical_white': [
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Otevři cesty střelci a dámě.',
        whyEn: 'Open lines for the bishop and queen.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'e5',
        whyCs: 'Černý drží podíl na centru.',
        whyEn: 'Black claims a share of the center.',
        zone: ['e5', 'd4', 'f4'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Útok na e5 je první krok španělské.',
        whyEn: 'Attacking e5 is the first step of the Spanish.',
        zone: ['f3', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Nc6',
        whyCs: 'Obrana e5 jezdcem.',
        whyEn: 'The knight defends e5.',
        zone: ['c6', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Bb5',
        whyCs: 'Střelec váže jezdce, který drží e5.',
        whyEn: 'The bishop pins the knight that holds e5.',
        zone: ['b5', 'c6', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'a6',
        whyCs: 'Otázka střelci: výměna, nebo ústup na a4.',
        whyEn: 'Ask the bishop: trade, or retreat to a4.',
        zone: ['a6', 'b5'],
      ),
      OpeningPlyGuide(
        san: 'Ba4',
        whyCs: 'Střelec si nechá vazbu a diagonálu.',
        whyEn: 'The bishop keeps the pin and the diagonal.',
        zone: ['a4', 'c6', 'b3'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Útok na e4 a rozvoj královského křídla.',
        whyEn: 'Attack e4 and develop the kingside.',
        zone: ['f6', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'd3',
        whyCs: 'Klidné centrum, e4 je chráněné.',
        whyEn: 'A calm center: e4 is defended.',
        zone: ['d3', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'Be7',
        whyCs: 'Střelec rozváže jezdce a chystá rošádu.',
        whyEn: 'The bishop breaks the pin and prepares castling.',
        zone: ['e7', 'f6', 'g8'],
      ),
    ],
    'spanish_berlin_white': [
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Centrum a otevřené linie.',
        whyEn: 'Center and open lines.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'e5',
        whyCs: 'Symetrická odpověď v centru.',
        whyEn: 'A symmetric central reply.',
        zone: ['e5', 'd4', 'f4'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Jezdec tlačí na e5.',
        whyEn: 'The knight presses e5.',
        zone: ['f3', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Nc6',
        whyCs: 'Obrana e5.',
        whyEn: 'Defending e5.',
        zone: ['c6', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Bb5',
        whyCs: 'Španělský střelec proti jezdci na c6.',
        whyEn: 'The Spanish bishop against the knight on c6.',
        zone: ['b5', 'c6'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Berlínská: okamžitý protiútok na e4.',
        whyEn: 'The Berlin: an immediate counterattack on e4.',
        zone: ['f6', 'e4'],
      ),
    ],
    'sicilian_odb_black': [
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Bílý zabírá centrum.',
        whyEn: 'White occupies the center.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'c5',
        whyCs: 'Sicilská bere d4 a bojuje o otevřený c-sloupec.',
        whyEn: 'The Sicilian fights for d4 and an open c-file.',
        zone: ['c5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Příprava d4 a útok na c5.',
        whyEn: 'Preparing d4 and attacking c5.',
        zone: ['f3', 'd4', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'd6',
        whyCs: 'Pevné centrum a cesta střelci na e7 nebo g7.',
        whyEn: 'A solid center and a path for the dark bishop.',
        zone: ['d6', 'e5', 'c5'],
      ),
      OpeningPlyGuide(
        san: 'd4',
        whyCs: 'Bílý otevírá centrum výměnou na d4.',
        whyEn: 'White opens the center by trading on d4.',
        zone: ['d4', 'c5', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Jezdec útočí na e4 dřív, než se centrum zavře.',
        whyEn: 'The knight attacks e4 before the center closes.',
        zone: ['f6', 'e4', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'Nc3',
        whyCs: 'Obrana e4 a kontrola d5.',
        whyEn: 'Defending e4 and controlling d5.',
        zone: ['c3', 'e4', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'a6',
        whyCs: 'Kontrola b5 a příprava dámského křídla.',
        whyEn: 'Controlling b5 and preparing the queenside.',
        zone: ['a6', 'b5'],
      ),
    ],
    'french_classical_black': [
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Bílý staví pěšce do centra.',
        whyEn: 'White puts a pawn in the center.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'e6',
        whyCs: 'Francouzská připraví d5 a pevný řetěz.',
        whyEn: 'The French prepares d5 and a solid chain.',
        zone: ['e6', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'd4',
        whyCs: 'Klasické centrum d4+e4.',
        whyEn: 'The classical d4+e4 center.',
        zone: ['d4', 'e5', 'c5'],
      ),
      OpeningPlyGuide(
        san: 'd5',
        whyCs: 'Okamžitý úder do e4.',
        whyEn: 'An immediate strike at e4.',
        zone: ['d5', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'Nd2',
        whyCs: 'Jezdec chrání e4 a nechává c-pěšce volného.',
        whyEn: 'The knight defends e4 and keeps the c-pawn free.',
        zone: ['d2', 'e4', 'c3'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Tlak na e4 a příprava rošády.',
        whyEn: 'Pressure on e4 and a path to castling.',
        zone: ['f6', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'e5',
        whyCs: 'Bílý získá prostor a zažene jezdce.',
        whyEn: 'White gains space and drives the knight back.',
        zone: ['e5', 'f6', 'd6'],
      ),
      OpeningPlyGuide(
        san: 'Nfd7',
        whyCs: 'Jezdec ustoupí a chystá c5.',
        whyEn: 'The knight retreats and prepares c5.',
        zone: ['d7', 'c5', 'f6'],
      ),
      OpeningPlyGuide(
        san: 'Bd3',
        whyCs: 'Střelec míří na královské křídlo.',
        whyEn: 'The bishop aims at the kingside.',
        zone: ['d3', 'h7'],
      ),
      OpeningPlyGuide(
        san: 'c5',
        whyCs: 'Typický francouzský protiúder na d4.',
        whyEn: 'The typical French counterstrike against d4.',
        zone: ['c5', 'd4'],
      ),
    ],
    'caro_kann_classical_black': [
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Bílý otevírá královského pěšce.',
        whyEn: 'White opens with the king pawn.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'c6',
        whyCs: 'Caro-Kann připraví d5 bez zavření střelce na c8.',
        whyEn: 'The Caro-Kann prepares d5 without burying the c8 bishop.',
        zone: ['c6', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'd4',
        whyCs: 'Bílý staví klasické centrum.',
        whyEn: 'White builds the classical center.',
        zone: ['d4', 'e5', 'c5'],
      ),
      OpeningPlyGuide(
        san: 'd5',
        whyCs: 'Úder do centra, hlavní idea Caro-Kann.',
        whyEn: 'The central strike, the point of the Caro-Kann.',
        zone: ['d5', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'Nc3',
        whyCs: 'Jezdec brání e4 a tlačí na d5.',
        whyEn: 'The knight defends e4 and presses d5.',
        zone: ['c3', 'd5', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'e6',
        whyCs: 'Pevná opora d5 a cesta střelci.',
        whyEn: 'A solid support of d5 and a path for the bishop.',
        zone: ['e6', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Rozvoj a kontrola e5.',
        whyEn: 'Development and control of e5.',
        zone: ['f3', 'e5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Jezdec rozvíjí královské křídlo.',
        whyEn: 'The knight develops the kingside.',
        zone: ['f6', 'd5', 'e4'],
      ),
    ],
    'queens_gambit_white': [
      OpeningPlyGuide(
        san: 'd4',
        whyCs: 'Dámský pěšec bere centrum.',
        whyEn: 'The queen pawn takes the center.',
        zone: ['d4', 'e5', 'c5'],
      ),
      OpeningPlyGuide(
        san: 'd5',
        whyCs: 'Černý centrum nepouští.',
        whyEn: 'Black does not give up the center.',
        zone: ['d5', 'e4', 'c4'],
      ),
      OpeningPlyGuide(
        san: 'c4',
        whyCs: 'Gambit útočí na d5 a otevírá c-sloupec.',
        whyEn: 'The gambit attacks d5 and opens the c-file.',
        zone: ['c4', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'e6',
        whyCs: 'Odmítnutý gambit drží pěšce na d5.',
        whyEn: 'The declined gambit keeps the pawn on d5.',
        zone: ['e6', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'Nc3',
        whyCs: 'Tlak na d5 a příprava e4.',
        whyEn: 'Pressure on d5 and a path to e4.',
        zone: ['c3', 'd5', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Jezdec brání d5 a hlídá e4.',
        whyEn: 'The knight defends d5 and watches e4.',
        zone: ['f6', 'd5', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Flexibilní rozvoj, centrum zůstává pevné.',
        whyEn: 'Flexible development; the center stays solid.',
        zone: ['f3', 'e5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Nd7',
        whyCs: 'Jezdec podpoří d5 a uvolní c-pěšce.',
        whyEn: 'The knight supports d5 and frees the c-pawn.',
        zone: ['d7', 'c5', 'e5'],
      ),
    ],
    'london_system_white': [
      OpeningPlyGuide(
        san: 'd4',
        whyCs: 'Londýn začíná pevným d4.',
        whyEn: 'The London starts with a solid d4.',
        zone: ['d4', 'e5', 'c5'],
      ),
      OpeningPlyGuide(
        san: 'd5',
        whyCs: 'Černý staví klasické centrum.',
        whyEn: 'Black builds a classical center.',
        zone: ['d5', 'e4', 'c4'],
      ),
      OpeningPlyGuide(
        san: 'Bf4',
        whyCs: 'Střelec jde ven dřív, než se centrum zavře.',
        whyEn: 'The bishop comes out before the center closes.',
        zone: ['f4', 'd6', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Přirozený rozvoj jezdce.',
        whyEn: 'Natural knight development.',
        zone: ['f6', 'e4', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'e3',
        whyCs: 'Opěra d4 a cesta střelci na d3.',
        whyEn: 'Support for d4 and a path for the light bishop.',
        zone: ['e3', 'd4', 'd3'],
      ),
      OpeningPlyGuide(
        san: 'e6',
        whyCs: 'Černý zpevní d5.',
        whyEn: 'Black reinforces d5.',
        zone: ['e6', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Jezdec drží d4 a e5.',
        whyEn: 'The knight holds d4 and e5.',
        zone: ['f3', 'e5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Bd6',
        whyCs: 'Černý nabízí výměnu aktivního střelce.',
        whyEn: 'Black offers a trade of the active bishop.',
        zone: ['d6', 'f4'],
      ),
    ],
    'kings_indian_black': [
      OpeningPlyGuide(
        san: 'd4',
        whyCs: 'Bílý bere prostor v centru.',
        whyEn: 'White takes space in the center.',
        zone: ['d4', 'e5', 'c5'],
      ),
      OpeningPlyGuide(
        san: 'Nf6',
        whyCs: 'Flexibilní jezdec, centrum přijde později.',
        whyEn: 'A flexible knight; the center comes later.',
        zone: ['f6', 'e4', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'c4',
        whyCs: 'Bílý rozšiřuje centrum.',
        whyEn: 'White expands the center.',
        zone: ['c4', 'd5'],
      ),
      OpeningPlyGuide(
        san: 'g6',
        whyCs: 'Fianchetto střelce na g7.',
        whyEn: 'Fianchetto the bishop to g7.',
        zone: ['g6', 'g7', 'f6'],
      ),
      OpeningPlyGuide(
        san: 'Nc3',
        whyCs: 'Podpora d5 a e4.',
        whyEn: 'Support for d5 and e4.',
        zone: ['c3', 'd5', 'e4'],
      ),
      OpeningPlyGuide(
        san: 'Bg7',
        whyCs: 'Střelec z g7 míří na dlouhou diagonálu.',
        whyEn: 'The bishop on g7 eyes the long diagonal.',
        zone: ['g7', 'd4', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'e4',
        whyCs: 'Bílý dokončí široké centrum.',
        whyEn: 'White completes a broad center.',
        zone: ['e4', 'd5', 'f5'],
      ),
      OpeningPlyGuide(
        san: 'd6',
        whyCs: 'Opěra pro e5 a pružný střed.',
        whyEn: 'Support for e5 and a flexible center.',
        zone: ['d6', 'e5'],
      ),
      OpeningPlyGuide(
        san: 'Nf3',
        whyCs: 'Rozvoj a kontrola e5.',
        whyEn: 'Development and control of e5.',
        zone: ['f3', 'e5', 'd4'],
      ),
      OpeningPlyGuide(
        san: 'Nd7',
        whyCs: 'Jezdec podpoří e5, aniž by zavřel střelce.',
        whyEn: 'The knight supports e5 without blocking the bishop.',
        zone: ['d7', 'e5', 'c5'],
      ),
    ],
  };
}
