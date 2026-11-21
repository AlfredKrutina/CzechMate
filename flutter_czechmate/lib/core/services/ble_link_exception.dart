import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';

/// Why a BLE command stopped before the board applied it.
enum BleLinkFailure {
  /// OTA, Wi‑Fi credentials, or factory reset need an encrypted link.
  pairingRequired,

  /// Game, puzzle, hint, or survey write was rejected without a raw ATT code.
  writeRejected,

  /// The GATT link dropped during the write.
  disconnected,
}

/// BLE failure whose [toString] is safe to show. It never includes
/// `FlutterBluePlusException` or `apple-code`.
class BleLinkException implements Exception {
  const BleLinkException(this.kind);

  final BleLinkFailure kind;

  @override
  String toString() {
    try {
      final code =
          WidgetsBinding.instance.platformDispatcher.locale.languageCode;
      final l = lookupAppLocalizations(
        Locale(code == 'cs' ? 'cs' : 'en'),
      );
      return bleLinkFailureText(l, kind);
    } catch (_) {
      switch (kind) {
        case BleLinkFailure.pairingRequired:
          return 'Bluetooth párování není hotové. Potvrď párování desky a zkus to znovu.';
        case BleLinkFailure.disconnected:
          return 'Bluetooth spojení s deskou spadlo. Připoj se znovu.';
        case BleLinkFailure.writeRejected:
          return 'Deska příkaz přes Bluetooth odmítla. Zůstaň blízko a zkus to znovu.';
      }
    }
  }
}

/// Localized sentence for [kind]. Callers that already have [AppLocalizations]
/// should use this instead of [BleLinkException.toString].
String bleLinkFailureText(AppLocalizations l, BleLinkFailure kind) {
  switch (kind) {
    case BleLinkFailure.pairingRequired:
      return l.userFacingErrBlePairingRequired;
    case BleLinkFailure.disconnected:
      return l.userFacingErrBle;
    case BleLinkFailure.writeRejected:
      return l.userFacingErrBleCommandRejected;
  }
}
