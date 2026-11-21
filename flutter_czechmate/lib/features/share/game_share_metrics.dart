import 'dart:math' as math;

/// Lichess accuracy curve. [acplCentipawns] is divided by 10 so the
/// exponent, published for a win-percent drop, tracks centipawn loss.
const double kLichessAccuracyScale = 103.1668100711649;
/// The lichess accuracy decay.
///
/// Compile-time constant. Type `double`.
const double kLichessAccuracyDecay = 0.04354415386753951;
/// The lichess accuracy offset.
///
/// Compile-time constant. Type `double`.
const double kLichessAccuracyOffset = 3.166924740191411;

/// Mate-scale evals are clipped before ACPL so one mate does not drown the game.
const double kShareEvalCapCp = 1000;

/// Quality nudges on top of the accuracy-to-Elo anchors.
const int kBrilliantElo = 15;
/// The best Elo.
///
/// Compile-time constant. Type `int`.
const int kBestElo = 2;
/// The inaccuracy Elo.
///
/// Compile-time constant. Type `int`.
const int kInaccuracyElo = -8;
/// The mistake Elo.
///
/// Compile-time constant. Type `int`.
const int kMistakeElo = -18;
/// The blunder Elo.
///
/// Compile-time constant. Type `int`.
const int kBlunderElo = -40;

/// `brilliant !!`, `best`, `inaccuracy ?!`, `mistake ?`, `blunder ??`.
enum ShareMoveClass {
  /// The brilliant value.
  ///
  /// One case of `ShareMoveClass`.
  brilliant('!!'),
  /// The best value.
  ///
  /// One case of `ShareMoveClass`.
  best(''),
  /// The inaccuracy value.
  ///
  /// One case of `ShareMoveClass`.
  inaccuracy('?!'),
  /// The mistake value.
  ///
  /// One case of `ShareMoveClass`.
  mistake('?'),
  /// The blunder value.
  ///
  /// One case of `ShareMoveClass`.
  blunder('??');

  /// Creates a `ShareMoveClass`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [mark].
  const ShareMoveClass(this.mark);
  /// The mark.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String mark;
}

/// One ply handed to the local share metrics. Evals are white's point of view,
/// in centipawns (positive = white is better).
class ShareMoveSample {
  /// Creates a `ShareMoveSample`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [san],
  /// [whiteMoved], [evalBeforeWhiteCp], [evalAfterWhiteCp], [sacrificesMaterial].
  const ShareMoveSample({
    required this.san,
    required this.whiteMoved,
    this.evalBeforeWhiteCp,
    this.evalAfterWhiteCp,
    this.sacrificesMaterial = false,
  });

  /// The san.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String san;
  /// The white moved.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool whiteMoved;
  /// The eval before white cp.
  ///
  /// Final field. The value is fixed after initialization. Type `double?`.
  final double? evalBeforeWhiteCp;
  /// The eval after white cp.
  ///
  /// Final field. The value is fixed after initialization. Type `double?`.
  final double? evalAfterWhiteCp;

  /// Engine-best sacrifice: material goes down while the eval holds.
  final bool sacrificesMaterial;
}

/// Eval curve point.
///
/// Public operations include `EvalCurvePoint`, `hashCode`.
class EvalCurvePoint {
  /// Creates a `EvalCurvePoint`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [ply], [whiteCp].
  const EvalCurvePoint({required this.ply, required this.whiteCp});

  /// The ply.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int ply;
  /// The white cp.
  ///
  /// Final field. The value is fixed after initialization. Type `double`.
  final double whiteCp;

  @override
  bool operator ==(Object other) =>
      other is EvalCurvePoint && other.ply == ply && other.whiteCp == whiteCp;

  /// The hash code.
  ///
  /// Returns `int`.
  @override
  int get hashCode => Object.hash(ply, whiteCp);
}

