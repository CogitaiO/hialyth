import 'package:material_ui/material_ui.dart';

import 'app_palette.dart';
import 'app_surfaces.dart';

/// Base color palette for a visual theme preset.
///
/// Presets describe raw (untinted) tokens. Accent-derived surfaces are resolved
/// by the theme resolver from the active preset and accent color, keeping
/// screens and widgets free of palette logic.
@immutable
class AppThemePalette {
  const AppThemePalette({
    required this.page,
    required this.raised,
    required this.quiet,
    required this.container,
    required this.containerHigh,
    required this.hover,
    required this.overlay,
    required this.glass,
    required this.videoSurface,
    required this.scrim,
    required this.surfaceSubtle,
    required this.surfaceFaint,
    required this.surfaceDisabled,
    required this.borderFaint,
    required this.borderSubtle,
    required this.borderStrong,
    required this.glassBorderOpacity,
    required this.contentPrimary,
    required this.contentSecondary,
    required this.contentMuted,
    required this.contentSubtle,
    required this.contentDisabled,
    required this.success,
    required this.info,
    required this.warning,
    required this.danger,
    required this.statusPlanned,
    required this.statusWatching,
    required this.statusCompleted,
    required this.statusDropped,
    required this.windowCloseHover,
  });

  /// Hialyth's original dark palette. Values intentionally match
  /// [AppSurfaces] and the legacy [AppThemeExtension.dark] tokens.
  static const AppThemePalette hialyth = AppThemePalette(
    page: AppSurfaces.base,
    raised: AppSurfaces.raised,
    quiet: AppSurfaces.quiet,
    container: AppSurfaces.container,
    containerHigh: AppSurfaces.containerHigh,
    hover: AppSurfaces.hover,
    overlay: AppSurfaces.overlay,
    glass: AppSurfaces.glass,
    videoSurface: AppSurfaces.videoSurface,
    scrim: AppSurfaces.scrim,
    surfaceSubtle: Color(0x0DFFFFFF),
    surfaceFaint: Color(0x08FFFFFF),
    surfaceDisabled: Color(0x33FFFFFF),
    borderFaint: AppSurfaces.borderFaint,
    borderSubtle: AppSurfaces.borderSubtle,
    borderStrong: AppSurfaces.borderStrong,
    glassBorderOpacity: 0.12,
    contentPrimary: AppSurfaces.contentPrimary,
    contentSecondary: AppSurfaces.contentSecondary,
    contentMuted: AppSurfaces.contentMuted,
    contentSubtle: AppSurfaces.contentSecondary,
    contentDisabled: Color(0x33FFFFFF),
    success: AppSurfaces.success,
    info: AppSurfaces.info,
    warning: AppSurfaces.warning,
    danger: AppSurfaces.danger,
    statusPlanned: AppSurfaces.statusPlanned,
    statusWatching: AppSurfaces.statusWatching,
    statusCompleted: AppSurfaces.statusCompleted,
    statusDropped: AppSurfaces.statusDropped,
    windowCloseHover: AppPalette.windowCloseHover,
  );

  /// Tonal dark base palette for the Namida Dark preset. Surfaces step up
  /// from [AppSurfaces.raised] so accent washes tint the full page and cards.
  static const AppThemePalette namida = AppThemePalette(
    page: AppSurfaces.raised,
    raised: AppSurfaces.quiet,
    quiet: AppSurfaces.container,
    container: AppSurfaces.containerHigh,
    containerHigh: AppSurfaces.containerHigh,
    hover: AppSurfaces.hover,
    overlay: AppSurfaces.overlay,
    glass: AppSurfaces.glass,
    videoSurface: AppSurfaces.videoSurface,
    scrim: AppSurfaces.scrim,
    surfaceSubtle: Color(0x0DFFFFFF),
    surfaceFaint: Color(0x08FFFFFF),
    surfaceDisabled: Color(0x33FFFFFF),
    borderFaint: AppSurfaces.borderFaint,
    borderSubtle: AppSurfaces.borderSubtle,
    borderStrong: AppSurfaces.borderStrong,
    glassBorderOpacity: AppSurfaces.glassBorderOpacity,
    contentPrimary: AppSurfaces.contentPrimary,
    contentSecondary: AppSurfaces.contentSecondary,
    contentMuted: AppSurfaces.contentMuted,
    contentSubtle: AppSurfaces.contentSecondary,
    contentDisabled: Color(0x33FFFFFF),
    success: AppSurfaces.success,
    info: AppSurfaces.info,
    warning: AppSurfaces.warning,
    danger: AppSurfaces.danger,
    statusPlanned: AppSurfaces.statusPlanned,
    statusWatching: AppSurfaces.statusWatching,
    statusCompleted: AppSurfaces.statusCompleted,
    statusDropped: AppSurfaces.statusDropped,
    windowCloseHover: AppPalette.windowCloseHover,
  );

