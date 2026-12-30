import 'package:material_ui/material_ui.dart';

import 'app_palette.dart';
import 'app_surfaces.dart';
import 'app_theme_preset.dart';

/// Resolution context for a theme instance.
enum AppThemeKind { app, neutral, artwork }

@immutable
class AppThemeExtension extends ThemeExtension<AppThemeExtension> {
  const AppThemeExtension({
    required this.pageSurface,
    required this.titleBarSurface,
    required this.cardSurface,
    required this.container,
    required this.containerHigh,
    required this.hover,
    required this.surfaceSubtle,
    required this.surfaceFaint,
    required this.surfaceHover,
    required this.surfaceDisabled,
    required this.surfaceTooltip,
    required this.surfaceOverlay,
    required this.glass,
    required this.videoSurface,
    required this.borderFaint,
    required this.borderSubtle,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.textSubtle,
    required this.textDisabled,
    required this.success,
    required this.info,
    required this.warning,
    required this.danger,
    required this.destructive,
    required this.statusPlanned,
    required this.statusWatching,
    required this.statusCompleted,
    required this.statusDropped,
    required this.windowCloseHover,
    this.preset = AppThemePresets.defaultPreset,
    this.kind = AppThemeKind.app,
    this.accent = AppPalette.fallbackAccent,
    this.artworkColor,
  });

  /// Builds base tokens from a [palette] before accent washes are applied.
  factory AppThemeExtension.fromPalette(
    AppThemePalette palette, {
    AppThemePreset? preset,
    AppThemeKind kind = AppThemeKind.app,
    Color? accent,
    Color? artworkColor,
  }) {
    final resolvedPreset = preset ?? AppThemePresets.defaultPreset;
    return AppThemeExtension(
      pageSurface: palette.page,
      titleBarSurface: palette.raised,
      cardSurface: palette.quiet,
      container: palette.container,
      containerHigh: palette.containerHigh,
      hover: palette.hover,
      surfaceSubtle: palette.surfaceSubtle,
      surfaceFaint: palette.surfaceFaint,
      surfaceHover: palette.hover,
      surfaceDisabled: palette.surfaceDisabled,
      surfaceTooltip: palette.page,
      surfaceOverlay: palette.overlay,
      glass: palette.glass,
      videoSurface: palette.videoSurface,
      borderFaint: palette.borderFaint,
      borderSubtle: palette.borderSubtle,
      borderStrong: palette.borderStrong,
      textPrimary: palette.contentPrimary,
      textSecondary: palette.contentSecondary,
      textMuted: palette.contentMuted,
      textSubtle: palette.contentSubtle,
      textDisabled: palette.contentDisabled,
      success: palette.success,
      info: palette.info,
      warning: palette.warning,
      danger: palette.danger,
      destructive: palette.danger,
      statusPlanned: palette.statusPlanned,
      statusWatching: palette.statusWatching,
      statusCompleted: palette.statusCompleted,
      statusDropped: palette.statusDropped,
      windowCloseHover: palette.windowCloseHover,
      preset: resolvedPreset,
      kind: kind,
      accent: accent ?? resolvedPreset.defaultAccent,
      artworkColor: artworkColor,
    );
  }

