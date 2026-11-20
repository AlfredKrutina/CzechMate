import 'package:czechmate/app_providers.dart';
import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/services/prefs_repository.dart';
import 'package:czechmate/core/theme/app_theme.dart';
import 'package:czechmate/features/coach/ai_coach_endpoint.dart';
import 'package:czechmate/features/coach/ai_coach_prompt.dart';
import 'package:czechmate/features/coach/ai_coach_sheet.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1';

  test('system prompt includes FEN, PGN, eval, best line and mode', () {
    final prompt = buildAiCoachSystemPrompt(
      level: 2,
      context: const AiCoachLiveContext(
        fen: fen,
        pgn: '1. e4',
        lastMove: 'e4',
        evaluation: '+0.32',
        bestLine: 'e7e5 g1f3',
        mode: AiCoachMode.opening,
      ),
    );

    expect(prompt, contains('FEN: $fen'));
    expect(prompt, contains('PGN: 1. e4'));
    expect(prompt, contains('Last move: e4'));
    expect(prompt, contains('Stockfish evaluation: +0.32'));
    expect(prompt, contains('Best line: e7e5 g1f3'));
    expect(prompt, contains('Mode: Zahájení'));
  });

  test('live context assembles history, eval and the four modes', () {
    final ctx = assembleAiCoachLiveContext(
      fen: '8/8/8/8/8/8/4K3/4k3 w - - 0 1',
      moves: const [
        GameHistoryMove(san: 'e4'),
        GameHistoryMove(from: 'e7', to: 'e5'),
      ],
      evalWhitePawns: 0.5,
      bestLine: 'Ke2 Ke7',
      sessionKind: 'stockfish',
    );
    final prompt = buildAiCoachSystemPrompt(level: 3, context: ctx);

    expect(ctx.pgn, '1. e4 e7e5');
    expect(ctx.lastMove, 'e7e5');
    expect(ctx.evaluation, '+0.50');
    expect(prompt, contains('Mode: Stockfish'));
    expect(prompt, contains('PGN: 1. e4 e7e5'));
    expect(prompt, contains('Stockfish evaluation: +0.50'));
    expect(prompt, contains('Best line: Ke2 Ke7'));
    expect(aiCoachModeLabel(AiCoachMode.oneVsOne), '1v1');
    expect(aiCoachModeLabel(AiCoachMode.endgame), 'Koncovka');
    expect(
      resolveAiCoachMode(endgameActive: true),
      AiCoachMode.endgame,
    );
    expect(resolveAiCoachMode(openingActive: true), AiCoachMode.opening);
  });

  test('providers come from configuration and never embed an API key', () async {
    expect(AiCoachEndpoint.environmentEndpoints(), isEmpty);
    expect(
      AiCoachEndpoint.classify(Uri.parse('https://api.openai.com/v1')),
      AiCoachBackendKind.openAi,
    );
    expect(
      AiCoachEndpoint.classify(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta'),
      ),
      AiCoachBackendKind.gemini,
    );
    expect(
      AiCoachEndpoint.classify(Uri.parse('https://api.anthropic.com')),
      AiCoachBackendKind.anthropic,
    );
    expect(
      AiCoachEndpoint.classify(Uri.parse('http://127.0.0.1:11434/v1')),
      AiCoachBackendKind.openAiCompatible,
    );

    SharedPreferences.setMockInitialValues({});
    final prefs = PrefsRepository(await SharedPreferences.getInstance());
    final endpoints = AiCoachEndpoint.configured(prefs);
    expect(endpoints.map((e) => e.kind), [AiCoachBackendKind.openAiCompatible]);
    expect(endpoints.single.apiKey, isEmpty);
    expect(endpoints.single.baseUrl, contains('11434'));
  });

  testWidgets('coach bottom sheet renders four quick chips', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('cs'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: _OpenCoach()),
        ),
      ),
    );

    await tester.tap(find.text('open-coach'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ai-coach-sheet')), findsOneWidget);
    expect(find.text('Vysvětli můj poslední tah'), findsOneWidget);
    expect(find.text('Jaký mám teď strategický plán?'), findsOneWidget);
    expect(
      find.text('Dej mi jen slovní nápovědu bez prozrazení tahu'),
      findsOneWidget,
    );
    expect(
      find.text('Kde jsem v téhle partii udělal největší chybu?'),
      findsOneWidget,
    );
    expect(find.byType(ActionChip), findsNWidgets(4));
  });
}

class _OpenCoach extends ConsumerWidget {
  const _OpenCoach();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TextButton(
      onPressed: () => showAiCoachChatSheet(context, ref),
      child: const Text('open-coach'),
    );
  }
}
