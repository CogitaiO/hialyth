import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_palette.dart';
import 'app_surfaces.dart';
import 'app_theme_extension.dart';
import 'app_theme_preset.dart';
import 'app_typography.dart';

/// Centralized Material theme builder. Standard Material components use
/// semantic ColorScheme, AppThemeExtension, and component themes. App-specific
/// widgets should use the same semantic tokens instead of raw color literals.
abstract final class AppTheme {
  /// Resolves a preset with an optional accent override (defaults to the
  /// preset's default accent). This is the single entry point for app themes.
  static ThemeData forPreset(AppThemePreset preset, {Color? accent}) {
    return _resolve(
      preset: preset,
      accent: accent ?? preset.defaultAccent,
      kind: AppThemeKind.app,
    );
  }

  /// Resolves the A4 appearance selection: a persisted preset id plus accent.
  /// Unknown or stale preset ids fall back to [AppThemePresets.defaultPreset].
  static ThemeData forSelection({
    required String presetId,
    required Color accent,
  }) => forPreset(AppThemePresets.resolve(presetId), accent: accent);

  /// Builds the app theme with the given accent color using [preset]
  /// (defaults to [AppThemePresets.defaultPreset]).
  static ThemeData dark({Color? accent, AppThemePreset? preset}) {
    final resolved = preset ?? AppThemePresets.defaultPreset;
    return _resolve(
      preset: resolved,
      accent: accent ?? resolved.defaultAccent,
      kind: AppThemeKind.app,
    );
  }

  /// Builds the tonal Namida dark theme.
  static ThemeData namidaDark({Color? accent}) =>
      forPreset(AppThemePreset.namidaDark, accent: accent);

  /// Builds the warm charcoal Zen Linen dark theme.
  static ThemeData linenDark({Color? accent}) =>
      forPreset(AppThemePreset.linenDark, accent: accent);

  /// Builds the warm paper Zen Linen light theme.
  static ThemeData linenLight({Color? accent}) =>
      forPreset(AppThemePreset.linenLight, accent: accent);

  /// Neutral theme for title surfaces without usable poster color.
  static ThemeData neutral({AppThemePreset? preset}) {
    final resolved = preset ?? AppThemePresets.defaultPreset;
    return _resolve(
      preset: resolved,
      accent: resolved.neutralAccent,
      kind: AppThemeKind.neutral,
    );
  }

  /// Theme for title-scoped surfaces: poster color when available, otherwise
  /// the neutral fallback. The platform is copied by [forArtworkContext].
  static ThemeData artwork(Color? artworkColor, {AppThemePreset? preset}) {
    final resolved = preset ?? AppThemePresets.defaultPreset;
    if (artworkColor == null) return neutral(preset: resolved);
    return _resolve(
      preset: resolved,
      accent: artworkColor,
      kind: AppThemeKind.artwork,
      artworkColor: artworkColor,
    );
  }

  /// Resolves a dark theme for video playback chrome so overlays stay legible
  /// over dark video even when a light visual preset is active.
  static ThemeData forDarkPlayerContext(BuildContext context) {
    final host = Theme.of(context);
    if (host.brightness == Brightness.dark) return host;
    final tokens = host.extension<AppThemeExtension>();
    final fallback =
        AppThemePresets.tryParse(AppThemePreset.linenDarkId) ??
        AppThemePresets.defaultPreset;
    return forPreset(
      fallback,
      accent: tokens?.accent ?? fallback.defaultAccent,
    ).copyWith(platform: host.platform);
  }

  /// Resolves and preserves the host platform and active preset for local
  /// title themes. Presets with [AppThemePreset.useArtworkAccent] disabled keep
  /// the host theme rather than overriding the user's accent from the poster.
  static ThemeData forArtworkContext(
    BuildContext context,
    Color? artworkColor,
  ) {
    final host = Theme.of(context);
    final preset =
        host.extension<AppThemeExtension>()?.preset ??
        AppThemePresets.defaultPreset;
    if (!preset.useArtworkAccent) {
      return host.copyWith(platform: host.platform);
    }
    return artwork(
      artworkColor,
      preset: preset,
    ).copyWith(platform: host.platform);
  }

