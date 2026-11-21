import 'package:flutter/material.dart';

import '../../core/localization/context_l10n.dart';
import 'coach_chat_panel.dart';
import 'coach_level_selector.dart';

/// Full-screen AI coach chat. Provider and explanation level live in the header sheet.
class CoachScreen extends StatelessWidget {
  /// Creates a `CoachScreen`.
  const CoachScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.coachScreenTitle),
        actions: [
          IconButton(
            tooltip: l10n.settingsCoachAiTitle,
            onPressed: () => showCoachChatSettingsSheet(context),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: const CoachChatPanel(embedded: false),
    );
  }
}