  /// Dark theme using design contract tokens.
  /// All values are compile-time constants.
  const AppThemeExtension.dark()
    : pageSurface = AppSurfaces.base, // AppSurfaces.base
      titleBarSurface = AppSurfaces.raised, // AppSurfaces.raised
      cardSurface = AppSurfaces.quiet,
      container = AppSurfaces.container, // AppSurfaces.container
      containerHigh = AppSurfaces.containerHigh, // AppSurfaces.containerHigh
      hover = AppSurfaces.hover,
      surfaceSubtle = const Color(0x0DFFFFFF), // white 0.05
      surfaceFaint = const Color(0x08FFFFFF), // white 0.03
      surfaceHover = AppSurfaces.hover,
      surfaceDisabled = const Color(0x33FFFFFF), // white 0.2
      surfaceTooltip = AppSurfaces.base, // AppSurfaces.base
      surfaceOverlay = AppSurfaces.overlay, // AppSurfaces.overlay 0.88
      glass = AppSurfaces.glass, // AppSurfaces.glass 0.55
      videoSurface = Colors.black, // AppSurfaces.videoSurface
      borderFaint = AppSurfaces.borderFaint, // white 0.1
      borderSubtle = AppSurfaces.borderSubtle, // AppSurfaces.borderSubtle
      borderStrong = AppSurfaces.borderStrong, // AppSurfaces.borderStrong
      textPrimary = AppSurfaces.contentPrimary, // AppSurfaces.contentPrimary
      textSecondary =
          AppSurfaces.contentSecondary, // AppSurfaces.contentSecondary
      textMuted = AppSurfaces.contentMuted, // AppSurfaces.contentMuted
      textSubtle = AppSurfaces.contentSecondary, // white 0.38
      textDisabled = const Color(0x33FFFFFF), // white 0.2
      success = AppPalette.success, // 0xFF4ADE80
      info = AppPalette.info, // 0xFF60A5FA
      warning = AppPalette.warning, // 0xFFFBBF24
      danger = AppPalette.danger, // 0xFFF87171
      destructive = AppPalette.danger, // alias
      statusPlanned = AppPalette.statusPlanned, // 0xFFC4B5FD
      statusWatching = AppPalette.statusWatching, // 0xFF7DB7FF
      statusCompleted = AppPalette.statusCompleted, // 0xFF6EE7B7
      statusDropped = AppPalette.statusDropped, // 0xFFFCA5A5
      windowCloseHover = AppPalette.windowCloseHover, // 0xFFE81123
      preset = AppThemePresets.defaultPreset,
      kind = AppThemeKind.app,
      accent = AppPalette.fallbackAccent,
      artworkColor = null;

  final Color pageSurface;
  final Color titleBarSurface;
  final Color cardSurface;
  final Color container;
  final Color containerHigh;
  final Color hover;
  final Color surfaceSubtle;
  final Color surfaceFaint;
  final Color surfaceHover;
  final Color surfaceDisabled;
  final Color surfaceTooltip;
  final Color surfaceOverlay;
  final Color glass;
  final Color videoSurface;
  final Color borderFaint;
  final Color borderSubtle;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color textSubtle;
  final Color textDisabled;
  final Color success;
  final Color info;
  final Color warning;
  final Color danger;
  final Color destructive;
  final Color statusPlanned;
  final Color statusWatching;
  final Color statusCompleted;
  final Color statusDropped;
  final Color windowCloseHover;

  /// Visual preset that resolved this theme.
  final AppThemePreset preset;

  /// Whether this theme was resolved for global chrome, a neutral title
  /// surface, or an artwork-tinted title surface.
  final AppThemeKind kind;

  /// Accent used for this theme: the app accent, neutral fallback, or the
  /// resolved poster/cover color for artwork contexts.
  final Color accent;

  /// Resolved artwork color for artwork contexts; null for app/neutral themes.
  final Color? artworkColor;

  List<Color> get accentPresets => preset.accentPresets;
  List<Color> get accentSpectrum => preset.accentSpectrum;

  Color get onAccent => AppPalette.onAccent(accent);
  Color get accentInk => accentInkFor(accent);
  Color get accentContainer => accent.withValues(alpha: 0.16);
  Color get accentContainerSoft => accent.withValues(alpha: 0.12);

  Color accentInkFor(Color artwork) {
    if (preset.flatSurfaces || preset.brightness == Brightness.light) {
      final background = preset.brightness == Brightness.light
          ? preset.palette.raised
          : preset.palette.container;
      return AppPalette.highlightFor(
        artwork,
        brightness: preset.brightness,
        background: background,
      );
    }
    return AppSurfaces.accentInk(artwork);
  }

  Color onAccentFor(Color color) => AppPalette.onAccent(color);

