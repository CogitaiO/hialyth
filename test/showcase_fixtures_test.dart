import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/demo/showcase_fixtures.dart';
import 'package:nekaido_pre/demo/showcase_storage.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _ControlledPrefs extends Fake implements SharedPreferences {
  final Map<String, Object> values = {};
  final Map<String, Object> cached = {};
  bool rejectWrites = false;
  bool throwWrites = false;

  @override
  bool? getBool(String key) => cached[key] as bool?;

  @override
  Future<void> reload() async {
    cached
      ..clear()
      ..addAll(values);
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    cached[key] = value;
    if (throwWrites) throw StateError('preference write threw');
    if (rejectWrites) return false;
    values[key] = value;
    return true;
  }
}

Future<(Isar, AnimeRepository)> _openRepository() async {
  final directory = await Directory.systemTemp.createTemp(
    'hialyth_showcase_seed_',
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
  return (isar, AnimeRepository(isar));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeIsarCoreForTests);

  test('showcase storage has its own database and preference namespace', () {
    final normalDatabase =
        '${Directory.systemTemp.path}${Platform.pathSeparator}Documents';
    final showcaseDatabase = ShowcaseStorage.databasePath(
      '${Directory.systemTemp.path}${Platform.pathSeparator}hialyth',
    );

    expect(showcaseDatabase, isNot(normalDatabase));
    expect(
      showcaseDatabase.split(Platform.pathSeparator).last,
      ShowcaseStorage.databaseDirectoryName,
    );
    expect(ShowcaseStorage.preferencesPrefix, isNotEmpty);
  });

  test(
    'preset fixtures cover layout statuses, progress, posters and long text',
    () {
      final fixtures = ShowcaseFixtures.presetAnimes();

      expect(fixtures, hasLength(8));
      expect(
        fixtures.map((anime) => anime.status).toSet(),
        AnimeStatus.values.toSet(),
      );
      expect(fixtures.any((anime) => anime.coverUrl == null), isTrue);
      expect(fixtures.any((anime) => anime.title.length > 50), isTrue);
      expect(fixtures.any((anime) => anime.watchProgress > 0), isTrue);
      expect(
        fixtures
            .where((anime) => anime.coverUrl != null)
            .every((anime) => anime.coverUrl!.startsWith('asset:')),
        isTrue,
      );
      expect(
        fixtures.every(
          (anime) =>
              anime.episodePaths.every((path) => path.startsWith('/showcase/')),
        ),
        isTrue,
      );
    },
  );

  test('bundles original local poster assets', () async {
    for (final asset in ShowcaseFixtures.posterAssets) {
      final image = await rootBundle.load(asset);
      expect(image.lengthInBytes, greaterThan(0));
    }
  });

  test('custom fixtures clamp episode values and accept local posters', () {
    final anime = ShowcaseFixtures.customAnime(
      title: ' Custom fixture ',
      episodes: 4,
      watched: 30,
      status: AnimeStatus.watching,
      cover: '/tmp/custom-poster.png',
    );

    expect(anime.title, 'Custom fixture');
    expect(anime.episodePaths, hasLength(4));
    expect(anime.watchedEpisodes, hasLength(4));
    expect(anime.coverUrl, '/tmp/custom-poster.png');
    expect(anime.status, AnimeStatus.watching);

    final windowsPoster = ShowcaseFixtures.customAnime(
      title: 'Windows poster',
      episodes: 1,
      watched: 0,
      status: AnimeStatus.planned,
      cover: r'C:\demo\poster.png',
    );
    expect(windowsPoster.coverUrl, r'C:\demo\poster.png');
  });

  test(
    'rejected seed marker preserves seeded data and retry acknowledges it',
    () async {
      final (isar, repository) = await _openRepository();
      final prefs = _ControlledPrefs()..rejectWrites = true;

      expect(
        await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs),
        isFalse,
      );
      expect(prefs.values['showcase_initial_fixtures_seeded'], isNull);
      expect(await isar.animes.count(), ShowcaseFixtures.presetAnimes().length);

      prefs.rejectWrites = false;
      expect(
        await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs),
        isTrue,
      );
      expect(prefs.values['showcase_initial_fixtures_seeded'], isTrue);
      expect(await isar.animes.count(), ShowcaseFixtures.presetAnimes().length);

      await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs);
      expect(await isar.animes.count(), ShowcaseFixtures.presetAnimes().length);
    },
  );

  test(
    'thrown seed marker write does not acknowledge or duplicate fixtures',
    () async {
      final (isar, repository) = await _openRepository();
      final prefs = _ControlledPrefs()..throwWrites = true;

      expect(
        await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs),
        isFalse,
      );
      expect(prefs.values['showcase_initial_fixtures_seeded'], isNull);
      expect(await isar.animes.count(), ShowcaseFixtures.presetAnimes().length);

      prefs.throwWrites = false;
      expect(
        await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs),
        isTrue,
      );
      expect(prefs.values['showcase_initial_fixtures_seeded'], isTrue);
      expect(await isar.animes.count(), ShowcaseFixtures.presetAnimes().length);
    },
  );

  test('acknowledged seed marker skips an untouched database', () async {
    final (isar, repository) = await _openRepository();
    final prefs = _ControlledPrefs()
      ..values['showcase_initial_fixtures_seeded'] = true;

    await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs);

    expect(await isar.animes.count(), 0);
  });
}
