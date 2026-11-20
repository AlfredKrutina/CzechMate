import 'package:flutter/widgets.dart';

/// Czech and English copy for the play launcher. Kept local so wave 4B-2
/// does not edit the shared ARB tables while 4B-1 is in flight.
class LauncherCopy {
  const LauncherCopy._(this.czech);

  final bool czech;

  factory LauncherCopy.of(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return LauncherCopy._(code == 'cs');
  }

  String pick(String cs, String en) => czech ? cs : en;

  String get bullet => 'Bullet';
  String get blitz => 'Blitz';
  String get rapid => 'Rapid';
  String get classic => pick('Klasika', 'Classical');
  String get noClock => pick('Bez hodin', 'No clock');
  String get custom => pick('Vlastní', 'Custom');
  String get customTime =>
      pick('Vlastní čas + inkrement', 'Custom time + increment');
  String get minutes => pick('Minuty', 'Minutes');
  String get increment => pick('Inkrement', 'Increment');
  String get continueGame => pick('Pokračovat v partii', 'Continue game');
  String get playLast => pick('Hrát naposledy', 'Play last settings');
  String get mode => pick('Režim', 'Mode');
  String get overTheBoard => pick('1v1 na desce', '1v1 on the board');
  String get stockfish => pick('Proti Stockfishi', 'Vs Stockfish');
  String get lichess => 'Lichess Online';
  String get tabletopClock => pick('Stolní hodiny', 'Tabletop clock');
  String get tabletopClockHint => pick(
        'Celá obrazovka vedle desky',
        'Full screen beside the board',
      );
  String get time => pick('Čas', 'Time');
  String get yourColor => pick('Barva figur', 'Your pieces');
  String get white => pick('Bílé', 'White');
  String get black => pick('Černé', 'Black');
  String get strength => pick('Síla Stockfishe', 'Stockfish strength');
  String get account => pick('Účet', 'Account');
  String get accountConnected => pick('Účet připojen', 'Account connected');
  String get accountSignedOut => pick('Nepřihlášeno', 'Signed out');
  String get signIn => pick('Přihlásit', 'Sign in');
  String get start => pick('Začít', 'Start');
  String get hint => pick('Nápověda', 'Hint');
  String get undo => pick('Zpět', 'Undo');
  String get clock => pick('Hodiny', 'Clock');
  String get rotate => pick('Otočit', 'Rotate');
  String get clockOrRotate => pick('Hodiny nebo otočit', 'Clock or rotate');
  String get menuGlyph => '•••';
  String get coach => 'AI Coach';
  String get resign => pick('Vzdát', 'Resign');
  String get draw => pick('Remíza', 'Draw');
  String get pause => pick('Pauza', 'Pause');
  String get newGame => pick('Nová hra', 'New game');
  String get shareResult => pick('Sdílet výsledek', 'Share result');
  String get undoOnBoard => pick(
        'Vrácení tahu pošli z desky, nebo přes Bluetooth.',
        'Take the move back on the board, or over Bluetooth.',
      );
  String get offerDrawTitle => pick('Nabídnout remízu?', 'Offer a draw?');
  String get offerDrawBody => pick(
        'Partie skončí remízou. Deska zastaví hodiny.',
        'The game ends as a draw. The board stops the clock.',
      );
  String get cancel => pick('Zrušit', 'Cancel');
  String get lichessUnavailable => pick(
        'Lichess online zatím není napojený. Zvol 1v1 nebo Stockfish.',
        'Lichess online is not connected yet. Choose 1v1 or Stockfish.',
      );
  String get drawSent => pick('Remíza odeslána.', 'Draw sent.');
  String get whiteToMove => pick('Bílý na tahu', 'White to move');
  String get blackToMove => pick('Černý na tahu', 'Black to move');

  String moveLine({required bool whiteToMove, required int ply}) {
    final side = whiteToMove ? this.whiteToMove : blackToMove;
    final fullmove = (ply ~/ 2) + 1;
    final moveWord = pick('tah', 'move');
    return '$side · $fullmove. $moveWord';
  }

  String eloBand(int elo) {
    if (elo < 800) return pick('Začátečník', 'Beginner');
    if (elo < 1200) return pick('Klub', 'Club');
    if (elo < 1600) return pick('Pokročilý', 'Intermediate');
    if (elo < 2000) return pick('Kandidát', 'Candidate');
    if (elo < 2400) return pick('Mistr', 'Master');
    return pick('Velmistr', 'Grandmaster');
  }
}
