/// PGN with CzechMate headers, players, ECO and the move list.
String buildSharePgn({
  required String white,
  required String black,
  required String result,
  required List<String> moves,
  String eco = '',
  String opening = '',
  String date = '',
  String timeControl = '',
  String event = 'CzechMate',
  String site = 'CzechMate',
}) {
  final safeResult = _result(result);
  final buffer = StringBuffer()
    ..writeln('[Event "${_escape(event)}"]')
    ..writeln('[Site "${_escape(site)}"]');
  if (date.trim().isNotEmpty) {
    buffer.writeln('[Date "${_escape(date.trim())}"]');
  }
  buffer
    ..writeln('[White "${_escape(white)}"]')
    ..writeln('[Black "${_escape(black)}"]')
    ..writeln('[Result "$safeResult"]');
  final ecoClean = eco.trim();
  if (ecoClean.isNotEmpty && ecoClean != '—' && ecoClean != '-') {
    buffer.writeln('[ECO "${_escape(ecoClean)}"]');
  }
  final openingClean = opening.trim();
  if (openingClean.isNotEmpty &&
      openingClean != '—' &&
      openingClean != '-' &&
      openingClean != 'Partie' &&
      openingClean != 'Game') {
    buffer.writeln('[Opening "${_escape(openingClean)}"]');
  }
  final tempo = timeControl.trim();
  if (tempo.isNotEmpty && tempo != '—') {
    buffer.writeln('[TimeControl "${_escape(tempo)}"]');
  }
  buffer.writeln();

  final line = StringBuffer();
  for (var i = 0; i < moves.length; i++) {
    final token = moves[i].trim();
    if (token.isEmpty) continue;
    if (i.isEven) line.write('${i ~/ 2 + 1}. ');
    line.write('$token ');
    if (line.length > 76 && i.isOdd) {
      buffer.writeln(line.toString().trimRight());
      line.clear();
    }
  }
  if (line.isNotEmpty) buffer.writeln(line.toString().trimRight());
  buffer.writeln(safeResult);
  return buffer.toString();
}

String _result(String result) {
  switch (result.trim()) {
    case '1-0':
    case '0-1':
    case '1/2-1/2':
      return result.trim();
    default:
      return '*';
  }
}

String _escape(String value) =>
    value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