  /// Warm charcoal "Zen Linen" dark palette.
  static const AppThemePalette linenDark = AppThemePalette(
    page: Color(0xFF141414),
    raised: Color(0xFF101010),
    quiet: Color(0xFF1C1C1C),
    container: Color(0xFF222222),
    containerHigh: Color(0xFF1C1C1C),
    hover: Color(0xFF363636),
    overlay: Color(0xE6141414),
    glass: Color(0xFF1C1C1C),
    videoSurface: Colors.black,
    scrim: AppSurfaces.scrim,
    surfaceSubtle: Color(0x0DD1CFC0),
    surfaceFaint: Color(0x0AD1CFC0),
    surfaceDisabled: Color(0xFF2A2A2A),
    borderFaint: Color(0x1AD1CFC0),
    borderSubtle: Color(0xFF2C2C2C),
    borderStrong: Color(0xFF5C5A56),
    glassBorderOpacity: AppSurfaces.glassBorderOpacity,
    contentPrimary: Color(0xFFE8E3DA),
    contentSecondary: Color(0xFFD1CFC0),
    contentMuted: Color(0xFF8E8A83),
    contentSubtle: Color(0xFF8E8A83),
    contentDisabled: Color(0xFF5C5A56),
    success: Color(0xFF7ED9A4),
    info: Color(0xFF8EB7E8),
    warning: Color(0xFFE8B65A),
    danger: Color(0xFFF08A7A),
    statusPlanned: Color(0xFFC4B5FD),
    statusWatching: Color(0xFF8EB7E8),
    statusCompleted: Color(0xFF7ED9A4),
    statusDropped: Color(0xFFF08A7A),
    windowCloseHover: AppPalette.windowCloseHover,
  );

  /// Warm paper "Zen Linen" light palette.
  static const AppThemePalette linenLight = AppThemePalette(
    page: Color(0xFFE9E4D8),
    raised: Color(0xFFE3DDCF),
    quiet: Color(0xFFF4EFE4),
    container: Color(0xFFE6E4D7),
    containerHigh: Color(0xFFF4EFE4),
    hover: Color(0xFFD8D2C4),
    overlay: Color(0xE6E9E4D8),
    glass: Color(0xFFF4EFE4),
    videoSurface: Colors.black,
    scrim: AppSurfaces.scrim,
    surfaceSubtle: Color(0x0D1E1E1E),
    surfaceFaint: Color(0x081E1E1E),
    surfaceDisabled: Color(0xFFCFC8B8),
    borderFaint: Color(0x80D2CBBB),
    borderSubtle: Color(0xFFD2CBBB),
    borderStrong: Color(0xFFA89F8F),
    glassBorderOpacity: AppSurfaces.glassBorderOpacityLight,
    contentPrimary: Color(0xFF1E1E1E),
    contentSecondary: Color(0xFF4F4B43),
    contentMuted: Color(0xFF5E5A52),
    contentSubtle: Color(0xFF5E5A52),
    contentDisabled: Color(0xFFA89F8F),
    success: Color(0xFF177245),
    info: Color(0xFF1D5FA8),
    warning: Color(0xFF8A5A00),
    danger: Color(0xFFB91C1C),
    statusPlanned: Color(0xFF6D28D9),
    statusWatching: Color(0xFF1D5FA8),
    statusCompleted: Color(0xFF177245),
    statusDropped: Color(0xFFB91C1C),
    windowCloseHover: AppPalette.windowCloseHover,
  );

  final Color page;
  final Color raised;
  final Color quiet;
  final Color container;
  final Color containerHigh;
  final Color hover;
  final Color overlay;
  final Color glass;
  final Color videoSurface;
  final Color scrim;
  final Color surfaceSubtle;
  final Color surfaceFaint;
  final Color surfaceDisabled;
  final Color borderFaint;
  final Color borderSubtle;
  final Color borderStrong;
  final double glassBorderOpacity;
  final Color contentPrimary;
  final Color contentSecondary;
  final Color contentMuted;
  final Color contentSubtle;
  final Color contentDisabled;
  final Color success;
  final Color info;
  final Color warning;
  final Color danger;
  final Color statusPlanned;
  final Color statusWatching;
  final Color statusCompleted;
  final Color statusDropped;
  final Color windowCloseHover;
}

/// Selectable visual theme definition.
///
/// A preset bundles its base [palette], default/neutral accents, accent preset
/// choices, and the accent-wash weights used to resolve themed surfaces.
/// Screens consume resolved [AppThemeExtension] tokens only; adding or swapping
/// a preset never requires widget-level branching.
@immutable
class AppThemePreset {
  const AppThemePreset({
    required this.id,
    required this.palette,
    required this.defaultAccent,
    required this.neutralAccent,
    required this.accentPresets,
    required this.accentSpectrum,
    this.brightness = Brightness.dark,
    this.pageWash = 0.0,
    this.titleBarWash = .06,
    this.cardWash = .08,
    this.containerWash = .14,
    this.containerHighWash = .20,
    this.hoverWash = .18,
    this.flatSurfaces = false,
    this.useArtworkAccent = true,
    this.useInkPrimaryActions = false,
    this.outlinedSurfaces = false,
  });

