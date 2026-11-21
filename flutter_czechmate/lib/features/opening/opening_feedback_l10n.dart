/// Human-readable opening trainer messages (parity with web `opening_trainer.js` §8.9).
class OpeningFeedbackL10n {
  const OpeningFeedbackL10n._();

  static bool _cs(String locale) => locale.startsWith('cs');

  /// Moves label.
  ///
  /// Takes [locale], [playerPlyIndex], [playerPlyTotal], [from], [to], [feedback],
  /// and 7 more arguments. Returns `String`.
  static String moveLabel({
    required String locale,
    required int playerPlyIndex,
    required int playerPlyTotal,
    required String from,
    required String to,
    required String feedback,
    required bool drillLike,
    required bool isSetupPhase,
    required bool isCheckpoint,
    required bool physicalSynced,
    required int mismatchCount,
    required bool physicalMatch,
    required String opponentMode,
  }) {
    if (isSetupPhase) {
      if (physicalMatch == false) {
        return _cs(locale)
            ? 'Deska nesedí se startem — použij průvodce rozestavením.'
            : 'Board does not match the start — use the setup wizard.';
      }
      return _cs(locale)
          ? 'Kontroluji fyzickou desku…'
          : 'Checking the physical board…';
    }

    if (isCheckpoint) {
      if (physicalSynced) {
        return _cs(locale)
            ? 'Deska sedí — potvrď a pokračuj.'
            : 'Board matches — confirm and continue.';
      }
      if (mismatchCount == 0) {
        return _cs(locale)
            ? 'Srovnej fyzickou desku s logickou pozicí…'
            : 'Sync the physical board to the logical position…';
      }
      return _cs(locale)
          ? 'Nejdřív srovnej desku ($mismatchCount rozdílů).'
          : 'Sync the board first ($mismatchCount differences).';
    }

    switch (feedback) {
      case 'complete':
        return _cs(locale) ? 'Linie dokončena.' : 'Line complete.';
      case 'mistake_hint':
        final hintArrow = _arrow(from, to);
        if (hintArrow == null) {
          return _cs(locale)
              ? 'Po 3 chybách — správný tah.'
              : 'After 3 errors — correct move.';
        }
        return _cs(locale)
            ? 'Po 3 chybách — správný tah: $hintArrow'
            : 'After 3 errors — correct move: $hintArrow';
      case 'opponent_turn':
        final oppFrom = _algebraic(from);
        final oppTo = _algebraic(to);
        if (oppFrom == null || oppTo == null) {
          return _cs(locale) ? 'Tah soupeře.' : 'Opponent move.';
        }
        return _cs(locale)
            ? 'Tah soupeře — zvedni z $oppFrom a polož na $oppTo'
            : 'Opponent move — pick up from $oppFrom and place on $oppTo';
      case 'wrong':
        return drillLike
            ? (_cs(locale) ? 'Chyba' : 'Wrong')
            : (_cs(locale)
                ? 'To není plánovaný tah. Zkus znovu.'
                : 'Not the planned move. Try again.');
      case 'illegal':
        return drillLike
            ? (_cs(locale) ? 'Chyba' : 'Wrong')
            : (_cs(locale) ? 'Tah není legální.' : 'Illegal move.');
      case 'checkpoint':
        return _cs(locale)
            ? 'Srovnej desku s logickou pozicí.'
            : 'Sync the board to the logical position.';
      default:
        if (drillLike) {
          return _cs(locale)
              ? 'Tah ${playerPlyIndex + 1}/$playerPlyTotal'
              : 'Move ${playerPlyIndex + 1}/$playerPlyTotal';
        }
        final arrow = _arrow(from, to);
        if (arrow == null) {
          return _cs(locale) ? 'Táhni na desce' : 'Play on the board';
        }
        return _cs(locale)
            ? 'Táhni na desce: $arrow'
            : 'Play on the board: $arrow';
    }
  }

  /// Board squares for the lesson card. Confirmed squares win; otherwise the
  /// move comes from the line so the card never waits on `? → ?`.
  static ({String from, String to}) moveSquares({
    required String? expectedFrom,
    required String? expectedTo,
    required List<String> lineUci,
    required List<int> playerPlyIndices,
    required int playerPlyIndex,
    required int? statusPly,
    required bool opponentTurn,
  }) {
    final knownFrom = _algebraic(expectedFrom);
    final knownTo = _algebraic(expectedTo);
    if (knownFrom != null && knownTo != null) {
      return (from: knownFrom, to: knownTo);
    }
    final int? ply;
    if (opponentTurn && statusPly != null) {
      ply = statusPly;
    } else if (playerPlyIndex >= 0 &&
        playerPlyIndex < playerPlyIndices.length) {
      ply = playerPlyIndices[playerPlyIndex];
    } else {
      ply = statusPly;
    }
    if (ply != null && ply >= 0 && ply < lineUci.length) {
      final uci = lineUci[ply].trim().toLowerCase();
      if (uci.length >= 4) {
        final from = _algebraic(uci.substring(0, 2));
        final to = _algebraic(uci.substring(2, 4));
        if (from != null && to != null) return (from: from, to: to);
      }
    }
    return (from: knownFrom ?? '', to: knownTo ?? '');
  }

  static String? _algebraic(String? raw) {
    final t = raw?.trim().toLowerCase() ?? '';
    if (t.length < 2) return null;
    final file = t.codeUnitAt(0);
    final rank = t.codeUnitAt(1);
    if (file < 97 || file > 104 || rank < 49 || rank > 56) return null;
    return t.substring(0, 2);
  }

  static String? _arrow(String from, String to) {
    final f = _algebraic(from);
    final t = _algebraic(to);
    if (f == null || t == null) return null;
    return '$f → $t';
  }

  /// Opponents mode hint.
  ///
  /// Takes [locale], [opponentMode]. Returns `String?`.
  static String? opponentModeHint(String locale, String opponentMode) {
    if (opponentMode == 'physical') {
      return _cs(locale)
          ? 'Fyzický režim — LED ukáže tah soupeře, figurku přesuneš sám.'
          : 'Physical mode — LED shows the opponent move; you move the piece.';
    }
    if (opponentMode == 'virtual') {
      return _cs(locale)
          ? 'Virtuální režim — po tahu soupeře může být potřeba srovnat desku.'
          : 'Virtual mode — you may need to resync the board after opponent moves.';
    }
    return null;
  }

  /// Modes label.
  ///
  /// Takes [locale], [mode]. Returns `String`.
  static String modeLabel(String locale, String mode) {
    switch (mode) {
      case 'drill':
        return _cs(locale) ? 'Drill' : 'Drill';
      case 'timed':
        return _cs(locale) ? 'Na čas' : 'Timed';
      case 'mirror':
        return _cs(locale) ? 'Mirror' : 'Mirror';
      default:
        return _cs(locale) ? 'Učení' : 'Learn';
    }
  }
}
