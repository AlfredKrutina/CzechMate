import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/layout/form_factor.dart';
import 'endgame_catalog.dart';
import 'endgame_progress_repository.dart';
import 'endgame_trainer_screen.dart';

class EndgameCatalogScreen extends ConsumerWidget {
  const EndgameCatalogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Localizations.localeOf(context).languageCode.startsWith('cs');
    ref.watch(endgameProgressTickProvider);
    final done = ref.watch(endgameProgressRepositoryProvider).completedIds();
    final theme = Theme.of(context);

    String themeTitle(EndgameTheme value) {
      return switch (value) {
        EndgameTheme.basicMate => cs ? 'Základní maty' : 'Basic mates',
        EndgameTheme.pawn => cs ? 'Pěšcové' : 'Pawns',
        EndgameTheme.rook => cs ? 'Věžové' : 'Rooks',
        EndgameTheme.minor => cs ? 'Lehké figury' : 'Minor pieces',
      };
    }

    return Scaffold(
      appBar: AppBar(title: Text(cs ? 'Koncovky' : 'Endgames')),
      body: desktopFormDetailBody(
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              cs
                  ? '${done.length}/${EndgameCatalog.positions.length} hotovo'
                  : '${done.length}/${EndgameCatalog.positions.length} done',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: done.length / EndgameCatalog.positions.length,
            ),
            for (final group in EndgameTheme.values) ...[
              const SizedBox(height: 20),
              Text(themeTitle(group), style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final position in EndgameCatalog.byTheme(group))
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(position.name(cs ? 'cs' : 'en')),
                    subtitle: Text(
                      '★${position.difficulty} · '
                      '${position.goal == EndgameGoal.win ? (cs ? 'výhra' : 'win') : (cs ? 'remíza' : 'draw')} · '
                      'SF ${position.stockfishElo}',
                    ),
                    trailing: Icon(
                      done.contains(position.id)
                          ? Icons.check_circle
                          : Icons.chevron_right,
                    ),
                    onTap: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              EndgameTrainerScreen(positionId: position.id),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
