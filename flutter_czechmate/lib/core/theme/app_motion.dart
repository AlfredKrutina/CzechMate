import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Shared timings and curves. Everything is short and ease-out; nothing waits
/// for effect. Use [resolve] so the system "reduce motion" setting turns
/// animations off.
abstract final class AppMotion {
  /// Sheet present duration. 220 ms.
  static const Duration sheetOpen = Duration(milliseconds: 220);

  /// Sheet dismiss duration. 180 ms.
  static const Duration sheetClose = Duration(milliseconds: 180);

  /// Press and other sub-200 ms feedback. 150 ms.
  static const Duration microInteraction = Duration(milliseconds: 150);

  /// Color and state cross-fades that are not a sheet. 200 ms.
  static const Duration stateChange = Duration(milliseconds: 200);

  /// [AnimatedSwitcher] duration used by busy indicators. 200 ms.
  static const Duration crossFade = Duration(milliseconds: 200);

  /// Default ease-out curve for entrances.
  static const Curve standardCurve = Curves.easeOutCubic;

  /// Ease-in curve for dismissals.
  static const Curve reverseCurve = Curves.easeInCubic;

  /// Same curve as [standardCurve], named for call sites that want emphasis.
  static const Curve emphasisCurve = Curves.easeOutCubic;

  /// Snappy, interruptible motion for the pill and sheets.
  static const SpringDescription snappy = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 28,
  );

  /// True when the platform asks to disable animations.
  ///
  /// Returns false when [context] has no [MediaQuery], so a widget built
  /// above the app's media query still animates.
  static bool reduced(BuildContext context) {
    if (MediaQuery.maybeOf(context) == null) return false;
    return MediaQuery.disableAnimationsOf(context);
  }

  /// Drives [controller] with [snappy]. Reduced motion jumps to [target].
  static void springTo(
    AnimationController controller, {
    required double target,
    required bool reduced,
    double velocity = 0,
  }) {
    if (reduced) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(snappy, controller.value, target, velocity),
    );
  }

  /// [d], or [Duration.zero] when [reduced] is true for [context].
  static Duration resolve(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;

  /// Sheet [AnimationStyle] using [sheetOpen], [sheetClose], and the standard curves.
  ///
  /// Reduced motion returns [AnimationStyle.noAnimation].
  static AnimationStyle sheetStyle(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: sheetOpen,
          reverseDuration: sheetClose,
          curve: standardCurve,
          reverseCurve: reverseCurve,
        );

  /// Edge swipe back on every platform. The fade transition has no gesture,
  /// and a fullscreen dialog disables the iOS back swipe.
  static const PageTransitionsTheme pageTransitionsTheme = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
      TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
    },
  );
}

/// Move, lift, error and game-end taps. No-ops where the platform has no motor.
abstract final class AppHaptics {
  /// Light impact. The plugin no-ops on hosts without a motor.
  static void light() => HapticFeedback.lightImpact();

  /// Medium impact. The plugin no-ops on hosts without a motor.
  static void medium() => HapticFeedback.mediumImpact();

  /// Heavy impact. The plugin no-ops on hosts without a motor.
  static void heavy() => HapticFeedback.heavyImpact();

  /// Selection click, used for toggles and picker ticks.
  static void selection() => HapticFeedback.selectionClick();
}
