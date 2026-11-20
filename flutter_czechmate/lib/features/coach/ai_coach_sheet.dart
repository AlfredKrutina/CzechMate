import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/context_l10n.dart';
import '../../core/theme/glass_surface.dart';
import 'ai_coach_context.dart';
import 'ai_coach_prompt.dart';
import 'coach_chat_notifier.dart';
import 'coach_chat_panel.dart';

/// Glass chat sheet for a game, analysis, or a trainer.
Future<void> showAiCoachChatSheet(
  BuildContext context,
  WidgetRef ref, {
  AiCoachLiveContext? liveContext,
  AiCoachMode? mode,
  AiCoachEngineHint? engine,
}) {
  if (mode != null) {
    ref.read(aiCoachModeOverrideProvider.notifier).state = mode;
  }
  if (engine != null) {
    ref.read(aiCoachEngineHintProvider.notifier).state = engine;
  }
  final notifier = ref.read(coachChatProvider.notifier);
  notifier.adoptLiveContext(liveContext);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (sheetContext) {
      final height = MediaQuery.sizeOf(sheetContext).height * 0.92;
      return Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(sheetContext).top),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: height,
            child: const AiCoachChatSheet(),
          ),
        ),
      );
    },
  ).whenComplete(notifier.unlockLiveContext);
}

class AiCoachChatSheet extends ConsumerWidget {
  const AiCoachChatSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final language = Localizations.localeOf(context).languageCode;
    final busy = ref.watch(coachChatProvider.select((s) => s.busy));
    return Material(
      type: MaterialType.transparency,
      child: GlassSurface(
        key: const Key('ai-coach-sheet'),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.coachScreenTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            AiCoachQuickChipBar(
              languageCode: language,
              enabled: !busy,
              onSelected: (chip) {
                ref.read(coachChatProvider.notifier).submit(chip.label(language));
              },
            ),
            const SizedBox(height: 8),
            const Expanded(
              child: CoachChatPanel(
                embedded: true,
                showDisconnectedBanner: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AiCoachQuickChipBar extends StatelessWidget {
  const AiCoachQuickChipBar({
    super.key,
    required this.languageCode,
    required this.onSelected,
    this.enabled = true,
  });

  final String languageCode;
  final ValueChanged<AiCoachQuickChip> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < aiCoachQuickChips.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ActionChip(
              key: Key('ai-coach-chip-${aiCoachQuickChips[i].id}'),
              label: Text(aiCoachQuickChips[i].label(languageCode)),
              onPressed: enabled ? () => onSelected(aiCoachQuickChips[i]) : null,
            ),
          ],
        ],
      ),
    );
  }
}