/// Classified share move.
///
/// Public operations include `ClassifiedShareMove`.
class ClassifiedShareMove {
  /// Creates a `ClassifiedShareMove`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [san],
  /// [whiteMoved], [classification], [centipawnLoss].
  const ClassifiedShareMove({
    required this.san,
    required this.whiteMoved,
    required this.classification,
    this.centipawnLoss,
  });

  /// The san.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String san;
  /// The white moved.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool whiteMoved;
  /// The classification.
  ///
  /// Final field. The value is fixed after initialization. Type `ShareMoveClass`.
  final ShareMoveClass classification;
  /// The centipawn loss.
  ///
  /// Final field. The value is fixed after initialization. Type `double?`.
  final double? centipawnLoss;
}

/// Game share metrics.
///
/// Public operations include `GameShareMetrics`, `GameShareMetrics.fromMoves`.
class GameShareMetrics {
  /// Creates a `GameShareMetrics`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [acplCentipawns],
  /// [accuracyPercent], [performanceElo], [brilliant], [best], [inaccuracy], and 4
  /// more arguments.
  const GameShareMetrics({
    required this.acplCentipawns,
    required this.accuracyPercent,
    required this.performanceElo,
    required this.brilliant,
    required this.best,
    required this.inaccuracy,
    required this.mistake,
    required this.blunder,
    required this.evalCurve,
    required this.moves,
  });

  /// The ACPL centipawns.
  ///
  /// Final field. The value is fixed after initialization. Type `double`.
  final double acplCentipawns;
  /// The accuracy percent.
  ///
  /// Final field. The value is fixed after initialization. Type `double`.
  final double accuracyPercent;
  /// The performance Elo.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int performanceElo;
  /// The brilliant.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int brilliant;
  /// The best.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int best;
  /// The inaccuracy.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int inaccuracy;
  /// The mistake.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int mistake;
  /// The blunder.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int blunder;
  /// The eval curve.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<EvalCurvePoint>`.
  final List<EvalCurvePoint> evalCurve;
  /// The moves.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<ClassifiedShareMove>`.
  final List<ClassifiedShareMove> moves;

  /// Creates `GameShareMetrics` with `GameShareMetrics.fromMoves`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes
  /// [samples].
  factory GameShareMetrics.fromMoves(List<ShareMoveSample> samples) {
    final classified = <ClassifiedShareMove>[];
    final curve = <EvalCurvePoint>[];
    var lossSum = 0.0;
    var lossCount = 0;
    var brilliant = 0;
    var best = 0;
    var inaccuracy = 0;
    var mistake = 0;
    var blunder = 0;

    for (var i = 0; i < samples.length; i++) {
      final sample = samples[i];
      final before = _capEval(sample.evalBeforeWhiteCp);
      final after = _capEval(sample.evalAfterWhiteCp);
      if (i == 0 && before != null) {
        curve.add(EvalCurvePoint(ply: 0, whiteCp: before));
      }
      if (after != null) {
        curve.add(EvalCurvePoint(ply: i + 1, whiteCp: after));
      }

      final loss = centipawnLossOf(sample);
      if (loss != null) {
        lossSum += loss;
        lossCount += 1;
      }
      final klass = classifyShareMove(
        centipawnLoss: loss,
        sacrificesMaterial: sample.sacrificesMaterial,
      );
      switch (klass) {
        case ShareMoveClass.brilliant:
          brilliant += 1;
        case ShareMoveClass.best:
          best += 1;
        case ShareMoveClass.inaccuracy:
          inaccuracy += 1;
        case ShareMoveClass.mistake:
          mistake += 1;
        case ShareMoveClass.blunder:
          blunder += 1;
      }
      classified.add(
        ClassifiedShareMove(
          san: sample.san,
          whiteMoved: sample.whiteMoved,
          classification: klass,
          centipawnLoss: loss,
        ),
      );
    }

    final acpl = lossCount == 0 ? 0.0 : lossSum / lossCount;
    final accuracy = accuracyPercentFromAcpl(acpl);
    return GameShareMetrics(
      acplCentipawns: acpl,
      accuracyPercent: accuracy,
      performanceElo: estimatedPerformanceElo(
        accuracyPercent: accuracy,
        brilliant: brilliant,
        best: best,
        inaccuracy: inaccuracy,
        mistake: mistake,
        blunder: blunder,
      ),
      brilliant: brilliant,
      best: best,
      inaccuracy: inaccuracy,
      mistake: mistake,
      blunder: blunder,
      evalCurve: List.unmodifiable(curve),
      moves: List.unmodifiable(classified),
    );
  }
}

