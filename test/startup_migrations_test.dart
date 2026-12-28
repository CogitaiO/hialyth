import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/data/services/startup_migrations.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _RejectingStore extends PreferencesStore {
  _RejectingStore(super.prefs);

  @override
  Future<bool> writeProgressStatusMigrationDone() async => false;
}

class _UnreadableMarkerFile implements File {
  @override
  Future<bool> exists() async {
    throw const FileSystemException('marker read failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeIsarCoreForTests);

  test(
    'legacy planned progress is repaired once and explicit planned survives',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth_status_migration_',
      );
      addTearDown(() => directory.delete(recursive: true));
      var isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      var repository = AnimeRepository(isar);
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      var store = PreferencesStore(prefs);

      final legacy = Anime()
        ..title = 'Legacy planned'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv']
        ..watchedEpisodes = ['/anime/1.mkv'];
      await repository.saveAnime(legacy);

      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: store,
        ),
        1,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.watching,
      );
      expect(store.readProgressStatusMigrationDone(), isTrue);

      final explicit = Anime()
        ..title = 'Explicit planned'
        ..status = AnimeStatus.watching
        ..episodePaths = ['/anime/2.mkv'];
      await repository.saveAnime(explicit);
      await repository.savePlaybackPosition(explicit.id, '/anime/2.mkv', 30);
      expect(
        await repository.updateStatus(explicit.id, AnimeStatus.planned),
        const Applied<bool>(true),
      );

