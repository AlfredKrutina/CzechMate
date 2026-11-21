import 'stockfish_api_client.dart';

/// Score from a UCI-style engine. [mate] is set when the line is a forced mate.
/// [text] is `#N` or `-#N` for mate lines and may carry a short PV otherwise.
class LocalEngineScore {
  const LocalEngineScore({this.pawns, this.mate, this.text});

  final double? pawns;
  final int? mate;
  final String? text;

  bool get isMate => mate != null;
}

/// One best line: UCI move plus the score for the position before the move.
class LocalEngineLine {
  const LocalEngineLine({
    required this.uci,
    required this.from,
    required this.to,
    required this.score,
  });

  final String uci;
  final String from;
  final String to;
  final LocalEngineScore score;
}

/// UCI-shaped local engine. Swap the implementation before a commercial
/// release; callers stay on [init], [evaluate], [bestMove] and [dispose].
abstract class LocalChessEngine {
  Future<void> init();

  Future<LocalEngineScore> evaluate(String fen, {int depth = 12});

  Future<LocalEngineLine> bestMove(String fen, {int depth = 12});

  Future<void> dispose();
}

/// Cloud cascade behind the local-engine API (chess-api, then stockfish.online,
/// then Lichess cloud-eval). Does not own [client]; the provider closes it.
class CloudHybridChessEngine implements LocalChessEngine {
  CloudHybridChessEngine(this.client);

  final StockfishApiClient client;

  bool _open = false;
  bool _disposed = false;

  static LocalEngineLine lineFrom(StockfishBestMove move) {
    final promo = move.text != null &&
            move.mate == null &&
            RegExp(r'^[qrbn]$').hasMatch(move.text!)
        ? move.text!
        : '';
    return LocalEngineLine(
      uci: '${move.from}${move.to}$promo',
      from: move.from,
      to: move.to,
      score: LocalEngineScore(
        pawns: move.evalPawns,
        mate: move.mate,
        text: move.text,
      ),
    );
  }

  @override
  Future<void> init() async {
    if (_disposed) {
      throw StateError('LocalChessEngine is disposed');
    }
    _open = true;
  }

  Future<void> _ready() async {
    if (_disposed) {
      throw StateError('LocalChessEngine is disposed');
    }
    if (!_open) await init();
  }

  @override
  Future<LocalEngineScore> evaluate(String fen, {int depth = 12}) async {
    final line = await bestMove(fen, depth: depth);
    return line.score;
  }

  @override
  Future<LocalEngineLine> bestMove(String fen, {int depth = 12}) async {
    await _ready();
    final move = await client.fetchBestMove(fen, depth: depth);
    return lineFrom(move);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _open = false;
  }
}