  static ThemeData _resolve({
    required AppThemePreset preset,
    required Color accent,
    required AppThemeKind kind,
    Color? artworkColor,
  }) {
    final base = AppThemeExtension.fromPalette(
      preset.palette,
      preset: preset,
      kind: kind,
      accent: accent,
      artworkColor: artworkColor,
    );
    Color wash(Color surface, double strength) =>
        strength <= 0 || preset.flatSurfaces
        ? surface
        : AppSurfaces.artworkWash(accent, surface, strength: strength);
    final extension = base.copyWith(
      pageSurface: wash(base.pageSurface, preset.pageWash),
      titleBarSurface: wash(base.titleBarSurface, preset.titleBarWash),
      cardSurface: wash(base.cardSurface, preset.cardWash),
      container: wash(base.container, preset.containerWash),
      containerHigh: wash(base.containerHigh, preset.containerHighWash),
      hover: wash(base.hover, preset.hoverWash),
    );
    final scheme = _buildColorScheme(accent, preset.brightness, extension);

    return ThemeData(
      brightness: preset.brightness,
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      colorScheme: scheme,
      scaffoldBackgroundColor: extension.pageSurface,
      extensions: [extension],
      textTheme: AppTypography.textTheme(scheme),
      // Font families are baked into TextTheme styles; set here as fallback.
      fontFamily: 'Inter',
      fontFamilyFallback: const ['JetBrainsMono', 'Roboto'],

      // ── Component themes ──

      // Buttons
      elevatedButtonTheme: _elevatedButtonTheme(scheme, extension),
      filledButtonTheme: _filledButtonTheme(scheme, extension),
      outlinedButtonTheme: _outlinedButtonTheme(scheme, extension),
      textButtonTheme: _textButtonTheme(scheme, extension),

      // Cards
      cardTheme: _cardTheme(scheme, extension),

      // Dialogs
      dialogTheme: _dialogTheme(scheme, extension),

      // Menus
      menuTheme: _menuTheme(scheme, extension),
      popupMenuTheme: _popupMenuTheme(scheme, extension),
      menuButtonTheme: MenuButtonThemeData(
        style: ButtonStyle(
          animationDuration: AppMotion.medium,
          padding: WidgetStateProperty.all(
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.focused)
                ? scheme.primaryContainer
                : Colors.transparent,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          animationDuration: AppMotion.medium,
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.primary
                : extension.textSecondary,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.primaryContainer
                : Colors.transparent,
          ),
        ),
      ),

      // Chips
      chipTheme: _chipTheme(scheme, extension),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          if (!states.contains(WidgetState.selected)) {
            return extension.textMuted;
          }
          if (extension.preset.flatSurfaces) {
            return extension.preset.brightness == Brightness.light
                ? extension.cardSurface
                : extension.pageSurface;
          }
          return extension.accentInk;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          if (!states.contains(WidgetState.selected)) {
            return extension.container;
          }
          if (extension.preset.flatSurfaces) return scheme.primary;
          return extension.controlSurfaceOn(extension.containerHigh);
        }),
      ),

      // Sliders
      sliderTheme: _sliderTheme(scheme, extension),

      // Tooltips
      tooltipTheme: _tooltipTheme(scheme, extension),

      // Inputs
      inputDecorationTheme: _inputDecorationTheme(scheme, extension),

      // Snackbars
      snackBarTheme: _snackBarTheme(scheme, extension),

      // Tabs
      tabBarTheme: _tabBarTheme(scheme, extension),

      // Dividers
      dividerTheme: _dividerTheme(extension),

      // List tiles
      listTileTheme: _listTileTheme(scheme, extension),

      // Icons
      iconTheme: IconThemeData(color: extension.textSecondary, size: 20),

      // App bar (for any legacy MaterialAppBar usage)
      appBarTheme: AppBarTheme(
        backgroundColor: extension.titleBarSurface,
        foregroundColor: extension.textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.titleLarge.copyWith(
          color: extension.textPrimary,
        ),
        iconTheme: IconThemeData(color: extension.textPrimary),
        actionsIconTheme: IconThemeData(color: extension.textPrimary),
      ),

      // Bottom sheets
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: extension.containerHigh,
        modalBackgroundColor: extension.containerHigh,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
        elevation: 0,
      ),

      // Navigation rail (for future medium breakpoint)
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: extension.titleBarSurface,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(
          color: scheme.onPrimaryContainer,
          size: 24,
        ),
        unselectedIconTheme: IconThemeData(
          color: extension.textSubtle,
          size: 24,
        ),
        selectedLabelTextStyle: AppTypography.label.copyWith(
          color: scheme.onPrimaryContainer,
        ),
        unselectedLabelTextStyle: AppTypography.label.copyWith(
          color: extension.textSubtle,
        ),
        labelType: NavigationRailLabelType.all,
      ),

      // Page transitions
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: AppMotion.pageTransitionsBuilder(),
          TargetPlatform.linux: AppMotion.pageTransitionsBuilder(),
          TargetPlatform.macOS: AppMotion.pageTransitionsBuilder(),
          TargetPlatform.android: AppMotion.pageTransitionsBuilder(),
          TargetPlatform.iOS: AppMotion.pageTransitionsBuilder(),
        },
      ),

      // Visual density — comfortable by default
      visualDensity: VisualDensity.standard,

      // Material tap target size
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // ColorScheme construction
  // ──────────────────────────────────────────────────────────────

  static ColorScheme _buildColorScheme(
    Color accent,
    Brightness brightness,
    AppThemeExtension surfaces,
  ) {
    final palette = surfaces.preset.palette;
    final flat = surfaces.preset.flatSurfaces;
    final highlightBackground = brightness == Brightness.light
        ? surfaces.titleBarSurface
        : surfaces.container;
    final primary = flat || brightness == Brightness.light
        ? AppPalette.highlightFor(
            accent,
            brightness: brightness,
            background: highlightBackground,
          )
        : accent;
    final onPrimary = AppPalette.onAccent(primary);
    final action = surfaces.preset.useInkPrimaryActions
        ? (brightness == Brightness.light
              ? const Color(0xFF2E2E2E)
              : const Color(0xFFD1CFC0))
        : primary;
    final onAction = surfaces.preset.useInkPrimaryActions
        ? (brightness == Brightness.light
              ? const Color(0xFFE6E4D7)
              : const Color(0xFF363636))
        : onPrimary;

    return ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primary.withValues(alpha: 0.16),
      onPrimaryContainer: surfaces.textPrimary,
      secondary: action,
      onSecondary: onAction,
      secondaryContainer: primary.withValues(alpha: 0.12),
      onSecondaryContainer: surfaces.textPrimary,
      tertiary: primary,
      onTertiary: onPrimary,
      tertiaryContainer: primary.withValues(alpha: 0.16),
      onTertiaryContainer: surfaces.textPrimary,
      surface: surfaces.pageSurface,
      onSurface: surfaces.textPrimary,
      surfaceContainer: surfaces.container,
      surfaceContainerLow: surfaces.cardSurface,
      surfaceContainerLowest: surfaces.pageSurface,
      surfaceContainerHigh: surfaces.containerHigh,
      surfaceContainerHighest: surfaces.hover,
      onSurfaceVariant: brightness == Brightness.light
          ? surfaces.textSecondary
          : surfaces.textMuted,
      outline: palette.borderSubtle,
      outlineVariant: palette.borderFaint,
      shadow: Colors.black,
      scrim: palette.scrim,
      surfaceTint: Colors.transparent,
      inverseSurface: brightness == Brightness.dark
          ? surfaces.textPrimary
          : const Color(0xFF2E2E2E),
      onInverseSurface: brightness == Brightness.dark
          ? const Color(0xFF1E1E1E)
          : const Color(0xFFE6E4D7),
      inversePrimary: primary,
      error: palette.danger,
      onError: AppPalette.onAccent(palette.danger),
      errorContainer: palette.danger.withValues(alpha: 0.16),
      onErrorContainer: palette.danger,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Component theme builders
  // ──────────────────────────────────────────────────────────────

  static Color _actionBackground(ColorScheme scheme, AppThemeExtension ext) {
    if (!ext.preset.useInkPrimaryActions) return scheme.primary;
    return ext.preset.brightness == Brightness.light
        ? const Color(0xFF2E2E2E)
        : const Color(0xFFD1CFC0);
  }

  static Color _actionForeground(ColorScheme scheme, AppThemeExtension ext) {
    if (!ext.preset.useInkPrimaryActions) return scheme.onPrimary;
    return ext.preset.brightness == Brightness.light
        ? const Color(0xFFE6E4D7)
        : const Color(0xFF363636);
  }

  static ElevatedButtonThemeData _elevatedButtonTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final action = _actionBackground(scheme, ext);
    final onAction = _actionForeground(scheme, ext);
    return ElevatedButtonThemeData(
      style: ButtonStyle(
        animationDuration: AppMotion.medium,
        minimumSize: WidgetStateProperty.all(const Size(88, 40)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 16),
        ),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ext.surfaceDisabled;
          if (states.contains(WidgetState.hovered)) {
            return action.withValues(alpha: 0.9);
          }
          if (states.contains(WidgetState.focused)) {
            return action.withValues(alpha: 0.95);
          }
          if (states.contains(WidgetState.pressed)) {
            return action.withValues(alpha: 1.0);
          }
          return action;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ext.textDisabled;
          return onAction;
        }),
        overlayColor: WidgetStateProperty.all(onAction.withValues(alpha: 0.12)),
        elevation: WidgetStateProperty.all(0),
        shadowColor: WidgetStateProperty.all(Colors.transparent),
        side: WidgetStateProperty.all(BorderSide.none),
        textStyle: WidgetStateProperty.all(AppTypography.label),
      ),
    );
  }

  static FilledButtonThemeData _filledButtonTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final action = _actionBackground(scheme, ext);
    final onAction = _actionForeground(scheme, ext);
    return FilledButtonThemeData(
      style: ButtonStyle(
        animationDuration: AppMotion.medium,
        minimumSize: WidgetStateProperty.all(const Size(88, 40)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 16),
        ),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ext.surfaceDisabled;
          if (states.contains(WidgetState.hovered)) {
            return action.withValues(alpha: 0.9);
          }
          if (states.contains(WidgetState.focused)) {
            return action.withValues(alpha: 0.95);
          }
          if (states.contains(WidgetState.pressed)) {
            return action.withValues(alpha: 1.0);
          }
          return action;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ext.textDisabled;
          return onAction;
        }),
        overlayColor: WidgetStateProperty.all(onAction.withValues(alpha: 0.12)),
        elevation: WidgetStateProperty.all(0),
        textStyle: WidgetStateProperty.all(AppTypography.label),
      ),
    );
  }

  static OutlinedButtonThemeData _outlinedButtonTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final action = _actionBackground(scheme, ext);
    return OutlinedButtonThemeData(
      style: ButtonStyle(
        animationDuration: AppMotion.medium,
        minimumSize: WidgetStateProperty.all(const Size(88, 40)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 16),
        ),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ext.textDisabled;
          return action;
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered)) {
            return scheme.primaryContainer;
          }
          if (states.contains(WidgetState.focused)) {
            return scheme.primaryContainer;
          }
          if (states.contains(WidgetState.pressed)) {
            return scheme.primaryContainer.withValues(alpha: 0.8);
          }
          return Colors.transparent;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return BorderSide(color: ext.borderSubtle);
          }
          if (states.contains(WidgetState.hovered)) {
            return BorderSide(color: scheme.primary, width: 1.5);
          }
          if (states.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.primary, width: 2);
          }
          return BorderSide(color: ext.borderStrong);
        }),
        overlayColor: WidgetStateProperty.all(
          scheme.primary.withValues(alpha: 0.12),
        ),
        textStyle: WidgetStateProperty.all(AppTypography.label),
      ),
    );
  }

  static TextButtonThemeData _textButtonTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final action = _actionBackground(scheme, ext);
    return TextButtonThemeData(
      style: ButtonStyle(
        animationDuration: AppMotion.medium,
        minimumSize: WidgetStateProperty.all(const Size(64, 36)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 12),
        ),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ext.textDisabled;
          return action;
        }),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered)) {
            return scheme.primaryContainer;
          }
          if (states.contains(WidgetState.focused)) {
            return scheme.primaryContainer;
          }
          if (states.contains(WidgetState.pressed)) {
            return scheme.primaryContainer.withValues(alpha: 0.8);
          }
          return Colors.transparent;
        }),
        overlayColor: WidgetStateProperty.all(
          scheme.primary.withValues(alpha: 0.12),
        ),
        textStyle: WidgetStateProperty.all(AppTypography.label),
      ),
    );
  }

  static CardThemeData _cardTheme(ColorScheme scheme, AppThemeExtension ext) {
    final outlined = ext.preset.outlinedSurfaces;
    return CardThemeData(
      color: ext.cardSurface,
      surfaceTintColor: Colors.transparent,
      elevation: outlined ? 0 : 2,
      shadowColor: AppShadows.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: outlined ? BorderSide(color: ext.borderSubtle) : BorderSide.none,
      ),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
    );
  }

  static DialogThemeData _dialogTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final outlined = ext.preset.outlinedSurfaces;
    return DialogThemeData(
      backgroundColor: ext.containerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: outlined ? 0 : 2,
      shadowColor: AppShadows.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.dialog),
        side: outlined ? BorderSide(color: ext.borderSubtle) : BorderSide.none,
      ),
      titleTextStyle: AppTypography.titleLarge.copyWith(color: ext.textPrimary),
      contentTextStyle: AppTypography.body.copyWith(color: ext.textSecondary),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      alignment: Alignment.center,
    );
  }

  static MenuThemeData _menuTheme(ColorScheme scheme, AppThemeExtension ext) {
    final outlined = ext.preset.outlinedSurfaces;
    return MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStateProperty.all(ext.containerHigh),
        surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
        elevation: WidgetStateProperty.all(outlined ? 0 : 2),
        shadowColor: WidgetStateProperty.all(AppShadows.color),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            side: BorderSide(color: ext.borderSubtle),
          ),
        ),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(vertical: 8),
        ),
        maximumSize: WidgetStateProperty.all(const Size(320, double.infinity)),
      ),
    );
  }

  static PopupMenuThemeData _popupMenuTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final outlined = ext.preset.outlinedSurfaces;
    return PopupMenuThemeData(
      color: ext.containerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: outlined ? 0 : 2,
      shadowColor: AppShadows.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: BorderSide(color: ext.borderSubtle),
      ),
      textStyle: AppTypography.body.copyWith(color: ext.textPrimary),
      // labelTextStyle: WidgetStateProperty.all(AppTypography.label.copyWith(color: scheme.primary)),
      iconColor: ext.textSecondary,
      mouseCursor: WidgetStateProperty.all(SystemMouseCursors.click),
    );
  }

  static ChipThemeData _chipTheme(ColorScheme scheme, AppThemeExtension ext) {
    return ChipThemeData(
      backgroundColor: ext.container,
      disabledColor: ext.surfaceDisabled,
      selectedColor: ext.controlSurfaceOn(ext.cardSurface),
      secondarySelectedColor: ext.controlSurfaceOn(ext.cardSurface),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
      labelStyle: AppTypography.label.copyWith(color: ext.textPrimary),
      secondaryLabelStyle: AppTypography.label.copyWith(color: ext.accentInk),
      brightness: ext.preset.brightness,
      elevation: 0,
      shadowColor: Colors.transparent,
      pressElevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.chip),
        side: BorderSide(color: ext.borderSubtle),
      ),
      selectedShadowColor: Colors.transparent,
      showCheckmark: false,
    );
  }

  static SliderThemeData _sliderTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    return SliderThemeData(
      activeTrackColor: scheme.primary,
      inactiveTrackColor: ext.borderSubtle,
      thumbColor: scheme.primary,
      overlayColor: scheme.primary.withValues(alpha: 0.16),
      valueIndicatorColor: scheme.primary,
      valueIndicatorTextStyle: AppTypography.monoSmall.copyWith(
        color: scheme.onPrimary,
      ),
      activeTickMarkColor: scheme.primary,
      inactiveTickMarkColor: ext.borderSubtle,
      trackHeight: 2,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 0),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      valueIndicatorShape: const PaddleSliderValueIndicatorShape(),
      showValueIndicator: ShowValueIndicator.onlyForDiscrete,
      rangeThumbShape: const RoundRangeSliderThumbShape(enabledThumbRadius: 0),
      // rangeTickMarkShape: const RoundRangeTickMarkShape(), // Not available in this Flutter version
      rangeValueIndicatorShape: const PaddleRangeSliderValueIndicatorShape(),
    );
  }

  static TooltipThemeData _tooltipTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    return TooltipThemeData(
      decoration: BoxDecoration(
        color: ext.surfaceTooltip,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: ext.borderSubtle),
      ),
      textStyle: AppTypography.caption.copyWith(color: ext.textPrimary),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      verticalOffset: 8,
      preferBelow: true,
      excludeFromSemantics: false,
      waitDuration: const Duration(milliseconds: 300),
      showDuration: const Duration(seconds: 4),
    );
  }

  static InputDecorationThemeData _inputDecorationTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    OutlineInputBorder outline(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.input),
          borderSide: BorderSide(color: color, width: width),
        );

    return InputDecorationThemeData(
      filled: true,
      fillColor: ext.container,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      isDense: true,
      hintStyle: AppTypography.body.copyWith(color: ext.textMuted),
      labelStyle: AppTypography.body.copyWith(color: ext.textSecondary),
      floatingLabelStyle: AppTypography.label.copyWith(color: scheme.primary),
      helperStyle: AppTypography.caption.copyWith(color: ext.textMuted),
      errorStyle: AppTypography.caption.copyWith(color: scheme.error),
      enabledBorder: outline(ext.borderSubtle),
      focusedBorder: outline(scheme.primary, width: 2),
      disabledBorder: outline(ext.borderFaint),
      errorBorder: outline(scheme.error),
      focusedErrorBorder: outline(scheme.error, width: 2),
      prefixIconColor: ext.textMuted,
      suffixIconColor: ext.textMuted,
    );
  }

  static SnackBarThemeData _snackBarTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    final outlined = ext.preset.outlinedSurfaces;
    return SnackBarThemeData(
      backgroundColor: ext.containerHigh,
      contentTextStyle: AppTypography.body.copyWith(color: ext.textPrimary),
      actionTextColor: scheme.primary,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: outlined ? BorderSide(color: ext.borderSubtle) : BorderSide.none,
      ),
      elevation: 0,
      showCloseIcon: true,
      closeIconColor: ext.textMuted,
      dismissDirection: DismissDirection.horizontal,
    );
  }

  static TabBarThemeData _tabBarTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    return TabBarThemeData(
      labelColor: scheme.primary,
      unselectedLabelColor: ext.textMuted,
      indicatorColor: scheme.primary,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: Colors.transparent,
      labelStyle: AppTypography.label,
      unselectedLabelStyle: AppTypography.label,
      overlayColor: WidgetStateProperty.all(scheme.primaryContainer),
      splashFactory: NoSplash.splashFactory,
      tabAlignment: TabAlignment.start,
    );
  }

  static DividerThemeData _dividerTheme(AppThemeExtension ext) {
    return DividerThemeData(
      color: ext.borderFaint,
      thickness: 1,
      space: 1,
      indent: 0,
      endIndent: 0,
    );
  }

  static ListTileThemeData _listTileTheme(
    ColorScheme scheme,
    AppThemeExtension ext,
  ) {
    return ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      tileColor: Colors.transparent,
      selectedTileColor: scheme.primaryContainer,
      selectedColor: scheme.onPrimaryContainer,
      iconColor: ext.textMuted,
      textColor: ext.textPrimary,
      titleTextStyle: AppTypography.title.copyWith(color: ext.textPrimary),
      subtitleTextStyle: AppTypography.bodySmall.copyWith(
        color: ext.textSecondary,
      ),
      leadingAndTrailingTextStyle: AppTypography.bodySmall.copyWith(
        color: ext.textMuted,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      horizontalTitleGap: 16,
      minVerticalPadding: 8,
    );
  }
}
