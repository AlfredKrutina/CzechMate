import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';

/// Watch mirror toggles. Command delivery stays in `watch_command_binding.dart`.
class SettingsWatchPage extends ConsumerStatefulWidget {
  const SettingsWatchPage({super.key});

  @override
  ConsumerState<SettingsWatchPage> createState() => _SettingsWatchPageState();
}

class _SettingsWatchPageState extends ConsumerState<SettingsWatchPage> {
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final prefs = ref.watch(prefsRepositoryProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsBoardWatch)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Material(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                  SwitchListTile(
                    secondary: const Icon(Icons.watch_outlined),
                    title: Text(l10n.settingsWearMirrorTitle),
                    subtitle: Text(l10n.settingsWearMirrorSubtitle),
                    value: prefs.wearDataLayerMirrorEnabled,
                    onChanged: (v) async {
                      if (v) await Permission.notification.request();
                      await prefs.setWearDataLayerMirrorEnabled(v);
                      if (mounted) setState(() {});
                    },
                  ),
                if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
                  SwitchListTile(
                    secondary: const Icon(Icons.watch_outlined),
                    title: Text(l10n.settingsWatchMirrorTitle),
                    subtitle: Text(l10n.settingsWatchMirrorSubtitle),
                    value: prefs.watchCompanionMirrorEnabled,
                    onChanged: (v) async {
                      await prefs.setWatchCompanionMirrorEnabled(v);
                      if (mounted) setState(() {});
                    },
                  ),
                if (kIsWeb ||
                    (defaultTargetPlatform != TargetPlatform.android &&
                        defaultTargetPlatform != TargetPlatform.iOS))
                  ListTile(
                    leading: const Icon(Icons.watch_outlined),
                    title: Text(l10n.settingsBoardWatch),
                    subtitle: Text(l10n.settingsWatchMirrorSubtitle),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
