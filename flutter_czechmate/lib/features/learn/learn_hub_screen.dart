import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/localization/context_l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/quiet_list.dart';
import '../analysis/analysis_screen.dart';
import '../coach/coach_screen.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';
import '../endgame/endgame_catalog.dart';
import '../endgame/endgame_catalog_screen.dart';
import '../endgame/endgame_progress_repository.dart';
import '../opening/opening_catalog_screen.dart';
import '../opening/opening_led_guide.dart';
import '../opening/opening_progress_repository.dart';
import '../profile/user_profile_screen.dart';
import '../puzzle/puzzle_screen.dart';
import '../setup/board_setup_wizard_screen.dart';

/// Train tab: openings, endgames, puzzles with setup, history and analysis.
class TrainScreen extends ConsumerStatefulWidget {
  /// Creates a `TrainScreen`.
  ///
  /// Can be a compile-time constant when every argument is constant. Takes [key].
  const TrainScreen({super.key});

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<TrainScreen> createState() => _TrainScreenState();
}

class _TrainScreenState extends ConsumerState<TrainScreen> {
  Future<void> _push(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Localizations.localeOf(context).languageCode.startsWith('cs');
    final session = ref.watch(boardSessionNotifierProvider);
    final boardCommands = (session.transport == BoardTransport.wifi &&
            session.wifiBaseUrl != null) ||
        session.transport == BoardTransport.ble;
    final openingProgress = ref.watch(openingProgressRepositoryProvider).loadAll();
    ref.watch(endgameProgressTickProvider);
    final endgameDone =
        ref.watch(endgameProgressRepositoryProvider).completedIds().length;
    final puzzles = ref.watch(prefsRepositoryProvider).puzzleStatsLastDays(7);
    final moves = session.snapshot?.history.moves.length ?? 0;

    final openingScore = _openingScore(openingProgress);
    final endgameScore = endgameDone / EndgameCatalog.positions.length;
    final puzzleTarget = puzzles.solved7d + puzzles.failed7d;
    final puzzleScore = puzzleTarget == 0
        ? 0.0
        : (puzzles.solved7d / puzzleTarget).clamp(0.0, 1.0);
    final historyScore = (moves / 20).clamp(0.0, 1.0);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: desktopFormDetailBody(
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              _TrainSection(
                title: cs ? 'Zahájení' : 'Openings',
                progress: openingScore,
                detail: cs
                    ? '${(openingScore * 100).round()} % mastery'
                    : '${(openingScore * 100).round()}% mastery',
                children: [
                  QuietRow(
                    icon: Icons.menu_book_outlined,
                    title: l10n.trainOpenings,
                    onTap: () => _push(const OpeningCatalogScreen()),
                  ),
                ],
              ),
              _TrainSection(
                title: cs ? 'Koncovky' : 'Endgames',
                progress: endgameScore,
                detail: '$endgameDone/${EndgameCatalog.positions.length}',
                children: [
                  QuietRow(
                    icon: Icons.flag_outlined,
                    title: cs ? 'Katalog koncovek' : 'Endgame catalog',
                    onTap: () => _push(const EndgameCatalogScreen()),
                  ),
                ],
              ),
              _TrainSection(
                title: cs
                    ? 'Úlohy a průvodce rozestavením'
                    : 'Puzzles and setup guide',
                progress: puzzleScore,
                detail: cs
                    ? '${puzzles.solved7d} za 7 dní'
                    : '${puzzles.solved7d} in 7 days',
                children: [
                  QuietRow(
                    icon: Icons.extension_rounded,
                    title: l10n.trainDaily,
                    onTap: () => _push(const PuzzleScreen()),
                  ),
                  QuietRow(
                    icon: Icons.collections_bookmark_outlined,
                    title: l10n.trainLibrary,
                    onTap: () => _push(const PuzzleScreen(initialTab: 1)),
                  ),
                  QuietRow(
                    icon: Icons.timer_outlined,
                    title: l10n.trainTimed,
                    onTap: () => _push(const PuzzleScreen(initialTab: 2)),
                  ),
                  QuietRow(
                    icon: Icons.auto_fix_high_outlined,
                    title: l10n.trainSetup,
                    onTap: boardCommands
                        ? () => _push(
                              const BoardSetupWizardScreen(
                                kind: BoardSetupWizardKind.standardStart,
                              ),
                            )
                        : null,
                  ),
                ],
              ),
              _TrainSection(
                title: cs ? 'Historie a analýza' : 'History and analysis',
                progress: historyScore,
                detail: cs ? '$moves tahů na desce' : '$moves board moves',
                children: [
                  QuietRow(
                    icon: Icons.insights_outlined,
                    title: l10n.navAnalysis,
                    onTap: () => _push(const AnalysisScreen()),
                  ),
                  QuietRow(
                    icon: Icons.history,
                    title: l10n.trainProgress,
                    onTap: () => _push(const UserProfileScreen()),
                  ),
                  QuietRow(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: l10n.trainCoach,
                    onTap: () => _push(const CoachScreen()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _openingScore(Map<String, OpeningLineProgress> progress) {
    const ids = OpeningLedGuide.ids;
    if (ids.isEmpty) return 0;
    var sum = 0;
    for (final id in ids) {
      final row = progress[id];
      if (row == null) continue;
      sum += row.masteryPercent > 0 ? row.masteryPercent : row.stars * 25;
    }
    return (sum / ids.length) / 100;
  }
}

class _TrainSection extends StatelessWidget {
  const _TrainSection({
    required this.title,
    required this.progress,
    required this.detail,
    required this.children,
  });

  final String title;
  final double progress;
  final String detail;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = progress.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                    Text(detail, style: theme.textTheme.labelLarge),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  child: LinearProgressIndicator(value: value, minHeight: 6),
                ),
              ],
            ),
          ),
          QuietGroup(children: children),
        ],
      ),
    );
  }
}
