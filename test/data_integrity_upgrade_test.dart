import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/data/services/startup_migrations.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeIsarCoreForTests);

  test('populated library and preferences survive upgrade reopen, rescans, metadata refresh, and settings reset', () async {
    final appDocs = await Directory.systemTemp.createTemp('hialyth_upgrade_');
    final animeRoot = await Directory('${appDocs.path}/anime_library')
        .create(recursive: true);
    final mangaRoot = await Directory('${appDocs.path}/manga_library')
        .create(recursive: true);
    final mangaCoverDirectory = await Directory('${appDocs.path}/manga_covers')
        .create(recursive: true);

    var animeDb = await Isar.open(
      [AnimeSchema],
      directory: appDocs.path,
      inspector: false,
    );
    var mangaDb = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: appDocs.path,
      inspector: false,
    );
    var animeOpen = true;
    var mangaOpen = true;
    addTearDown(() async {
      if (animeOpen) await animeDb.close(deleteFromDisk: true);
      if (mangaOpen) await mangaDb.close(deleteFromDisk: true);
      if (await appDocs.exists()) await appDocs.delete(recursive: true);
    });

    var animeRepository = AnimeRepository(animeDb);
    var mangaRepository = MangaRepository(mangaDb);

    // Seed a populated anime library through repository APIs.
    final ep1 = File('${animeRoot.path}/Show - 01.mkv');
    final ep2 = File('${animeRoot.path}/Show - 02.mkv');
    final ep3 = File('${animeRoot.path}/Show - 03.mkv');
    await ep1.writeAsString('episode 1');
    await ep2.writeAsString('episode 2');
    await ep3.writeAsString('episode 3');

    final seededAnime = (await animeRepository.reconcileScan(animeRoot.path, {
      'Scanned Show': [ep1.path, ep2.path, ep3.path],
    })).single;
    final animeId = seededAnime.id;
    await animeRepository.markEpisodeAsWatched(animeId, ep1.path);
    await animeRepository.markEpisodeAsWatched(animeId, ep2.path);
    await animeRepository.savePlaybackPosition(animeId, ep3.path, 125);
    await animeRepository.addNote(animeId, ep1.path, 12, 'opening note');
    await animeRepository.addNote(animeId, ep2.path, 34, 'second episode note');
    await animeRepository.addToCollection(animeId, 'Favorites');
    await animeRepository.addToCollection(animeId, 'Weekend');

    final manualAnimeCover = File('${appDocs.path}/manual_anime_cover.png');
    await manualAnimeCover.writeAsBytes(testPngBytes);
    await animeRepository.editAnimeDetails(
      seededAnime,
      'My Manual Anime',
      manualAnimeCover.path,
    );
    expect(
      await animeRepository.applyMetadata(
        animeId,
        const MetadataDetails(
          source: 'anilist',
          externalId: '9001',
          title: 'My Manual Anime',
          malId: 555,
          description: 'Initial metadata synopsis',
          genres: ['Action', 'Drama'],
          coverUrl: 'https://metadata.example/initial-anime.jpg',
        ),
      ),
      isTrue,
    );
    await animeRepository.updateMetadata(
      animeId,
      description: 'Manual description override',
    );
    await animeRepository.updateStatus(animeId, AnimeStatus.completed);

    // A legacy Planned record with saved progress should be repaired once by
    // the startup migration and then retain its repaired status.
    final legacyPath = '${appDocs.path}/legacy_library/Legacy - 01.mkv';
    final legacyAnime = Anime()
      ..title = 'Legacy Planned'
      ..status = AnimeStatus.planned
      ..episodePaths = [legacyPath]
      ..watchedEpisodes = [legacyPath];
    await animeRepository.saveAnime(legacyAnime);

    // Seed a populated manga library through repository APIs.
    final seededManga = (await mangaRepository.reconcileScan(mangaRoot.path, [
      _scannedManga(
        root: mangaRoot.path,
        relativePath: 'Series A',
        title: 'Series A',
      ),
    ])).single;
    final mangaId = seededManga.id;
    final mangaSourceKey = seededManga.sourceKey;
    await mangaRepository.saveProgressByKey(mangaId, 'chapter-2', 2);
    await mangaRepository.completeManga(mangaId);

    final manualMangaCover = File(
      '${mangaCoverDirectory.path}/manual_series_a.png',
    );
    await manualMangaCover.writeAsBytes(testPngBytes);
    await mangaRepository.setManualCover(
      mangaId,
      manualMangaCover.path,
      focus: MangaCoverFocus.right,
    );
    final metadataCoverFile = File(
      '${mangaCoverDirectory.path}/metadata_series_a.png',
    );
    await metadataCoverFile.writeAsBytes(testPngBytes);
    final seededMetadataUpdatedAt = DateTime(2026, 12, 20, 12);
    await mangaRepository.updateMetadata(
      mangaId,
      description: 'Manual manga synopsis',
      genres: const ['Drama', 'Mystery'],
      alternativeTitles: const ['Alternative Series A'],
      author: 'Author Name',
      status: 'ongoing',
      year: 2024,
      metadataSource: 'shikimori',
      externalId: '777',
      metadataCoverUrl: 'https://metadata.example/manga-cover.jpg',
      metadataCoverCachePath: metadataCoverFile.path,
      metadataUpdatedAt: seededMetadataUpdatedAt,
    );

    final seededAnimeBeforeClose = (await animeRepository.getAnimeById(
      animeId,
    ))!;
    final seededNote1 = seededAnimeBeforeClose.notes.firstWhere(
      (note) => note.episodePath == ep1.path,
    );
    final seededNote2 = seededAnimeBeforeClose.notes.firstWhere(
      (note) => note.episodePath == ep2.path,
    );
    final expectedLastWatchedAt = seededAnimeBeforeClose.lastWatchedAt!;
    final seededMangaBeforeClose = (await mangaRepository.getMangaById(
      mangaId,
    ))!;
    final expectedCompletedAt = seededMangaBeforeClose.completedAt!;
    final expectedLastReadAt = seededMangaBeforeClose.lastReadAt!;
    const expectedProgress = MangaProgress(
      chapterKey: 'chapter-2',
      chapter: 1,
      page: 2,
      completed: true,
    );

    // Seed valid preferences alongside wrong-type/corrupt values to prove
    // typed fallbacks do not damage the library.
    const corruptProgressKey =
        '${PreferencesStore.mangaProgressKeyPrefix}999999';
    SharedPreferences.setMockInitialValues({
      PreferencesStore.accentColorKey: 0xFF123456,
      PreferencesStore.themePresetKey: 'classicDark',
      PreferencesStore.reduceMotionKey: true,
      PreferencesStore.autoSkipKey: true,
      PreferencesStore.audioLanguageKey: 'eng,jpn',
      PreferencesStore.playerVolumeKey: 42.5,
      PreferencesStore.discordRpcKey: false,
      PreferencesStore.libraryFoldersKey: [animeRoot.path],
      PreferencesStore.librarySortKey: 'lastWatched',
      PreferencesStore.libraryListKey: true,
      PreferencesStore.libraryMediaModeKey: 'manga',
      PreferencesStore.mangaFoldersKey: [mangaRoot.path],
      PreferencesStore.mangaLibraryListKey: true,
      PreferencesStore.mangaAutoMergeKey: true,
      PreferencesStore.mangaCollapseDownloadCopiesKey: false,
      PreferencesStore.mangaDuplicateHintSeenKey: true,
      PreferencesStore.mangaReaderModeKey: 'longStrip',
      '${PreferencesStore.mangaDirectionKeyPrefix}$mangaSourceKey': 'rtl',
      PreferencesStore.metadataDefaultSourceKey: 'anilist',
      PreferencesStore.metadataAnimeSourceKey: 'jikan',
      PreferencesStore.metadataMangaSourceKey: 'shikimori',
      PreferencesStore.reduceTransparencyKey: 'yes',
      PreferencesStore.hardwareDecoderKey: 'bogus',
      PreferencesStore.subtitleLanguageKey: 123,
      PreferencesStore.seenVpnWarningKey: 'seen',
      corruptProgressKey: '{broken',
    });
    var prefs = await SharedPreferences.getInstance();
    var store = PreferencesStore(prefs);
    var mangaPrefs = MangaPreferences(prefs);
    expect(await mangaPrefs.writeProgress(mangaId, expectedProgress), isTrue);
    expect(
      await mangaPrefs.addMergeDecision(
        MangaMergeDecision(
          groupKey: 'chapter:hash-merge',
          kind: 'chapter',
          createdAt: DateTime(2026, 12, 21),
        ),
      ),
      isTrue,
    );

    void expectValidPreferences(PreferencesStore candidate) {
      expect(candidate.readAccentColorValue(), 0xFF123456);
      expect(candidate.readThemePresetId(), 'classicDark');
      expect(candidate.readReduceMotion(), isTrue);
      expect(candidate.readAutoSkip(), isTrue);
      expect(candidate.readAudioLanguage(), 'eng,jpn');
      expect(candidate.readPlayerVolume(), 42.5);
      expect(candidate.readDiscordRpcEnabled(), isFalse);
      expect(candidate.readLibraryFolders(), [animeRoot.path]);
      expect(candidate.readLibrarySort(), 'lastWatched');
      expect(candidate.readLibraryList(), isTrue);
      expect(candidate.readMediaLibraryMode(), 'manga');
      expect(candidate.readMangaFolders(), [mangaRoot.path]);
      expect(candidate.readMangaLibraryList(), isTrue);
      expect(candidate.readMangaAutoMerge(), isTrue);
      expect(candidate.readMangaCollapseDownloadCopies(), isFalse);
      expect(candidate.readMangaDuplicateHintSeen(), isTrue);
      expect(candidate.readMangaReaderMode(), 'longStrip');
      expect(candidate.readMangaDirection(mangaSourceKey), 'rtl');
      expect(candidate.readAnimeMetadataSource(), 'jikan');
      expect(candidate.readMangaMetadataSource(), 'shikimori');
      expect(candidate.readReduceTransparency(), isFalse);
      expect(candidate.readHardwareDecoder(), 'auto-safe');
      expect(
        candidate.readSubtitleLanguage(),
        PreferencesStore.defaultSubtitleLanguage,
      );
      expect(candidate.readSeenVpnWarning(), isFalse);
    }

    void expectAnimeUserData(Anime anime) {
      expect(anime.id, animeId);
      expect(anime.title, 'My Manual Anime');
      expect(anime.scanTitle, 'Scanned Show');
      expect(anime.episodePaths.toSet(), {ep1.path, ep2.path, ep3.path});
      expect(anime.watchedEpisodes.toSet(), {ep1.path, ep2.path});
      expect(anime.savedSecondsFor(ep3.path), 125);
      expect(anime.notes, hasLength(2));
      final note1 = anime.notes.firstWhere(
        (note) => note.episodePath == ep1.path,
      );
      expect(note1.timestampSeconds, 12);
      expect(note1.text, 'opening note');
      expect(note1.createdAt!.isAtSameMomentAs(seededNote1.createdAt!), isTrue);
      final note2 = anime.notes.firstWhere(
        (note) => note.episodePath == ep2.path,
      );
      expect(note2.timestampSeconds, 34);
      expect(note2.text, 'second episode note');
      expect(note2.createdAt!.isAtSameMomentAs(seededNote2.createdAt!), isTrue);
      expect(anime.customCollections.toSet(), {'Favorites', 'Weekend'});
      expect(anime.coverUrl, manualAnimeCover.path);
      expect(anime.status, AnimeStatus.completed);
      expect(anime.boundSource, 'anilist');
      expect(anime.boundExternalId, '9001');
      expect(anime.shikimoriId, 555);
      expect(anime.lastWatchedAt, isNotNull);
      expect(
        anime.lastWatchedAt!.isAtSameMomentAs(expectedLastWatchedAt),
        isTrue,
      );
    }

    void expectAnimeMetadata(
      Anime anime, {
      required String description,
      required Set<String> genres,
    }) {
      expect(anime.descripion, description);
      expect(anime.genres.toSet(), genres);
    }

    void expectMangaUserData(Manga manga) {
      expect(manga.id, mangaId);
      expect(manga.title, 'Series A');
      expect(manga.sourceKey, mangaSourceKey);
      expect(manga.chapters.map((chapter) => chapter.stableKey).toList(), [
        'chapter-1',
        'chapter-2',
        'chapter-3',
      ]);
      expect(manga.currentChapterKey, 'chapter-2');
      expect(manga.currentChapter, 1);
      expect(manga.currentPage, 2);
      expect(manga.completed, isTrue);
      expect(manga.completedAt, isNotNull);
      expect(manga.completedAt!.isAtSameMomentAs(expectedCompletedAt), isTrue);
      expect(manga.lastReadAt, isNotNull);
      expect(manga.lastReadAt!.isAtSameMomentAs(expectedLastReadAt), isTrue);
      expect(manga.coverCachePath, manualMangaCover.path);
      expect(manga.coverSourceKey, 'manual:right');
      expect(manga.duplicateGroup, 'title:$mangaSourceKey-dupes');
      expect(manga.duplicateSourceKeys, ['$mangaSourceKey-copy']);
      expect(manga.mergedSourceKeys, [mangaSourceKey, '$mangaSourceKey-copy']);
      expect(manga.chapters.last.duplicateGroup, 'chapter:chapter-3-duplicate');
      expect(manga.chapters.last.duplicateKeys, ['chapter-3-copy']);
    }

    void expectMangaMetadata(
      Manga manga, {
      required String description,
      required Set<String> genres,
      required List<String> alternativeTitles,
      required String author,
      required String status,
      required int year,
      required String source,
      required String externalId,
      required String coverUrl,
      required String coverCachePath,
      required DateTime updatedAt,
    }) {
      expect(manga.description, description);
      expect(manga.genres.toSet(), genres);
      expect(manga.alternativeTitles, alternativeTitles);
      expect(manga.author, author);
      expect(manga.status, status);
      expect(manga.year, year);
      expect(manga.metadataSource, source);
      expect(manga.externalId, externalId);
      expect(manga.metadataCoverUrl, coverUrl);
      expect(manga.metadataCoverCachePath, coverCachePath);
      expect(manga.metadataUpdatedAt, isNotNull);
      expect(manga.metadataUpdatedAt!.isAtSameMomentAs(updatedAt), isTrue);
    }

    Future<void> expectManualCoverOnDisk() async {
      expect(await manualMangaCover.exists(), isTrue);
      expect(await manualMangaCover.readAsBytes(), orderedEquals(testPngBytes));
    }

    // Simulate an app upgrade/relaunch: close both Isar databases and reopen
    // them from the same app documents directory.
    await animeDb.close();
    animeOpen = false;
    await mangaDb.close();
    mangaOpen = false;
    animeDb = await Isar.open(
      [AnimeSchema],
      directory: appDocs.path,
      inspector: false,
    );
    animeOpen = true;
    mangaDb = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: appDocs.path,
      inspector: false,
    );
    mangaOpen = true;
    animeRepository = AnimeRepository(animeDb);
    mangaRepository = MangaRepository(mangaDb);
    prefs = await SharedPreferences.getInstance();
    store = PreferencesStore(prefs);
    mangaPrefs = MangaPreferences(prefs);

    // Startup equivalents from lib/main.dart.
    await store.ensureMetadataSourceDefaults();
    expect(
      await migrateLegacyProgressStatusesOnce(
        repository: animeRepository,
        preferences: store,
      ),
      1,
    );
    expect(store.readProgressStatusMigrationDone(), isTrue);
    expect(
      (await animeRepository.getAnimeById(legacyAnime.id))!.status,
      AnimeStatus.watching,
    );

    expectValidPreferences(store);
    expect(
      prefs.getString(PreferencesStore.metadataDefaultSourceKey),
      'anilist',
    );
    expect(store.readProgressStatusMigrationDone(), isTrue);
    expect(mangaPrefs.readProgress(mangaId), expectedProgress);
    expect(mangaPrefs.mergedGroupKeys(), contains('chapter:hash-merge'));
    final corruptProgress = mangaPrefs.readProgressState(999999);
    expect(corruptProgress.isCorrupt, isTrue);
    expect(corruptProgress.value, isNull);
    expect(mangaPrefs.readProgress(999999), isNull);

    final reopenedAnime = (await animeRepository.getAnimeById(animeId))!;
    expectAnimeUserData(reopenedAnime);
    expectAnimeMetadata(
      reopenedAnime,
      description: 'Manual description override',
      genres: {'Action', 'Drama'},
    );

    final reopenedManga = (await mangaRepository.getMangaById(mangaId))!;
    expectMangaUserData(reopenedManga);
    expectMangaMetadata(
      reopenedManga,
      description: 'Manual manga synopsis',
      genres: {'Drama', 'Mystery'},
      alternativeTitles: const ['Alternative Series A'],
      author: 'Author Name',
      status: 'ongoing',
      year: 2024,
      source: 'shikimori',
      externalId: '777',
      coverUrl: 'https://metadata.example/manga-cover.jpg',
      coverCachePath: metadataCoverFile.path,
      updatedAt: seededMetadataUpdatedAt,
    );
    expect(await mangaRepository.getProgress(mangaId), expectedProgress);
    await expectManualCoverOnDisk();

    // Rescan the anime library with matching files.
    final rescannedAnime = (await animeRepository.reconcileScan(
      animeRoot.path,
      {
        'Scanned Show': [ep1.path, ep2.path, ep3.path],
      },
    )).single;
    expect(rescannedAnime.id, animeId);
    final afterAnimeRescan = (await animeRepository.getAnimeById(animeId))!;
    expectAnimeUserData(afterAnimeRescan);
    expectAnimeMetadata(
      afterAnimeRescan,
      description: 'Manual description override',
      genres: {'Action', 'Drama'},
    );

    // Rescan the manga library from a fresh scan with matching chapter keys.
    final rescannedManga = (await mangaRepository.reconcileScan(
      mangaRoot.path,
      [
        _scannedManga(
          root: mangaRoot.path,
          relativePath: 'Series A',
          title: 'Series A',
        ),
      ],
    )).single;
    expect(rescannedManga.id, mangaId);
    final afterMangaRescan = (await mangaRepository.getMangaById(mangaId))!;
    expectMangaUserData(afterMangaRescan);
    expectMangaMetadata(
      afterMangaRescan,
      description: 'Manual manga synopsis',
      genres: {'Drama', 'Mystery'},
      alternativeTitles: const ['Alternative Series A'],
      author: 'Author Name',
      status: 'ongoing',
      year: 2024,
      source: 'shikimori',
      externalId: '777',
      coverUrl: 'https://metadata.example/manga-cover.jpg',
      coverCachePath: metadataCoverFile.path,
      updatedAt: seededMetadataUpdatedAt,
    );
    expect(await mangaRepository.getProgress(mangaId), expectedProgress);
    await expectManualCoverOnDisk();

    // Explicit anime metadata refresh updates metadata fields but preserves
    // user-owned notes, progress, collections, status and manual cover.
    expect(
      await animeRepository.applyMetadata(
        animeId,
        const MetadataDetails(
          source: 'anilist',
          externalId: '9001',
          title: 'Metadata Title',
          malId: 555,
          description: 'Refreshed metadata synopsis',
          genres: ['Adventure'],
          coverUrl: 'https://metadata.example/refreshed-anime.jpg',
        ),
        replaceCover: true,
      ),
      isTrue,
    );
    final afterAnimeRefresh = (await animeRepository.getAnimeById(animeId))!;
    expectAnimeUserData(afterAnimeRefresh);
    expect(afterAnimeRefresh.manualCover, isTrue);
    expectAnimeMetadata(
      afterAnimeRefresh,
      description: 'Refreshed metadata synopsis',
      genres: {'Adventure'},
    );

    // Explicit manga metadata refresh replaces metadata fields but preserves
    // reading progress, completion and the manual cover selection.
    final refreshedMetadataUpdatedAt = DateTime(2026, 12, 27, 9, 30);
    final refreshedMetadataCoverPath =
        '${mangaCoverDirectory.path}/refreshed_metadata_cover.png';
    final updatedManga = await mangaRepository.updateMetadata(
      mangaId,
      description: 'Refreshed manga synopsis',
      genres: const ['Fantasy', 'Sci-Fi'],
      alternativeTitles: const ['Refreshed Alternative'],
      author: 'Refreshed Author',
      status: 'completed',
      year: 2025,
      metadataSource: 'anilist',
      externalId: '9002',
      metadataCoverUrl: 'https://metadata.example/refreshed-manga.jpg',
      metadataCoverCachePath: refreshedMetadataCoverPath,
      metadataUpdatedAt: refreshedMetadataUpdatedAt,
    );
    expect(updatedManga, isNotNull);
    final afterMangaRefresh = (await mangaRepository.getMangaById(mangaId))!;
    expectMangaUserData(afterMangaRefresh);
    expectMangaMetadata(
      afterMangaRefresh,
      description: 'Refreshed manga synopsis',
      genres: {'Fantasy', 'Sci-Fi'},
      alternativeTitles: const ['Refreshed Alternative'],
      author: 'Refreshed Author',
      status: 'completed',
      year: 2025,
      source: 'anilist',
      externalId: '9002',
      coverUrl: 'https://metadata.example/refreshed-manga.jpg',
      coverCachePath: refreshedMetadataCoverPath,
      updatedAt: refreshedMetadataUpdatedAt,
    );
    expect(await mangaRepository.getProgress(mangaId), expectedProgress);
    await expectManualCoverOnDisk();

    // Resetting all settings clears only preference categories. Library
    // rows, the progress mirror, merge decision, manual cover file and
    // one-time migration marker must all remain.
    await store.resetAllSettings();
    expect(
      store.readAccentColorValue(),
      PreferencesStore.defaultAccentColorValue,
    );
    expect(store.readThemePresetId(), PreferencesStore.defaultThemePresetId);
    expect(store.readReduceMotion(), isFalse);
    expect(store.readAutoSkip(), isFalse);
    expect(store.readAudioLanguage(), PreferencesStore.defaultAudioLanguage);
    expect(store.readPlayerVolume(), 100.0);
    expect(store.readDiscordRpcEnabled(), isTrue);
    expect(store.readLibraryFolders(), isEmpty);
    expect(store.readLibrarySort(), isNull);
    expect(store.readLibraryList(), isFalse);
    expect(store.readMediaLibraryMode(), 'anime');
    expect(store.readMangaFolders(), isEmpty);
    expect(store.readMangaLibraryList(), isFalse);
    expect(store.readMangaAutoMerge(), isFalse);
    expect(store.readMangaCollapseDownloadCopies(), isTrue);
    expect(store.readMangaDuplicateHintSeen(), isFalse);
    expect(store.readMangaReaderMode(), isNull);
    expect(store.readMangaDirection(mangaSourceKey), isNull);
    expect(store.readSeenVpnWarning(), isFalse);
    expect(store.readReduceTransparency(), isFalse);
    expect(store.readHardwareDecoder(), 'auto-safe');
    expect(
      store.readSubtitleLanguage(),
      PreferencesStore.defaultSubtitleLanguage,
    );
    expect(store.readAnimeMetadataSource(), 'anilist');
    expect(store.readMangaMetadataSource(), 'anilist');
    expect(
      prefs.getString(PreferencesStore.metadataDefaultSourceKey),
      'anilist',
    );
    expect(store.readProgressStatusMigrationDone(), isTrue);
    expect(mangaPrefs.readProgress(mangaId), expectedProgress);
    expect(mangaPrefs.mergedGroupKeys(), contains('chapter:hash-merge'));
    expect(mangaPrefs.readProgressState(999999).isCorrupt, isTrue);

    final animeAfterReset = (await animeRepository.getAnimeById(animeId))!;
    expectAnimeUserData(animeAfterReset);
    expectAnimeMetadata(
      animeAfterReset,
      description: 'Refreshed metadata synopsis',
      genres: {'Adventure'},
    );
    expect(
      (await animeRepository.getAnimeById(legacyAnime.id))!.status,
      AnimeStatus.watching,
    );
    final mangaAfterReset = (await mangaRepository.getMangaById(mangaId))!;
    expectMangaUserData(mangaAfterReset);
    expectMangaMetadata(
      mangaAfterReset,
      description: 'Refreshed manga synopsis',
      genres: {'Fantasy', 'Sci-Fi'},
      alternativeTitles: const ['Refreshed Alternative'],
      author: 'Refreshed Author',
      status: 'completed',
      year: 2025,
      source: 'anilist',
      externalId: '9002',
      coverUrl: 'https://metadata.example/refreshed-manga.jpg',
      coverCachePath: refreshedMetadataCoverPath,
      updatedAt: refreshedMetadataUpdatedAt,
    );
    expect(await mangaRepository.getProgress(mangaId), expectedProgress);
    await expectManualCoverOnDisk();
    expect(
      await migrateLegacyProgressStatusesOnce(
        repository: animeRepository,
        preferences: store,
      ),
      0,
    );
  });
}