      // Simulate a second launch with a reopened database and fresh store
      // wrappers over the persisted preferences.
      await isar.close();
      isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      repository = AnimeRepository(isar);
      store = PreferencesStore(await SharedPreferences.getInstance());
      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: store,
        ),
        0,
      );
      expect(
        (await repository.getAnimeById(explicit.id))!.status,
        AnimeStatus.planned,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.watching,
      );
    },
  );

  test(
    'rejected migration marker resumes without repeating the repair',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth_status_migration_reject_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      final repository = AnimeRepository(isar);
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final legacy = Anime()
        ..title = 'Legacy planned'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv']
        ..watchedEpisodes = ['/anime/1.mkv'];
      await repository.saveAnime(legacy);

      await expectLater(
        migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: _RejectingStore(prefs),
        ),
        throwsA(isA<WriteRejected>()),
      );
      expect(
        PreferencesStore(prefs).readProgressStatusMigrationDone(),
        isFalse,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.watching,
      );

      final retried = await migrateLegacyProgressStatusesOnce(
        repository: repository,
        preferences: PreferencesStore(prefs),
      );
      expect(retried, 0);
      expect(PreferencesStore(prefs).readProgressStatusMigrationDone(), isTrue);
    },
  );

  test(
    'explicit planned progress survives prefs loss when marker file exists',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth_status_migration_prefs_loss_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      final repository = AnimeRepository(isar);
      final markerFile = progressStatusMigrationMarkerFile(directory);
      SharedPreferences.setMockInitialValues({'pref_discord': false});

      final legacy = Anime()
        ..title = 'Legacy planned'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv']
        ..watchedEpisodes = ['/anime/1.mkv'];
      await repository.saveAnime(legacy);
      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: PreferencesStore(await SharedPreferences.getInstance()),
          markerFile: markerFile,
        ),
        1,
      );
      expect(await markerFile.exists(), isTrue);

      final explicit = Anime()
        ..title = 'Explicit planned'
        ..status = AnimeStatus.watching
        ..episodePaths = ['/anime/2.mkv'];
      await repository.saveAnime(explicit);
      await repository.savePlaybackPosition(explicit.id, '/anime/2.mkv', 30);
      expect(
        (await repository.updateStatus(
          explicit.id,
          AnimeStatus.planned,
        )).isSuccess,
        isTrue,
      );

      // Simulate prefs loss while the anime database and marker file survive.
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);
      expect(store.readProgressStatusMigrationDone(), isFalse);
      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: store,
          markerFile: markerFile,
        ),
        0,
      );
      expect(store.readProgressStatusMigrationDone(), isTrue);
      expect(
        (await repository.getAnimeById(explicit.id))!.status,
        AnimeStatus.planned,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.watching,
      );
      expect(await markerFile.exists(), isTrue);
    },
  );

  test('prefs marker creates missing marker file and skips repair', () async {
    final directory = await Directory.systemTemp.createTemp(
      'hialyth_status_migration_file_repair_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final isar = await Isar.open(
      [AnimeSchema],
      directory: directory.path,
      inspector: false,
    );
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
    });
    final repository = AnimeRepository(isar);
    final markerFile = progressStatusMigrationMarkerFile(directory);
    SharedPreferences.setMockInitialValues({
      'pref_discord': false,
      PreferencesStore.progressStatusMigrationKey: true,
    });
    final legacy = Anime()
      ..title = 'Legacy planned'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv']
      ..watchedEpisodes = ['/anime/1.mkv'];
    await repository.saveAnime(legacy);
    expect(await markerFile.exists(), isFalse);

    expect(
      await migrateLegacyProgressStatusesOnce(
        repository: repository,
        preferences: PreferencesStore(await SharedPreferences.getInstance()),
        markerFile: markerFile,
      ),
      0,
    );
    expect(await markerFile.exists(), isTrue);
    expect(
      (await repository.getAnimeById(legacy.id))!.status,
      AnimeStatus.planned,
    );
  });

  test(
    'existing marker file skips repair when prefs marker restore is rejected',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth_status_migration_restore_reject_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      final repository = AnimeRepository(isar);
      final markerFile = progressStatusMigrationMarkerFile(directory);
      await markerFile.writeAsString('watching_v1\n');
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final legacy = Anime()
        ..title = 'Legacy planned'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv']
        ..watchedEpisodes = ['/anime/1.mkv'];
      await repository.saveAnime(legacy);

      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: _RejectingStore(prefs),
          markerFile: markerFile,
        ),
        0,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.planned,
      );
      expect(
        PreferencesStore(prefs).readProgressStatusMigrationDone(),
        isFalse,
      );
      expect(await markerFile.exists(), isTrue);
    },
  );

  test('prefs marker rejection throws without creating marker file', () async {
    final directory = await Directory.systemTemp.createTemp(
      'hialyth_status_migration_reject_file_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final isar = await Isar.open(
      [AnimeSchema],
      directory: directory.path,
      inspector: false,
    );
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
    });
    final repository = AnimeRepository(isar);
    final markerFile = progressStatusMigrationMarkerFile(directory);
    SharedPreferences.setMockInitialValues({'pref_discord': false});
    final prefs = await SharedPreferences.getInstance();
    final legacy = Anime()
      ..title = 'Legacy planned'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv']
      ..watchedEpisodes = ['/anime/1.mkv'];
    await repository.saveAnime(legacy);

    await expectLater(
      migrateLegacyProgressStatusesOnce(
        repository: repository,
        preferences: _RejectingStore(prefs),
        markerFile: markerFile,
      ),
      throwsA(isA<WriteRejected>()),
    );
    expect(await markerFile.exists(), isFalse);
    expect(
      (await repository.getAnimeById(legacy.id))!.status,
      AnimeStatus.watching,
    );

    final retried = await migrateLegacyProgressStatusesOnce(
      repository: repository,
      preferences: PreferencesStore(prefs),
      markerFile: markerFile,
    );
    expect(retried, 0);
    expect(PreferencesStore(prefs).readProgressStatusMigrationDone(), isTrue);
    expect(await markerFile.exists(), isTrue);
  });

  test(
    'marker file write failure does not block startup or repeat repair',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth_status_migration_file_failure_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      final repository = AnimeRepository(isar);
      final markerFile = File(
        '${directory.path}${Platform.pathSeparator}missing'
        '${Platform.pathSeparator}$progressStatusMigrationMarkerName',
      );
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final legacy = Anime()
        ..title = 'Legacy planned'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv']
        ..watchedEpisodes = ['/anime/1.mkv'];
      await repository.saveAnime(legacy);

      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: PreferencesStore(prefs),
          markerFile: markerFile,
        ),
        1,
      );
      expect(PreferencesStore(prefs).readProgressStatusMigrationDone(), isTrue);
      expect(await markerFile.exists(), isFalse);

      final explicit = Anime()
        ..title = 'Explicit planned'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/2.mkv']
        ..watchedEpisodes = ['/anime/2.mkv'];
      await repository.saveAnime(explicit);
      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: PreferencesStore(prefs),
          markerFile: markerFile,
        ),
        0,
      );
      expect(
        (await repository.getAnimeById(explicit.id))!.status,
        AnimeStatus.planned,
      );
    },
  );

  test(
    'unreadable marker file defers repair instead of promoting records',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth_status_migration_unreadable_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final isar = await Isar.open(
        [AnimeSchema],
        directory: directory.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      final repository = AnimeRepository(isar);
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);
      final legacy = Anime()
        ..title = 'Explicit planned kept'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv']
        ..watchedEpisodes = ['/anime/1.mkv'];
      await repository.saveAnime(legacy);

      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: store,
          markerFile: _UnreadableMarkerFile(),
        ),
        0,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.planned,
      );
      expect(store.readProgressStatusMigrationDone(), isFalse);

      // A later readable launch confirms absence and performs the repair.
      expect(
        await migrateLegacyProgressStatusesOnce(
          repository: repository,
          preferences: store,
          markerFile: progressStatusMigrationMarkerFile(directory),
        ),
        1,
      );
      expect(
        (await repository.getAnimeById(legacy.id))!.status,
        AnimeStatus.watching,
      );
    },
  );

  test('marker file helper targets the database directory', () async {
    final directory = await Directory.systemTemp.createTemp(
      'hialyth_status_migration_path_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final markerFile = progressStatusMigrationMarkerFile(directory);
    expect(
      markerFile.path,
      '${directory.path}${Platform.pathSeparator}'
      '$progressStatusMigrationMarkerName',
    );
    expect(markerFile.parent.path, directory.path);
  });
}
