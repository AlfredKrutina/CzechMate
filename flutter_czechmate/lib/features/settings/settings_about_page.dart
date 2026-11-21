import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/localization/context_l10n.dart';
import 'app_update_banner.dart';

/// Settings about page is a page in the settings or connection flow.
///
/// Extends `ConsumerStatefulWidget`. Public operations include `SettingsAboutPage`,
/// `createState`. The paired state is created by `createState` and disposed with
/// the element.
class SettingsAboutPage extends ConsumerStatefulWidget {
  /// Creates a `SettingsAboutPage`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const SettingsAboutPage({super.key});

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<SettingsAboutPage> createState() => _SettingsAboutPageState();
}

class _SettingsAboutPageState extends ConsumerState<SettingsAboutPage> {
  int _devVersionTapCount = 0;
  DateTime? _devVersionLastTap;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.invalidate(appUpdateSuggestionProvider);
    });
  }

  void _onVersionCardTap() {
    final now = DateTime.now();
    if (_devVersionLastTap == null ||
        now.difference(_devVersionLastTap!) >
            const Duration(milliseconds: 600)) {
      _devVersionTapCount = 1;
    } else {
      _devVersionTapCount++;
    }
    _devVersionLastTap = now;
    if (_devVersionTapCount >= 7) {
      _devVersionTapCount = 0;
      unawaited(
          ref.read(prefsRepositoryProvider).setDeveloperModeUnlocked(true));
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.l10n.settingsDeveloperModeUnlockedSnack,
        duration: const Duration(seconds: 2),
      );
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsRepositoryProvider);
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTileAboutTitle)),
      body: desktopSettingsDetailBody(
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Text(
              l10n.settingsTileAboutSubtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 16),
            FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (context, snap) {
                final v = snap.data;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _onVersionCardTap,
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      title: Text(l10n.gameAppBarTitle),
                      subtitle: Text(
                        v == null
                            ? l10n.settingsAboutVersionLoading
                            : l10n.settingsAboutVersionLine(
                                v.version, v.buildNumber),
                      ),
                      leading: const Icon(Icons.info_outline),
                    ),
                  ),
                );
              },
            ),
            const AppUpdateAboutHint(),
            if (prefs.developerModeUnlocked) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.developer_mode_outlined),
                title: Text(l10n.settingsAboutDeveloperModeTitle),
                subtitle: Text(l10n.settingsAboutDeveloperModeSubtitleOn),
                value: true,
                onChanged: (on) async {
                  if (!on) {
                    await prefs.setDeveloperModeUnlocked(false);
                    if (!context.mounted) return;
                    showAppSnackBar(
                      context,
                      context.l10n.settingsDeveloperModeDisabledSnack,
                    );
                    setState(() {});
                  }
                },
              ),
            ],
            const SizedBox(height: 12),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(l10n.settingsPrivacyTitle),
                subtitle: Text(l10n.settingsPrivacyBody),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
