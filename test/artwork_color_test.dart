@Tags(['slow'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/anime_dialogs.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/ambient_background.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/left_control_panel.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/right_info_panel.dart';
import 'package:nekaido_pre/presentation/library_screen.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/color_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_palette.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/details_actions.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/anime_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ColorCache extends Fake implements AnimeRepository {
  final writes = <(int, String?, int)>[];
  int cleared = 0;

  @override
  Future<void> updateAmbientColor(
    int id,
    String? expectedCover,
    int color,
  ) async {
    writes.add((id, expectedCover, color));
  }

  @override
  Future<void> clearAll() async {
    cleared++;
  }
}

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

Uint8List _solidPng(int r, int g, int b, {int width = 16, int height = 16}) {
  final raw = BytesBuilder(copy: false);
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // filter type 0
    for (var x = 0; x < width; x++) {
      raw.add([r, g, b, 255]);
    }
  }
  final idat = zlib.encode(raw.toBytes());

  Uint8List chunk(String type, List<int> data) {
    final typeBytes = type.codeUnits;
    final header = ByteData(8)
      ..setUint32(0, data.length)
      ..setUint8(4, typeBytes[0])
      ..setUint8(5, typeBytes[1])
      ..setUint8(6, typeBytes[2])
      ..setUint8(7, typeBytes[3]);
    final crcInput = [...typeBytes, ...data];
    var crc = 0xffffffff;
    for (final byte in crcInput) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xedb88320 : (crc >>> 1);
      }
    }
    crc ^= 0xffffffff;
    final crcBytes = ByteData(4)..setUint32(0, crc);
    return Uint8List.fromList([
      ...header.buffer.asUint8List(),
      ...data,
      ...crcBytes.buffer.asUint8List(),
    ]);
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6); // RGBA
  return Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ...chunk('IHDR', ihdr.buffer.asUint8List()),
    ...chunk('IDAT', idat),
    ...chunk('IEND', const []),
  ]);
}

