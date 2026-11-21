import 'package:flutter/widgets.dart';

/// Czech and English copy for the play launcher. Kept local so wave 4B-2
/// does not edit the shared ARB tables while 4B-1 is in flight.
class LauncherCopy {
  const LauncherCopy._(this.czech);

  /// The czech.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool czech;

  /// Creates `LauncherCopy` with `LauncherCopy.of`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes
  /// [context].
  factory LauncherCopy.of(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return LauncherCopy._(code == 'cs');
  }

  /// Picks.
  ///
  /// Takes [cs], [en]. Returns `String`. Chooses the Czech or English string for
  /// the active UI language.
  String pick(String cs, String en) => czech ? cs : en;

  /// The bullet.
  ///
  /// Returns `String`.
  String get bullet => 'Bullet';
  /// The blitz.
  ///
  /// Returns `String`.
  String get blitz => 'Blitz';
  /// The rapid.
  ///
  /// Returns `String`.
  String get rapid => 'Rapid';
  /// The classic.
  ///
  /// Returns `String`. The English copy is "Classical".
  String get classic => pick('Klasika', 'Classical');
  /// The no clock.
  ///
  /// Returns `String`. The English copy is "No clock".
  String get noClock => pick('Bez hodin', 'No clock');
  /// The custom.
  ///
  /// Returns `String`. The English copy is "Custom".
  String get custom => pick('Vlastní', 'Custom');
  /// The custom time.
  ///
  /// Returns `String`. The English copy is "Custom time + increment".
  String get customTime =>
      pick('Vlastní čas + inkrement', 'Custom time + increment');
  /// The minutes.
  ///
  /// Returns `String`. The English copy is "Minutes".
  String get minutes => pick('Minuty', 'Minutes');
  /// The increment.
  ///
  /// Returns `String`. The English copy is "Increment".
  String get increment => pick('Inkrement', 'Increment');
  /// The continue game.
  ///
  /// Returns `String`. The English copy is "Continue game".
  String get continueGame => pick('Pokračovat v partii', 'Continue game');
  /// The play last.
  ///
  /// Returns `String`. The English copy is "Play last settings".
  String get playLast => pick('Hrát naposledy', 'Play last settings');
  /// The mode.
  ///
  /// Returns `String`. The English copy is "Mode".
  String get mode => pick('Režim', 'Mode');
  /// The over the board.
  ///
  /// Returns `String`. The English copy is "1v1 on the board".
  String get overTheBoard => pick('1v1 na desce', '1v1 on the board');
  /// The stockfish.
  ///
  /// Returns `String`. The English copy is "Vs Stockfish".
  String get stockfish => pick('Proti Stockfishi', 'Vs Stockfish');
  /// The lichess.
  ///
  /// Returns `String`.
  String get lichess => 'Lichess Online';
  /// The tabletop clock.
  ///
  /// Returns `String`. The English copy is "Tabletop clock".
  String get tabletopClock => pick('Stolní hodiny', 'Tabletop clock');
  /// The tabletop clock hint.
  ///
  /// Returns `String`. The English copy is "Full screen beside the board".
  String get tabletopClockHint => pick(
        'Celá obrazovka vedle desky',
        'Full screen beside the board',
      );
  /// The time.
  ///
  /// Returns `String`. The English copy is "Time".
  String get time => pick('Čas', 'Time');
  /// The your color.
  ///
  /// Returns `String`. The English copy is "Your pieces".
  String get yourColor => pick('Barva figur', 'Your pieces');
  /// The white.
  ///
  /// Returns `String`. The English copy is "White".
  String get white => pick('Bílé', 'White');
  /// The black.
  ///
  /// Returns `String`. The English copy is "Black".
  String get black => pick('Černé', 'Black');
  /// The strength.
  ///
  /// Returns `String`. The English copy is "Stockfish strength".
  String get strength => pick('Síla Stockfishe', 'Stockfish strength');
  /// The account.
  ///
  /// Returns `String`. The English copy is "Account".
  String get account => pick('Účet', 'Account');
  /// The account connected.
  ///
  /// Returns `String`. The English copy is "Account connected".
  String get accountConnected => pick('Účet připojen', 'Account connected');
  /// The account signed out.
  ///
  /// Returns `String`. The English copy is "Signed out".
  String get accountSignedOut => pick('Nepřihlášeno', 'Signed out');
  /// The sign in.
  ///
  /// Returns `String`. The English copy is "Sign in".
  String get signIn => pick('Přihlásit', 'Sign in');
  /// The start.
  ///
  /// Returns `String`. The English copy is "Start".
  String get start => pick('Začít', 'Start');
  /// The hint.
  ///
  /// Returns `String`. The English copy is "Hint".
  String get hint => pick('Nápověda', 'Hint');
  /// The undo.
  ///
  /// Returns `String`. The English copy is "Undo".
  String get undo => pick('Zpět', 'Undo');
  /// The clock.
  ///
  /// Returns `String`. The English copy is "Clock".
  String get clock => pick('Hodiny', 'Clock');
  /// The rotate.
  ///
  /// Returns `String`. The English copy is "Rotate".
  String get rotate => pick('Otočit', 'Rotate');
  /// The clock or rotate.
  ///
  /// Returns `String`. The English copy is "Clock or rotate".
  String get clockOrRotate => pick('Hodiny nebo otočit', 'Clock or rotate');
  /// The menu glyph.
  ///
  /// Returns `String`.
  String get menuGlyph => '•••';

