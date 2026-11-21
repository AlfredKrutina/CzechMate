import 'package:flutter/material.dart';

import '../../core/localization/context_l10n.dart';
import 'widgets/board_lamp_studio.dart';

/// Settings board light page is a page in the settings or connection flow.
///
/// Extends `StatelessWidget`. Public operations include `SettingsBoardLightPage`,
/// `build`. Flutter rebuilds it when the configuration or a watched provider
/// changes.
class SettingsBoardLightPage extends StatelessWidget {
  /// Creates a `SettingsBoardLightPage`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const SettingsBoardLightPage({super.key});

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTileBoardLightTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: const [
          BoardLampStudioPanel(),
        ],
      ),
    );
  }
}
