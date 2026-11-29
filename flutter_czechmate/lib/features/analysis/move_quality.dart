import 'package:flutter/material.dart';

import '../../core/analysis/move_evaluation.dart';
import '../../l10n/app_localizations.dart';

/// Quality of one ply from the mover's centipawn loss.
///
/// An engine-identical move is [best]. Otherwise the cut points match
/// [MoveEvaluation.classify]: 20 / 50 / 100 centipawns.
enum MoveQuality { best, good, inaccuracy, mistake, blunder }

/// Colors, glyphs and centipawn cuts for [MoveQuality].
abstract final class MoveQualityScale {
  /// [engineMove] wins over the loss, including a zero-loss non-match.
  static MoveQuality fromCentipawnLoss(
    int centipawns, {
    bool engineMove = false,
  }) {
    if (engineMove) return MoveQuality.best;
    if (centipawns <= 20) return MoveQuality.good;
    if (centipawns <= 50) return MoveQuality.inaccuracy;
    if (centipawns <= 100) return MoveQuality.mistake;
    return MoveQuality.blunder;
  }

  /// `null` for [MoveGrade.error], which is not a quality bucket.
  static MoveQuality? fromGrade(MoveGrade grade) => switch (grade) {
        MoveGrade.best => MoveQuality.best,
        MoveGrade.good => MoveQuality.good,
        MoveGrade.inaccuracy => MoveQuality.inaccuracy,
        MoveGrade.mistake => MoveQuality.mistake,
        MoveGrade.blunder => MoveQuality.blunder,
        MoveGrade.error => null,
      };

  static Color color(MoveQuality quality) => switch (quality) {
        MoveQuality.best => const Color(0xFF1F8A4C),
        MoveQuality.good => const Color(0xFF3DDC97),
        MoveQuality.inaccuracy => const Color(0xFFE2B657),
        MoveQuality.mistake => const Color(0xFFE5923A),
        MoveQuality.blunder => const Color(0xFFB42318),
      };

  static String glyph(MoveQuality quality) => switch (quality) {
        MoveQuality.best => '★',
        MoveQuality.good => '✓',
        MoveQuality.inaccuracy => '?!',
        MoveQuality.mistake => '?',
        MoveQuality.blunder => '??',
      };

  static String label(AppLocalizations l10n, MoveQuality quality) =>
      switch (quality) {
        MoveQuality.best => l10n.moveQualityBest,
        MoveQuality.good => l10n.moveQualityGood,
        MoveQuality.inaccuracy => l10n.moveQualityInaccuracy,
        MoveQuality.mistake => l10n.moveQualityMistake,
        MoveQuality.blunder => l10n.moveQualityBlunder,
      };
}

/// Counts and a 0–100 accuracy score. Error grades are ignored.
class MoveAccuracySummary {
  const MoveAccuracySummary({
    required this.best,
    required this.good,
    required this.inaccuracy,
    required this.mistake,
    required this.blunder,
  });

  final int best;
  final int good;
  final int inaccuracy;
  final int mistake;
  final int blunder;

  int get total => best + good + inaccuracy + mistake + blunder;

  /// Weighted mean: best 100, good 90, inaccuracy 60, mistake 30, blunder 0.
  int get percent {
    if (total == 0) return 0;
    final score = best * 100 + good * 90 + inaccuracy * 60 + mistake * 30;
    return (score / total).round();
  }

  factory MoveAccuracySummary.fromEntries(List<MoveEvalHistoryEntry> entries) {
    var best = 0;
    var good = 0;
    var inaccuracy = 0;
    var mistake = 0;
    var blunder = 0;
    for (final entry in entries) {
      switch (MoveQualityScale.fromGrade(entry.grade)) {
        case MoveQuality.best:
          best++;
        case MoveQuality.good:
          good++;
        case MoveQuality.inaccuracy:
          inaccuracy++;
        case MoveQuality.mistake:
          mistake++;
        case MoveQuality.blunder:
          blunder++;
        case null:
          break;
      }
    }
    return MoveAccuracySummary(
      best: best,
      good: good,
      inaccuracy: inaccuracy,
      mistake: mistake,
      blunder: blunder,
    );
  }
}

/// Share of the bar that belongs to White. `null` is an even position.
double evalWhiteShare(double? whitePawns) {
  if (whitePawns == null) return 0.5;
  final clamped = whitePawns.clamp(-4.0, 4.0);
  return (0.5 + clamped / 8.0).clamp(0.08, 0.92);
}

/// `+0.8` from White's side. A missing score is an em dash.
String formatEvalPawns(double? pawns) {
  if (pawns == null) return '—';
  if (pawns.abs() < 0.05) return '0.0';
  final sign = pawns > 0 ? '+' : '';
  return '$sign${pawns.toStringAsFixed(1)}';
}