  /// Lifts [surface] with [artwork]'s hue using the active preset's base
  /// surface vocabulary, or keeps [surface] flat when the preset disables
  /// artwork washes.
  Color artworkWash(Color artwork, Color surface, {double strength = .36}) =>
      preset.flatSurfaces
      ? surface
      : AppSurfaces.artworkWash(artwork, surface, strength: strength);

  Color controlSurfaceOn(Color surface, {Color? color}) {
    if (preset.flatSurfaces) {
      return Color.alphaBlend(
        accentInkFor(color ?? accent).withValues(alpha: 0.14),
        surface,
      );
    }
    return AppSurfaces.artworkWash(color ?? accent, surface, strength: .31);
  }

  Color artworkMenu({Color? color}) => preset.flatSurfaces
      ? preset.palette.containerHigh
      : AppSurfaces.artworkWash(
          color ?? accent,
          preset.palette.containerHigh,
          strength: .19,
        );

  /// Resolved semantic surfaces derived from the active preset and accent.
  Color get menuSurface => artworkMenu();
  Color get selectedSurface => controlSurfaceOn(container);
  Color get selectedCardSurface => controlSurfaceOn(cardSurface);
  Color get selectedContainerHighSurface => controlSurfaceOn(containerHigh);
  Color get detailsChipSurface => preset.flatSurfaces
      ? preset.palette.container
      : artworkWash(accent, preset.palette.quiet, strength: .12);
  Color get quietSelectionSurface =>
      controlSurfaceOn(preset.palette.quiet, color: accent);
  Color get brandSurface => artworkWash(accent, containerHigh, strength: .38);
  Color get drawerSelectedSurface => preset.flatSurfaces
      ? controlSurfaceOn(containerHigh)
      : Color.alphaBlend(accent.withValues(alpha: .28), containerHigh);
  Color get backdropWash => artworkWash(accent, pageSurface, strength: .31);

  /// Glass surface composed with the scrim, before opacity reduction.
  Color get glassFill =>
      preset.flatSurfaces && preset.brightness == Brightness.light
      ? glass
      : Color.alphaBlend(preset.palette.scrim, glass).withValues(alpha: .80);

  /// Border color for a non-opaque glass surface.
  Color get glassBorder =>
      (preset.brightness == Brightness.dark ? Colors.white : Colors.black)
          .withValues(alpha: preset.palette.glassBorderOpacity);

  /// Scrim for video overlays.
  Color scrim(double opacity) => Colors.black.withValues(alpha: opacity);

  @override
  AppThemeExtension copyWith({
    Color? pageSurface,
    Color? titleBarSurface,
    Color? cardSurface,
    Color? container,
    Color? containerHigh,
    Color? hover,
    Color? surfaceSubtle,
    Color? surfaceFaint,
    Color? surfaceHover,
    Color? surfaceDisabled,
    Color? surfaceTooltip,
    Color? surfaceOverlay,
    Color? glass,
    Color? videoSurface,
    Color? borderFaint,
    Color? borderSubtle,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? textSubtle,
    Color? textDisabled,
    Color? success,
    Color? info,
    Color? warning,
    Color? danger,
    Color? destructive,
    Color? statusPlanned,
    Color? statusWatching,
    Color? statusCompleted,
    Color? statusDropped,
    Color? windowCloseHover,
    AppThemePreset? preset,
    AppThemeKind? kind,
    Color? accent,
    Color? artworkColor,
  }) {
    return AppThemeExtension(
      pageSurface: pageSurface ?? this.pageSurface,
      titleBarSurface: titleBarSurface ?? this.titleBarSurface,
      cardSurface: cardSurface ?? this.cardSurface,
      container: container ?? this.container,
      containerHigh: containerHigh ?? this.containerHigh,
      hover: hover ?? this.hover,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      surfaceFaint: surfaceFaint ?? this.surfaceFaint,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceDisabled: surfaceDisabled ?? this.surfaceDisabled,
      surfaceTooltip: surfaceTooltip ?? this.surfaceTooltip,
      surfaceOverlay: surfaceOverlay ?? this.surfaceOverlay,
      glass: glass ?? this.glass,
      videoSurface: videoSurface ?? this.videoSurface,
      borderFaint: borderFaint ?? this.borderFaint,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      textSubtle: textSubtle ?? this.textSubtle,
      textDisabled: textDisabled ?? this.textDisabled,
      success: success ?? this.success,
      info: info ?? this.info,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      destructive: destructive ?? this.destructive,
      statusPlanned: statusPlanned ?? this.statusPlanned,
      statusWatching: statusWatching ?? this.statusWatching,
      statusCompleted: statusCompleted ?? this.statusCompleted,
      statusDropped: statusDropped ?? this.statusDropped,
      windowCloseHover: windowCloseHover ?? this.windowCloseHover,
      preset: preset ?? this.preset,
      kind: kind ?? this.kind,
      accent: accent ?? this.accent,
      artworkColor: artworkColor ?? this.artworkColor,
    );
  }

