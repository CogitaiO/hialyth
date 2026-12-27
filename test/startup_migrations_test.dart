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
}
