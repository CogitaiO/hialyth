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
    this.titleBarWash = .06,
    this.cardWash = .08,
    this.containerWash = .14,
    this.containerHighWash = .20,
    this.hoverWash = .18,
  });

  /// Original Hialyth presentation. Kept as the default so existing screens
  /// and goldens remain pixel-identical.
  static const String classicDarkId = 'classicDark';

  static const AppThemePreset classicDark = AppThemePreset(
    id: classicDarkId,
    palette: AppThemePalette.hialyth,
    defaultAccent: AppPalette.fallbackAccent,
    neutralAccent: AppPalette.neutralAccent,
    accentPresets: AppPalette.accentPresets,
    accentSpectrum: AppPalette.accentSpectrum,
  );

  final String id;
  final AppThemePalette palette;
  final Color defaultAccent;
  final Color neutralAccent;
  final List<Color> accentPresets;
  final List<Color> accentSpectrum;
  final Brightness brightness;
  final double titleBarWash;
  final double cardWash;
  final double containerWash;
  final double containerHighWash;
  final double hoverWash;
}

/// Registry of built-in visual presets.
///
/// Future presets only need to be added here; theme resolution, A4 preference
/// validation, and accent presets flow from the registered definition.
abstract final class AppThemePresets {
  static const AppThemePreset defaultPreset = AppThemePreset.classicDark;

  static const List<AppThemePreset> builtIn = [AppThemePreset.classicDark];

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
