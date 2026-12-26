import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/library_components.dart';
import 'package:nekaido_pre/presentation/library/media_library_shell.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

List<Anime> _animes() => [
  Anime()
    ..id = 1
    ..title = 'Frieren: Beyond Journey’s End'
    ..episodePaths = ['/a/1.mkv', '/a/2.mkv']
    ..watchedEpisodes = ['/a/1.mkv']
    ..lastWatchedAt = DateTime(2026, 1, 2),
  Anime()
    ..id = 2
    ..title = 'Orbit'
    ..episodePaths = ['/b/1.mkv', '/b/2.mkv']
    ..watchedEpisodes = ['/b/1.mkv']
    ..lastWatchedAt = DateTime(2026, 1, 1),
];

Future<void> _mountShell(
  WidgetTester tester, {
  Size size = const Size(390, 800),
  double textScale = 1,
  List<Anime>? animes,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
  final prefs = await SharedPreferences.getInstance();
  final coverDir = Directory.systemTemp.createTempSync('hialyth_cards_');
  addTearDown(() => coverDir.deleteSync(recursive: true));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        libraryProvider.overrideWith(
          (ref) => Stream.value(animes ?? _animes()),
        ),
        scannerProvider.overrideWithValue(
          FileDiscoveryService(_UnusedAnimeRepository()),
        ),
        mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
        mangaCoverDirectoryProvider.overrideWithValue(coverDir),
        mangaFolderPickerProvider.overrideWithValue(() async => null),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const MediaLibraryShell(),
      ),
    ),
  );
  await tester.pumpAndSettle();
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

  for (final (size, scale) in [
    (const Size(390, 800), 1.0),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets(
      'anime grid keeps 2 columns with full-bleed 2:3 covers at ${size.width.toInt()}x${size.height.toInt()} x$scale',
      (tester) async {
        await _mountShell(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        final cards = find.byType(AnimeCard);
        expect(cards, findsNWidgets(2));
        final first = tester.getRect(cards.at(0));
        final second = tester.getRect(cards.at(1));
        final expectedWidth = (size.width - 32 - 8) / 2;
        expect(first.left, closeTo(16, .5));
        expect(first.width, closeTo(expectedWidth, .5));
        expect(second.left, closeTo(first.right + 8, .5));
        expect(second.top, closeTo(first.top, .5));

        final hero = find.descendant(
          of: cards.at(0),
          matching: find.byType(Hero),
        );
        final poster = tester.getRect(hero);
        expect(poster.left, closeTo(first.left, .5));
        expect(poster.top, closeTo(first.top, .5));
        expect(poster.width, closeTo(first.width, .5));
        expect(poster.height / poster.width, closeTo(3 / 2, .01));

        final title = find.descendant(
          of: cards.at(0),
          matching: find.textContaining('Frieren'),
        );
        expect(title, findsOneWidget);
        expect(tester.getTopLeft(title).dx, closeTo(first.left + 12, .5));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (width, scale) in [
    (320.0, 2.0),
    (320.0, 1.0),
    (390.0, 1.0),
    (430.0, 1.0),
  ]) {
    testWidgets(
      'Continue Watching shows a proportional next-card peek at $width x$scale',
      (tester) async {
        await _mountShell(tester, size: Size(width, 800), textScale: scale);
        expect(tester.takeException(), isNull);
        final cards = find.byType(ContinueWatchingCard);
        expect(cards, findsNWidgets(2));
        final first = tester.getRect(cards.at(0));
        final second = tester.getRect(cards.at(1));
        final expectedWidth = (width * .80).clamp(240.0, 340.0);
        expect(first.left, closeTo(16, .5));
        expect(first.width, closeTo(expectedWidth, .5));
        expect(second.left, lessThan(width));
        expect(width - second.left, greaterThanOrEqualTo(24));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'phone places Continue Watching full-width above compact filters and tight card metadata',
    (tester) async {
      final single = [
        Anime()
          ..id = 1
          ..title = 'Chainsaw Man'
          ..episodePaths = [for (var i = 1; i <= 12; i++) '/c/$i.mkv']
          ..watchedEpisodes = ['/c/1.mkv']
          ..lastWatchedAt = DateTime(2026, 1, 2),
      ];
      await _mountShell(tester, size: const Size(390, 800), animes: single);
      expect(tester.takeException(), isNull);

      final continueRect = tester.getRect(find.byType(ContinueWatchingSection));
      final continueCardRect = tester.getRect(
        find.byType(ContinueWatchingCard),
      );
      final filterRect = tester.getRect(
        find.byKey(const ValueKey('library-filter-strip')),
      );
      final gridCard = find.byType(AnimeCard);
      final gridCardRect = tester.getRect(gridCard);

      expect(continueCardRect.left, closeTo(16, .5));
      expect(continueCardRect.right, closeTo(390 - 16, .5));
      expect(continueRect.bottom, lessThanOrEqualTo(filterRect.top));
      expect(filterRect.bottom, lessThanOrEqualTo(gridCardRect.top));

      final chipTapTarget = tester.getSize(
        find.byKey(const ValueKey('library-filter-chip-0')),
      );
      expect(chipTapTarget.height, greaterThanOrEqualTo(48));

      final titleRect = tester.getRect(
        find.descendant(of: gridCard, matching: find.text('Chainsaw Man')),
      );
      final countRect = tester.getRect(
        find.descendant(of: gridCard, matching: find.text('1 / 12')),
      );
      expect(countRect.top - titleRect.bottom, lessThanOrEqualTo(8));
      expect(tester.takeException(), isNull);
    },
  );
}
