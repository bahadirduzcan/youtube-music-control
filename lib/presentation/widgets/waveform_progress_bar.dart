import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tactile waveform scrubber with smooth local drag preview so seeking only
/// fires network requests on tap or drag end instead of spamming every frame.
class WaveformProgressBar extends StatefulWidget {
  final double progress;
  final bool isPlaying;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double> onSeek;
  final ValueChanged<double?>? onDragProgressChanged;
  final double height;

  const WaveformProgressBar({
    super.key,
    required this.progress,
    required this.isPlaying,
    this.activeColor = const Color(0xFFFF3B5C),
    this.inactiveColor = const Color(0xFF2C2C2C),
    required this.onSeek,
    this.onDragProgressChanged,
    this.height = 38,
  });

  @override
  State<WaveformProgressBar> createState() => _WaveformProgressBarState();
}

class _WaveformProgressBarState extends State<WaveformProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<double> _barHeights;
  double? _dragProgress;

  static const int _barCount = 44;

  @override
  void initState() {
    super.initState();

    // Organic musical envelope (higher energy near middle, gentle ends)
    final rng = math.Random(17);
    _barHeights = List.generate(_barCount, (index) {
      final norm = index / (_barCount - 1);
      final envelope = 0.55 + 0.45 * math.sin(norm * math.pi);
      final raw = 0.25 + rng.nextDouble() * 0.75;
      return (raw * envelope).clamp(0.18, 0.96);
    });

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );

    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(WaveformProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _fractionForDx(double dx, double width) {
    if (width <= 0) return 0;
    return (dx / width).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveProgress =
        (_dragProgress ?? widget.progress).clamp(0.0, 1.0);

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              HapticFeedback.selectionClick();
              final pct = _fractionForDx(details.localPosition.dx, width);
              widget.onSeek(pct);
            },
            onHorizontalDragStart: (details) {
              HapticFeedback.selectionClick();
              final pct = _fractionForDx(details.localPosition.dx, width);
              setState(() => _dragProgress = pct);
              widget.onDragProgressChanged?.call(pct);
            },
            onHorizontalDragUpdate: (details) {
              final pct = _fractionForDx(details.localPosition.dx, width);
              setState(() => _dragProgress = pct);
              widget.onDragProgressChanged?.call(pct);
            },
            onHorizontalDragEnd: (_) {
              final target = _dragProgress;
              setState(() => _dragProgress = null);
              widget.onDragProgressChanged?.call(null);
              if (target != null) {
                widget.onSeek(target);
              }
            },
            onHorizontalDragCancel: () {
              setState(() => _dragProgress = null);
              widget.onDragProgressChanged?.call(null);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  return CustomPaint(
                    size: Size(width, widget.height),
                    painter: _WaveformPainter(
                      barHeights: _barHeights,
                      progress: effectiveProgress,
                      isPlaying: widget.isPlaying,
                      isDragging: _dragProgress != null,
                      activeColor: widget.activeColor,
                      inactiveColor: widget.inactiveColor,
                      animationValue: _controller.value,
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> barHeights;
  final double progress;
  final bool isPlaying;
  final bool isDragging;
  final Color activeColor;
  final Color inactiveColor;
  final double animationValue;

  const _WaveformPainter({
    required this.barHeights,
    required this.progress,
    required this.isPlaying,
    required this.isDragging,
    required this.activeColor,
    required this.inactiveColor,
    required this.animationValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final barCount = barHeights.length;
    const gap = 2.5;
    final barWidth = ((size.width - gap * (barCount - 1)) / barCount)
        .clamp(2.0, 6.0);
    final totalDrawWidth = barCount * barWidth + (barCount - 1) * gap;
    final startX = (size.width - totalDrawWidth) / 2;
    final maxBarHeight = size.height;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.fill;
    final inactivePaint = Paint()
      ..color = inactiveColor
      ..style = PaintingStyle.fill;

    for (int i = 0; i < barCount; i++) {
      final barX = startX + i * (barWidth + gap);
      final barCenter = (barX + barWidth / 2) / size.width;
      final isActive = barCenter <= progress;

      var heightMultiplier = barHeights[i];
      if (isPlaying && !isDragging) {
        final wave =
            math.sin(animationValue * 2 * math.pi + i * 0.35) * 0.06;
        heightMultiplier = (heightMultiplier + wave).clamp(0.18, 1.0);
      }

      final barHeight = maxBarHeight * heightMultiplier;
      final y = (size.height - barHeight) / 2;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(barX, y, barWidth, barHeight),
        Radius.circular(barWidth / 2),
      );

      canvas.drawRRect(rrect, isActive ? activePaint : inactivePaint);
    }

    // Playhead indicator needle when scrubbing
    if (isDragging) {
      final needleX = (progress * size.width).clamp(2.0, size.width - 2.0);
      final needlePaint = Paint()
        ..color = activeColor
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(needleX, 0),
        Offset(needleX, size.height),
        needlePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.isDragging != isDragging ||
        oldDelegate.animationValue != animationValue ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor;
  }
}