/// Accuracy 0–100 from average centipawn loss.
double accuracyPercentFromAcpl(double acplCentipawns) {
  if (acplCentipawns.isNaN) return 0;
  if (acplCentipawns <= 0) return 100;
  final raw = kLichessAccuracyScale *
          math.exp(-kLichessAccuracyDecay * (acplCentipawns / 10)) -
      kLichessAccuracyOffset;
  if (raw.isNaN) return 0;
  return raw.clamp(0.0, 100.0);
}

/// Estimated performance rating from accuracy, then move-quality nudges.
///
/// Anchors: 0% → 400, 50% → 800, 70% → 1400, 85% → 1900, 95% → 2400, 100% → 2800.
int estimatedPerformanceElo({
  required double accuracyPercent,
  int brilliant = 0,
  int best = 0,
  int inaccuracy = 0,
  int mistake = 0,
  int blunder = 0,
}) {
  final accuracy = accuracyPercent.isNaN ? 0.0 : accuracyPercent.clamp(0.0, 100.0);
  final base = _eloFromAccuracy(accuracy);
  final quality = brilliant * kBrilliantElo +
      best * kBestElo +
      inaccuracy * kInaccuracyElo +
      mistake * kMistakeElo +
      blunder * kBlunderElo;
  return (base + quality).round().clamp(100, 3200);
}

/// Centipawn loss for the side that moved. Improvements count as 0.
/// Evals are clipped to ±[kShareEvalCapCp] first. Null when an eval is missing.
double? centipawnLossOf(ShareMoveSample sample) {
  final before = _capEval(sample.evalBeforeWhiteCp);
  final after = _capEval(sample.evalAfterWhiteCp);
  if (before == null || after == null) return null;
  final drop = sample.whiteMoved ? (before - after) : (after - before);
  return drop < 0 ? 0 : drop;
}

/// Bands, in centipawns lost by the mover:
/// `!!` ≤ 10 and a sacrifice, `best` ≤ 20, `?!` ≤ 50, `?` ≤ 100, else `??`.
/// A missing eval stays `best` so unknown plies do not look like blunders.
ShareMoveClass classifyShareMove({
  required double? centipawnLoss,
  bool sacrificesMaterial = false,
}) {
  if (centipawnLoss == null) return ShareMoveClass.best;
  final loss = centipawnLoss < 0 ? 0.0 : centipawnLoss;
  if (loss <= 10 && sacrificesMaterial) return ShareMoveClass.brilliant;
  if (loss <= 20) return ShareMoveClass.best;
  if (loss <= 50) return ShareMoveClass.inaccuracy;
  if (loss <= 100) return ShareMoveClass.mistake;
  return ShareMoveClass.blunder;
}

double? _capEval(double? cp) {
  if (cp == null || cp.isNaN) return null;
  return cp.clamp(-kShareEvalCapCp, kShareEvalCapCp);
}

double _eloFromAccuracy(double accuracy) {
  const anchors = <(double accuracy, double elo)>[
    (0, 400),
    (50, 800),
    (70, 1400),
    (85, 1900),
    (95, 2400),
    (100, 2800),
  ];
  for (var i = 1; i < anchors.length; i++) {
    final left = anchors[i - 1];
    final right = anchors[i];
    if (accuracy <= right.$1) {
      final span = right.$1 - left.$1;
      final t = span == 0 ? 0.0 : (accuracy - left.$1) / span;
      return left.$2 + t * (right.$2 - left.$2);
    }
  }
  return anchors.last.$2;
}
