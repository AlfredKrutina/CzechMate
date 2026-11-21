/// File letters `a` through `h`, index 0 = a-file.
const kFiles = 'abcdefgh';

/// Algebraic square for a widget cell.
///
/// [screenRow] 0 is the top of the widget and [screenCol] 0 is the left.
/// When [flipped] is false, the top row is rank 8 and the left column is
/// the a-file. When [flipped] is true, the top row is rank 1 and the left
/// column is the h-file. Coordinates outside 0…7 return an empty string.
/// Does not throw.
String algebraicAt({
  required bool flipped,
  required int screenRow,
  required int screenCol,
}) {
  if (screenRow < 0 || screenRow > 7 || screenCol < 0 || screenCol > 7) {
    return '';
  }
  if (!flipped) {
    final rank = 8 - screenRow;
    return '${kFiles[screenCol]}$rank';
  }
  final rank = screenRow + 1;
  return '${kFiles[7 - screenCol]}$rank';
}

/// Inverse of [algebraicAt].
///
/// Returns widget `(screenRow, screenCol)` for [algebraic]. The same
/// [flipped] flag used to render the board must be passed here. Malformed
/// input (shorter than two characters, file outside a–h, rank outside 1–8)
/// returns `(-1, -1)` and does not throw. Only the first character and the
/// remainder of the string are parsed, so a trailing promotion letter is
/// treated as part of the rank and fails the rank check.
(int screenRow, int screenCol) screenCoordsFromAlgebraic({
  required bool flipped,
  required String algebraic,
}) {
  if (algebraic.length < 2) return (-1, -1);
  final f = algebraic.codeUnitAt(0) - 97;
  final rank = int.tryParse(algebraic.substring(1)) ?? -1;
  if (f < 0 || f > 7 || rank < 1 || rank > 8) return (-1, -1);
  if (!flipped) {
    return (8 - rank, f);
  }
  return (rank - 1, 7 - f);
}