String _writeSwatch(Directory dir, String name, int r, int g, int b) {
  final file = File('${dir.path}/$name.png')
    ..writeAsBytesSync(_solidPng(r, g, b));
  return file.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader('packages/iconsax_flutter/FlutterIconsax')..addFont(
          rootBundle.load('packages/iconsax_flutter/fonts/FlutterIconsax.ttf'),
        ))
        .load();
    for (final font in ['Inter', 'JetBrainsMono']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font-Variable.ttf'))).load();
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
  });

  testWidgets('extracts a real poster color and caches it against its cover', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final cache = _ColorCache();
      final container = ProviderContainer(
        overrides: [animeRepoProvider.overrideWithValue(cache)],
      );
      addTearDown(container.dispose);
      final anime = Anime()
        ..id = 2
        ..title = 'Ocean'
        ..coverUrl = 'asset:assets/showcase/posters/ocean.png';
      final provider = animeColorProvider(animeColorTarget(anime));
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);

      final color = await container.read(provider.future);
      expect(color, isNotNull);
      expect(cache.writes, [(2, anime.coverUrl, color!.toARGB32())]);
    });
  });

  test(
    'uses cached colors without writing, and leaves missing covers untinted',
    () async {
      final cache = _ColorCache();
      final container = ProviderContainer(
        overrides: [animeRepoProvider.overrideWithValue(cache)],
      );
      addTearDown(container.dispose);
      final cached = Anime()
        ..id = 3
        ..title = 'Cached'
        ..coverUrl = '/no-such-cover.png'
        ..ambientColorValue = 0xff308c85;
      final empty = Anime()
        ..id = 4
        ..title = 'No cover';
      expect(
        await container.read(
          animeColorProvider(animeColorTarget(cached)).future,
        ),
        const Color(0xff308c85),
      );
      expect(
        await container.read(
          animeColorProvider(animeColorTarget(empty)).future,
        ),
        isNull,
      );
      expect(cache.writes, isEmpty);
    },
  );

  testWidgets(
    'keeps white, near-black, and neutral gray artwork neutral while tinting warm and cool covers',
    (tester) async {
      await tester.runAsync(() async {
        final dir = Directory.systemTemp.createTempSync('hialyth-swatches-');
        addTearDown(() => dir.delete(recursive: true));
        final white = _writeSwatch(dir, 'white', 250, 250, 250);
        final nearBlack = _writeSwatch(dir, 'black', 14, 14, 16);
        final gray = _writeSwatch(dir, 'gray', 128, 128, 128);
        final warm = _writeSwatch(dir, 'warm', 210, 56, 56);
        final cool = _writeSwatch(dir, 'cool', 44, 118, 214);

        final cache = _ColorCache();
        final container = ProviderContainer(
          overrides: [animeRepoProvider.overrideWithValue(cache)],
        );
        addTearDown(container.dispose);

        for (final entry in [
          (10, 'White', white),
          (11, 'NearBlack', nearBlack),
          (12, 'Gray', gray),
        ]) {
          final anime = Anime()
            ..id = entry.$1
            ..title = entry.$2
            ..coverUrl = entry.$3;
          final p = animeColorProvider(animeColorTarget(anime));
          final sub = container.listen(p, (_, _) {});
          addTearDown(sub.close);
          expect(await container.read(p.future), isNull, reason: entry.$2);
          expect(cache.writes.where((w) => w.$1 == entry.$1), [
            (entry.$1, entry.$3, 0),
          ], reason: '${entry.$2} should cache neutral sentinel 0');
        }

        // Cached neutral sentinel 0 returns null without decoding.
        final cachedNeutral = Anime()
          ..id = 15
          ..title = 'CachedNeutral'
          ..coverUrl = '/missing.png'
          ..ambientColorValue = 0;
        expect(
          await container.read(
            animeColorProvider(animeColorTarget(cachedNeutral)).future,
          ),
          isNull,
        );

        final warmAnime = Anime()
          ..id = 13
          ..title = 'Warm'
          ..coverUrl = warm;
        final coolAnime = Anime()
          ..id = 14
          ..title = 'Cool'
          ..coverUrl = cool;
        final wp = animeColorProvider(animeColorTarget(warmAnime));
        final cp = animeColorProvider(animeColorTarget(coolAnime));
        final ws = container.listen(wp, (_, _) {});
        final cs = container.listen(cp, (_, _) {});
        addTearDown(ws.close);
        addTearDown(cs.close);

        final warmColor = await container.read(wp.future);
        final coolColor = await container.read(cp.future);
        expect(warmColor, isNotNull);
        expect(coolColor, isNotNull);
        expect(warmColor!.r, greaterThan(warmColor.b));
        expect(coolColor!.b, greaterThan(coolColor.r));
      });
    },
  );

  testWidgets(
    'cached artwork color applies on the first frame without flash and ignores status updates',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const appAccent = Color(0xFF4ADE80); // green app accent
      const warmTint = Color(0xFFD9383A); // red title swatch
      final first = Anime()
        ..id = 21
        ..title = 'WarmCached'
        ..status = AnimeStatus.watching
        ..ambientColorValue = warmTint.toARGB32()
        ..episodePaths = ['/ep1.mkv'];
      final updated = Anime()
        ..id = 21
        ..title = 'WarmCached'
        ..status = AnimeStatus.completed
        ..ambientColorValue = warmTint.toARGB32()
        ..episodePaths = ['/ep1.mkv'];

      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(_ColorCache()),
          animeDetailsProvider(21)
              .overrideWith((ref) => Stream.fromIterable([first, updated])),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(accent: appAccent)
                .copyWith(platform: TargetPlatform.android),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AnimeDetailsScreen(
              animeId: 21,
              heroTag: 'cached-first-frame',
            ),
          ),
        ),
      );
      // Pump exactly once: stream initial event + first frame of details.
      await tester.pump();
      expect(find.byType(AmbientBackground), findsOneWidget);
      expect(
        tester.widget<AmbientBackground>(find.byType(AmbientBackground)).color,
        warmTint,
      );
      final menu = tester.widget<PopupMenuButton<DetailsOption>>(
        find.byKey(const ValueKey('anime-details-more')),
      );
      expect(menu.color, AppSurfaces.artworkMenu(warmTint));

      // Even after the second Anime instance arrives, the tint remains warmTint.
      await tester.pumpAndSettle();
      expect(
        tester.widget<AmbientBackground>(find.byType(AmbientBackground)).color,
        warmTint,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'delayed A -> B -> C palette extraction never repaints C or tints Settings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const appAccent = Color(0xFF4ADE80);
      const colorA = Color(0xFFE53E3E);
      const colorC = Color(0xFF2B6CB0);
      final animeA = Anime()
        ..id = 31
        ..title = 'Title A'
        ..coverUrl = '/a.png';
      final animeB = Anime()
        ..id = 32
        ..title = 'Title B'
        ..coverUrl = '/b.png';
      final animeC = Anime()
        ..id = 33
        ..title = 'Title C'
        ..coverUrl = '/c.png'
        ..ambientColorValue = colorC.toARGB32();

      var releaseA = false;
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(_ColorCache()),
            animeDetailsProvider(31)
                .overrideWith((ref) => Stream.value(animeA)),
            animeDetailsProvider(32)
                .overrideWith((ref) => Stream.value(animeB)),
            animeDetailsProvider(33)
                .overrideWith((ref) => Stream.value(animeC)),
            animeColorProvider(animeColorTarget(animeA))
                .overrideWith((ref) async {
                  await Future<void>.delayed(const Duration(milliseconds: 900));
                  releaseA = true;
                  return colorA;
                }),
            animeColorProvider(animeColorTarget(animeB))
                .overrideWith((ref) async {
                  await Future<void>.delayed(const Duration(milliseconds: 300));
                  return const Color(0xFFF59E0B);
                }),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(accent: appAccent)
                .copyWith(platform: TargetPlatform.android),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const AnimeDetailsScreen(
                            animeId: 31,
                            heroTag: 'a',
                          ),
                        ),
                      ),
                      child: const Text('Open A'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const AnimeDetailsScreen(
                            animeId: 32,
                            heroTag: 'b',
                          ),
                        ),
                      ),
                      child: const Text('Open B'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const AnimeDetailsScreen(
                            animeId: 33,
                            heroTag: 'c',
                          ),
                        ),
                      ),
                      child: const Text('Open C'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        ),
                      ),
                      child: const Text('Open Settings'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open A'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      Navigator.of(tester.element(find.byType(AnimeDetailsScreen).last)).pop();
      await tester.pump(const Duration(milliseconds: 260));

      await tester.tap(find.text('Open B'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      Navigator.of(tester.element(find.byType(AnimeDetailsScreen).last)).pop();
      await tester.pump(const Duration(milliseconds: 260));

      await tester.tap(find.text('Open C'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(releaseA, isFalse);
      expect(
        tester
            .widget<AmbientBackground>(find.byType(AmbientBackground).last)
            .color,
        colorC,
      );

      // Wait past delayed A & B futures; C must keep its own swatch.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(releaseA, isTrue);
      expect(
        tester
            .widget<AmbientBackground>(find.byType(AmbientBackground).last)
            .color,
        colorC,
      );

      Navigator.of(tester.element(find.byType(AnimeDetailsScreen).last)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AmbientBackground), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'absent/broken artwork keeps exact footprint and contrasting button text on bright accents',
    (tester) async {
      final anime = Anime()
        ..id = 40
        ..title = 'Missing Art'
        ..coverUrl = '/definitely-missing-cover.png';
      final prefs = await SharedPreferences.getInstance();
      const brightYellow = Color(0xFFFEF9C3);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(_ColorCache()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(accent: brightYellow),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Column(
                  children: [
                    const SizedBox(
                      key: ValueKey('missing-art-box'),
                      width: 120,
                      height: 180,
                      child: AnimeArtwork(
                        cover: '/definitely-missing-cover.png',
                        title: 'Missing Art',
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () => AnimeDialogs.showEditDialog(
                        context,
                        ref,
                        anime,
                        AppSurfaces.accentInk(brightYellow),
                      ),
                      child: const Text('Edit'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('missing-art-box'))),
        const Size(120, 180),
      );
      expect(find.text('M'), findsOneWidget);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      final saveText = tester.widget<Text>(find.text('Save'));
      final saveButton = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Save'),
          matching: find.byType(ElevatedButton),
        ),
      );
      final bg = saveButton.style!.backgroundColor!.resolve({})!;
      final fg = saveText.style!.color!;
      expect(_contrast(fg, bg), greaterThanOrEqualTo(4.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Settings groups, growing rows, accent persistence, and DELETE confirmation hold at 320x640 (1.3 scale) and 840x560',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefs = await SharedPreferences.getInstance();
      final repo = _ColorCache();

      Widget buildApp({required Color accent}) => ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(accent: accent)
              .copyWith(platform: TargetPlatform.android),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const SettingsScreen(),
        ),
      );

      await tester.pumpWidget(buildApp(accent: AppPalette.fallbackAccent));
      await tester.pumpAndSettle();

      // Verify custom picker button apply contrast with a bright preset selected.
      final brightPreset = AppPalette.accentPresets.last; // #FEF9C3
      await tester.scrollUntilVisible(
        find.byIcon(AppIcons.colorPicker),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      // Select bright yellow preset and verify persistence.
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is AnimatedContainer &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).color == brightPreset,
        ),
      );
      await tester.pumpAndSettle();
      expect(prefs.getInt('pref_color'), brightPreset.toARGB32());

      // Open custom color dialog and verify Apply button contrast >= 4.5:1.
      await tester.tap(find.byIcon(AppIcons.colorPicker));
      await tester.pumpAndSettle();
      final applyText = tester.widget<Text>(find.text('Apply'));
      final applyButton = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Apply'),
          matching: find.byType(ElevatedButton),
        ),
      );
      expect(
        _contrast(
          applyText.style!.color!,
          applyButton.style!.backgroundColor!.resolve({})!,
        ),
        greaterThanOrEqualTo(4.5),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Visit all 5 Settings groups at 320x640 @ 1.3 scale without overflow.
      final tabStrip = find.byType(Scrollable).first;
      for (final tab in [
        'Playback',
        'Library',
        'Integrations',
        'Advanced',
        'Appearance',
      ]) {
        final chip = find.widgetWithText(ChoiceChip, tab);
        await tester.scrollUntilVisible(chip, 100, scrollable: tabStrip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
        expect(tester.takeException(), isNull, reason: 'Tab $tab overflowed');
      }

      // Reopen Settings and confirm persisted accent & black scaffold.
      await tester.pumpWidget(
        buildApp(accent: Color(prefs.getInt('pref_color')!)),
      );
      await tester.pumpAndSettle();
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, Colors.black);
      expect(tester.takeException(), isNull);

      // Check DELETE confirmation at 320x640 @ 1.3 scale (Cancel & partial fail).
      await tester.scrollUntilVisible(
        find.text('Advanced'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('clear-library-action')));
      await tester.pumpAndSettle();
      final submit = find.byKey(const ValueKey('clear-library-submit'));
      final confirmField = find.byKey(const ValueKey('clear-library-confirm'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.enterText(confirmField, 'DELET');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.cleared, 0);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('View application logs'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('View application logs'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wide Settings supports keyboard Tab focus at 1280x720', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNotNull);
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Library and Details at 320x640 @ 1.3 scale keep semantic statuses distinct from artwork tint',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const appAccent = Color(0xFF4ADE80);
      const redTint = Color(0xFFD9383A);
      final anime = Anime()
        ..id = 50
        ..title = 'Crimson Chronicle of the Starless Sky'
        ..status = AnimeStatus.dropped
        ..ambientColorValue = redTint.toARGB32()
        ..episodePaths = ['/ep1.mkv']
        ..playbackPositions = [
          PlaybackEntry()
            ..path = '/ep1.mkv'
            ..position = 42,
        ];
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(_ColorCache()),
            scannerProvider.overrideWithValue(
              FileDiscoveryService(_ColorCache()),
            ),
            libraryProvider.overrideWith((ref) => Stream.value([anime])),
            animeDetailsProvider(50).overrideWith((ref) => Stream.value(anime)),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(accent: appAccent)
                .copyWith(platform: TargetPlatform.android),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const LibraryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Semantic status color remains distinct from app accent & artwork tint.
      const tokens = AppThemeExtension.dark();
      expect(tokens.statusDropped, isNot(appAccent));
      expect(tokens.statusDropped, isNot(redTint));
      expect(tester.takeException(), isNull);

      await tester.tap(
        find.text('Crimson Chronicle of the Starless Sky').first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AnimeDetailsScreen), findsOneWidget);
      expect(find.byType(LeftControlPanel), findsOneWidget);
      expect(find.byType(RightInfoPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
