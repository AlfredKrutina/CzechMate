import 'dart:math' as math;
import 'dart:typed_data';

import 'package:czechmate/core/theme/app_theme.dart';
import 'package:czechmate/features/share/game_gif_exporter.dart';
import 'package:czechmate/features/share/game_share_metrics.dart';
import 'package:czechmate/features/share/share_studio_sheet.dart';
import 'package:czechmate/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('accuracy and performance Elo', () {
    test('accuracy is 100 at zero ACPL and follows the Lichess curve', () {
      expect(accuracyPercentFromAcpl(0), 100);
      expect(accuracyPercentFromAcpl(-4), 100);
      expect(accuracyPercentFromAcpl(double.nan), 0);

      expect(
        accuracyPercentFromAcpl(50),
        closeTo(_referenceAccuracy(50), 1e-9),
      );
      expect(accuracyPercentFromAcpl(50), inInclusiveRange(75, 85));
      expect(
        accuracyPercentFromAcpl(180),
        closeTo(_referenceAccuracy(180), 1e-9),
      );
      expect(accuracyPercentFromAcpl(5000), 0);
    });

    test('performance Elo uses the accuracy anchors and move quality', () {
      expect(estimatedPerformanceElo(accuracyPercent: 100), 2800);
      expect(estimatedPerformanceElo(accuracyPercent: 95), 2400);
      expect(estimatedPerformanceElo(accuracyPercent: 85), 1900);
      expect(estimatedPerformanceElo(accuracyPercent: 70), 1400);
      expect(estimatedPerformanceElo(accuracyPercent: 50), 800);
      expect(estimatedPerformanceElo(accuracyPercent: 0), 400);
      expect(estimatedPerformanceElo(accuracyPercent: 60), 1100);
      expect(estimatedPerformanceElo(accuracyPercent: 77.5), 1650);
      expect(
        estimatedPerformanceElo(
          accuracyPercent: 60,
          brilliant: 2,
          blunder: 1,
        ),
        1090,
      );
      expect(
        estimatedPerformanceElo(accuracyPercent: 100, brilliant: 100),
        3200,
      );
      expect(estimatedPerformanceElo(accuracyPercent: 0, blunder: 20), 100);
    });

    test('fromMoves rolls ACPL, classes and the eval curve into one rating', () {
      final metrics = GameShareMetrics.fromMoves(_sampleMoves);
      expect(metrics.moves.map((move) => move.classification).toList(), [
        ShareMoveClass.best,
        ShareMoveClass.blunder,
        ShareMoveClass.brilliant,
      ]);
      expect(metrics.best, 1);
      expect(metrics.blunder, 1);
      expect(metrics.brilliant, 1);
      expect(metrics.inaccuracy, 0);
      expect(metrics.mistake, 0);
      expect(metrics.acplCentipawns, closeTo(395 / 3, 1e-9));
      expect(
        metrics.accuracyPercent,
        closeTo(accuracyPercentFromAcpl(395 / 3), 1e-9),
      );
      expect(
        metrics.performanceElo,
        estimatedPerformanceElo(
          accuracyPercent: metrics.accuracyPercent,
          brilliant: 1,
          best: 1,
          blunder: 1,
        ),
      );
      expect(metrics.evalCurve, const [
        EvalCurvePoint(ply: 0, whiteCp: 20),
        EvalCurvePoint(ply: 1, whiteCp: 15),
        EvalCurvePoint(ply: 2, whiteCp: 400),
        EvalCurvePoint(ply: 3, whiteCp: 395),
      ]);
    });
  });

  group('move classification', () {
    test('bands are brilliant, best, inaccuracy, mistake and blunder', () {
      expect(
        classifyShareMove(centipawnLoss: 5, sacrificesMaterial: true),
        ShareMoveClass.brilliant,
      );
      expect(
        classifyShareMove(centipawnLoss: 10, sacrificesMaterial: true).mark,
        '!!',
      );
      expect(classifyShareMove(centipawnLoss: 10), ShareMoveClass.best);
      expect(classifyShareMove(centipawnLoss: 20), ShareMoveClass.best);
      expect(classifyShareMove(centipawnLoss: 20.1).mark, '?!');
      expect(classifyShareMove(centipawnLoss: 50), ShareMoveClass.inaccuracy);
      expect(classifyShareMove(centipawnLoss: 50.1), ShareMoveClass.mistake);
      expect(classifyShareMove(centipawnLoss: 100).mark, '?');
      expect(classifyShareMove(centipawnLoss: 100.1).mark, '??');
      expect(classifyShareMove(centipawnLoss: null), ShareMoveClass.best);
      expect(classifyShareMove(centipawnLoss: -30), ShareMoveClass.best);
    });

    test('mate-scale evals are clipped before the loss is classified', () {
      final loss = centipawnLossOf(
        const ShareMoveSample(
          san: 'Qh5',
          whiteMoved: true,
          evalBeforeWhiteCp: 0,
          evalAfterWhiteCp: -5000,
        ),
      );
      expect(loss, 1000);
      expect(classifyShareMove(centipawnLoss: loss), ShareMoveClass.blunder);
    });
  });

  group('ShareStudioSheet', () {
    testWidgets('swipes and dots cross all four templates', (tester) async {
      await _pumpStudio(tester);
      expect(
        find.byKey(ShareStudioSheet.templateKey(ShareCardTemplate.glass)),
        findsOneWidget,
      );
      expect(find.text('SKLO'), findsOneWidget);
      expect(find.text('Výsledek a zahájení'), findsOneWidget);

      await tester.fling(
        find.byKey(ShareStudioSheet.pagesKey),
        const Offset(-700, 0),
        2000,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(ShareStudioSheet.templateKey(ShareCardTemplate.obsidian)),
        findsOneWidget,
      );

      for (final template in ShareCardTemplate.values) {
        await tester.tap(
          find.byKey(ShareStudioSheet.dotKey(template.index)),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(ShareStudioSheet.templateKey(template)),
          findsOneWidget,
        );
      }
    });

    testWidgets('toggles hide and restore every card block', (tester) async {
      await _pumpStudio(tester);
      expect(find.text('1-0'), findsOneWidget);
      expect(find.textContaining('18:42'), findsOneWidget);
      expect(find.text('CzechMate'), findsOneWidget);

      for (final toggle in ShareCardToggle.values) {
        expect(
          find.byKey(ShareStudioSheet.sectionKey(toggle)),
          findsOneWidget,
        );
        await tester.tap(find.byKey(ShareStudioSheet.toggleKey(toggle)));
        await tester.pumpAndSettle();
        expect(find.byKey(ShareStudioSheet.sectionKey(toggle)), findsNothing);
      }

      expect(find.text('CzechMate'), findsNothing);
      expect(find.text('1-0'), findsNothing);

      for (final toggle in ShareCardToggle.values) {
        await tester.tap(find.byKey(ShareStudioSheet.toggleKey(toggle)));
        await tester.pumpAndSettle();
        expect(
          find.byKey(ShareStudioSheet.sectionKey(toggle)),
          findsOneWidget,
        );
      }
    });

    testWidgets('english locale renames the templates and toggles', (
      tester,
    ) async {
      await _pumpStudio(tester, locale: const Locale('en'));
      expect(find.text('Share game'), findsOneWidget);
      expect(find.text('GLASS'), findsOneWidget);
      expect(find.text('Eval curve'), findsOneWidget);
    });
  });

  group('GameGifExporter', () {
    test('writes a square GIF89a and a 9:16 GIF with a closing frame', () {
      final square = GameGifExporter.build(
        const GameGifExportRequest(
          sanMoves: ['e4', 'e5'],
          aspect: ShareGifAspect.square,
          tempo: ShareGifTempo.x1,
          showEvalBar: true,
          showClosingCard: true,
          resultLabel: '1-0',
          whiteEvalCp: [12, 30, -10],
          squarePixels: 12,
        ),
      );
      final stories = GameGifExporter.build(
        const GameGifExportRequest(
          sanMoves: ['e4', 'e5'],
          aspect: ShareGifAspect.stories,
          tempo: ShareGifTempo.x2,
          showEvalBar: false,
          showClosingCard: false,
          squarePixels: 12,
        ),
      );

      expect(String.fromCharCodes(square.sublist(0, 6)), 'GIF89a');
      expect(square.last, 0x3B);
      final squareLayout = GameGifExporter.layoutFor(
        const GameGifExportRequest(
          sanMoves: ['e4', 'e5'],
          aspect: ShareGifAspect.square,
          tempo: ShareGifTempo.x1,
          showEvalBar: true,
          showClosingCard: true,
          resultLabel: '1-0',
          whiteEvalCp: [12, 30, -10],
          squarePixels: 12,
        ),
      );
      expect(squareLayout.width, squareLayout.height);
      expect(_gifSize(square), (width: squareLayout.width, height: squareLayout.height));
      final decoded = img.decodeGif(square);
      expect(decoded, isNotNull);
      expect(decoded!.frames.length, 4);

      final layout = GameGifExporter.layoutFor(
        const GameGifExportRequest(
          sanMoves: ['e4', 'e5'],
          showEvalBar: true,
          squarePixels: 12,
        ),
      );
      final start = layout.squareCenter('e7');
      final after = decoded.frames[2];
      final before = decoded.frames.first;
      expect(
        _luma(before, start.$1, start.$2),
        lessThan(_luma(after, start.$1, start.$2) - 40),
      );

      expect(String.fromCharCodes(stories.sublist(0, 6)), 'GIF89a');
      final storiesLayout = GameGifExporter.layoutFor(
        const GameGifExportRequest(
          sanMoves: ['e4', 'e5'],
          aspect: ShareGifAspect.stories,
          tempo: ShareGifTempo.x2,
          showEvalBar: false,
          showClosingCard: false,
          squarePixels: 12,
        ),
      );
      expect(
        storiesLayout.height / storiesLayout.width,
        closeTo(16 / 9, 0.05),
      );
      expect(
        _gifSize(stories),
        (width: storiesLayout.width, height: storiesLayout.height),
      );
      expect(img.decodeGif(stories)!.frames.length, 3);
      expect(square, isNot(equals(stories)));
    });

    test('encodes a GIF inside an isolate and shrinks long games', () async {
      final bytes = await GameGifExporter.buildAsync(
        const GameGifExportRequest(
          sanMoves: ['e4', 'e5'],
          squarePixels: 12,
          showClosingCard: true,
        ),
      );
      expect(String.fromCharCodes(bytes.sublist(0, 6)), 'GIF89a');
      expect(bytes.last, 0x3B);

      final shrunk = GameGifExporter.memorySafeSquare(
        GameGifExportRequest(
          sanMoves: List<String>.filled(400, 'e4'),
          squarePixels: 48,
        ),
      );
      expect(shrunk, lessThan(16));
      expect(shrunk, greaterThanOrEqualTo(4));
    });

    test('rejects an illegal ply before encoding', () {
      expect(
        () => GameGifExporter.build(
          const GameGifExportRequest(sanMoves: ['e5'], squarePixels: 8),
        ),
        throwsFormatException,
      );
    });
  });
}

