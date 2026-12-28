import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/responsive.dart';
import '../core/theme.dart';
import 'pressable_scale.dart';

class ScanButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final bool isBusy;
  final String busyLabel;

  const ScanButton({
    super.key,
    this.onPressed,
    this.isBusy = false,
    this.busyLabel = 'Opening scanner…',
  });

  @override
  State<ScanButton> createState() => _ScanButtonState();
}

class _ScanButtonState extends State<ScanButton>
    with SingleTickerProviderStateMixin {
  AnimationController? _shimmerController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncShimmer();
  }

  @override
  void didUpdateWidget(covariant ScanButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isBusy != oldWidget.isBusy) _syncShimmer();
  }

  void _syncShimmer() {
    if (widget.isBusy && !MediaQuery.disableAnimationsOf(context)) {
      if (_shimmerController?.isAnimating != true) _startShimmer();
    } else {
      _stopShimmer();
    }
  }

  void _startShimmer() {
    _shimmerController ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _shimmerController!.repeat();
  }

  void _stopShimmer() {
    _shimmerController?.stop();
    _shimmerController?.reset();
  }

  @override
  void dispose() {
    _shimmerController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layout = AppLayout.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final isEnabled = widget.onPressed != null && !widget.isBusy;

    return RepaintBoundary(
      child: PressableScale(
        onTap: isEnabled ? widget.onPressed : null,
        pressedScale: 0.975,
        haptic: true,
        child: AnimatedOpacity(
          duration: disableAnimations ? Duration.zero : AppMotion.fast,
          opacity: isEnabled || widget.isBusy ? 1.0 : 0.65,
          child: Container(
            constraints: BoxConstraints(
              minHeight: layout.scanButtonHeight,
              minWidth: double.infinity,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [appAccentSoft, appAccent],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: appAccent.withValues(alpha: 0.22),
                  blurRadius: 18,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.isBusy &&
                    _shimmerController != null &&
                    !disableAnimations)
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _shimmerController!,
                      builder: (context, _) {
                        final x = (_shimmerController!.value * 2.6) - 1.3;
                        return FractionallySizedBox(
                          alignment: Alignment(x, 0),
                          widthFactor: 0.4,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.white.withValues(alpha: 0.0),
                                  Colors.white.withValues(alpha: 0.3),
                                  Colors.white.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Semantics(
                  button: true,
                  enabled: isEnabled,
                  liveRegion: widget.isBusy,
                  excludeSemantics: true,
                  label: widget.isBusy ? widget.busyLabel : 'Scan document',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: AnimatedSwitcher(
                      duration:
                          disableAnimations ? Duration.zero : AppMotion.fast,
                      switchInCurve: AppMotion.enter,
                      switchOutCurve: AppMotion.exit,
                      child: Row(
                        key: ValueKey<String>(
                          widget.isBusy ? widget.busyLabel : 'ready',
                        ),
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.isBusy)
                            const SizedBox(
                              width: 19,
                              height: 19,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.black,
                              ),
                            )
                          else
                            Icon(
                              Icons.document_scanner_rounded,
                              color: Colors.black,
                              size: layout.isCompactHeight ? 22 : 24,
                            ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              widget.isBusy
                                  ? widget.busyLabel
                                  : 'Scan document',
                              softWrap: true,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.spaceGrotesk(
                                fontSize: layout.isCompactHeight ? 17 : 18,
                                fontWeight: FontWeight.w600,
                                color: Colors.black,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
