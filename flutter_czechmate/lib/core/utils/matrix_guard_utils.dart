/// Decodes matrix-guard bitmasks from `/api/status` into chess squares.
///
/// [maskLow] holds squares 0…31 and [maskHigh] holds squares 32…63, where
/// square `i` is file `a + (i % 8)` and rank `(i ~/ 8) + 1` (a1 = bit 0).
/// Null masks are treated as zero. Bits are tested with an arithmetic shift,
/// so a negative mask (a signed 32-bit value with the high bit set) does not
/// match the unsigned firmware layout. Returns squares in bit order, which
/// is a1, b1, … h8. Synchronous.
List<String> matrixGuardMaskToSquares(int? maskLow, int? maskHigh) {
  final low = maskLow ?? 0;
  final high = maskHigh ?? 0;
  final squares = <String>[];
  for (var i = 0; i < 64; i++) {
    final bit = i < 32 ? ((low >> i) & 1) : ((high >> (i - 32)) & 1);
    if (bit == 0) continue;
    final file = String.fromCharCode('a'.codeUnitAt(0) + (i % 8));
    final rank = (i ~/ 8) + 1;
    squares.add('$file$rank');
  }
  return squares;
}

/// Comma-separated squares that the matrix guard reports as lifted or dropped.
///
/// Null masks are treated as zero. The two masks are unioned, sorted
/// alphabetically, and joined. An empty union returns an em dash so the UI
/// can show a stable placeholder. Synchronous and allocation-only.
String matrixGuardSquaresLabel({
  required int? liftedLow,
  required int? liftedHigh,
  required int? droppedLow,
  required int? droppedHigh,
}) {
  final all = <String>{
    ...matrixGuardMaskToSquares(liftedLow, liftedHigh),
    ...matrixGuardMaskToSquares(droppedLow, droppedHigh),
  }.toList()
    ..sort();
  return all.isEmpty ? '—' : all.join(', ');
}
