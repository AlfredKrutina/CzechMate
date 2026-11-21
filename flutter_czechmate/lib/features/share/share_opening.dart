/// Opening looked up from the longest matching SAN prefix.
class DetectedOpening {
  /// Creates a `DetectedOpening`.
  const DetectedOpening({
    required this.eco,
    required this.en,
    required this.cs,
  });

  /// The ECO.
  final String eco;

  /// English opening title.
  final String en;

  /// Czech opening title.
  final String cs;

  /// Returns the title for [czech].
  String name({required bool czech}) => czech ? cs : en;
}

/// Returns the longest known opening for [sans], or null.
DetectedOpening? detectOpeningFromSans(List<String> sans) {
  final cleaned = <String>[
    for (final san in sans)
      if (_cleanSan(san).isNotEmpty) _cleanSan(san),
  ];
  DetectedOpening? best;
  var bestLen = 0;
  for (final row in _openings) {
    if (row.moves.length <= bestLen || row.moves.length > cleaned.length) {
      continue;
    }
    var matches = true;
    for (var i = 0; i < row.moves.length; i++) {
      if (cleaned[i] != row.moves[i]) {
        matches = false;
        break;
      }
    }
    if (!matches) continue;
    best = row.opening;
    bestLen = row.moves.length;
  }
  return best;
}

String _cleanSan(String san) =>
    san.trim().replaceAll(RegExp(r'[+#?!]'), '');

class _OpeningRow {
  const _OpeningRow(this.moves, this.opening);
  final List<String> moves;
  final DetectedOpening opening;
}

const _openings = <_OpeningRow>[
  _OpeningRow(['e4'], DetectedOpening(eco: 'B00', en: "King's Pawn", cs: 'Hra královského pěšce')),
  _OpeningRow(['e4', 'c5'], DetectedOpening(eco: 'B20', en: 'Sicilian Defence', cs: 'Sicilská obrana')),
  _OpeningRow(['e4', 'c5', 'Nf3'], DetectedOpening(eco: 'B50', en: 'Sicilian Defence', cs: 'Sicilská obrana')),
  _OpeningRow(['e4', 'c5', 'Nf3', 'd6', 'd4'], DetectedOpening(eco: 'B54', en: 'Sicilian Defence', cs: 'Sicilská obrana')),
  _OpeningRow(['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6'], DetectedOpening(eco: 'B90', en: 'Sicilian Najdorf', cs: 'Sicilská, Najdorf')),
  _OpeningRow(['e4', 'c6'], DetectedOpening(eco: 'B10', en: 'Caro-Kann Defence', cs: 'Caro-Kann')),
  _OpeningRow(['e4', 'c6', 'd4', 'd5'], DetectedOpening(eco: 'B12', en: 'Caro-Kann Defence', cs: 'Caro-Kann')),
  _OpeningRow(['e4', 'e6'], DetectedOpening(eco: 'C00', en: 'French Defence', cs: 'Francouzská obrana')),
  _OpeningRow(['e4', 'e6', 'd4', 'd5'], DetectedOpening(eco: 'C00', en: 'French Defence', cs: 'Francouzská obrana')),
  _OpeningRow(['e4', 'e6', 'd4', 'd5', 'e5'], DetectedOpening(eco: 'C02', en: 'French Defence, Advance', cs: 'Francouzská, postup')),
  _OpeningRow(['e4', 'd5'], DetectedOpening(eco: 'B01', en: 'Scandinavian Defence', cs: 'Skandinávská obrana')),
  _OpeningRow(['e4', 'd6'], DetectedOpening(eco: 'B07', en: 'Pirc Defence', cs: 'Pircova obrana')),
  _OpeningRow(['e4', 'e5'], DetectedOpening(eco: 'C20', en: "King's Pawn Game", cs: 'Otevřená hra')),
  _OpeningRow(['e4', 'e5', 'f4'], DetectedOpening(eco: 'C30', en: "King's Gambit", cs: 'Královský gambit')),
  _OpeningRow(['e4', 'e5', 'Nf3'], DetectedOpening(eco: 'C40', en: "King's Knight Opening", cs: 'Hra královského jezdce')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'Nc6'], DetectedOpening(eco: 'C44', en: "King's Knight Opening", cs: 'Hra královského jezdce')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'Nc6', 'Bc4'], DetectedOpening(eco: 'C50', en: 'Italian Game', cs: 'Italská hra')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5'], DetectedOpening(eco: 'C50', en: 'Italian Game', cs: 'Italská hra')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Nf6'], DetectedOpening(eco: 'C55', en: 'Two Knights Defence', cs: 'Dvoujezdcová obrana')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'], DetectedOpening(eco: 'C60', en: 'Ruy Lopez', cs: 'Španělská hra')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'Nf6'], DetectedOpening(eco: 'C42', en: 'Petrov Defence', cs: 'Petrovova obrana')),
  _OpeningRow(['e4', 'e5', 'Nf3', 'd6'], DetectedOpening(eco: 'C41', en: 'Philidor Defence', cs: 'Philidorova obrana')),
  _OpeningRow(['d4'], DetectedOpening(eco: 'A40', en: "Queen's Pawn", cs: 'Hra dámského pěšce')),
  _OpeningRow(['d4', 'd5'], DetectedOpening(eco: 'D00', en: "Queen's Pawn Game", cs: 'Hra dámského pěšce')),
  _OpeningRow(['d4', 'd5', 'c4'], DetectedOpening(eco: 'D06', en: "Queen's Gambit", cs: 'Dámský gambit')),
  _OpeningRow(['d4', 'd5', 'c4', 'dxc4'], DetectedOpening(eco: 'D20', en: "Queen's Gambit Accepted", cs: 'Přijatý dámský gambit')),
  _OpeningRow(['d4', 'd5', 'c4', 'e6'], DetectedOpening(eco: 'D30', en: "Queen's Gambit Declined", cs: 'Odmítnutý dámský gambit')),
  _OpeningRow(['d4', 'Nf6'], DetectedOpening(eco: 'A45', en: "Queen's Pawn", cs: 'Hra dámského pěšce')),
  _OpeningRow(['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'Bb4'], DetectedOpening(eco: 'E20', en: 'Nimzo-Indian Defence', cs: 'Nimzoindická obrana')),
  _OpeningRow(['d4', 'Nf6', 'c4', 'g6'], DetectedOpening(eco: 'E60', en: "King's Indian Defence", cs: 'Královská indická')),
  _OpeningRow(['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'd5'], DetectedOpening(eco: 'D80', en: 'Grünfeld Defence', cs: 'Grünfeldova indická')),
  _OpeningRow(['d4', 'f5'], DetectedOpening(eco: 'A80', en: 'Dutch Defence', cs: 'Holandská obrana')),
  _OpeningRow(['c4'], DetectedOpening(eco: 'A10', en: 'English Opening', cs: 'Anglická hra')),
  _OpeningRow(['c4', 'e5'], DetectedOpening(eco: 'A20', en: 'English Opening', cs: 'Anglická hra')),
  _OpeningRow(['Nf3'], DetectedOpening(eco: 'A04', en: 'Réti Opening', cs: 'Rétiho zahájení')),
];
