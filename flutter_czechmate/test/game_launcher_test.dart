import 'package:czechmate/core/theme/app_theme.dart';
import 'package:czechmate/features/game/widgets/focus_game_dock.dart';
import 'package:czechmate/features/game/widgets/game_launcher.dart';
import 'package:czechmate/features/game/widgets/time_control_picker.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(Widget child) {
  return MaterialApp(
    theme: AppTheme.dark(),
    locale: const Locale('cs'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('time control grid selects 15+10', (tester) async {
    var value = TimeControlChoice.blitz5Plus0;
    await tester.pumpWidget(
      host(
        ListView(
          children: [
            StatefulBuilder(
              builder: (context, setState) {
                return TimeControlPicker(
                  value: value,
                  onChanged: (next) => setState(() => value = next),
                );
              },
            ),
          ],
        ),
      ),
    );

    await tester.scrollUntilVisible(
      find.text('15+10'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('15+10'));
    await tester.pump();

    expect(value, TimeControlChoice.rapid15Plus10);
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '15+10'),
    );
    expect(chip.selected, isTrue);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '5+0'))
          .selected,
      isFalse,
    );
  });

  testWidgets('stockfish elo slider updates the readout', (tester) async {
    await tester.pumpWidget(host(const GameLauncher()));

    await tester.tap(find.text('Proti Stockfishi'));
    await tester.pump();

    expect(find.byKey(const Key('stockfish-elo-slider')), findsOneWidget);
    expect(find.text('1400'), findsOneWidget);
    expect(find.text('Pokročilý'), findsOneWidget);
    expect(find.text('Stolní hodiny'), findsNothing);

    final slider = tester.widget<Slider>(
      find.byKey(const Key('stockfish-elo-slider')),
    );
    slider.onChanged!(2200);
    await tester.pump();

    expect(find.text('2200'), findsOneWidget);
    expect(find.text('Mistr'), findsOneWidget);
    expect(find.text('1400'), findsNothing);
  });

  testWidgets('continue card shows only while a game is unfinished', (
    tester,
  ) async {
    const preview = ActiveGamePreview(
      fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
      whiteToMove: true,
      ply: 16,
      whiteClock: '5:00',
      blackClock: '4:12',
    );

    await tester.pumpWidget(
      host(
        const GameLauncher(
          hasActiveGame: true,
          activePreview: preview,
        ),
      ),
    );

    expect(find.byKey(const Key('continue-game-card')), findsOneWidget);
    expect(find.text('Pokračovat v partii'), findsOneWidget);
    expect(find.text('Bílý na tahu · 9. tah'), findsOneWidget);
    expect(find.textContaining('5:00'), findsOneWidget);
    expect(find.textContaining('4:12'), findsOneWidget);

    await tester.pumpWidget(host(const GameLauncher()));
    await tester.pump();

    expect(find.text('Pokračovat v partii'), findsNothing);
    expect(find.byKey(const Key('continue-game-card')), findsNothing);
  });

  testWidgets('focus dock menu offers resign, draw, pause and new game', (
    tester,
  ) async {
    var resigned = false;
    await tester.pumpWidget(
      host(
        FocusGameDock(
          onHint: () {},
          onUndo: () {},
          onClockOrRotate: () {},
          onResign: () => resigned = true,
          onOfferDraw: () {},
          onPause: () {},
          onNewGame: () {},
          onCoach: () {},
        ),
      ),
    );

    expect(find.text('Nápověda'), findsOneWidget);
    expect(find.text('Zpět'), findsOneWidget);
    expect(find.text('Hodiny'), findsOneWidget);

    await tester.tap(find.byKey(const Key('focus-dock-menu')));
    await tester.pumpAndSettle();

    expect(find.text('Vzdát'), findsOneWidget);
    expect(find.text('Remíza'), findsOneWidget);
    expect(find.text('Pauza'), findsOneWidget);
    expect(find.text('Nová hra'), findsOneWidget);
    expect(find.text('AI Coach'), findsOneWidget);

    await tester.tap(find.text('Vzdát'));
    await tester.pumpAndSettle();
    expect(resigned, isTrue);
  });
}
