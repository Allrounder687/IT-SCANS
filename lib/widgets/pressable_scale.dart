import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme.dart';

/// GPU-composited tactile press micro-interaction with zero layout pass.
/// Responds on pointer down (~90ms) and springs smoothly back on release.
/// Honors `MediaQuery.disableAnimationsOf(context)`.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool haptic;

  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.haptic = false,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  bool get _isInteractive => widget.onTap != null || widget.onLongPress != null;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final targetScale =
        (_pressed && _isInteractive && !disableAnimations)
            ? widget.pressedScale
            : 1.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _isInteractive ? (_) => _setPressed(true) : null,
      onPointerUp: _isInteractive ? (_) => _setPressed(false) : null,
      onPointerCancel: _isInteractive ? (_) => _setPressed(false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) {
                  unawaited(HapticFeedback.selectionClick());
                }
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: targetScale,
          duration: _pressed ? AppMotion.instant : AppMotion.fast,
          curve: _pressed ? AppMotion.snap : AppMotion.enter,
          child: widget.child,
        ),
      ),
    );
  }
}
