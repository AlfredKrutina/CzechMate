import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Blurred surface with a 1px hairline. No heavy frame.
///
/// Clips to [borderRadius] and blurs 18px in both axes. The fill is [tint],
/// or a translucent elevated color in dark mode and translucent white in
/// light mode. A soft drop shadow sits under the clip. Rebuilds when the
/// theme brightness changes. The blur is not disabled for reduced motion.
class GlassSurface extends StatelessWidget {
  /// [borderRadius] defaults to 28 and [padding] to 14×10.
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.tint,
  });

  /// Content drawn above the blur, inside [padding].
  final Widget child;

  /// Clip and border radius. Defaults to a 28px rounded rect.
  final BorderRadius borderRadius;

  /// Inset around [child].
  final EdgeInsetsGeometry padding;

  /// Optional fill. Null uses the theme-dependent default.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = tint ??
        (dark
            ? AppPalette.elevated.withValues(alpha: 0.72)
            : Colors.white.withValues(alpha: 0.78));
    // Shadow sits outside the clip. A BackdropFilter whose saveLayer is
    // larger than this pill/dock paints a gray rect over an idle
    // RepaintBoundary (the board). ClipRect bounds that layer to this
    // widget; ClipRRect only rounds the pixels.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.28 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRect(
        clipBehavior: Clip.hardEdge,
        child: ClipRRect(
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: borderRadius,
                border: Border.all(
                  color: AppPalette.hairline(Theme.of(context).brightness),
                ),
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
