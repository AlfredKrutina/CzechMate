import 'package:flutter/material.dart';

import '../../core/analysis/move_evaluation.dart';
import '../../l10n/app_localizations.dart';
import '../analysis/move_eval_notifier.dart';
import 'move_quality.dart';

/// Fixed-height reading. Busy with no prior score shows `...`; otherwise the
/// last number and badge stay until a newer reading replaces them.
String moveEvalSlotLabel(MoveEvalState state, AppLocalizations l10n) {
  final waiting = state.lastBusy &&
      state.lastQuality == null &&
      state.lastEvalWhitePawns == null;
  if (waiting) return '...';
  if (state.lastQuality == null && state.lastEvalWhitePawns == null) {
    return '—';
  }
  final number = formatEvalPawns(state.lastEvalWhitePawns);
  final quality = state.lastQuality;
  if (quality == null) return number;
  final glyph = MoveQualityScale.glyph(quality);
  final name = MoveQualityScale.label(l10n, quality);
  return '$number · $glyph $name';
}

/// One line that never changes height when the text or color changes.
class StableEvalReadout extends StatelessWidget {
  const StableEvalReadout({
    super.key,
    required this.label,
    this.color,
    this.height = 28,
    this.centered = false,
    this.scaleDown = false,
  });

  final String label;
  final Color? color;
  final double height;
  final bool centered;
  final bool scaleDown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = (Theme.of(context).textTheme.labelLarge ?? const TextStyle())
        .copyWith(
      color: color ?? scheme.onSurface,
      fontWeight: FontWeight.w700,
      height: 1.1,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
    );
    return SizedBox(
      height: height,
      width: double.infinity,
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        style: style,
        child: Align(
          alignment: centered ? Alignment.center : Alignment.centerLeft,
          child: scaleDown
              ? FittedBox(fit: BoxFit.scaleDown, child: text)
              : text,
        ),
      ),
    );
  }
}

/// Thin vertical White/Black bar. The outer size stays put; only the split moves.
class StableEvalBar extends StatelessWidget {
  const StableEvalBar({
    super.key,
    required this.whitePawns,
    required this.whiteAtBottom,
    required this.height,
  });

  final double? whitePawns;
  final bool whiteAtBottom;
  final double height;

  static const _white = Color(0xFFF4F1E8);
  static const _black = Color(0xFF1A1D24);
  static const _width = 8.0;

  @override
  Widget build(BuildContext context) {
    final whiteShare = evalWhiteShare(whitePawns);
    final bottomShare = whiteAtBottom ? whiteShare : 1 - whiteShare;
    final bottomColor = whiteAtBottom ? _white : _black;
    final topColor = whiteAtBottom ? _black : _white;
    return SizedBox(
      width: _width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: bottomShare),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          builder: (context, share, _) {
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: topColor),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: share.clamp(0.0, 1.0),
                    widthFactor: 1,
                    child: ColoredBox(color: bottomColor),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Colored quality pill used in the end-of-game report.
class MoveQualityBadge extends StatelessWidget {
  const MoveQualityBadge({
    super.key,
    required this.quality,
    this.caption,
  });

  final MoveQuality quality;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final color = MoveQualityScale.color(quality);
    final l10n = AppLocalizations.of(context);
    final name = l10n == null
        ? MoveQualityScale.glyph(quality)
        : '${MoveQualityScale.glyph(quality)} ${MoveQualityScale.label(l10n, quality)}';
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(
        caption == null ? name : '$caption $name',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// Accuracy percent, bucket counts and one badge per graded ply.
class MoveAccuracyPanel extends StatelessWidget {
  const MoveAccuracyPanel({super.key, required this.entries});

  final List<MoveEvalHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final summary = MoveAccuracySummary.fromEntries(entries);
    if (summary.total == 0) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(l10n.reportAccuracyTitle, style: tt.titleSmall),
        const SizedBox(height: 4),
        Text(
          l10n.reportAccuracySummary(
            summary.percent,
            summary.best,
            summary.inaccuracy,
            summary.mistake,
            summary.blunder,
          ),
          key: const Key('report-accuracy-summary'),
          style: tt.bodyMedium?.copyWith(color: cs.onSurface),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in entries)
              if (MoveQualityScale.fromGrade(entry.grade) case final quality?)
                MoveQualityBadge(
                  quality: quality,
                  caption: '${entry.moveIndex1Based}',
                ),
          ],
        ),
      ],
    );
  }
}
