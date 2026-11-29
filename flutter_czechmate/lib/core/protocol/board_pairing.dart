import 'dart:convert';

/// Manufacturer id in the board scan response (Espressif 0x02E5).
const czechmateMfgCompanyId = 0x02E5;

/// First payload byte so we ignore other Espressif advertisements.
const czechmateMfgMagic = 0xC2;

/// What the board is advertising. [unknown] means the scan response had no status byte.
enum BoardAirStatus {
  /// Missing company id, short payload, or magic byte other than [czechmateMfgMagic].
  unknown,

  /// Status byte has neither the busy nor the pairing bit set.
  idle,

  /// Bit 0 of the status byte is set and bit 1 is clear.
  pairing,

  /// Bit 1 of the status byte is set. Wins over the pairing bit.
  busy,
}

/// How discovery should treat a tap on a CZECHMATE advertisement.
enum BoardJoin {
  /// This remote id was saved before. Reconnect without a new pair.
  reconnectKnown,

  /// Unknown board that is currently in pairing mode.
  pairNew,

  /// Unknown board advertising idle. The user must enable pairing on the board.
  notInPairingMode,

  /// Board advertises busy, whether or not it is a known device.
  occupied,

  /// Status could not be read. The caller may still attempt a connection.
  tryConnect,
}

/// Reads the CZECHMATE manufacturer payload.
///
/// Requires company id [czechmateMfgCompanyId], at least two bytes, and
/// magic [czechmateMfgMagic]. Byte 1 is the status: bit 1 (value 2) is busy,
/// bit 0 (value 1) is pairing, and busy is tested first. Anything else is
/// [BoardAirStatus.idle]. A missing or foreign payload is
/// [BoardAirStatus.unknown]. Does not throw.
BoardAirStatus boardAirStatusFromManufacturer(Map<int, List<int>> data) {
  final payload = data[czechmateMfgCompanyId];
  if (payload == null || payload.length < 2 || payload[0] != czechmateMfgMagic) {
    return BoardAirStatus.unknown;
  }
  final status = payload[1];
  if ((status & 2) != 0) return BoardAirStatus.busy;
  if ((status & 1) != 0) return BoardAirStatus.pairing;
  return BoardAirStatus.idle;
}

/// Chooses the discovery action for one advertisement.
///
/// Busy always returns [BoardJoin.occupied], including a known device.
/// When [air] is [BoardAirStatus.pairing] and either the device is unknown or
/// [hasCommandToken] is false, returns [BoardJoin.pairNew] so the app runs
/// the `pair_token` handshake instead of failing a known-device reconnect.
/// Otherwise a [knownDevice] returns [BoardJoin.reconnectKnown] even when
/// [air] is [BoardAirStatus.unknown]. An unknown idle board returns
/// [BoardJoin.notInPairingMode], and an unknown unreadable advert returns
/// [BoardJoin.tryConnect].
BoardJoin decideBoardJoin({
  required bool knownDevice,
  required BoardAirStatus air,
  bool hasCommandToken = true,
}) {
  if (air == BoardAirStatus.busy) return BoardJoin.occupied;
  if (air == BoardAirStatus.pairing && (!knownDevice || !hasCommandToken)) {
    return BoardJoin.pairNew;
  }
  if (knownDevice) return BoardJoin.reconnectKnown;
  if (air == BoardAirStatus.pairing) return BoardJoin.pairNew;
  if (air == BoardAirStatus.idle) return BoardJoin.notInPairingMode;
  return BoardJoin.tryConnect;
}

/// API token from a pair ack, or null.
///
/// Expects JSON `{"code":"paired","api_token":"<64 hex>"}`. The token must
/// be exactly 64 hexadecimal characters after trimming. Wrong `code`, a
/// non-string token, bad UTF-8, or non-object JSON returns null. Does not
/// throw. The token is a secret; do not log the return value.
String? commandTokenFromAck(List<int> raw) {
  try {
    final parsed = jsonDecode(utf8.decode(raw));
    if (parsed is! Map) return null;
    if (parsed['code'] != 'paired') return null;
    final tok = parsed['api_token'];
    if (tok is! String) return null;
    final text = tok.trim();
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(text)) return null;
    return text;
  } catch (_) {
    return null;
  }
}