const _sampleMoves = <ShareMoveSample>[
  ShareMoveSample(
    san: 'e4',
    whiteMoved: true,
    evalBeforeWhiteCp: 20,
    evalAfterWhiteCp: 15,
  ),
  ShareMoveSample(
    san: 'Qh5',
    whiteMoved: false,
    evalBeforeWhiteCp: 15,
    evalAfterWhiteCp: 400,
  ),
  ShareMoveSample(
    san: 'Nxf7',
    whiteMoved: true,
    evalBeforeWhiteCp: 400,
    evalAfterWhiteCp: 395,
    sacrificesMaterial: true,
  ),
];

double _referenceAccuracy(double acpl) {
  const scale = 103.1668100711649;
  const decay = 0.04354415386753951;
  const offset = 3.166924740191411;
  final raw = scale * math.exp(-decay * acpl / 10) - offset;
  return raw.clamp(0.0, 100.0);
}

({int width, int height}) _gifSize(Uint8List bytes) {
  return (width: bytes[6] | (bytes[7] << 8), height: bytes[8] | (bytes[9] << 8));
}

int _luma(img.Image image, int x, int y) {
  final pixel = image.getPixel(x, y);
  return (0.2126 * pixel.r + 0.7152 * pixel.g + 0.0722 * pixel.b).round();
}

Future<void> _pumpStudio(
  WidgetTester tester, {
  Locale locale = const Locale('cs'),
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final metrics = GameShareMetrics.fromMoves(_sampleMoves);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ShareStudioSheet(
        metrics: metrics,
        game: const ShareGameSummary(
          whiteName: 'Alfred',
          blackName: 'Stockfish',
          result: '1-0',
          eco: 'C50',
          openingName: 'Italian Game',
          timeControl: '10+0',
          length: Duration(minutes: 18, seconds: 42),
          finalFen:
              'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
