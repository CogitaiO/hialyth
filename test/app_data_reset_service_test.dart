import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/app_data_reset_service.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _RecordingArchiveCacheCleaner implements ArchiveCacheCleaner {
  int clears = 0;
  bool failNext = false;

  @override
  Future<void> clear() async {
    clears++;
    if (failNext) {
      failNext = false;
      throw StateError('archive clear failed');
    }
  }
}

class _FailingAnimeRepository extends AnimeRepository {
  _FailingAnimeRepository(super.db);

  int clearCalls = 0;
  bool failClear = false;
  Completer<void>? clearGate;

  @override
  Future<void> clearAll() async {
    clearCalls++;
    final gate = clearGate;
    if (gate != null) await gate.future;
    if (failClear) {
      failClear = false;
      throw StateError('anime clear failed');
    }
    await super.clearAll();
  }
}

class _FailingMangaRepository extends MangaRepository {
  _FailingMangaRepository(super.db);

  bool failClear = false;
  bool failManualCovers = false;

  @override
  Future<void> clearAll() async {
    if (failClear) {
      failClear = false;
      throw StateError('manga clear failed');
    }
    await super.clearAll();
  }

  @override
  Future<Set<String>> manualCoverPaths() async {
    if (failManualCovers) {
      failManualCovers = false;
      throw StateError('manual cover lookup failed');
    }
    return super.manualCoverPaths();
  }
}

class _FailingPreferencesStore extends PreferencesStore {
  _FailingPreferencesStore(super.prefs);

  bool failAnimeTracks = false;
  bool failMangaMetadata = false;
  bool failClearAll = false;

  @override
  Future<void> clearAnimeTrackPreferences() async {
    if (failAnimeTracks) {
      failAnimeTracks = false;
      throw StateError('anime track clear failed');
    }
    await super.clearAnimeTrackPreferences();
  }

  @override
  Future<void> clearMangaLibraryMetadata() async {
    if (failMangaMetadata) {
      failMangaMetadata = false;
      throw StateError('manga metadata clear failed');
    }
    await super.clearMangaLibraryMetadata();
  }

  @override
  Future<void> clearAll() async {
    if (failClearAll) {
      failClearAll = false;
      throw StateError('preferences clear failed');
    }
    await super.clearAll();
  }
}

