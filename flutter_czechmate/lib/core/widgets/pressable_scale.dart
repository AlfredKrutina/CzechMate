import 'package:flutter/material.dart';

import '../theme/app_motion.dart';

/// Scales [child] down while a pointer is down.
///
/// Uses a [Listener], so the gesture arena still delivers taps to [child].
/// The scale returns to 1 on pointer up or cancel. A pointer that goes down
/// on this widget and up outside it does not deliver those events here, so
/// the pressed scale can stick until another pointer event arrives.
/// Duration follows [AppMotion.resolve]. Disabled widgets ignore pointer down.
class PressableScale extends StatefulWidget {
  /// [pressedScale] defaults to 0.97. [enabled] defaults to true.
  const PressableScale({
    super.key,
    required this.child,
    this.pressedScale = 0.97,
    this.enabled = true,
  });

  /// Widget that receives the scale transform. Taps pass through to it.
  final Widget child;

  /// Scale used while pressed. 1 leaves the size unchanged.
  final double pressedScale;

  /// When false, pointer down does not enter the pressed scale.
  final bool enabled;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _set(bool v) {
    if (!widget.enabled && v) return;
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: AppMotion.resolve(context, AppMotion.microInteraction),
        curve: AppMotion.standardCurve,
        child: widget.child,
      ),
    );
  }
}
