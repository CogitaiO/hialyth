import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/domain/media_status.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/ambient_background.dart';
import 'package:nekaido_pre/presentation/manga/manga_details_screen.dart';
import 'package:nekaido_pre/providers/color_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_palette.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/expandable_description.dart';
import 'package:nekaido_pre/widgets/manga_cover.dart';
import 'package:nekaido_pre/widgets/metadata_tags.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

Manga _manga({
  String title = 'Series',
  String? coverPath,
  String? description,
  List<String> genres = const [],
  List<String> alternatives = const [],
  String author = '',
  String? status,
  int? year,
  String? metadataSource,
  String? externalId,
  DateTime? metadataUpdatedAt,
  int chapterCount = 1,
  int pagesPerChapter = 1,
  int savedChapter = 0,
  int savedPage = 0,
  bool started = true,
}) {
  final chapters = [
    for (var c = 0; c < chapterCount; c++)
      MangaChapter.from(
        title: 'Ch ${c + 1}',
        source: '/library/$title/Ch ${c + 1}',
        stableKey: 'folder:$title/Ch ${c + 1}',
        pages: [
          for (var p = 0; p < pagesPerChapter; p++)
            MangaPage.image(
              source: '/library/$title/Ch ${c + 1}/0${p + 1}.png',
            ),
        ],
      ),
  ];
  final current = chapters[savedChapter.clamp(0, chapters.length - 1)];
  return Manga()
    ..sourceKey = '/library::$title'
    ..title = title
    ..rootPath = '/library'
    ..relativePath = title
    ..coverCachePath = coverPath
    ..coverSourceKey = coverPath == null ? null : 'manual'
    ..description = description
    ..genres = genres
    ..alternativeTitles = alternatives
    ..author = author
    ..status = status
    ..year = year
    ..metadataSource = metadataSource
    ..externalId = externalId
    ..metadataUpdatedAt = metadataUpdatedAt
    ..currentChapterKey = started ? current.stableKey : ''
    ..currentPage = started ? savedPage : 0
    ..lastReadAt = started ? DateTime(2026, 1, 1) : null
    ..chapters = chapters;
}

