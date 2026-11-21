import 'package:flutter/material.dart';

import '../../../core/localization/context_l10n.dart';

/// Common SSID/password fields + actions for STA provisioning via BLE (sheet and Settings).
class BoardWifiProvisionFields extends StatelessWidget {
  /// Creates a `BoardWifiProvisionFields`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key],
  /// [ssidController], [pwdController], [onSendCredentials], [onUsePhoneSsid],
  /// [onScanBoardNetworks], and 7 more arguments.
  const BoardWifiProvisionFields({
    super.key,
    required this.ssidController,
    required this.pwdController,
    required this.onSendCredentials,
    required this.onUsePhoneSsid,
    this.onScanBoardNetworks,
    this.scanBusy = false,
    this.sendBusy = false,
    this.surveyPhoneVisible,
    this.surveyDisplaySsidForChip,
    this.actionsEnabled = true,
    this.denseSubtitle = false,

    /// `false' in the bottom sheet after Discovery — the title is already in the sheet.
    this.showSectionHeader = true,
  });

  /// The SSID controller.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `TextEditingController`.
  final TextEditingController ssidController;
  /// The pwd controller.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `TextEditingController`.
  final TextEditingController pwdController;
  /// The on send credentials.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback`.
  final VoidCallback onSendCredentials;
  /// The on use phone SSID.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback`.
  final VoidCallback onUsePhoneSsid;
  /// The on scan board networks.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onScanBoardNetworks;
  /// The scan busy.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool scanBusy;
  /// The send busy.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool sendBusy;

  /// `null` — no scan result yet; `true` / `false` — visibility of the current SSID field.
  final bool? surveyPhoneVisible;

  /// SSID displayed in the "visible" chip (current network of the device / array).
  final String? surveyDisplaySsidForChip;
  /// The actions enabled.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool actionsEnabled;
  /// The dense subtitle.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool denseSubtitle;
  /// The show section header.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool showSectionHeader;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final displaySsid =
        (surveyDisplaySsidForChip ?? ssidController.text).trim();
    final leadOrFirmwareSubtitle = denseSubtitle
        ? l10n.boardWifiProvisionSheetLead
        : l10n.firmwareWifiBleProvisionSubtitle;
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSectionHeader) ...[
            Text(
              l10n.firmwareWifiBleProvisionTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            SizedBox(height: denseSubtitle ? 4 : 8),
            Text(
              leadOrFirmwareSubtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            SizedBox(height: denseSubtitle ? 8 : 12),
          ] else ...[
            Text(
              leadOrFirmwareSubtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 10),
          ],
          Text(
            l10n.boardWifiProvisionIosSsidHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 12),
          if (surveyPhoneVisible != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Chip(
                  avatar: Icon(
                    surveyPhoneVisible!
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_outlined,
                    size: 18,
                    color: surveyPhoneVisible! ? cs.primary : cs.tertiary,
                  ),
                  label: Text(
                    surveyPhoneVisible!
                        ? l10n.boardWifiProvisionVisibleYes(
                            displaySsid.isEmpty ? '…' : displaySsid,
                          )
                        : l10n.boardWifiProvisionVisibleNo,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ),
          TextField(
            controller: ssidController,
            enabled: actionsEnabled && !sendBusy,
            decoration: InputDecoration(
              labelText: l10n.firmwareWifiBleSsidLabel,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: pwdController,
            enabled: actionsEnabled && !sendBusy,
            obscureText: true,
            decoration: InputDecoration(
              labelText: l10n.firmwareWifiBlePasswordLabel,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: !actionsEnabled || sendBusy ? null : onUsePhoneSsid,
                child: Text(l10n.firmwareWifiBleUsePhoneSsidButton),
              ),
              if (onScanBoardNetworks != null)
                TextButton(
                  onPressed: !actionsEnabled || sendBusy || scanBusy
                      ? null
                      : onScanBoardNetworks,
                  child: Text(
                    scanBusy
                        ? l10n.boardWifiProvisionScanning
                        : l10n.boardWifiProvisionScanBoardButton,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: !actionsEnabled || sendBusy ? null : onSendCredentials,
            child: Text(
              l10n.firmwareWifiBleSendCredentials,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
