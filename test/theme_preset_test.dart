import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:nekaido_pre/theme/app_palette.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/theme/app_theme_preset.dart';
import 'package:nekaido_pre/widgets/artwork_theme_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _customPalette = AppThemePalette(
  page: Color(0xFF040506),
  raised: Color(0xFF101214),
  quiet: Color(0xFF17191B),
  container: Color(0xFF202325),
  containerHigh: Color(0xFF2A2E31),
  hover: Color(0xFF3A3F43),
  overlay: Color(0xE6080A0C),
  glass: Color(0x8C101418),
  videoSurface: Colors.black,
  scrim: Color(0x59000000),
  surfaceSubtle: Color(0x0DFFFFFF),
  surfaceFaint: Color(0x08FFFFFF),
  surfaceDisabled: Color(0x33FFFFFF),
  borderFaint: Color(0x1AFFFFFF),
  borderSubtle: Color(0xFF2D3134),
  borderStrong: Color(0xFF60676C),
  glassBorderOpacity: 0.14,
  contentPrimary: Color(0xFFF4F1EA),
  contentSecondary: Color(0xFFCAC5BA),
  contentMuted: Color(0xFFA8A398),
  contentSubtle: Color(0xFFCAC5BA),
  contentDisabled: Color(0x33FFFFFF),
  success: Color(0xFF4ADE80),
  info: Color(0xFF60A5FA),
  warning: Color(0xFFFBBF24),
  danger: Color(0xFFF87171),
  statusPlanned: Color(0xFFC4B5FD),
  statusWatching: Color(0xFF7DB7FF),
  statusCompleted: Color(0xFF6EE7B7),
  statusDropped: Color(0xFFFCA5A5),
  windowCloseHover: Color(0xFFE81123),
);

