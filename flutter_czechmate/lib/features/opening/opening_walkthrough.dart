import 'opening_catalog_repository.dart';
import 'opening_led_guide.dart';

/// Wire body for firmware `tutorial_step` (`from`, `to`, `zone`, `message_key`).
class OpeningTutorialCommand {
  /// Creates a `OpeningTutorialCommand`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [from], [to],
  /// [zone], [messageKey], [ply], [playerMove].
  const OpeningTutorialCommand({
    required this.from,
    required this.to,
    required this.zone,
    required this.messageKey,
    required this.ply,
    required this.playerMove,
  });

  /// The from.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String from;
  /// The to.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String to;
  /// The zone.
  ///
  /// Final field. The value is fixed after initialization. Type `List<String>`.
  final List<String> zone;
  /// The message key.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String messageKey;
  /// The ply.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int ply;
  /// The player move.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool playerMove;

  /// Serializes this value into a JSON-compatible map.
  ///
  /// Returns `Map<String, dynamic>`.
  Map<String, dynamic> toJson() => {
        'cmd': 'tutorial_step',
        'from': from,
        'to': to,
        'zone': zone,
        'message_key': messageKey,
      };
}

/// Guided lights every ply. Drill hides the player's move until a hint.
abstract final class OpeningWalkthrough {
  /// Steps for.
  ///
  /// Takes [line], [ply], [guided], [hint]. Returns `OpeningTutorialCommand?`.
  /// Returns immediately when `ply < 0 || ply >= line.lineUci.length`. Returns
  /// immediately when `player && !guided && !hint`.
  static OpeningTutorialCommand? stepFor({
    required OpeningLine line,
    required int ply,
    required bool guided,
    required bool hint,
  }) {
    if (ply < 0 || ply >= line.lineUci.length) return null;
    final player = line.playerPlyIndices.contains(ply);
    if (player && !guided && !hint) return null;
    final uci = line.lineUci[ply].trim().toLowerCase();
    if (uci.length < 4) return null;
    final guide = OpeningLedGuide.of(line.id, ply);
    final destination = uci.substring(2, 4);
    final zone = guide?.zone ?? <String>[destination];
    return OpeningTutorialCommand(
      from: uci.substring(0, 2),
      to: destination,
      zone: zone.length > 8 ? zone.sublist(0, 8) : zone,
      messageKey: OpeningLedGuide.messageKey(line.id, ply),
      ply: ply,
      playerMove: player,
    );
  }
}