Map<String, Object> _seedPreferences() => {
  PreferencesStore.accentColorKey: 0xFF123456,
  PreferencesStore.themePresetKey: 'classicDark',
  PreferencesStore.reduceMotionKey: true,
  PreferencesStore.audioLanguageKey: 'eng,jpn',
  PreferencesStore.playerVolumeKey: 42.5,
  PreferencesStore.discordRpcKey: false,
  PreferencesStore.libraryFoldersKey: ['/media'],
  PreferencesStore.libraryMediaModeKey: 'manga',
  PreferencesStore.mangaFoldersKey: ['/media'],
  PreferencesStore.mangaAutoMergeKey: true,
  PreferencesStore.mangaCollapseDownloadCopiesKey: false,
  PreferencesStore.mangaReaderModeKey: 'longStrip',
  '${PreferencesStore.mangaDirectionKeyPrefix}/media::Manga': 'ltr',
  'anime_7_audio': '{"id":"2"}',
  '${PreferencesStore.mangaProgressKeyPrefix}1': '{"chapter":0,"page":2}',
  PreferencesStore.mangaIgnoredEntriesKey: '[]',
  PreferencesStore.mangaMergeDecisionsKey: '[]',
  PreferencesStore.mangaHashMismatchesKey: ['a'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeIsarCoreForTests);

  late Directory root;
  late Isar animeIsar;
  late Isar mangaIsar;
  late AnimeRepository animeRepository;
  late MangaRepository mangaRepository;
  late Directory coverDirectory;
  late File videoFile;
  late File mangaFile;
  late _RecordingArchiveCacheCleaner archiveCleaner;
  late int imageCacheClears;
  late PreferencesStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('hialyth-reset-service-');
    final dbDir = Directory('${root.path}/db');
    await dbDir.create(recursive: true);
    animeIsar = await Isar.open(
      [AnimeSchema],
      directory: dbDir.path,
      inspector: false,
    );
    mangaIsar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: dbDir.path,
      inspector: false,
    );
    animeRepository = AnimeRepository(animeIsar);
    mangaRepository = MangaRepository(mangaIsar);
    await animeRepository.saveAnime(
      Anime()
        ..id = Isar.autoIncrement
        ..title = 'Show'
        ..episodePaths = ['${root.path}/media/Show - 01.mkv']
        ..watchedEpisodes = ['${root.path}/media/Show - 01.mkv']
        ..customCollections = ['Favorites']
        ..notes = [
          EpisodeNote()
            ..episodePath = 'ep'
            ..text = 'note',
        ],
    );
    final manga = Manga()
      ..sourceKey = '/media::Manga'
      ..title = 'Manga'
      ..rootPath = '/media'
      ..relativePath = 'Manga';
    await mangaIsar.writeTxn(() => mangaIsar.mangas.put(manga));

    final mediaDir = Directory('${root.path}/media');
    await mediaDir.create(recursive: true);
    videoFile = File('${mediaDir.path}/Show - 01.mkv')
      ..writeAsStringSync('user video bytes');
    mangaFile = File('${mediaDir.path}/manga.cbz')
      ..writeAsStringSync('user manga bytes');

    coverDirectory = Directory('${root.path}/app/manga_covers');
    await coverDirectory.create(recursive: true);
    await File('${coverDirectory.path}/cached.cover')
        .writeAsString('generated cover');

    SharedPreferences.setMockInitialValues(_seedPreferences());
    store = PreferencesStore(await SharedPreferences.getInstance());
    archiveCleaner = _RecordingArchiveCacheCleaner();
    imageCacheClears = 0;
  });

  tearDown(() async {
    await animeIsar.close(deleteFromDisk: true);
    await mangaIsar.close(deleteFromDisk: true);
    await root.delete(recursive: true);
  });

  AppDataResetService service() => AppDataResetService(
    animeRepository: animeRepository,
    mangaRepository: mangaRepository,
    preferences: store,
    mangaCoverDirectory: coverDirectory,
    archiveCacheCleaner: archiveCleaner,
    clearImageCache: () async => imageCacheClears++,
  );

  test('cache cleanup removes only generated caches', () async {
    await service().clearCache();

    expect(archiveCleaner.clears, 1);
    expect(imageCacheClears, 1);
    expect(coverDirectory.existsSync(), isFalse);
    expect(await animeIsar.animes.count(), 1);
    expect(await mangaIsar.mangas.count(), 1);
    expect(store.readAccentColorValue(), 0xFF123456);
    expect(store.readLibraryFolders(), ['/media']);
    expect(videoFile.readAsStringSync(), 'user video bytes');
    expect(mangaFile.readAsStringSync(), 'user manga bytes');
  });

  for (final focus in MangaCoverFocus.values) {
    test('cache cleanup keeps manual $focus cover until full reset', () async {
      final id = (await mangaRepository.getAllMangas()).single.id;
      final file = File('${coverDirectory.path}/selected.cover');
      await file.writeAsString('selected page');
      await mangaRepository.setManualCover(id, file.path, focus: focus);
      await service().clearCache();
      final manga = (await mangaRepository.getMangaById(id))!;
      expect(manga.coverCachePath, file.path);
      expect(MangaCoverCache.resolveState(manga).focus, focus);
      expect(await file.readAsString(), 'selected page');
      expect(
        await File('${coverDirectory.path}/cached.cover').exists(),
        isFalse,
      );
      await service().resetApplicationData();
      expect(await file.exists(), isFalse);
      expect(await mangaFile.readAsString(), 'user manga bytes');
    });
  }

  test('anime library removal clears anime DB and track prefs only', () async {
    await service().removeAnimeLibrary();

    expect(await animeIsar.animes.count(), 0);
    expect(await mangaIsar.mangas.count(), 1);
    expect(store.readAnimeTrackPreference(7, 'audio'), isNull);
    expect(store.readMangaFolders(), ['/media']);
    expect(store.readMangaReaderMode(), 'longStrip');
    expect(
      store.prefs.containsKey('${PreferencesStore.mangaProgressKeyPrefix}1'),
      isTrue,
    );
    expect(store.readLibraryFolders(), ['/media']);
    expect(coverDirectory.existsSync(), isTrue);
    expect(videoFile.existsSync(), isTrue);
    expect(mangaFile.existsSync(), isTrue);
  });

  test('manga library removal clears manga DB and its metadata only', () async {
    await service().removeMangaLibrary();

    expect(await mangaIsar.mangas.count(), 0);
    expect(await animeIsar.animes.count(), 1);
    final prefs = store.prefs;
    expect(
      prefs.containsKey('${PreferencesStore.mangaProgressKeyPrefix}1'),
      isFalse,
    );
    expect(prefs.containsKey(PreferencesStore.mangaIgnoredEntriesKey), isFalse);
    expect(prefs.containsKey(PreferencesStore.mangaMergeDecisionsKey), isFalse);
    expect(prefs.containsKey(PreferencesStore.mangaHashMismatchesKey), isFalse);
    expect(
      prefs.containsKey(
        '${PreferencesStore.mangaDirectionKeyPrefix}/media::Manga',
      ),
      isFalse,
    );
    expect(store.readMangaFolders(), ['/media']);
    expect(store.readMangaReaderMode(), 'longStrip');
    expect(store.readAnimeTrackPreference(7, 'audio'), isNotNull);
    expect(store.readLibraryFolders(), ['/media']);
    expect(coverDirectory.existsSync(), isTrue);
    expect(videoFile.existsSync(), isTrue);
    expect(mangaFile.existsSync(), isTrue);
  });

  test('settings resets are scoped and preserve libraries/media', () async {
    await service().resetSettings(PreferenceCategory.appearance);
    expect(
      store.readAccentColorValue(),
      PreferencesStore.defaultAccentColorValue,
    );
    expect(store.readThemePresetId(), PreferencesStore.defaultThemePresetId);
    expect(store.readReduceMotion(), isFalse);
    expect(store.readAudioLanguage(), 'eng,jpn');
    expect(store.readMangaReaderMode(), 'longStrip');
    expect(store.readLibraryFolders(), ['/media']);
    expect(await animeIsar.animes.count(), 1);

    await service().resetAllSettings();
    expect(store.readAudioLanguage(), PreferencesStore.defaultAudioLanguage);
    expect(store.readMangaReaderMode(), isNull);
    expect(store.readAnimeTrackPreference(7, 'audio'), isNull);
    expect(store.readMangaFolders(), isEmpty);
    expect(store.readLibraryFolders(), isEmpty);
    expect(
      store.prefs.containsKey('${PreferencesStore.mangaProgressKeyPrefix}1'),
      isTrue,
    );
    expect(
      store.prefs.containsKey(PreferencesStore.mangaIgnoredEntriesKey),
      isTrue,
    );
    expect(videoFile.existsSync(), isTrue);
    expect(mangaFile.existsSync(), isTrue);
  });

  test(
    'complete application data reset clears everything except user media',
    () async {
      await service().resetApplicationData();

      expect(await animeIsar.animes.count(), 0);
      expect(await mangaIsar.mangas.count(), 0);
      expect(store.prefs.getKeys(), isEmpty);
      expect(archiveCleaner.clears, 1);
      expect(imageCacheClears, 1);
      expect(coverDirectory.existsSync(), isFalse);
      expect(videoFile.readAsStringSync(), 'user video bytes');
      expect(mangaFile.readAsStringSync(), 'user manga bytes');
    },
  );

  test('partial full reset reports applied and remaining steps and retries only failures', () async {
    final failingManga = _FailingMangaRepository(mangaIsar)..failClear = true;
    final service = AppDataResetService(
      animeRepository: animeRepository,
      mangaRepository: failingManga,
      preferences: _FailingPreferencesStore(store.prefs),
      mangaCoverDirectory: coverDirectory,
      archiveCacheCleaner: archiveCleaner,
      clearImageCache: () async => imageCacheClears++,
    );

    final outcome = await service.resetApplicationData();
    expect(outcome, isA<Partial<ResetProgress>>());
    final progress = (outcome as Partial<ResetProgress>).committed;
    expect(
      progress.applied,
      containsAll([
        ResetStep.animeLibrary,
        ResetStep.preferences,
        ResetStep.covers,
        ResetStep.archiveCache,
        ResetStep.imageCache,
      ]),
    );
    expect(progress.remaining, {ResetStep.mangaLibrary});
    expect(await animeIsar.animes.count(), 0);
    expect(await mangaIsar.mangas.count(), 1);
    expect(store.prefs.getKeys(), isEmpty);

    // Retry through fresh service/repository wrappers as after a restart.
    final retryService = AppDataResetService(
      animeRepository: AnimeRepository(animeIsar),
      mangaRepository: _FailingMangaRepository(mangaIsar),
      preferences: PreferencesStore(store.prefs),
      mangaCoverDirectory: coverDirectory,
      archiveCacheCleaner: archiveCleaner,
      clearImageCache: () async => imageCacheClears++,
    );
    final retry = await retryService.resetApplicationData(
      steps: progress.remaining,
    );
    expect(retry, isA<Applied<ResetProgress>>());
    final retryProgress = (retry as Applied<ResetProgress>).value;
    expect(retryProgress.applied, {ResetStep.mangaLibrary});
    expect(retryProgress.remaining, isEmpty);
    expect(await mangaIsar.mangas.count(), 0);
    expect(archiveCleaner.clears, 1);
    expect(videoFile.readAsStringSync(), 'user video bytes');
    expect(mangaFile.readAsStringSync(), 'user manga bytes');
  });

  test(
    'cache cleanup partial failure retries only the failed cache step',
    () async {
      archiveCleaner.failNext = true;
      final service = AppDataResetService(
        animeRepository: animeRepository,
        mangaRepository: mangaRepository,
        preferences: store,
        mangaCoverDirectory: coverDirectory,
        archiveCacheCleaner: archiveCleaner,
        clearImageCache: () async => imageCacheClears++,
      );

      final outcome = await service.clearCache();
      expect(outcome, isA<Partial<ResetProgress>>());
      final progress = (outcome as Partial<ResetProgress>).committed;
      expect(progress.applied, {ResetStep.covers, ResetStep.imageCache});
      expect(progress.remaining, {ResetStep.archiveCache});
      expect(imageCacheClears, 1);
      expect(coverDirectory.existsSync(), isFalse);

      final replacement = File('${coverDirectory.path}/new.cover')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('new cover');
      final retry = await service.clearCache(steps: progress.remaining);
      expect(retry, isA<Applied<ResetProgress>>());
      expect((retry as Applied<ResetProgress>).value.applied, {
        ResetStep.archiveCache,
      });
      expect(imageCacheClears, 1);
      expect(replacement.existsSync(), isTrue);
    },
  );

  test(
    'anime removal partial failure retries only track preferences',
    () async {
      final failingAnime = _FailingAnimeRepository(animeIsar);
      final failingPrefs = _FailingPreferencesStore(store.prefs)
        ..failAnimeTracks = true;
      final service = AppDataResetService(
        animeRepository: failingAnime,
        mangaRepository: mangaRepository,
        preferences: failingPrefs,
        mangaCoverDirectory: coverDirectory,
        archiveCacheCleaner: archiveCleaner,
        clearImageCache: () async => imageCacheClears++,
      );

      final outcome = await service.removeAnimeLibrary();
      final progress = (outcome as Partial<ResetProgress>).committed;
      expect(progress.applied, {ResetStep.animeLibrary});
      expect(progress.remaining, {ResetStep.animeTrackPreferences});
      expect(await animeIsar.animes.count(), 0);
      expect(
        store.prefs.containsKey(
          '${PreferencesStore.animeTrackKeyPrefix}7_audio',
        ),
        isTrue,
      );

      final retry = await service.removeAnimeLibrary(steps: progress.remaining);
      expect(retry, isA<Applied<ResetProgress>>());
      expect(failingAnime.clearCalls, 1);
      expect(
        store.prefs.containsKey(
          '${PreferencesStore.animeTrackKeyPrefix}7_audio',
        ),
        isFalse,
      );
    },
  );

  test(
    'concurrent reset calls are rejected while the first is active',
    () async {
      final failingAnime = _FailingAnimeRepository(animeIsar);
      final gate = Completer<void>();
      failingAnime.clearGate = gate;
      final service = AppDataResetService(
        animeRepository: failingAnime,
        mangaRepository: mangaRepository,
        preferences: store,
        mangaCoverDirectory: coverDirectory,
        archiveCacheCleaner: archiveCleaner,
        clearImageCache: () async => imageCacheClears++,
      );

      final first = service.resetApplicationData(
        steps: {ResetStep.animeLibrary},
      );
      await Future<void>.delayed(Duration.zero);
      final second = await service.resetApplicationData(
        steps: {ResetStep.animeLibrary},
      );
      expect(second, isA<OperationFailure>());
      expect((second as OperationFailure).stage, 'busy');

      gate.complete();
      expect(await first, isA<Applied<ResetProgress>>());
    },
  );
}
