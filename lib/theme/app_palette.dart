import 'package:material_ui/material_ui.dart';

import 'app_surfaces.dart';

/// Fixed colors for UI outside the semantic dark theme: accent presets,
/// player markers, and poster effects.
/// Updated to match design contract: Iris fallback, no red in presets.
abstract final class AppPalette {
  /// Fallback accent used when a user/artwork accent is unavailable.
  static const Color fallbackAccent = Color(0xFF8B7CF6);

  /// Neutral accent used for title surfaces without usable poster color.
  static const Color neutralAccent = Color(0xFF8B9195);

  /// Accent presets shown in Settings — curated, no red.
  static const List<Color> accentPresets = [
    // Iris / violet family
    Color(0xFF8B7CF6), // primary Iris
    Color(0xFFA78BFA),
    Color(0xFFC4B5FD),
    Color(0xFFDDD6FE),
    // Blue family
    Color(0xFF60A5FA),
    Color(0xFF93C5FD),
    Color(0xFFBFDBFE),
    Color(0xFFDBEAFE),
    // Teal / cyan family
    Color(0xFF2DD4BF),
    Color(0xFF5EEAD4),
    Color(0xFF99F6E4),
    Color(0xFFCCFBF1),
    // Green family
    Color(0xFF4ADE80),
    Color(0xFF86EFAC),
    Color(0xFFBBF7D0),
    Color(0xFFDCFCE7),
    // Amber / orange family
    Color(0xFFFBBF24),
    Color(0xFFFDE047),
    Color(0xFFFEF08A),
    Color(0xFFFEF9C3),
  ];

  /// Rainbow ring around the custom accent picker (hue sweep).
  static const List<Color> accentSpectrum = [
    Color(0xFFF87171), // red (only in picker spectrum)
    Color(0xFFFBBF24), // amber
    Color(0xFF4ADE80), // green
    Color(0xFF2DD4BF), // teal
    Color(0xFF60A5FA), // blue
    Color(0xFFA78BFA), // violet
    Color(0xFFF87171), // back to red
  ];

  /// Timeline marker for opening/ending intervals — white 80%.
  static const Color skipMarker = Color(0xCCFFFFFF);

  /// Returns black or white according to which gives better WCAG contrast.
  static Color onAccent(Color accent) {
    final luminance = accent.computeLuminance();
    final blackContrast = (luminance + 0.05) / 0.05;
    final whiteContrast = 1.05 / (luminance + 0.05);
    return blackContrast >= whiteContrast ? Colors.black : Colors.white;
  }

  /// Returns an accent tone that stays readable on [background].
  ///
  /// Flat/paper presets use the user's accent for progress, selection and
  /// focus highlights. Accents readable as-is are returned unchanged; lighter
  /// or darker tones are adjusted in HSL until they reach WCAG text contrast
  /// (4.5:1) against [background].
  static Color highlightFor(
    Color accent, {
    required Brightness brightness,
    required Color background,
  }) {
    if (_contrastRatio(accent, background) >= 4.5) return accent;
    final hsl = HSLColor.fromColor(accent);
    if (brightness == Brightness.light) {
      var lightness = hsl.lightness.clamp(0.0, 0.50);
      while (lightness >= 0.0) {
        final candidate = hsl
            .withSaturation(hsl.saturation.clamp(0.0, 0.45))
            .withLightness(lightness)
            .toColor();
        if (_contrastRatio(candidate, background) >= 4.5) return candidate;
        lightness -= 0.01;
      }
      return Colors.black;
    }
    var lightness = hsl.lightness.clamp(0.64, 1.0);
    while (lightness <= 1.0) {
      final candidate = hsl
          .withSaturation(hsl.saturation.clamp(0.0, 0.65))
          .withLightness(lightness)
          .toColor();
      if (_contrastRatio(candidate, background) >= 4.5) return candidate;
      lightness += 0.01;
    }
    return Colors.white;
  }

  static double _contrastRatio(Color a, Color b) {
    final aLuminance = a.computeLuminance();
    final bLuminance = b.computeLuminance();
    final lighter = aLuminance > bLuminance ? aLuminance : bLuminance;
    final darker = aLuminance > bLuminance ? bLuminance : aLuminance;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Status colors — semantic, not accent.
  static const Color statusPlanned = AppSurfaces.statusPlanned;
  static const Color statusWatching = AppSurfaces.statusWatching;
  static const Color statusCompleted = AppSurfaces.statusCompleted;
  static const Color statusDropped = AppSurfaces.statusDropped;

  /// Semantic UI colors.
  static const Color success = AppSurfaces.success;
  static const Color warning = AppSurfaces.warning;
  static const Color danger = AppSurfaces.danger;
  static const Color info = AppSurfaces.info;

  /// Poster-derived ambient glow — 15% opacity.
  static Color posterGlow(Color color) => color.withValues(alpha: 0.15);

  /// Poster-derived ambient shadow — 20% opacity.
  static Color posterShadow(Color color) => color.withValues(alpha: 0.2);

  /// Window close button hover — Windows red.
  static const Color windowCloseHover = Color(0xFFE81123);
}
