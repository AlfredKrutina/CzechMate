import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Shared timings and curves. Everything is short and ease-out; nothing waits
/// for effect. Use [resolve] so the system "reduce motion" setting turns
/// animations off.
abstract final class AppMotion {
  static const Duration sheetOpen = Duration(milliseconds: 220);
  static const Duration sheetClose = Duration(milliseconds: 180);

  static const Duration microInteraction = Duration(milliseconds: 150);
  static const Duration stateChange = Duration(milliseconds: 200);
  static const Duration crossFade = Duration(milliseconds: 200);

  static const Curve standardCurve = Curves.easeOutCubic;
  static const Curve reverseCurve = Curves.easeInCubic;
  static const Curve emphasisCurve = Curves.easeOutCubic;

  /// Snappy, interruptible motion for the pill and sheets.
  static const SpringDescription snappy = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 28,
  );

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

  static Duration resolve(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;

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
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
  static void heavy() => HapticFeedback.heavyImpact();
  static void selection() => HapticFeedback.selectionClick();
}
