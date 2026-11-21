import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:czechmate/core/services/stockfish_api_client.dart';

void main() {
  group('StockfishJsonParsers.fromChessApiCompatible', () {
    test('parses flat move + eval', () {
      final m = StockfishJsonParsers.fromChessApiCompatible(jsonDecode(r'''
{"move":"e2e4","eval":0.4,"from":"e2","to":"e4"}
''') as Map<String, dynamic>);
      expect(m.from, 'e2');
      expect(m.to, 'e4');
      expect(m.evalPawns, closeTo(0.4, 0.001));
    });

    test('parses nested data + centipawns string', () {
      final m = StockfishJsonParsers.fromChessApiCompatible(jsonDecode(r'''
{"data":{"from":"g1","to":"f3","centipawns":"40"}}
''') as Map<String, dynamic>);
      expect(m.from, 'g1');
      expect(m.to, 'f3');
      expect(m.evalPawns, closeTo(0.4, 0.001));
    });

    test('throws without move', () {
      expect(
        () => StockfishJsonParsers.fromChessApiCompatible(<String, dynamic>{}),
        throwsA(isA<StockfishApiException>()),
      );
    });
  });

  group('StockfishJsonParsers.fromStockfishOnline', () {
    test('parses bestmove line', () {
      final m = StockfishJsonParsers.fromStockfishOnline(jsonDecode(r'''
{"success":true,"evaluation":0.47,"mate":null,"bestmove":"bestmove e2e4 ponder c7c5","continuation":"e2e4 c7c5"}
''') as Map<String, dynamic>);
      expect(m.from, 'e2');
      expect(m.to, 'e4');
      expect(m.evalPawns, closeTo(0.47, 0.001));
    });

    test('keeps mate when evaluation is null', () {
      final m = StockfishJsonParsers.fromStockfishOnline(jsonDecode(r'''
{"success":true,"evaluation":null,"mate":1,"bestmove":"bestmove e2e4"}
''') as Map<String, dynamic>);
      expect(m.from, 'e2');
      expect(m.to, 'e4');
      expect(m.mate, 1);
      expect(m.text, '#1');
      expect(m.evalPawns, isNotNull);
    });

    test('throws when success false', () {
      expect(
        () => StockfishJsonParsers.fromStockfishOnline(jsonDecode(r'''
{"success":false,"error":"Invalid FEN"}
''') as Map<String, dynamic>),
        throwsA(predicate((Object e) =>
            e is StockfishApiException && e.message.contains('Invalid FEN'))),
      );
    });
  });

  group('StockfishJsonParsers.fromLichessCloudEval', () {
    test('parses pvs moves + cp', () {
      final m = StockfishJsonParsers.fromLichessCloudEval(jsonDecode(r'''
{"fen":"...","depth":75,"pvs":[{"moves":"e2e4 e7e5","cp":19}]}
''') as Map<String, dynamic>);
      expect(m.from, 'e2');
      expect(m.to, 'e4');
      expect(m.evalPawns, closeTo(0.19, 0.001));
    });

    test('keeps a positive mate as #N instead of dropping the score', () {
      final m = StockfishJsonParsers.fromLichessCloudEval(jsonDecode(r'''
{"fen":"...","depth":40,"pvs":[{"moves":"h6g7 f8g7","mate":3}]}
''') as Map<String, dynamic>);
      expect(m.from, 'h6');
      expect(m.to, 'g7');
      expect(m.mate, 3);
      expect(m.text, '#3');
      expect(m.evalPawns, StockfishJsonParsers.mateEvalPawns(3));
      expect(m.evalPawns, greaterThan(50));
    });

    test('keeps a negative mate as -#N', () {
      final m = StockfishJsonParsers.fromLichessCloudEval(jsonDecode(r'''
{"pvs":[{"moves":"a7a8q","mate":-2}]}
''') as Map<String, dynamic>);
      expect(m.from, 'a7');
      expect(m.to, 'a8');
      expect(m.mate, -2);
      expect(m.text, '-#2');
      expect(m.evalPawns, lessThan(0));
      expect(m.evalPawns, StockfishJsonParsers.mateEvalPawns(-2));
    });

    test('throws on error field', () {
      expect(
        () => StockfishJsonParsers.fromLichessCloudEval(jsonDecode(r'''
{"error":"No cloud evaluation available for that position"}
''') as Map<String, dynamic>),
        throwsA(isA<StockfishApiException>()),
      );
    });
  });
}
