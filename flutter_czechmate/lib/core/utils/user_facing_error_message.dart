import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../l10n/app_localizations.dart';
import '../protocol/board_command_ack.dart';
import '../services/ble_link_exception.dart';
import '../services/board_api_exception.dart';

/// User-facing sentence for a firmware `cmd_ack.code`.
String boardCommandAckText(AppLocalizations l, String code) {
  switch (code.trim().toLowerCase()) {
    case 'busy':
      return l.cmdAckBusy;
    case 'blocked':
      return l.cmdAckBlocked;
    case 'invalid_argument':
    case 'error':
      return l.cmdAckInvalid;
    case 'needs_encryption':
      return l.cmdAckNeedsEncryption;
    case 'stale':
      return l.cmdAckStale;
    default:
      return l.userFacingErrBleCommandRejected;
  }
}

/// Maps a BLE stack failure to a short sentence. Never returns
/// `FlutterBluePlusException`, `writeCharacteristic`, or `apple-code`.
String bleUserFacingError(AppLocalizations l, Object error) {
  if (error is BleLinkException) return bleLinkFailureText(l, error.kind);
  if (error is FlutterBluePlusException) {
    final desc = (error.description ?? '').toLowerCase();
    if (desc.contains('removed pairing') ||
        desc.contains('pairing information')) {
      return l.userFacingErrBlePairingReset;
    }
    if (_bleTextIsAuthorization(desc) ||
        error.code == 5 ||
        error.code == 8 ||
        error.code == 15) {
      return l.userFacingErrBlePairingRequired;
    }
    return l.userFacingErrBle;
  }
  return _bleTextOrGeneric(l, error.toString());
}

bool _bleTextIsAuthorization(String lower) {
  return lower.contains('apple-code: 8') ||
      lower.contains('apple-code:8') ||
      lower.contains('authorization is insufficient') ||
      lower.contains('insufficient authorization') ||
      lower.contains('insufficient encryption') ||
      lower.contains('insufficient authentication');
}

String _bleTextOrGeneric(AppLocalizations l, String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('removed pairing') ||
      lower.contains('pairing information')) {
    return l.userFacingErrBlePairingReset;
  }
  if (_bleTextIsAuthorization(lower)) return l.userFacingErrBlePairingRequired;
  if (lower.contains('flutterblueplusexception') ||
      lower.contains('flutter_blue_plus') ||
      lower.contains('apple-code') ||
      lower.contains('writecharacteristic')) {
    return l.userFacingErrBle;
  }
  return l.userFacingErrGeneric;
}

/// Maps exceptions and low-level errors to short, localized copy for UI (no stack traces).
String userFacingErrorSummary(AppLocalizations l, Object? error) {
  if (error == null) return '';
  if (error is BoardCommandRejected) return boardCommandAckText(l, error.code);
  if (error is BleLinkException) return bleLinkFailureText(l, error.kind);
  if (error is StateError) {
    final hidden = _hiddenBleStackText(l, error.message);
    if (hidden != null) return hidden;
    return error.message;
  }
  if (error is UnsupportedError) {
    final msg = error.message ?? '';
    if (msg.toLowerCase().contains('flutter_blue_plus')) {
      return l.errBleHostUnsupported;
    }
  }

  if (error is BoardApiException) {
    if (error.isWebLocked) return l.userFacingBoardWebLocked;
    if (error.isApiTokenRequired) return l.userFacingBoardApiToken;
    if (error.isBoardBusy) return l.discoveryBoardOccupied;
    if (error.isNotInPairingMode) return l.discoveryNotInPairingMode;
    switch (error.statusCode) {
      case 400:
        return error.detail != null && error.detail!.isNotEmpty
            ? '${l.userFacingBoardBadRequest} (${error.detail})'
            : l.userFacingBoardBadRequest;
      case 401:
        return l.userFacingBoardUnauthorized;
      case 404:
        return l.userFacingBoardNotFound;
      case 500:
        return l.userFacingBoardServerError;
      case 503:
        return l.userFacingBoardUnavailable;
      case 304:
        return '';
      default:
        if (error.statusCode != null) {
          final d = error.detail;
          if (d != null && d.isNotEmpty) {
            return '${l.userFacingBoardHttpOther} (${error.statusCode}: $d)';
          }
          return '${l.userFacingBoardHttpOther} (${error.statusCode})';
        }
        return error.message;
    }
  }

  if (error is FlutterBluePlusException) {
    return bleUserFacingError(l, error);
  }

  final s = error.toString();
  final ack = RegExp(r'BoardCommandRejected\(([^)]+)\)').firstMatch(s);
  if (ack != null) return boardCommandAckText(l, ack.group(1)!);
  final hiddenBle = _hiddenBleStackText(l, s);
  if (hiddenBle != null) return hiddenBle;

  if (s.contains('Bluetooth')) {
    return l.userFacingErrBle;
  }
  if (s.contains('WebSocketChannelException') ||
      s.contains('WebSocket') ||
      s.contains('websocket')) {
    return l.userFacingErrWebSocket;
  }
  if (s.contains('SocketException') ||
      s.contains('Failed host lookup') ||
      s.contains('Connection refused') ||
      s.contains('Network is unreachable') ||
      s.contains('ClientException')) {
    return l.userFacingErrNetworkReach;
  }
  if (s.contains('TimeoutException') || s.contains('timed out')) {
    return l.userFacingErrTimeout;
  }
  if (s.contains('HandshakeException')) {
    return l.userFacingErrTls;
  }
  if (s.contains('HttpException')) {
    return l.userFacingErrNetworkReach;
  }
  if (s.contains('No host specified') ||
      (s.contains('Invalid argument') && s.contains('URI'))) {
    return l.userFacingErrBoardUrlHostMissing;
  }
  if (s.contains('CERTIFICATE_VERIFY_FAILED') ||
      s.contains('CertificateException')) {
    return l.userFacingErrTls;
  }
  if (s.contains('PlatformException') &&
      (s.contains('bluetooth') || s.contains('Bluetooth'))) {
    return l.userFacingErrBle;
  }

  return l.userFacingErrGeneric;
}

/// Non-null when [raw] is a BLE stack dump that must not reach the UI.
String? _hiddenBleStackText(AppLocalizations l, String raw) {
  final lower = raw.toLowerCase();
  final bleDump = lower.contains('flutterblueplusexception') ||
      lower.contains('apple-code') ||
      lower.contains('writecharacteristic') ||
      _bleTextIsAuthorization(lower);
  if (!bleDump) return null;
  return _bleTextOrGeneric(l, raw);
}