const _customPreset = AppThemePreset(
  id: 'testPreset',
  palette: _customPalette,
  defaultAccent: Color(0xFF22C55E),
  neutralAccent: Color(0xFF9CA3AF),
  accentPresets: [Color(0xFF22C55E), Color(0xFF38BDF8)],
  accentSpectrum: [Color(0xFFF87171), Color(0xFF22C55E)],
  titleBarWash: .10,
  cardWash: .12,
  containerWash: .18,
  containerHighWash: .24,
  hoverWash: .22,
);

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final high = l1 > l2 ? l1 : l2;
  final low = l1 > l2 ? l2 : l1;
  return (high + .05) / (low + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => AppThemePresets.unregister(_customPreset.id));

  test('preset registry resolves ids and supports extensions safely', () {
    expect(AppThemePresets.defaultPreset.id, 'classicDark');
    expect(AppThemePresets.resolve(null), AppThemePresets.defaultPreset);
    expect(AppThemePresets.resolve(''), AppThemePresets.defaultPreset);
    expect(AppThemePresets.resolve('missing'), AppThemePresets.defaultPreset);
    expect(
      AppThemePresets.tryParse('classicDark'),
      AppThemePresets.defaultPreset,
    );
    expect(AppThemePresets.normalizeId('missing'), 'classicDark');

    AppThemePresets.register(_customPreset);
    expect(AppThemePresets.tryParse('testPreset'), _customPreset);
    expect(AppThemePresets.resolve('testPreset'), _customPreset);
    expect(AppThemePresets.values, contains(_customPreset));
    expect(
      () => AppThemePresets.register(AppThemePreset.classicDark),
      throwsArgumentError,
    );
    expect(
      () => AppThemePresets.register(
        const AppThemePreset(
          id: '',
          palette: _customPalette,
          defaultAccent: Colors.teal,
          neutralAccent: Colors.grey,
          accentPresets: [],
          accentSpectrum: [],
        ),
      ),
      throwsArgumentError,
    );

    AppThemePresets.unregister('testPreset');
    expect(
      AppThemePresets.resolve('testPreset'),
      AppThemePresets.defaultPreset,
    );
  });

  test('resolves app, neutral and artwork themes from one preset', () {
    const accent = Color(0xFF38BDF8);
    final app = AppTheme.forPreset(_customPreset, accent: accent);
    expect(app.brightness, Brightness.dark);
    expect(app.appTheme.preset, _customPreset);
    expect(app.appTheme.kind, AppThemeKind.app);
    expect(app.appTheme.accent, accent);
    expect(app.appTheme.artworkColor, isNull);
    expect(app.colorScheme.primary, accent);
    expect(app.scaffoldBackgroundColor, _customPalette.page);
    expect(
      app.appTheme.titleBarSurface,
      AppSurfaces.artworkWash(accent, _customPalette.raised, strength: .10),
    );
    expect(
      app.appTheme.cardSurface,
      AppSurfaces.artworkWash(accent, _customPalette.quiet, strength: .12),
    );
    expect(
      app.appTheme.container,
      AppSurfaces.artworkWash(accent, _customPalette.container, strength: .18),
    );
    expect(
      app.appTheme.containerHigh,
      AppSurfaces.artworkWash(
        accent,
        _customPalette.containerHigh,
        strength: .24,
      ),
    );
    expect(
      app.appTheme.hover,
      AppSurfaces.artworkWash(accent, _customPalette.hover, strength: .22),
    );
    expect(
      app.appTheme.menuSurface,
      AppSurfaces.artworkWash(
        accent,
        _customPalette.containerHigh,
        strength: .19,
      ),
    );
    expect(app.popupMenuTheme.color, app.appTheme.containerHigh);
    expect(app.dialogTheme.backgroundColor, app.appTheme.containerHigh);
    expect(app.bottomSheetTheme.backgroundColor, app.appTheme.containerHigh);
    expect(app.appTheme.glassBorder, Colors.white.withValues(alpha: .14));

    final defaultAccent = AppTheme.forPreset(_customPreset);
    expect(defaultAccent.colorScheme.primary, _customPreset.defaultAccent);
    expect(defaultAccent.appTheme.accent, _customPreset.defaultAccent);

    final neutral = AppTheme.neutral(preset: _customPreset);
    expect(neutral.appTheme.preset, _customPreset);
    expect(neutral.appTheme.kind, AppThemeKind.neutral);
    expect(neutral.appTheme.accent, _customPreset.neutralAccent);
    expect(neutral.appTheme.artworkColor, isNull);
    expect(neutral.colorScheme.primary, _customPreset.neutralAccent);
    expect(neutral.scaffoldBackgroundColor, _customPalette.page);

    const poster = Color(0xFFD9383A);
    final artwork = AppTheme.artwork(poster, preset: _customPreset);
    expect(artwork.appTheme.preset, _customPreset);
    expect(artwork.appTheme.kind, AppThemeKind.artwork);
    expect(artwork.appTheme.accent, poster);
    expect(artwork.appTheme.artworkColor, poster);
    expect(artwork.colorScheme.primary, poster);
    expect(
      artwork.appTheme.containerHigh,
      AppSurfaces.artworkWash(
        poster,
        _customPalette.containerHigh,
        strength: .24,
      ),
    );

    final neutralFallback = AppTheme.artwork(null, preset: _customPreset);
    expect(neutralFallback.appTheme.kind, AppThemeKind.neutral);
    expect(neutralFallback.appTheme.accent, _customPreset.neutralAccent);
    expect(neutralFallback.appTheme.artworkColor, isNull);
  });

  test('default preset preserves legacy accent-derived surface recipes', () {
    const accent = Color(0xFF2DD4BF);
    final theme = AppTheme.dark(accent: accent);
    final tokens = theme.appTheme;
    final base = AppThemeExtension.dark();
    expect(tokens.menuSurface, AppSurfaces.artworkMenu(accent));
    expect(
      tokens.selectedSurface,
      AppSurfaces.controlSurface(accent, tokens.container),
    );
    expect(
      tokens.selectedCardSurface,
      AppSurfaces.controlSurface(accent, tokens.cardSurface),
    );
    expect(
      tokens.selectedContainerHighSurface,
      AppSurfaces.controlSurface(accent, tokens.containerHigh),
    );
    expect(
      tokens.detailsChipSurface,
      AppSurfaces.artworkWash(accent, AppSurfaces.quiet, strength: .12),
    );
    expect(
      tokens.quietSelectionSurface,
      AppSurfaces.controlSurface(accent, AppSurfaces.quiet),
    );
    expect(
      tokens.brandSurface,
      AppSurfaces.artworkWash(accent, tokens.containerHigh, strength: .38),
    );
    expect(
      tokens.drawerSelectedSurface,
      Color.alphaBlend(accent.withValues(alpha: .28), tokens.containerHigh),
    );
    expect(
      tokens.backdropWash,
      AppSurfaces.artworkWash(accent, base.pageSurface, strength: .31),
    );
    expect(
      tokens.glassFill,
      Color.alphaBlend(AppSurfaces.scrim, base.glass).withValues(alpha: .80),
    );
    expect(tokens.glassBorder, Colors.white.withValues(alpha: .12));
  });

  test('selection resolves unknown preset ids to the default preset', () {
    const accent = Color(0xFF2DD4BF);
    final selected = AppTheme.forSelection(presetId: 'unknown', accent: accent);
    final expected = AppTheme.dark(accent: accent);
    expect(selected.appTheme.preset, AppThemePresets.defaultPreset);
    expect(selected.appTheme.accent, accent);
    expect(selected.scaffoldBackgroundColor, expected.scaffoldBackgroundColor);
    expect(selected.appTheme.containerHigh, expected.appTheme.containerHigh);
  });

  test('dark, neutral and artwork themes preserve invariant contrast', () {
    for (final theme in [
      AppTheme.forPreset(AppThemePresets.defaultPreset),
      AppTheme.neutral(),
      AppTheme.artwork(const Color(0xFFD9383A)),
    ]) {
      expect(theme.scaffoldBackgroundColor, Colors.black);
      expect(theme.appTheme.textPrimary, AppSurfaces.contentPrimary);
      expect(theme.appTheme.textSecondary, AppSurfaces.contentSecondary);
      expect(theme.popupMenuTheme.color, theme.appTheme.containerHigh);
      expect(
        theme.bottomSheetTheme.backgroundColor,
        theme.appTheme.containerHigh,
      );
      expect(theme.dialogTheme.backgroundColor, theme.appTheme.containerHigh);
      expect(
        theme.appTheme.container.computeLuminance(),
        greaterThan(theme.appTheme.cardSurface.computeLuminance()),
      );
      expect(
        theme.appTheme.containerHigh.computeLuminance(),
        greaterThan(theme.appTheme.container.computeLuminance()),
      );
      expect(
        _contrast(theme.appTheme.textPrimary, theme.appTheme.containerHigh),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        theme.appTheme.glassFill,
        Color.alphaBlend(
          AppSurfaces.scrim,
          theme.appTheme.glass,
        ).withValues(alpha: .80),
      );
      expect(theme.appTheme.glassBorder, Colors.white.withValues(alpha: .12));
    }

    final neutral = AppTheme.neutral();
    final posterTheme = AppTheme.artwork(const Color(0xFFD9383A));
    expect(neutral.appTheme.accent, AppPalette.neutralAccent);
    expect(neutral.appTheme.accent, isNot(posterTheme.appTheme.accent));
    expect(neutral.appTheme.artworkColor, isNull);
    expect(posterTheme.appTheme.artworkColor, const Color(0xFFD9383A));
    expect(
      posterTheme.appTheme.containerHigh,
      isNot(neutral.appTheme.containerHigh),
    );
  });

  testWidgets('artwork context inherits the active preset and platform', (
    tester,
  ) async {
    late ThemeData resolved;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forPreset(
          _customPreset,
          accent: const Color(0xFF38BDF8),
        ).copyWith(platform: TargetPlatform.android),
        home: Builder(
          builder: (context) {
            resolved = AppTheme.forArtworkContext(
              context,
              const Color(0xFFD9383A),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(resolved.platform, TargetPlatform.android);
    expect(resolved.appTheme.preset, _customPreset);
    expect(resolved.appTheme.kind, AppThemeKind.artwork);
    expect(resolved.appTheme.accent, const Color(0xFFD9383A));
    expect(resolved.appTheme.artworkColor, const Color(0xFFD9383A));
    expect(resolved.scaffoldBackgroundColor, _customPalette.page);
  });

  testWidgets('A4 settings switch, persist and reset registered presets', (
    tester,
  ) async {
    AppThemePresets.register(_customPreset);
    SharedPreferences.setMockInitialValues({
      PreferencesStore.themePresetKey: 'testPreset',
      PreferencesStore.accentColorKey: 0xFF38BDF8,
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(settingsProvider).themePreset, _customPreset);

    late BuildContext themeContext;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            final settings = ref.watch(settingsProvider);
            return MaterialApp(
              theme: AppTheme.forSelection(
                presetId: settings.themePresetId,
                accent: Color(settings.accentColorValue),
              ),
              home: Builder(
                builder: (context) {
                  themeContext = context;
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(Theme.of(themeContext).appTheme.preset, _customPreset);
    expect(Theme.of(themeContext).scaffoldBackgroundColor, _customPalette.page);
    expect(Theme.of(themeContext).appTheme.accent, const Color(0xFF38BDF8));

    container
        .read(settingsProvider.notifier)
        .updateThemePreset(AppThemePresets.defaultPreset.id);
    await tester.pumpAndSettle();
    expect(prefs.getString(PreferencesStore.themePresetKey), 'classicDark');
    expect(container.read(settingsProvider).themePresetId, 'classicDark');
    expect(
      Theme.of(themeContext).appTheme.preset,
      AppThemePresets.defaultPreset,
    );
    expect(Theme.of(themeContext).scaffoldBackgroundColor, Colors.black);

    await prefs.setString(PreferencesStore.themePresetKey, 'unknown');
    expect(
      PreferencesStore(prefs).readThemePresetId(),
      PreferencesStore.defaultThemePresetId,
    );

    container.read(settingsProvider.notifier).updateThemePreset('testPreset');
    expect(container.read(settingsProvider).themePreset, _customPreset);
    await PreferencesStore(prefs).resetCategory(PreferenceCategory.appearance);
    container.invalidate(settingsProvider);
    await tester.pumpAndSettle();
    expect(prefs.containsKey(PreferencesStore.themePresetKey), isFalse);
    expect(
      container.read(settingsProvider).themePresetId,
      PreferencesStore.defaultThemePresetId,
    );
    expect(
      Theme.of(themeContext).appTheme.preset,
      AppThemePresets.defaultPreset,
    );
  });

  test('built-in U1.5 presets register cleanly with classicDark default', () {
    expect(AppThemePresets.defaultPreset, AppThemePreset.classicDark);
    expect(AppThemePresets.builtIn.map((item) => item.id).toList(), [
      'classicDark',
      'namidaDark',
      'linenDark',
      'linenLight',
    ]);
    expect(AppThemePresets.resolve('namidaDark'), AppThemePreset.namidaDark);
    expect(AppThemePresets.resolve('linenDark'), AppThemePreset.linenDark);
    expect(AppThemePresets.resolve('linenLight'), AppThemePreset.linenLight);
  });

  test('namidaDark tints full surface stack while preserving contrast', () {
    final teal = AppTheme.namidaDark(accent: Colors.teal);
    final purple = AppTheme.namidaDark(accent: Colors.purple);
    expect(teal.brightness, Brightness.dark);
    expect(teal.appTheme.preset, AppThemePreset.namidaDark);
    expect(teal.appTheme.pageSurface, isNot(purple.appTheme.pageSurface));
    expect(teal.appTheme.cardSurface, isNot(purple.appTheme.cardSurface));

    for (final accent in AppPalette.accentPresets) {
      final theme = AppTheme.namidaDark(accent: accent);
      final tokens = theme.appTheme;
      expect(
        tokens.titleBarSurface.computeLuminance(),
        greaterThan(tokens.pageSurface.computeLuminance()),
      );
      expect(
        tokens.cardSurface.computeLuminance(),
        greaterThan(tokens.titleBarSurface.computeLuminance()),
      );
      expect(
        tokens.container.computeLuminance(),
        greaterThan(tokens.cardSurface.computeLuminance()),
      );
      expect(
        tokens.containerHigh.computeLuminance(),
        greaterThan(tokens.container.computeLuminance()),
      );
      expect(
        _contrast(tokens.textPrimary, tokens.containerHigh),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(tokens.textSecondary, tokens.containerHigh),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets('linenDark stays flat charcoal with contrast-safe accents', (
    tester,
  ) async {
    final teal = AppTheme.linenDark(accent: Colors.teal);
    final yellow = AppTheme.linenDark(accent: const Color(0xFFFEF9C3));
    expect(teal.brightness, Brightness.dark);
    expect(teal.scaffoldBackgroundColor, const Color(0xFF141414));
    expect(yellow.scaffoldBackgroundColor, const Color(0xFF141414));
    expect(teal.appTheme.cardSurface, yellow.appTheme.cardSurface);
    expect(
      teal.appTheme.artworkWash(Colors.red, teal.appTheme.pageSurface),
      teal.appTheme.pageSurface,
    );
    expect(teal.cardTheme.elevation, 0);
    expect(teal.dialogTheme.elevation, 0);
    expect(
      teal.elevatedButtonTheme.style!.backgroundColor!.resolve({}),
      const Color(0xFFD1CFC0),
    );
    expect(
      teal.elevatedButtonTheme.style!.foregroundColor!.resolve({}),
      const Color(0xFF363636),
    );

    for (final accent in AppPalette.accentPresets) {
      final theme = AppTheme.linenDark(accent: accent);
      final tokens = theme.appTheme;
      expect(
        _contrast(theme.colorScheme.primary, tokens.container),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(tokens.accentInk, tokens.container),
        greaterThanOrEqualTo(4.5),
      );
      for (final states in [
        <WidgetState>{},
        {WidgetState.selected},
      ]) {
        final thumb = theme.switchTheme.thumbColor!.resolve(states)!;
        final track = theme.switchTheme.trackColor!.resolve(states)!;
        expect(_contrast(thumb, track), greaterThanOrEqualTo(3.0));
      }
    }

    late ThemeData artworkContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: teal,
        home: Builder(
          builder: (context) {
            artworkContext = AppTheme.forArtworkContext(
              context,
              const Color(0xFFD9383A),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(artworkContext.appTheme.preset, AppThemePreset.linenDark);
    expect(artworkContext.appTheme.artworkColor, isNull);
  });

  testWidgets('linenLight stays flat warm paper with readable contrast', (
    tester,
  ) async {
    final iris = AppTheme.linenLight();
    final yellow = AppTheme.linenLight(accent: const Color(0xFFFEF9C3));
    expect(iris.brightness, Brightness.light);
    expect(iris.scaffoldBackgroundColor, const Color(0xFFE9E4D8));
    expect(yellow.scaffoldBackgroundColor, const Color(0xFFE9E4D8));
    expect(iris.appTheme.cardSurface, const Color(0xFFF4EFE4));
    expect(iris.appTheme.cardSurface, yellow.appTheme.cardSurface);
    expect(
      iris.appTheme.artworkWash(Colors.red, iris.appTheme.pageSurface),
      iris.appTheme.pageSurface,
    );
    expect(iris.cardTheme.elevation, 0);
    expect(iris.dialogTheme.elevation, 0);
    expect(
      iris.elevatedButtonTheme.style!.backgroundColor!.resolve({}),
      const Color(0xFF2E2E2E),
    );
    expect(
      iris.elevatedButtonTheme.style!.foregroundColor!.resolve({}),
      const Color(0xFFE6E4D7),
    );

    for (final accent in AppPalette.accentPresets) {
      final theme = AppTheme.linenLight(accent: accent);
      final tokens = theme.appTheme;
      for (final surface in [
        tokens.pageSurface,
        tokens.titleBarSurface,
        tokens.cardSurface,
        tokens.container,
      ]) {
        expect(
          _contrast(theme.colorScheme.primary, surface),
          greaterThanOrEqualTo(4.5),
          reason: 'Primary contrast on $surface for $accent',
        );
        expect(
          _contrast(tokens.accentInk, surface),
          greaterThanOrEqualTo(4.5),
          reason: 'Accent ink contrast on $surface for $accent',
        );
        expect(
          _contrast(tokens.textPrimary, surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(tokens.textSecondary, surface),
          greaterThanOrEqualTo(4.5),
        );
      }
      for (final states in [
        <WidgetState>{},
        {WidgetState.selected},
      ]) {
        final thumb = theme.switchTheme.thumbColor!.resolve(states)!;
        final track = theme.switchTheme.trackColor!.resolve(states)!;
        expect(_contrast(thumb, track), greaterThanOrEqualTo(3.0));
      }
    }

    late ThemeData artworkContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: iris,
        home: Builder(
          builder: (context) {
            artworkContext = AppTheme.forArtworkContext(
              context,
              const Color(0xFFD9383A),
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(artworkContext.appTheme.preset, AppThemePreset.linenLight);
    expect(artworkContext.appTheme.artworkColor, isNull);
  });

  testWidgets('DarkPlayerThemeScope keeps dark player chrome for light theme', (
    tester,
  ) async {
    late ThemeData scopedLight;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.linenLight(accent: Colors.teal),
        home: DarkPlayerThemeScope(
          builder: (context) {
            scopedLight = Theme.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(scopedLight.brightness, Brightness.dark);
    expect(scopedLight.appTheme.preset, AppThemePreset.linenDark);
    expect(scopedLight.appTheme.accent, Colors.teal);

    late ThemeData scopedDark;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.namidaDark(accent: Colors.teal),
        home: DarkPlayerThemeScope(
          builder: (context) {
            scopedDark = Theme.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(scopedDark.brightness, Brightness.dark);
    expect(scopedDark.appTheme.preset, AppThemePreset.namidaDark);
  });
}
