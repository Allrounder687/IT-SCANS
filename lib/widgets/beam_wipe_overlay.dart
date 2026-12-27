import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme.dart';

/// Fast, non-blocking optical scanner beam reveal on cold start (~420ms).
/// Uses `IgnorePointer` so touch input works immediately and skips entirely
/// when reduced motion is enabled.
class BeamWipeOverlay extends StatefulWidget {
  final Widget child;

  const BeamWipeOverlay({super.key, required this.child});

  @override
  State<BeamWipeOverlay> createState() => _BeamWipeOverlayState();
}

class _BeamWipeOverlayState extends State<BeamWipeOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  bool _animationComplete = false;
  bool _started = false;
  Timer? _hapticTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.beam,
    );
    _progress = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.enter,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _animationComplete = true);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    if (MediaQuery.disableAnimationsOf(context)) {
      _animationComplete = true;
      return;
    }

    unawaited(_controller.forward());
    _hapticTimer = Timer(const Duration(milliseconds: 210), () {
      if (mounted) unawaited(HapticFeedback.lightImpact());
    });
  }

  @override
  void dispose() {
    _hapticTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_animationComplete) {
      return widget.child;
    }

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _progress,
                builder: (context, _) {
                  final screenHeight = MediaQuery.sizeOf(context).height;
                  final t = _progress.value;
                  final beamY = t * screenHeight;
                  final fade = (1.0 - t).clamp(0.0, 1.0);
                  const trailHeight = 84.0;

                  return Stack(
                    children: [
                      // Subtle trailing amber optical wash above the beam line.
                      Positioned(
                        top: math.max(0.0, beamY - trailHeight),
                        left: 0,
                        right: 0,
                        height: math.min(trailHeight, beamY),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                appAccent.withValues(alpha: 0.0),
                                appAccent.withValues(alpha: 0.16 * fade),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Unscanned curtain below the leading beam edge.
                      Positioned(
                        top: beamY,
                        left: 0,
                        right: 0,
                        height: math.max(0.0, screenHeight - beamY),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: appBackground,
                            border: Border(
                              top: BorderSide(
                                color: appAccent.withValues(
                                  alpha: (0.4 + 0.6 * fade).clamp(0.0, 1.0),
                                ),
                                width: 2.5,
                              ),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: appAccent.withValues(alpha: 0.35 * fade),
                                blurRadius: 16.0,
                                spreadRadius: 1.0,
                                offset: const Offset(0, -3),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
