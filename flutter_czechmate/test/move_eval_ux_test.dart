import 'package:czechmate/core/analysis/move_evaluation.dart';
import 'package:czechmate/features/analysis/move_eval_notifier.dart';
import 'package:czechmate/features/analysis/move_eval_slot.dart';
import 'package:czechmate/features/analysis/move_quality.dart';
import 'package:czechmate/features/endgame/endgame_trainer_screen.dart';
import 'package:czechmate/features/endgame/endgame_trainer_session.dart';
import 'package:czechmate/features/game/controls/same_time_rematch.dart';
import 'package:czechmate/features/opening/opening_catalog_repository.dart';
import 'package:czechmate/features/opening/opening_line_match.dart';
import 'package:czechmate/features/opening/opening_virtual_line.dart';
import 'package:czechmate/features/share/share_opening.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:czechmate/app_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final l10n = lookupAppLocalizations(const Locale('cs'));

  group('MoveQuality', () {
    test('cuts centipawn loss at 20, 50 and 100', () {
      expect(MoveQualityScale.fromCentipawnLoss(0, engineMove: true), MoveQuality.best);
      expect(MoveQualityScale.fromCentipawnLoss(0), MoveQuality.good);
      expect(MoveQualityScale.fromCentipawnLoss(20), MoveQuality.good);
      expect(MoveQualityScale.fromCentipawnLoss(21), MoveQuality.inaccuracy);
      expect(MoveQualityScale.fromCentipawnLoss(50), MoveQuality.inaccuracy);
      expect(MoveQualityScale.fromCentipawnLoss(51), MoveQuality.mistake);
      expect(MoveQualityScale.fromCentipawnLoss(100), MoveQuality.mistake);
      expect(MoveQualityScale.fromCentipawnLoss(101), MoveQuality.blunder);
    });

    test('labels and glyphs stay on the published scale', () {
      expect(MoveQualityScale.glyph(MoveQuality.best), '★');
      expect(MoveQualityScale.glyph(MoveQuality.good), '✓');
      expect(MoveQualityScale.glyph(MoveQuality.inaccuracy), '?!');
      expect(MoveQualityScale.glyph(MoveQuality.mistake), '?');
      expect(MoveQualityScale.glyph(MoveQuality.blunder), '??');
      expect(MoveQualityScale.label(l10n, MoveQuality.best), 'Výborný');
      expect(MoveQualityScale.label(l10n, MoveQuality.blunder), 'Hrubka');
      expect(MoveQualityScale.fromGrade(MoveGrade.error), isNull);
    });

    test('accuracy counts the four buckets', () {
      final summary = MoveAccuracySummary.fromEntries(const [
        MoveEvalHistoryEntry(moveIndex1Based: 1, grade: MoveGrade.best),
        MoveEvalHistoryEntry(moveIndex1Based: 2, grade: MoveGrade.inaccuracy),
        MoveEvalHistoryEntry(moveIndex1Based: 3, grade: MoveGrade.mistake),
        MoveEvalHistoryEntry(moveIndex1Based: 4, grade: MoveGrade.blunder),
        MoveEvalHistoryEntry(moveIndex1Based: 5, grade: MoveGrade.error),
      ]);
      expect(summary.best, 1);
      expect(summary.inaccuracy, 1);
      expect(summary.mistake, 1);
      expect(summary.blunder, 1);
      expect(summary.total, 4);
      expect(summary.percent, 48);
    });
  });

  group('MoveEvalState', () {
    test('a running probe keeps the previous reading', () {
      const held = MoveEvalState(
        lastEvalWhitePawns: 0.8,
        lastQuality: MoveQuality.best,
        lastGrade: MoveGrade.best,
        lastMessage: 'held',
      );
      final busy = held.copyWith(lastBusy: true);
      expect(busy.lastEvalWhitePawns, 0.8);
      expect(busy.lastQuality, MoveQuality.best);
      expect(moveEvalSlotLabel(busy, l10n), '+0.8 · ★ Výborný');
      expect(moveEvalSlotLabel(const MoveEvalState(lastBusy: true), l10n), '...');
      expect(moveEvalSlotLabel(const MoveEvalState(), l10n), '—');
    });
  });

  group('rematch time', () {
    test('saved controls map onto firmware types', () {
      expect(firmwareTimeFromSaved(null).type, 6);
      expect(firmwareTimeFromSaved('p:noTimeLimit').type, 0);
      final custom = firmwareTimeFromSaved('c:10:5');
      expect(custom.type, 14);
      expect(custom.minutes, 10);
      expect(custom.increment, 5);
    });

    testWidgets('Odveta button is a fixed target', (tester) async {
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('cs'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SameTimeRematchButton(onPressed: () => taps++),
        ),
      ));
      expect(find.text('Odveta'), findsOneWidget);
      final size = tester.getSize(find.byKey(const Key('game-rematch')));
      expect(size.height, 40);
      await tester.tap(find.byKey(const Key('game-rematch')));
      expect(taps, 1);
    });
  });

  test('catalog opening matches the detected name', () {
    final italian = _line(id: 'italian', eco: 'C50', en: 'Italian Game', cs: 'Italská hra');
    final other = _line(id: 'other', eco: 'C50', en: 'Other', cs: 'Jiná');
    const detected = DetectedOpening(eco: 'C50', en: 'Italian Game', cs: 'Italská hra');
    expect(catalogLineMatchingOpening(detected, [other, italian])?.id, 'italian');
  });

  test('virtual opening plays the reply and rejects a wrong move', () {
    final line = _line(
      id: 'demo',
      eco: 'C20',
      en: "King's Pawn Game",
      cs: 'Otevřená hra',
      uci: const ['e2e4', 'e7e5', 'g1f3'],
      player: const [0, 2],
    );
    final virtual = OpeningVirtualLine(line);
    final start = virtual.chess.fen;
    virtual.play('d2', 'd4');
    expect(virtual.feedback, 'wrong');
    expect(virtual.chess.fen, start);
    virtual.play('e2', 'e4');
    expect(virtual.ply, 2);
    expect(virtual.feedback, 'none');
    expect(virtual.chess.fen, isNot(start));
    virtual.play('g1', 'f3');
    expect(virtual.complete, isTrue);
  });

  testWidgets('Další koncovka opens the next lesson', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: const MaterialApp(
        locale: Locale('cs'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: EndgameTrainerScreen(
          positionId: 'mate_queen',
          initialPhase: EndgamePhase.finished,
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('endgame-next')), findsOneWidget);
    expect(find.text('Další koncovka →'), findsOneWidget);
    await tester.tap(find.byKey(const Key('endgame-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Věž a král'), findsWidgets);
  });
}

OpeningLine _line({
  required String id,
  required String eco,
  required String en,
  required String cs,
  List<String> uci = const ['e2e4'],
  List<int> player = const [0],
}) {
  return OpeningLine(
    id: id,
    eco: eco,
    nameCs: cs,
    nameEn: en,
    side: 'white',
    difficulty: 1,
    startFen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
    lineUci: uci,
    playerPlyIndices: player,
  );
}
