import 'package:flutter/material.dart';

import '../../../core/localization/context_l10n.dart';

/// User decision when HTTPS OTA requires STA with Internet.
enum OtaHttpsStaGateChoice {
  /// The abort value.
  ///
  /// One case of `OtaHttpsStaGateChoice`.
  abort,
  /// The BLE upload value.
  ///
  /// One case of `OtaHttpsStaGateChoice`.
  bleUpload,
  /// The hotspot BLE value.
  ///
  /// One case of `OtaHttpsStaGateChoice`.
  hotspotBle,
  /// The Wi-Fi tips value.
  ///
  /// One case of `OtaHttpsStaGateChoice`.
  wifiTips,
}

/// Shows OTA HTTPS STA gate dialog.
///
/// Takes [context], [bleUploadAvailable]. Returns `Future<OtaHttpsStaGateChoice?>`.
/// Asynchronous. The future completes when the work finishes, and uncaught errors
/// propagate to the caller. Changes the navigator stack.
Future<OtaHttpsStaGateChoice?> showOtaHttpsStaGateDialog(
  BuildContext context, {
  required bool bleUploadAvailable,
}) {
  final l10n = context.l10n;
  return showDialog<OtaHttpsStaGateChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.otaHttpsStaGateTitle),
      content: SingleChildScrollView(
        child: Text(l10n.otaHttpsStaGateBody),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, OtaHttpsStaGateChoice.abort),
          child: Text(l10n.otaHttpsStaGateCancel),
        ),
        if (bleUploadAvailable)
          TextButton(
            onPressed: () =>
                Navigator.pop(ctx, OtaHttpsStaGateChoice.bleUpload),
            child: Text(l10n.otaHttpsStaGateBleUpload),
          ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, OtaHttpsStaGateChoice.wifiTips),
          child: Text(l10n.otaHttpsStaGateWifiTips),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, OtaHttpsStaGateChoice.hotspotBle),
          child: Text(l10n.otaHttpsStaGateHotspotBle),
        ),
      ],
    ),
  );
}

/// Shows OTA HTTPS Wi-Fi tips dialog.
///
/// Takes [context]. Returns `Future<void>`. Asynchronous. The future completes when
/// the work finishes, and uncaught errors propagate to the caller. Changes the
/// navigator stack.
Future<void> showOtaHttpsWifiTipsDialog(BuildContext context) {
  final l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.otaHttpsWifiTipsTitle),
      content: SingleChildScrollView(
        child: Text(l10n.otaHttpsWifiTipsBody),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10n.commonOk),
        ),
      ],
    ),
  );
}