Manga _scannedManga({
  required String root,
  required String relativePath,
  required String title,
}) {
  final sourceKey = '$root::$relativePath';
  final folderPath = '$root${Platform.pathSeparator}$relativePath';
  final specs = [
    ('chapter-1', 'Chapter 1', 2),
    ('chapter-2', 'Chapter 2', 3),
    ('chapter-3', 'Chapter 3', 1),
  ];
  final chapters = <MangaChapter>[
    for (var c = 0; c < specs.length; c++)
      MangaChapter.from(
        title: specs[c].$2,
        source: '$folderPath/${specs[c].$1}',
        stableKey: specs[c].$1,
        pages: [
          for (var p = 0; p < specs[c].$3; p++)
            MangaPage.image(
              source: '$folderPath/${specs[c].$1}/page-${p + 1}.jpg',
              aspectRatio: 1.5,
              size: 1024 + c * 100 + p,
            ),
        ],
      ),
  ];
  chapters.last
    ..duplicateGroup = 'chapter:chapter-3-duplicate'
    ..duplicateKeys = ['chapter-3-copy'];
  return Manga()
    ..sourceKey = sourceKey
    ..title = title
    ..rootPath = root
    ..relativePath = relativePath
    ..folderPath = folderPath
    ..chapters = chapters
    ..duplicateGroup = 'title:$sourceKey-dupes'
    ..duplicateSourceKeys = ['$sourceKey-copy']
    ..mergedSourceKeys = [sourceKey, '$sourceKey-copy'];
}
