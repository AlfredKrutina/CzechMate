import 'package:flutter/material.dart';

import '../theme/app_motion.dart';

/// Indeterminate progress bar that fades in and out with [busy].
///
/// The on state is a [LinearProgressIndicator]. The off state is an empty
/// box with a different switcher key, so the cross-fade runs. Duration is
/// [AppMotion.crossFade] and is not shortened for reduced motion.
class AnimatedLinearBusyStrip extends StatelessWidget {
  /// [minHeight] is forwarded to the progress indicator and may be null.
  const AnimatedLinearBusyStrip({
    super.key,
    required this.busy,
    this.minHeight,
  });

  /// When true, the indicator is shown. When false, the strip collapses.
  final bool busy;

  /// Height of the indicator. Null uses the theme default.
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.crossFade,
      switchInCurve: AppMotion.standardCurve,
      switchOutCurve: AppMotion.reverseCurve,
      child: busy
          ? LinearProgressIndicator(
              key: const ValueKey<String>('animated_linear_busy_on'),
              minHeight: minHeight,
            )
          : const SizedBox.shrink(
              key: ValueKey<String>('animated_linear_busy_off'),
            ),
    );
  }
}
