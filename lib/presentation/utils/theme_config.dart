import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../domain/entities/app_theme.dart';

/// Unified design token system across Studio Light, Studio Dark, and Cosmic themes.
class ThemeConfig {
  final AppTheme theme;

  const ThemeConfig(this.theme);

  bool get isDark => theme != AppTheme.light;

  /// Background gradient colors
  List<Color> get backgroundGradient {
    switch (theme) {
      case AppTheme.light:
        return const [
          Color(0xFFF7F5F0),
          Color(0xFFF1EEE8),
          Color(0xFFEAE5DD),
          Color(0xFFF4F1EB),
        ];
      case AppTheme.dark:
        return const [
          Color(0xFF0C0C10),
          Color(0xFF14141A),
          Color(0xFF1B1720),
          Color(0xFF0E0E13),
        ];
      case AppTheme.cosmic:
        return const [
          Color(0xFF090B1A),
          Color(0xFF12142B),
          Color(0xFF1C1738),
          Color(0xFF0B0D1F),
        ];
    }
  }

  /// Primary accent color
  Color get primaryColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFD61F4B);
      case AppTheme.dark:
        return const Color(0xFFFF3B5C);
      case AppTheme.cosmic:
        return const Color(0xFF5CE1E6);
    }
  }

  /// Guaranteed high-contrast foreground color for text/icons placed on [primaryColor].
  Color get onPrimaryColor {
    switch (theme) {
      case AppTheme.light:
        return Colors.white;
      case AppTheme.dark:
        return Colors.white;
      case AppTheme.cosmic:
        return const Color(0xFF07111A);
    }
  }

  /// Secondary accent color
  Color get secondaryColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFF6B4EFF);
      case AppTheme.dark:
        return const Color(0xFFFF8A65);
      case AppTheme.cosmic:
        return const Color(0xFF9E7BFF);
    }
  }

  /// Tertiary accent color
  Color get tertiaryColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFC62828);
      case AppTheme.dark:
        return const Color(0xFFEF5350);
      case AppTheme.cosmic:
        return const Color(0xFFFF5C8A);
    }
  }

  /// Connected / positive status color
  Color get successColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFF1B9E56);
      case AppTheme.dark:
        return const Color(0xFF2ED573);
      case AppTheme.cosmic:
        return const Color(0xFF34D399);
    }
  }

  /// Warning / reconnecting status color
  Color get warningColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFD97706);
      case AppTheme.dark:
        return const Color(0xFFFBBF24);
      case AppTheme.cosmic:
        return const Color(0xFFFBBF24);
    }
  }

  /// Primary text color
  Color get textPrimaryColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFF151519);
      case AppTheme.dark:
        return const Color(0xFFF5F5F7);
      case AppTheme.cosmic:
        return const Color(0xFFF3F5FF);
    }
  }

  /// Secondary muted text color
  Color get textSecondaryColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFF5D5D6A);
      case AppTheme.dark:
        return const Color(0xFF9C9CA8);
      case AppTheme.cosmic:
        return const Color(0xFF9EA5C4);
    }
  }

  /// Solid surface color for elevated cards and bottom sheets
  Color get surfaceColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFFFFFFF);
      case AppTheme.dark:
        return const Color(0xFF17171F);
      case AppTheme.cosmic:
        return const Color(0xFF14172E);
    }
  }

  /// Translucent card background
  Color get cardColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFFFFFFF).withValues(alpha: 0.90);
      case AppTheme.dark:
        return const Color(0xFF1D1D26).withValues(alpha: 0.78);
      case AppTheme.cosmic:
        return const Color(0xFF1A1E3A).withValues(alpha: 0.78);
    }
  }

  /// Subtle hairline border for cards and inputs
  Color get cardBorderColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFF151519).withValues(alpha: 0.08);
      case AppTheme.dark:
        return Colors.white.withValues(alpha: 0.08);
      case AppTheme.cosmic:
        return const Color(0xFF8B9CFF).withValues(alpha: 0.16);
    }
  }

  /// Subtle fill for icon buttons and input fields
  Color get inputFillColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFF3F1EC);
      case AppTheme.dark:
        return Colors.white.withValues(alpha: 0.05);
      case AppTheme.cosmic:
        return Colors.white.withValues(alpha: 0.06);
    }
  }

  /// Primary Play/Pause button background and foreground
  Color get playButtonBg {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFF151519);
      case AppTheme.dark:
        return const Color(0xFFF5F5F7);
      case AppTheme.cosmic:
        return const Color(0xFFF3F5FF);
    }
  }

  Color get playButtonFg {
    switch (theme) {
      case AppTheme.light:
        return Colors.white;
      case AppTheme.dark:
        return const Color(0xFF0C0C10);
      case AppTheme.cosmic:
        return const Color(0xFF090B1A);
    }
  }

  /// Whether to render ambient blurred album art behind the player
  bool get useAlbumArtBlur => theme != AppTheme.light;

  /// Progress bar & theme swatch gradient
  List<Color> get progressGradient {
    switch (theme) {
      case AppTheme.light:
        return const [
          Color(0xFFD61F4B),
          Color(0xFF6B4EFF),
        ];
      case AppTheme.dark:
        return const [
          Color(0xFFFF3B5C),
          Color(0xFFFF8A65),
        ];
      case AppTheme.cosmic:
        return const [
          Color(0xFF5CE1E6),
          Color(0xFF9E7BFF),
        ];
    }
  }

  /// Overlay / dialog / sheet background color
  Color get overlayBackgroundColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFFFFFFF);
      case AppTheme.dark:
        return const Color(0xFF1A1A23);
      case AppTheme.cosmic:
        return const Color(0xFF151830);
    }
  }

  /// Error / danger color
  Color get errorColor {
    switch (theme) {
      case AppTheme.light:
        return const Color(0xFFC62828);
      case AppTheme.dark:
        return const Color(0xFFFF5252);
      case AppTheme.cosmic:
        return const Color(0xFFFF5C8A);
    }
  }

  /// Soft elevation shadow appropriate for the current theme
  List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
          blurRadius: isDark ? 24 : 18,
          offset: const Offset(0, 8),
        ),
      ];

  static final Map<FontWeight, TextStyle> _displayBaseCache = {};
  static final Map<FontWeight, TextStyle> _bodyBaseCache = {};

  static TextStyle _baseDisplay(FontWeight weight) =>
      _displayBaseCache.putIfAbsent(
        weight,
        () => GoogleFonts.spaceGrotesk(fontWeight: weight),
      );

  static TextStyle _baseBody(FontWeight weight) => _bodyBaseCache.putIfAbsent(
        weight,
        () => GoogleFonts.inter(fontWeight: weight),
      );

  /// Typography helpers (cached Space Grotesk display + Inter body)
  TextStyle displayStyle({
    double fontSize = 22,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
    double? height,
  }) {
    return _baseDisplay(fontWeight).copyWith(
      fontSize: fontSize,
      color: color ?? textPrimaryColor,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  TextStyle bodyStyle({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.w400,
    Color? color,
    double? height,
  }) {
    return _baseBody(fontWeight).copyWith(
      fontSize: fontSize,
      color: color ?? textPrimaryColor,
      height: height,
    );
  }

  TextStyle tabularStyle({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
  }) {
    return _baseDisplay(fontWeight).copyWith(
      fontSize: fontSize,
      color: color ?? textSecondaryColor,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Builds a consistent, legible floating SnackBar.
  SnackBar buildSnackBar({
    required String message,
    IconData? icon,
    bool isError = false,
    bool isSuccess = false,
    Duration duration = const Duration(seconds: 3),
  }) {
    final accent = isError
        ? errorColor
        : (isSuccess ? successColor : primaryColor);
    return SnackBar(
      content: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: accent, size: 18),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              message,
              style: bodyStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: textPrimaryColor,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      backgroundColor: overlayBackgroundColor,
      behavior: SnackBarBehavior.floating,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent.withValues(alpha: 0.45)),
      ),
      duration: duration,
    );
  }
}
