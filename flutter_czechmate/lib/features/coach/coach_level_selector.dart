import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/models/coach_ai_provider.dart';
import '../../l10n/app_localizations.dart';

/// Coaches level tooltip.
///
/// Takes [l], [level]. Returns `String`.
String coachLevelTooltip(AppLocalizations l, int level) {
  return switch (level) {
    1 => l.progressLevelBeginner,
    2 => l.progressLevelIntermediate,
    3 => l.progressLevelAdvanced,
    4 => l.progressLevelExpert,
    _ => l.progressLevelNumber(level),
  };
}

bool _coachLevelSegmentedLabelsFit(
  BuildContext context,
  double rowWidth,
  List<String> labels,
) {
  if (rowWidth <= 0) return false;
  final style = Theme.of(context).textTheme.labelLarge ??
      const TextStyle(fontSize: 14, fontWeight: FontWeight.w500);
  final scaler = MediaQuery.textScalerOf(context);
  var maxLabel = 0.0;
  for (final label in labels) {
    final tp = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: double.infinity);
    maxLabel = math.max(maxLabel, tp.width);
  }
  const insetPaddingDividerBudget = 28.0;
  return (rowWidth / 4) >= maxLabel + insetPaddingDividerBudget;
}

/// Compact sheet: active provider (front of the priority chain) and explanation level.
Future<void> showCoachChatSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => const _CoachChatSettingsSheet(),
  );
}

class _CoachChatSettingsSheet extends ConsumerWidget {
  const _CoachChatSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsRepositoryProvider);
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final active =
        prefs.coachAiPriority.isEmpty ? null : prefs.coachAiPriority.first;
    final providerTitle = Localizations.localeOf(context).languageCode == 'cs'
        ? 'Poskytovatel'
        : 'Provider';

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          Text(
            l10n.settingsCoachExplanationLevel,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          const CoachExplanationLevelBar(),
          const SizedBox(height: 16),
          Text(
            providerTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final id in CoachAiProviderId.values)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                active == id ? Icons.check_circle : Icons.circle_outlined,
                color: active == id ? cs.primary : cs.onSurfaceVariant,
              ),
              title: Text(id.shortLabel),
              onTap: () {
                _setActiveProvider(ref, id);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _setActiveProvider(WidgetRef ref, CoachAiProviderId id) async {
    final prefs = ref.read(prefsRepositoryProvider);
    final rest = [
      for (final existing in prefs.coachAiPriority)
        if (existing != id) existing,
    ];
    await prefs.setCoachAiPriority([id, ...rest]);
    await prefs.syncCoachLlmBackendFromPriority();
    ref.invalidate(prefsRepositoryProvider);
  }
}

/// Segmented coach explanation level (1–4). Shared by Progress learn steps.
class CoachExplanationLevelBar extends ConsumerWidget {
  /// Creates a `CoachExplanationLevelBar`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const CoachExplanationLevelBar({super.key});

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context], [ref]. Returns `Widget`. Watched providers rebuild this
  /// object when they change. Returns immediately when `s.isEmpty`.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsRepositoryProvider);
    final cs = Theme.of(context).colorScheme;
    final level = prefs.coachUserLevel.clamp(1, 4);
    final l10n = context.l10n;
    final segLabels = [
      l10n.progressSegBeginner,
      l10n.progressSegIntermediate,
      l10n.progressSegAdvanced,
      l10n.progressSegExpert,
    ];

    Future<void> apply(int v) async {
      await ref.read(prefsRepositoryProvider).setCoachUserLevel(v);
      ref.invalidate(prefsRepositoryProvider);
    }

    return LayoutBuilder(
      builder: (context, bc) {
        final compact =
            !_coachLevelSegmentedLabelsFit(context, bc.maxWidth, segLabels);
        if (!compact) {
          return SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 1, label: Text(l10n.progressSegBeginner)),
              ButtonSegment(
                value: 2,
                label: Text(l10n.progressSegIntermediate),
              ),
              ButtonSegment(value: 3, label: Text(l10n.progressSegAdvanced)),
              ButtonSegment(value: 4, label: Text(l10n.progressSegExpert)),
            ],
            selected: {level},
            onSelectionChanged: (Set<int> s) async {
              if (s.isEmpty) return;
              await apply(s.first);
            },
          );
        }

        return Row(
          children: [
            for (var i = 1; i <= 4; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Tooltip(
                    message: coachLevelTooltip(l10n, i),
                    child: Semantics(
                      button: true,
                      label: coachLevelTooltip(l10n, i),
                      selected: level == i,
                      child: Material(
                        color: level == i
                            ? cs.primary
                            : cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => apply(i),
                          child: SizedBox(
                            height: 44,
                            child: Center(
                              child: level == i
                                  ? Icon(
                                      Icons.check_rounded,
                                      color: cs.onPrimary,
                                      size: 22,
                                    )
                                  : Text(
                                      '$i',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color: cs.onSurfaceVariant,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