Future<void> _mountDetails(
  WidgetTester tester,
  Manga manga, {
  required Directory coverDir,
  Size size = const Size(390, 800),
  double textScale = 1.0,
  ThemeData? theme,
  Color? coverColor,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
  final prefs = await SharedPreferences.getInstance();
  final repository = MemoryMangaRepository();
  await tester.runAsync(() => repository.reconcileScan('/library', [manga]));
  final saved = repository.mangasForTest.single;
  final coverPath = saved.coverCachePath;
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      allCollectionsProvider.overrideWithValue(['Anime favourites']),
      mangaRepoProvider.overrideWithValue(repository),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      if (coverColor != null && coverPath != null)
        artworkColorProvider(coverPath).overrideWith((ref) async => coverColor),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: MangaDetailsScreen(mangaId: saved.id),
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

  testWidgets('personal status, shared collection and reading statistics', (
    tester,
  ) async {
    final covers = Directory.systemTemp.createTempSync('manga_actions_');
    addTearDown(() => covers.delete(recursive: true));
    final manga = _manga(status: 'Ongoing', pagesPerChapter: 3, savedPage: 1);
    await _mountDetails(tester, manga, coverDir: covers);
    Future<void> tap(String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('manga-reading-status');
    await tap('manga-status-dropped');
    expect(manga.readingStatus, MediaStatus.dropped);
    expect(manga.status, 'Ongoing');
    expect(manga.currentPage, 1);
    await tap('manga-add-collection');
    await tap('collection-option-Anime favourites');
    await tap('collection-save');
    expect(manga.customCollections, ['Anime favourites']);
    await tap('manga-details-more');
    await tap('manga-statistics');
    expect(find.text('Total pages: 3'), findsOneWidget);
    expect(find.textContaining('Anime favourites'), findsOneWidget);
  });

  for (final (size, scale) in [
    (const Size(390, 800), 1.0),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets(
      'manga details aligns actions, 2:3 cover and one empty metadata prompt at ${size.width.toInt()}x${size.height.toInt()} x$scale',
      (tester) async {
        final coverDir = Directory.systemTemp.createTempSync('hialyth_md_cov_');
        addTearDown(() => coverDir.deleteSync(recursive: true));
        final cover = File('${coverDir.path}/cover.png')
          ..writeAsBytesSync(buildPng(width: 200, height: 300));
        final manga = _manga(
          title: 'A very long manga title that wraps on compact screens',
          coverPath: cover.path,
        );
        await _mountDetails(
          tester,
          manga,
          coverDir: coverDir,
          size: size,
          textScale: scale,
          coverColor: const Color(0xFF2563EB),
        );
        expect(tester.takeException(), isNull);

        expect(find.byKey(const ValueKey('details-back')), findsOneWidget);
        expect(find.byType(AmbientBackground), findsOneWidget);
        expect(find.byType(MangaCover), findsOneWidget);
        final coverSize = tester.getSize(find.byType(MangaCover));
        expect(coverSize.width / coverSize.height, closeTo(2 / 3, .01));

        final read = find.byKey(const ValueKey('manga-details-read'));
        expect(read, findsOneWidget);
        expect(tester.widget<FilledButton>(read).onPressed, isNotNull);
        expect(tester.getSize(read).height, greaterThanOrEqualTo(48));
        const coverTint = Color(0xFF2563EB);
        final detailsContext = tester.element(read);
        expect(Theme.of(detailsContext).colorScheme.primary, coverTint);
        expect(
          Theme.of(detailsContext).appTheme.containerHigh,
          AppTheme.artwork(coverTint).appTheme.containerHigh,
        );

        final chapters = find.byKey(const ValueKey('manga-details-chapters'));
        final setCover = find.byKey(const ValueKey('manga-set-cover'));
        final metadata = find.byKey(const ValueKey('manga-metadata-action'));
        final remove = find.byKey(const ValueKey('manga-details-remove'));
        final more = find.byKey(const ValueKey('manga-details-more'));
        for (final tile in [
          chapters,
          more,
          find.byKey(const ValueKey('manga-add-collection')),
        ]) {
          expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(tile).width, greaterThanOrEqualTo(48));
        }
        for (final option in [setCover, metadata, remove]) {
          expect(option, findsNothing);
        }
        expect(
          tester
              .widget<ColoredBox>(
                find.byKey(const ValueKey('manga-details-surface')),
              )
              .color,
          Theme.of(detailsContext).appTheme.pageSurface,
        );
        expect(find.byKey(const ValueKey('manga-reset-cover')), findsNothing);

        expect(
          find.byKey(const ValueKey('manga-metadata-empty')),
          findsOneWidget,
        );
        expect(
          find.text(
            'No metadata yet. Lookup uses Shikimori and works offline once cached.',
          ),
          findsOneWidget,
        );
        expect(find.text('Description'), findsNothing);

        await tester.scrollUntilVisible(
          chapters,
          -160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(chapters);
        await tester.pumpAndSettle();
        final sheetTitle = find.byKey(
          const ValueKey('manga-chapter-sheet-title'),
        );
        expect(sheetTitle, findsOneWidget);
        final sheetContext = tester.element(sheetTitle);
        expect(Theme.of(sheetContext).colorScheme.primary, coverTint);
        expect(
          tester
              .widget<Material>(
                find.byKey(const ValueKey('artwork-sheet-surface')),
              )
              .color,
          AppTheme.artwork(coverTint).appTheme.containerHigh,
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(more);
        await tester.pumpAndSettle();
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(setCover, findsOneWidget);
        expect(
          tester
              .widget<Icon>(
                find.descendant(
                  of: remove,
                  matching: find.byIcon(AppIcons.delete),
                ),
              )
              .color,
          AppSurfaces.danger,
        );
        await tester.ensureVisible(metadata);
        await tester.pumpAndSettle();
        await tester.tap(metadata);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('manga-metadata-fetch')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('manga-metadata-search')),
          findsOneWidget,
        );
        expect(find.text('Fetch automatically'), findsOneWidget);
        expect(find.text('Search manually'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('manga-metadata-fetch')),
            matching: find.byIcon(AppIcons.rescan),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('manga-metadata-search')),
            matching: find.byIcon(AppIcons.search),
          ),
          findsOneWidget,
        );
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'manga details uses shared description collapse and flat metadata tags',
    (tester) async {
      final coverDir = Directory.systemTemp.createTempSync('hialyth_md_cov2_');
      addTearDown(() => coverDir.deleteSync(recursive: true));
      final longDescription = List.filled(
        8,
        'A long manga description with Cyrillic text and 日本語 подробностями, '
        'which wraps across several lines without overflowing.',
      ).join(' ');
      final manga = _manga(
        title: 'Detailed Series',
        description: '[b]$longDescription[/b] [[Author]]',
        genres: const ['Action', 'Drama'],
        alternatives: const ['Alternative One', 'Alternative Two'],
        author: 'Author One',
        status: 'released',
        year: 1998,
        metadataSource: 'shikimori',
        externalId: '2',
        metadataUpdatedAt: DateTime(2026, 12, 25),
      );
      await _mountDetails(tester, manga, coverDir: coverDir);
      expect(tester.takeException(), isNull);
      final read = find.byKey(const ValueKey('manga-details-read'));
      expect(
        Theme.of(tester.element(read)).colorScheme.primary,
        AppPalette.neutralAccent,
      );

      expect(find.byType(ExpandableDescription), findsOneWidget);
      expect(find.text('Read more'), findsOneWidget);
      expect(find.textContaining('[[Author]]'), findsNothing);
      await tester.ensureVisible(find.text('Read more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Read more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);

      expect(find.byType(Chip), findsNothing);
      expect(
        find.byKey(const ValueKey('manga-details-genres')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('manga-details-progress')),
        findsOneWidget,
      );
      expect(find.text('Alternative One'), findsOneWidget);
      expect(find.text('Action'), findsOneWidget);
      expect(find.text('Metadata'), findsWidgets);
      expect(find.byKey(const ValueKey('manga-metadata-empty')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('manga-metadata-source')))
            .data,
        'Source: Shikimori · Updated 2026-12-25',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('manga details shows saved position progress and flat genres', (
    tester,
  ) async {
    final coverDir = Directory.systemTemp.createTempSync('hialyth_md_prog_');
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final manga = _manga(
      title: 'Progress Series',
      chapterCount: 2,
      pagesPerChapter: 2,
      savedChapter: 0,
      savedPage: 0,
      genres: const ['Экшен', 'Action'],
      metadataSource: 'jikan',
      externalId: '42',
      metadataUpdatedAt: DateTime(2026, 12, 26),
    );
    await _mountDetails(tester, manga, coverDir: coverDir);
    expect(tester.takeException(), isNull);

    final progress = find.byKey(const ValueKey('manga-details-progress'));
    expect(progress, findsOneWidget);
    expect(
      tester.widget<LinearProgressIndicator>(progress).value,
      closeTo(.25, .001),
    );
    expect(find.text('Ch. 1 · p. 1'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    final genres = find.byKey(const ValueKey('manga-details-genres'));
    expect(genres, findsOneWidget);
    expect(
      find.descendant(of: genres, matching: find.text('Экшен')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: genres, matching: find.text('Action')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: genres, matching: find.byType(MetadataTag)),
      findsNWidgets(2),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('manga-metadata-source')))
          .data,
      'Source: Jikan · Updated 2026-12-26',
    );
  });

  testWidgets('manga details shows Not started for unread titles', (
    tester,
  ) async {
    final coverDir = Directory.systemTemp.createTempSync('hialyth_md_new_');
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final manga = _manga(
      title: 'Unread Series',
      chapterCount: 2,
      pagesPerChapter: 3,
      started: false,
    );
    await _mountDetails(tester, manga, coverDir: coverDir);
    expect(tester.takeException(), isNull);
    expect(find.text('Not started'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const ValueKey('manga-details-progress')),
          )
          .value,
      0,
    );
  });

  for (final size in [const Size(390, 800), const Size(1280, 720)]) {
    testWidgets(
      'Namida Dark fills the whole manga route with the artwork surface at $size',
      (tester) async {
        final dir = Directory.systemTemp.createTempSync('manga_tint_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final cover = File('${dir.path}/cover.png')
          ..writeAsBytesSync(buildPng(width: 200, height: 300));
        final host = AppTheme.namidaDark(accent: const Color(0xFFEB3030));
        await _mountDetails(
          tester,
          _manga(coverPath: cover.path),
          coverDir: dir,
          theme: host,
          size: size,
          coverColor: const Color(0xFF2563EB),
        );
        final surface = find.byKey(const ValueKey('manga-details-surface'));
        final fill = tester.widget<ColoredBox>(surface).color;
        expect(fill, isNot(host.appTheme.pageSurface));
        expect(tester.getSize(surface), size);
        final background = find.descendant(
          of: find.byType(AmbientBackground),
          matching: find.byType(DecoratedBox),
        );
        final gradient =
            (tester.widget<DecoratedBox>(background).decoration
                    as BoxDecoration)
                .gradient!;
        expect(gradient.colors.last, fill);
      },
    );
  }

  testWidgets('manga details uses a two-column desktop layout', (tester) async {
    final coverDir = Directory.systemTemp.createTempSync('hialyth_md_wide_');
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final manga = _manga(
      title: 'Wide Series',
      description: 'A description for the wide layout.',
      genres: const ['Fantasy'],
      metadataSource: 'anilist',
      externalId: '9',
      metadataUpdatedAt: DateTime(2026, 12, 26),
    );
    await _mountDetails(
      tester,
      manga,
      coverDir: coverDir,
      size: const Size(1280, 720),
      coverColor: const Color(0xFF2563EB),
    );
    expect(tester.takeException(), isNull);
    final coverSize = tester.getSize(find.byType(MangaCover));
    expect(coverSize.width, closeTo(280, .01));
    expect(coverSize.width / coverSize.height, closeTo(2 / 3, .01));
    final read = find.byKey(const ValueKey('manga-details-read'));
    final description = find.text('Description');
    expect(read, findsOneWidget);
    expect(description, findsOneWidget);
    expect(
      tester.getRect(description).left,
      greaterThan(tester.getRect(read).right),
    );
    expect(find.byKey(const ValueKey('manga-details-genres')), findsOneWidget);
    expect(find.text('Fantasy'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('manga-metadata-source')))
          .data,
      'Source: AniList · Updated 2026-12-26',
    );
  });

  testWidgets('cover color provider extracts an artwork tint from a poster', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const source = 'asset:assets/showcase/posters/ocean.png';
      final provider = artworkColorProvider(source);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      final color = await container.read(provider.future);
      expect(color, isNotNull);
      expect(color, isNot(const Color(0xFF000000)));
    });
  });
}