  @override
  AppThemeExtension lerp(
    covariant ThemeExtension<AppThemeExtension>? other,
    double t,
  ) {
    if (other is! AppThemeExtension) return this;

    return AppThemeExtension(
      pageSurface: Color.lerp(pageSurface, other.pageSurface, t)!,
      titleBarSurface: Color.lerp(titleBarSurface, other.titleBarSurface, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      container: Color.lerp(container, other.container, t)!,
      containerHigh: Color.lerp(containerHigh, other.containerHigh, t)!,
      hover: Color.lerp(hover, other.hover, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      surfaceFaint: Color.lerp(surfaceFaint, other.surfaceFaint, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceDisabled: Color.lerp(surfaceDisabled, other.surfaceDisabled, t)!,
      surfaceTooltip: Color.lerp(surfaceTooltip, other.surfaceTooltip, t)!,
      surfaceOverlay: Color.lerp(surfaceOverlay, other.surfaceOverlay, t)!,
      glass: Color.lerp(glass, other.glass, t)!,
      videoSurface: Color.lerp(videoSurface, other.videoSurface, t)!,
      borderFaint: Color.lerp(borderFaint, other.borderFaint, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textSubtle: Color.lerp(textSubtle, other.textSubtle, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
      success: Color.lerp(success, other.success, t)!,
      info: Color.lerp(info, other.info, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      statusPlanned: Color.lerp(statusPlanned, other.statusPlanned, t)!,
      statusWatching: Color.lerp(statusWatching, other.statusWatching, t)!,
      statusCompleted: Color.lerp(statusCompleted, other.statusCompleted, t)!,
      statusDropped: Color.lerp(statusDropped, other.statusDropped, t)!,
      windowCloseHover: Color.lerp(
        windowCloseHover,
        other.windowCloseHover,
        t,
      )!,
      preset: t < .5 ? preset : other.preset,
      kind: t < .5 ? kind : other.kind,
      accent: Color.lerp(accent, other.accent, t)!,
      artworkColor: Color.lerp(artworkColor, other.artworkColor, t),
    );
  }
}

extension AppThemeExtensionContext on BuildContext {
  AppThemeExtension get appTheme =>
      Theme.of(this).extension<AppThemeExtension>()!;
}

extension AppThemeDataExtension on ThemeData {
  AppThemeExtension get appTheme => extension<AppThemeExtension>()!;
}

/// Shared spacing scale. Base unit 4px.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double s6 = 6;
  static const double xs = 8;
  static const double s10 = 10;
  static const double sm = 12;
  static const double s14 = 14;
  static const double md = 16;
  static const double s20 = 20;
  static const double lg = 24;
  static const double xl = 32;
  static const double s40 = 40;
  static const double s48 = 48;
  static const double s50 = 50;
  static const double s64 = 64;
}

/// Shared corner radii.
abstract final class AppRadii {
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double card = 14;
  static const double input = 14;
  static const double chip = 10;
  static const double xl = 16;
  static const double dialog = 24;
  static const double xxl = 24;
  static const double sheet = 28;
  static const double pill = 999;
}
