import 'package:flutter/material.dart';

/// Lightweight ambient gradient backdrop that smoothly transitions when
/// playback state or theme changes without burning 60fps CPU in the background.
class AnimatedGradientBackground extends StatelessWidget {
  final bool isPlaying;
  final List<Color> colors;
  final Widget? child;

  const AnimatedGradientBackground({
    super.key,
    required this.isPlaying,
    required this.colors,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final baseColors = colors.length >= 2
        ? colors
        : [colors.firstOrNull ?? Colors.black, Colors.black];

    return RepaintBoundary(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeInOut,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: isPlaying ? Alignment.topLeft : Alignment.topCenter,
            end: isPlaying ? Alignment.bottomRight : Alignment.bottomCenter,
            colors: baseColors,
          ),
        ),
        child: child,
      ),
    );
  }
}