  /// Original Hialyth presentation. Kept as the default so existing screens
  /// and goldens remain pixel-identical.
  static const String classicDarkId = 'classicDark';
  static const String namidaDarkId = 'namidaDark';
  static const String linenDarkId = 'linenDark';
  static const String linenLightId = 'linenLight';

  static const AppThemePreset classicDark = AppThemePreset(
    id: classicDarkId,
    palette: AppThemePalette.hialyth,
    defaultAccent: AppPalette.fallbackAccent,
    neutralAccent: AppPalette.neutralAccent,
    accentPresets: AppPalette.accentPresets,
    accentSpectrum: AppPalette.accentSpectrum,
  );

  /// Tonal dark preset inspired by Namida's accent-tinted elevation stack.
  static const AppThemePreset namidaDark = AppThemePreset(
    id: namidaDarkId,
    palette: AppThemePalette.namida,
    defaultAccent: AppPalette.fallbackAccent,
    neutralAccent: AppPalette.neutralAccent,
    accentPresets: AppPalette.accentPresets,
    accentSpectrum: AppPalette.accentSpectrum,
    pageWash: .10,
    titleBarWash: .12,
    cardWash: .14,
    containerWash: .18,
    containerHighWash: .26,
    hoverWash: .28,
  );

  /// Warm charcoal Zen Linen dark preset with flat, unwashed surfaces and
  /// ink primary actions.
  static const AppThemePreset linenDark = AppThemePreset(
    id: linenDarkId,
    palette: AppThemePalette.linenDark,
    defaultAccent: AppPalette.fallbackAccent,
    neutralAccent: AppPalette.neutralAccent,
    accentPresets: AppPalette.accentPresets,
    accentSpectrum: AppPalette.accentSpectrum,
    titleBarWash: 0,
    cardWash: 0,
    containerWash: 0,
    containerHighWash: 0,
    hoverWash: 0,
    flatSurfaces: true,
    useArtworkAccent: false,
    useInkPrimaryActions: true,
    outlinedSurfaces: true,
  );

  /// Warm paper Zen Linen light preset with flat, unwashed surfaces and
  /// ink primary actions.
  static const AppThemePreset linenLight = AppThemePreset(
    id: linenLightId,
    palette: AppThemePalette.linenLight,
    defaultAccent: AppPalette.fallbackAccent,
    neutralAccent: AppPalette.neutralAccent,
    accentPresets: AppPalette.accentPresets,
    accentSpectrum: AppPalette.accentSpectrum,
    brightness: Brightness.light,
    titleBarWash: 0,
    cardWash: 0,
    containerWash: 0,
    containerHighWash: 0,
    hoverWash: 0,
    flatSurfaces: true,
    useArtworkAccent: false,
    useInkPrimaryActions: true,
    outlinedSurfaces: true,
  );

  final String id;
  final AppThemePalette palette;
  final Color defaultAccent;
  final Color neutralAccent;
  final List<Color> accentPresets;
  final List<Color> accentSpectrum;
  final Brightness brightness;
  final double pageWash;
  final double titleBarWash;
  final double cardWash;
  final double containerWash;
  final double containerHighWash;
  final double hoverWash;
  final bool flatSurfaces;
  final bool useArtworkAccent;
  final bool useInkPrimaryActions;
  final bool outlinedSurfaces;
}

/// Registry of built-in visual presets.
///
/// Future presets only need to be added here; theme resolution, A4 preference
/// validation, and accent presets flow from the registered definition.
abstract final class AppThemePresets {
  static const AppThemePreset defaultPreset = AppThemePreset.classicDark;

  static const List<AppThemePreset> builtIn = [
    AppThemePreset.classicDark,
    AppThemePreset.namidaDark,
    AppThemePreset.linenDark,
    AppThemePreset.linenLight,
  ];

  static final List<AppThemePreset> _registered = [];

  /// All available presets: built-in definitions first, then any runtime
  /// registrations added by application extensions or tests.
  static List<AppThemePreset> get values =>
      List.unmodifiable([...builtIn, ..._registered]);

  /// Registers an additional replaceable visual preset.
  static void register(AppThemePreset preset) {
    final id = preset.id.trim();
    if (id.isEmpty || id != preset.id) {
      throw ArgumentError.value(preset.id, 'preset.id', 'must be non-empty');
    }
    if (builtIn.any((item) => item.id == id)) {
      throw ArgumentError.value(id, 'preset.id', 'duplicates a built-in');
    }
    _registered.removeWhere((item) => item.id == id);
    _registered.add(preset);
  }

  static void unregister(String id) {
    _registered.removeWhere((item) => item.id == id);
  }

  static AppThemePreset? tryParse(String? id) {
    final value = id?.trim();
    if (value == null || value.isEmpty) return null;
    for (final preset in values) {
      if (preset.id == value) return preset;
    }
    return null;
  }

  static AppThemePreset resolve(String? id) => tryParse(id) ?? defaultPreset;

  static String normalizeId(String? id) => resolve(id).id;
}