  /// Dock overflow label.
  String get more => pick('Více', 'More');

  /// Clock held while a piece is off its square.
  String get timePausedReturnPiece => pick(
        'Čas pozastaven — vrať figurku',
        'Time paused — put the piece back',
      );

  /// Recovery or setup when the board did not name two different squares.
  String get alignMarkedSquares => pick(
        'Srovnej figurky na vyznačených polích',
        'Align the pieces on the marked squares',
      );

  /// Tabletop clock follows physical moves only.
  String get clockAutoBoard => pick('Auto • Deska', 'Auto • Board');

  /// Tabletop clock switches on a screen tap.
  String get clockManualTouch => pick('Manuál • Dotyk', 'Manual • Touch');

  /// Starts the chosen tabletop time control.
  String get startClock => pick('Spustit', 'Start');
  /// The coach.
  ///
  /// Returns `String`.
  String get coach => 'AI Coach';
  /// The resign.
  ///
  /// Returns `String`. The English copy is "Resign".
  String get resign => pick('Vzdát', 'Resign');
  /// The draw.
  ///
  /// Returns `String`. The English copy is "Draw".
  String get draw => pick('Remíza', 'Draw');
  /// The pause.
  ///
  /// Returns `String`. The English copy is "Pause".
  String get pause => pick('Pauza', 'Pause');
  /// The new game.
  ///
  /// Returns `String`. The English copy is "New game".
  String get newGame => pick('Nová hra', 'New game');
  /// The share result.
  ///
  /// Returns `String`. The English copy is "Share result".
  String get shareResult => pick('Sdílet výsledek', 'Share result');
  /// The undo on board.
  ///
  /// Returns `String`. The English copy is "Take the move back on the board, or
  /// over Bluetooth.".
  String get undoOnBoard => pick(
        'Vrácení tahu pošli z desky, nebo přes Bluetooth.',
        'Take the move back on the board, or over Bluetooth.',
      );
  /// The offer draw title.
  ///
  /// Returns `String`. The English copy is "Offer a draw?".
  String get offerDrawTitle => pick('Nabídnout remízu?', 'Offer a draw?');
  /// The offer draw body.
  ///
  /// Returns `String`. The English copy is "The game ends as a draw. The board
  /// stops the clock.".
  String get offerDrawBody => pick(
        'Partie skončí remízou. Deska zastaví hodiny.',
        'The game ends as a draw. The board stops the clock.',
      );
  /// The cancel.
  ///
  /// Returns `String`. The English copy is "Cancel".
  String get cancel => pick('Zrušit', 'Cancel');
  /// The lichess unavailable.
  ///
  /// Returns `String`. The English copy is "Lichess online is not connected yet.
  /// Choose 1v1 or Stockfish.".
  String get lichessUnavailable => pick(
        'Lichess online zatím není napojený. Zvol 1v1 nebo Stockfish.',
        'Lichess online is not connected yet. Choose 1v1 or Stockfish.',
      );
  /// The draw sent.
  ///
  /// Returns `String`. The English copy is "Draw sent.".
  String get drawSent => pick('Remíza odeslána.', 'Draw sent.');
  /// The white to move.
  ///
  /// Returns `String`. The English copy is "White to move".
  String get whiteToMove => pick('Bílý na tahu', 'White to move');
  /// The black to move.
  ///
  /// Returns `String`. The English copy is "Black to move".
  String get blackToMove => pick('Černý na tahu', 'Black to move');

  /// Moves line.
  ///
  /// Takes [whiteToMove], [ply]. Returns `String`. The English copy is "move".
  String moveLine({required bool whiteToMove, required int ply}) {
    final side = whiteToMove ? this.whiteToMove : blackToMove;
    final fullmove = (ply ~/ 2) + 1;
    final moveWord = pick('tah', 'move');
    return '$side · $fullmove. $moveWord';
  }

  /// Elos band.
  ///
  /// Takes [elo]. Returns `String`. The English copy is "Beginner". Returns
  /// immediately when `elo < 800`. Returns immediately when `elo < 1200`.
  String eloBand(int elo) {
    if (elo < 800) return pick('Začátečník', 'Beginner');
    if (elo < 1200) return pick('Klub', 'Club');
    if (elo < 1600) return pick('Pokročilý', 'Intermediate');
    if (elo < 2000) return pick('Kandidát', 'Candidate');
    if (elo < 2400) return pick('Mistr', 'Master');
    return pick('Velmistr', 'Grandmaster');
  }
}
