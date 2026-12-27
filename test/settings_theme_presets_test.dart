import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/left_control_panel.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/theme/app_theme_preset.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SharedPreferences> _mountLiveSettings(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  Map<String, Object> initialPrefs = const {},
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    ...initialPrefs,
  });
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: Consumer(
        builder: (context, ref, _) {
          final settings = ref.watch(settingsProvider);
          return MaterialApp(
            theme: AppTheme.forSelection(
              presetId: settings.themePresetId,
              accent: Color(settings.accentColorValue),
            ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const SettingsScreen(),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return prefs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          return [
                'isMaximized',
                'isFullScreen',
                'isAlwaysOnTop',
              ].contains(call.method)
              ? false
              : null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
  });

  testWidgets('Appearance exposes all presets with 48dp targets and persists', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final prefs = await _mountLiveSettings(tester);
      expect(tester.takeException(), isNull);

      for (final preset in AppThemePresets.builtIn) {
        final chip = find.byKey(ValueKey('theme-preset-${preset.id}'));
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        expect(chip, findsOneWidget);
        final size = tester.getSize(chip);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }

      expect(
        tester.getSemantics(
          find.byKey(const ValueKey('theme-preset-classicDark')),
        ),
        isSemantics(isSelected: true, isButton: true),
      );

      for (final presetId in [
        AppThemePreset.namidaDarkId,
        AppThemePreset.linenDarkId,
        AppThemePreset.linenLightId,
        AppThemePreset.classicDarkId,
      ]) {
        final chip = find.byKey(ValueKey('theme-preset-$presetId'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(prefs.getString(PreferencesStore.themePresetKey), presetId);
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        final context = tester.element(find.byType(SettingsScreen));
        expect(context.appTheme.preset.id, presetId);
        expect(scaffold.backgroundColor, context.appTheme.pageSurface);
        expect(
          tester.getSemantics(chip),
          isSemantics(isSelected: true, isButton: true),
        );
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'Settings renders cleanly at 320x640 with 200% text across presets',
    (tester) async {
      for (final preset in AppThemePresets.builtIn) {
        await _mountLiveSettings(
          tester,
          size: const Size(320, 640),
          textScale: 2,
          initialPrefs: {PreferencesStore.themePresetKey: preset.id},
        );
        expect(tester.takeException(), isNull);
        final chip = find.byKey(ValueKey('theme-preset-${preset.id}'));
        await tester.scrollUntilVisible(
          chip,
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(chip, findsOneWidget);
      }
    },
  );

  testWidgets(
    'AnimeDetailsScreen keeps host theme in linenLight and tints in namidaDark',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final prefs = await SharedPreferences.getInstance();
      final anime = Anime()
        ..id = 7
        ..title = 'Frieren'
        ..episodePaths = const ['/anime/01.mkv', '/anime/02.mkv']
        ..watchedEpisodes = const ['/anime/01.mkv']
        ..status = AnimeStatus.watching
        ..genres = const ['Adventure', 'Drama']
        ..metadataSource = 'anilist'
        ..ambientColorValue = const Color(0xFFD9383A).toARGB32();

      for (final preset in [
        AppThemePreset.linenLight,
        AppThemePreset.namidaDark,
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              animeDetailsProvider(anime.id)
                  .overrideWith((_) => Stream.value(anime)),
            ],
            child: MaterialApp(
              theme: AppTheme.forPreset(
                preset,
                accent: const Color(0xFF2DD4BF),
              ),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: AnimeDetailsScreen(animeId: anime.id, heroTag: 'hero_7'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final panelContext = tester.element(find.byType(LeftControlPanel));
        expect(panelContext.appTheme.preset, preset);
        if (preset == AppThemePreset.linenLight) {
          expect(panelContext.appTheme.artworkColor, isNull);
          expect(panelContext.appTheme.accent, const Color(0xFF2DD4BF));
        } else {
          expect(panelContext.appTheme.artworkColor, const Color(0xFFD9383A));
          expect(panelContext.appTheme.accent, const Color(0xFFD9383A));
        }
      }
    },
  );
}
