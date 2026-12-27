import 'dart:async';
import 'package:flutter/material.dart';

/// Cycles secondary card metadata smoothly while staying isolated inside a
/// [RepaintBoundary] and honoring reduced-motion preferences.
class RotatingSubtitle extends StatefulWidget {
  final List<String> texts;
  final TextStyle style;

  const RotatingSubtitle({
    super.key,
    required this.texts,
    required this.style,
  });

  @override
  State<RotatingSubtitle> createState() => _RotatingSubtitleState();
}

class _RotatingSubtitleState extends State<RotatingSubtitle> {
  int _currentIndex = 0;
  Timer? _startTimer;
  Timer? _timer;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    _scheduleRotation();
  }

  @override
  void didUpdateWidget(covariant RotatingSubtitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.texts.length != widget.texts.length) {
      _cancelTimers();
      _scheduleRotation();
    }
  }

  void _scheduleRotation() {
    if (widget.texts.length <= 1 || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final delay = (hashCode.abs() % 1000) + 2200;
    _startTimer = Timer(Duration(milliseconds: delay), () {
      if (!mounted || widget.texts.length <= 1) return;
      _timer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (mounted && widget.texts.length > 1) {
          setState(() {
            _currentIndex = (_currentIndex + 1) % widget.texts.length;
          });
        }
      });
    });
  }

  void _cancelTimers() {
    _startTimer?.cancel();
    _timer?.cancel();
    _startTimer = null;
    _timer = null;
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.texts.isEmpty) return const SizedBox.shrink();
    final text = widget.texts[_currentIndex % widget.texts.length];

    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) {
            return Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                if (currentChild != null) currentChild,
              ],
            );
          },
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.25),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: SizedBox(
            key: ValueKey<String>(text),
            width: double.infinity,
            child: Text(
              text,
              style: widget.style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.start,
            ),
          ),
        ),
      ),
    );
  }
}
