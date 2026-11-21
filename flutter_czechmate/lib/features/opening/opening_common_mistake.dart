/// Opening common mistake.
///
/// Public operations include `OpeningCommonMistake`, `hintForLocale`,
/// `OpeningCommonMistake.fromJson`.
class OpeningCommonMistake {
  /// Creates a `OpeningCommonMistake`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [wrongUci],
  /// [atPlyIndex], [hintCs], [hintEn].
  const OpeningCommonMistake({
    required this.wrongUci,
    required this.atPlyIndex,
    required this.hintCs,
    required this.hintEn,
  });

  /// The wrong UCI.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String wrongUci;
  /// The at ply index.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int atPlyIndex;
  /// The hint cs.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String hintCs;
  /// The hint en.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String hintEn;

  /// Shows a hint for for locale.
  ///
  /// Takes [cs]. Returns `String`.
  String hintForLocale(String locale) =>
      locale.startsWith('cs') ? hintCs : hintEn;

  /// Creates `OpeningCommonMistake` with `OpeningCommonMistake.fromJson`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes
  /// [json].
  factory OpeningCommonMistake.fromJson(Map<String, dynamic> json) {
    final hint = json['hint'] as Map<String, dynamic>? ?? {};
    return OpeningCommonMistake(
      wrongUci: json['wrong_uci'] as String,
      atPlyIndex: (json['at_ply_index'] as num).toInt(),
      hintCs: hint['cs'] as String? ?? '',
      hintEn: hint['en'] as String? ?? '',
    );
  }
}

/// Lookup pedagogical hint for a wrong UCI at the current line ply.
String? openingCommonMistakeHint({
  required List<OpeningCommonMistake> mistakes,
  required int? plyIndex,
  required String? lastWrongUci,
  required String locale,
}) {
  if (plyIndex == null || lastWrongUci == null || lastWrongUci.isEmpty) {
    return null;
  }
  final normalized = lastWrongUci.toLowerCase();
  for (final m in mistakes) {
    if (m.atPlyIndex == plyIndex && m.wrongUci.toLowerCase() == normalized) {
      final hint = m.hintForLocale(locale);
      return hint.isNotEmpty ? hint : null;
    }
  }
  return null;
}
