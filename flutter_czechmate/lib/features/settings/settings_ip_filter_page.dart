import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../connection/board_session_notifier.dart';

/// Advanced: third-octet filter stored in prefs and pushed to the board over BLE.
class SettingsIpFilterPage extends ConsumerStatefulWidget {
  /// Creates a `SettingsIpFilterPage`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const SettingsIpFilterPage({super.key});

  /// Creates the mutable state paired with this widget.
  ///
  /// Returns `ConsumerState<SettingsIpFilterPage>`.
  @override
  ConsumerState<SettingsIpFilterPage> createState() =>
      _SettingsIpFilterPageState();
}

class _SettingsIpFilterPageState extends ConsumerState<SettingsIpFilterPage> {
  late final TextEditingController _csv;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _csv = TextEditingController(
      text: ref.read(prefsRepositoryProvider).wifiBlockedThirdOctetsEditingText(),
    );
  }

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(prefsRepositoryProvider)
          .setWifiBlockedThirdOctetsFromUi(_csv.text);
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .syncWifiStaIpBlockToBoardIfBle();
      if (!mounted) return;
      showAppSnackBar(context, context.l10n.settingsBoardIpFilterSaved);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsBoardIpFilter)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          Text(
            l10n.settingsBoardIpFilterHint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _csv,
            keyboardType: TextInputType.text,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: InputDecoration(
              labelText: l10n.settingsBoardIpFilter,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(l10n.settingsIpFilterSave),
          ),
        ],
      ),
    );
  }
}
