import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/domain/anime.dart';

import 'manga_test_support.dart' show testPngBytes;

void main() {
  late Directory databaseDirectory;
  late Isar isar;
  late AnimeRepository repository;

  setUpAll(_initializeIsarCore);

  setUp(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'nekaido_anime_repository_',
    );
    isar = await Isar.open(
      [AnimeSchema],
      directory: databaseDirectory.path,
      inspector: false,
    );
    repository = AnimeRepository(isar);
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    await databaseDirectory.delete(recursive: true);
  });

  test(
    'opens pre-M1 Isar data and preserves local edits across rescan',
    () async {
      await isar.close();
      // Synthetic Linux x64 database written with the schema at 10dd246.
      final fixture = await File('test/fixtures/anime-pre-m1.isar.gz')
          .readAsBytes();
      await File('${databaseDirectory.path}/default.isar')
          .writeAsBytes(gzip.decode(fixture));
      isar = await Isar.open(
        [AnimeSchema],
        directory: databaseDirectory.path,
        inspector: false,
      );
      repository = AnimeRepository(isar);
      final original = (await repository.getAnimeByTitle('Custom'))!;
      expect(original.manualCover, isFalse);
      expect(original.genres, isEmpty);
      expect(original.metadataSource, isNull);
      expect(original.boundSource, 'shikimori');
      expect(original.boundExternalId, '42');
      expect(original.hasMetadata, isTrue);
      await repository.reconcileScan('/legacy', {
        'Original': ['/legacy/01.mkv', '/legacy/02.mkv'],
      });
      final saved = (await repository.getAnimeById(original.id))!;
      expect(saved.episodePaths, hasLength(2));
      expect(saved.title, 'Custom');
      expect(saved.descripion, 'legacy');
      expect(saved.coverUrl, '/cover.png');
      expect(saved.savedSecondsFor('/legacy/01.mkv'), 42);
      expect(saved.notes.single.text, 'OP');
      expect(saved.customCollections, ['Favorites']);
    },
    skip: Abi.current() != Abi.linuxX64,
  );

  test(
    'rebind without MAL ID rejects late AniSkip and scanner responses',
    () async {
      final anime = Anime()
        ..title = 'Local'
        ..coverUrl = '/manual.png'
        ..shikimoriId = 42;
      await repository.saveAnime(anime);
      final data = EpisodeSkipData()..episodePath = 'episode';
      expect(
        await repository.cacheSkipData(anime.id, data, expectedMalId: 42),
        isTrue,
      );
      const same = MetadataDetails(
        source: 'jikan',
        externalId: '42',
        title: 'Title',
        malId: 42,
      );
      await repository.applyMetadata(anime.id, same);
      expect((await repository.getAnimeById(anime.id))!.skipData, hasLength(1));
      const other = MetadataDetails(
        source: 'anilist',
        externalId: '101',
        title: 'Title',
        coverUrl: 'https://example.org/poster',
        description: '[b]Clean[/b]',
        genres: [' Action ', 'Экшен', 'Action', ''],
      );
      expect(await repository.applyMetadata(anime.id, other), isTrue);
      expect(
        await repository.applyMetadata(anime.id, same, expected: anime),
        isFalse,
      );
      expect(
        await repository.cacheSkipData(anime.id, data, expectedMalId: 42),
        isFalse,
      );
      expect(
        await repository.applyMetadata(anime.id, same, onlyIfMissing: true),
        isFalse,
      );
      final saved = (await repository.getAnimeById(anime.id))!;
      expect(saved.hasMetadata, isTrue);
      expect(saved.boundExternalId, '101');
      expect(saved.boundSource, 'anilist');
      expect(saved.shikimoriId, isNull);
      expect(saved.skipData, isEmpty);
      expect(saved.title, 'Local');
      expect(saved.coverUrl, '/manual.png');
      expect(saved.descripion, 'Clean');
      expect(saved.genres, ['Action', 'Экшен']);
    },
  );

  test('gallery cover survives picker cleanup, metadata refresh and invalid replacement', () async {
    final anime = Anime()
      ..title = 'Manual artwork'
      ..customCollections = ['Keep']
      ..ambientColorValue = 123;
    await repository.saveAnime(anime);
    final source = File('${databaseDirectory.path}/picker.png');
    await source.writeAsBytes(testPngBytes);
    await repository.saveGalleryCover(anime, source.path);
    await source.delete();
    final saved = (await repository.getAnimeById(anime.id))!;
    expect(saved.manualCover, isTrue);
    expect(saved.ambientColorValue, isNull);
    expect(await File(saved.coverUrl!).readAsBytes(), testPngBytes);
    await source.writeAsString('not an image');
    await expectLater(
      repository.saveGalleryCover(anime, source.path),
      throwsException,
    );
    await repository.applyMetadata(
      anime.id,
      const MetadataDetails(
        source: 'anilist',
        externalId: '101',
        title: 'Manual artwork',
        coverUrl: 'https://example.org/poster',
      ),
      replaceCover: true,
    );
    await repository.updateMetadata(
      anime.id,
      coverUrl: 'https://example.org/new',
    );
    final updated = (await repository.getAnimeById(anime.id))!;
    expect(updated.coverUrl, saved.coverUrl);
    expect(updated.customCollections, ['Keep']);
    expect(updated.metadataExternalId, '101');
  });

  test('persists anime without evaluating derived episode getters', () async {
    final anime = _AnimeWithGuardedGetters()
      ..title = 'Derived properties'
      ..episodePaths = ['/anime/10.mkv', '/anime/2.mkv', '/anime/1.mkv']
      ..watchedEpisodes = ['/anime/1.mkv'];

    expect(
      AnimeSchema.properties.keys,
      isNot(
        contains(
          anyOf(
            'sortedEpisodes',
            'nextEpisodeToPlay',
            'watchProgress',
            'progressFraction',
            'progressPercentage',
          ),
        ),
      ),
    );
    await repository.saveAnime(anime);

    final saved = await repository.getAnimeById(anime.id);
    expect(saved?.episodePaths, anime.episodePaths);
    expect(saved?.watchedEpisodes, anime.watchedEpisodes);
    expect(saved?.nextEpisodeToPlay, '/anime/2.mkv');
    expect(saved?.progressFraction, '1 / 3');
  });

  test(
    'marks all episodes watched in natural order and preserves existing ones',
    () async {
      final anime = Anime()
        ..title = 'Repository test'
        ..episodePaths = ['/anime/10.mkv', '/anime/2.mkv', '/anime/1.mkv']
        ..watchedEpisodes = ['/anime/2.mkv'];
      await repository.saveAnime(anime);

      await repository.markAllEpisodesWatched(anime.id);

      final savedAnime = await repository.getAnimeById(anime.id);
      expect(savedAnime?.watchedEpisodes, [
        '/anime/2.mkv',
        '/anime/1.mkv',
        '/anime/10.mkv',
      ]);
    },
  );

  test('is idempotent when all episodes are already watched', () async {
    final anime = Anime()
      ..title = 'Already watched'
      ..episodePaths = ['/anime/1.mkv', '/anime/2.mkv']
      ..watchedEpisodes = ['/anime/2.mkv', '/anime/1.mkv'];
    await repository.saveAnime(anime);

    await repository.markAllEpisodesWatched(anime.id);

    final savedAnime = await repository.getAnimeById(anime.id);
    expect(savedAnime?.watchedEpisodes, ['/anime/2.mkv', '/anime/1.mkv']);
  });

  test('does nothing when the anime id does not exist', () async {
    await expectLater(repository.markAllEpisodesWatched(999), completes);
  });

  test(
    'mutation outcomes distinguish changed, unchanged and missing records',
    () async {
      final anime = Anime()
        ..title = 'Outcome title'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/anime/1.mkv'];
      await repository.saveAnime(anime);

      expect(
        await repository.updateStatus(anime.id, AnimeStatus.planned),
        isA<Unchanged<bool>>(),
      );
      expect(
        await repository.updateStatus(anime.id, AnimeStatus.watching),
        isA<Applied<bool>>(),
      );
      expect(
        await repository.markEpisodeUnwatched(anime.id, '/anime/1.mkv'),
        isA<Unchanged<bool>>(),
      );
      expect(
        await repository.markEpisodeAsWatchedOutcome(anime.id, '/elsewhere'),
        isA<Unchanged<bool>>(),
      );
      expect(
        await repository.markEpisodeAsWatchedOutcome(anime.id, '/anime/1.mkv'),
        isA<Applied<bool>>(),
      );
      expect(
        await repository.addToCollection(anime.id, 'Favorites'),
        isA<Applied<bool>>(),
      );
      expect(
        await repository.addToCollection(anime.id, 'Favorites'),
        isA<Unchanged<bool>>(),
      );
      expect(
        await repository.addNote(anime.id, '/anime/1.mkv', 12, 'note'),
        isA<Applied<bool>>(),
      );
      final note = (await repository.getAnimeById(anime.id))!.notes.single;
      expect(
        await repository.deleteNote(anime.id, note.createdAt!),
        isA<Applied<bool>>(),
      );
      expect(
        await repository.deleteNote(anime.id, note.createdAt!),
        isA<Unchanged<bool>>(),
      );
      expect(await repository.deleteAnime(anime.id), isA<Applied<bool>>());
      expect(await repository.deleteAnime(anime.id), isA<Unchanged<bool>>());
      expect(
        await repository.updateStatus(anime.id, AnimeStatus.watching),
        isA<OperationFailure>(),
      );

      final missing = await repository.addNote(999, '/anime/1.mkv', 5, 'lost');
      expect(missing, isA<OperationFailure>());
      expect((missing as OperationFailure).reason, FailureReason.missing);
      expect(
        await repository.updateStatus(999, AnimeStatus.completed),
        isA<OperationFailure>(),
      );
      expect(
        await repository.markEpisodeAsWatchedOutcome(999, '/anime/1.mkv'),
        isA<OperationFailure>(),
      );
      expect(
        await repository.deleteNote(999, DateTime(2026)),
        isA<OperationFailure>(),
      );
      expect(
        await repository.addToCollection(999, 'Name'),
        isA<OperationFailure>(),
      );
      expect(await repository.deleteAnime(999), isA<OperationFailure>());
    },
  );

  test('Android folder rescan preserves progress and other sources', () async {
    const root = 'content://provider/tree/primary%3AAnime';
    const other = 'content://provider/tree/primary%3AOther';
    const first = '$root/document/primary%3AAnime%2Fshow%2F01.mkv';
    const second = '$root/document/primary%3AAnime%2Fshow%2F02.mkv';
    const third = '$other/document/primary%3AOther%2F03.mkv';
    final anime = (await repository.reconcileScan(root, {
      'Show': [first, second],
    })).single;
    await repository.reconcileScan(other, {
      'Show': [third],
    });
    await repository.addNote(anime.id, first, 5, 'keep');
    await repository.reconcileScan(root, {
      'Show': [second],
    });
    final saved = await repository.getAnimeById(anime.id);
    expect(saved!.episodePaths, containsAll([second, third]));
    expect(saved.episodePaths, isNot(contains(first)));
    expect(saved.notes.single.text, 'keep');
  });

  test(
    'unchanged rescan preserves records and does not notify watchers',
    () async {
      final root = databaseDirectory.path;
      final one = '$root/one.mkv';
      final two = '$root/two.mkv';
      final anime = (await repository.reconcileScan(root, {
        'Example': [one, two],
      })).single;
      await repository.addNote(anime.id, one, 5, 'keep');
      var notifications = 0;
      final subscription = isar.animes.watchObject(anime.id).listen((_) {
        notifications++;
      });
      addTearDown(subscription.cancel);
      final affected = await repository.reconcileScan(root, {
        'Example': [two, one],
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifications, 0);
      expect(affected.single.notes.single.text, 'keep');
      expect(affected.single.episodePaths, [one, two]);

      await repository.reconcileScan(root, {
        'Example': [two],
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifications, 1);
      final updated = await repository.getAnimeById(anime.id);
      expect(updated!.episodePaths, [two]);
      expect(updated.notes.single.text, 'keep');
    },
  );

  test('first saved playback progress promotes planned to watching', () async {
    final anime = Anime()
      ..title = 'Planned progress'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv', '/anime/2.mkv'];
    await repository.saveAnime(anime);

    await repository.savePlaybackPosition(anime.id, '/anime/1.mkv', 42);

    var saved = await repository.getAnimeById(anime.id);
    expect(saved!.status, AnimeStatus.watching);
    expect(saved.lastWatchedAt, isNotNull);
    expect(saved.playbackPositions.single.position, 42);

    final zero = Anime()
      ..title = 'Zero progress'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv'];
    await repository.saveAnime(zero);
    await repository.savePlaybackPosition(zero.id, '/anime/1.mkv', 0);
    saved = await repository.getAnimeById(zero.id);
    expect(saved!.status, AnimeStatus.planned);
  });

  test('marking a watched episode promotes planned to watching', () async {
    final anime = Anime()
      ..title = 'Planned watched'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv', '/anime/2.mkv'];
    await repository.saveAnime(anime);

    await repository.markEpisodeAsWatched(anime.id, '/anime/1.mkv');
    var saved = await repository.getAnimeById(anime.id);
    expect(saved!.status, AnimeStatus.watching);
    expect(saved.watchedEpisodes, ['/anime/1.mkv']);

    final invalid = Anime()
      ..title = 'Invalid path'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv'];
    await repository.saveAnime(invalid);
    await repository.markEpisodeAsWatched(invalid.id, '/elsewhere/1.mkv');
    saved = await repository.getAnimeById(invalid.id);
    expect(saved!.status, AnimeStatus.planned);
  });

  test('marking all episodes watched promotes planned with episodes', () async {
    final anime = Anime()
      ..title = 'Planned mark all'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/2.mkv', '/anime/1.mkv'];
    await repository.saveAnime(anime);
    await repository.markAllEpisodesWatched(anime.id);
    expect(
      (await repository.getAnimeById(anime.id))!.status,
      AnimeStatus.watching,
    );

    final empty = Anime()
      ..title = 'Planned no episodes'
      ..status = AnimeStatus.planned;
    await repository.saveAnime(empty);
    await repository.markAllEpisodesWatched(empty.id);
    expect(
      (await repository.getAnimeById(empty.id))!.status,
      AnimeStatus.planned,
    );
  });

  test('auto-promotion never overrides completed or dropped', () async {
    for (final status in [AnimeStatus.completed, AnimeStatus.dropped]) {
      final anime = Anime()
        ..title = 'Manual ${status.name}'
        ..status = status
        ..episodePaths = ['/anime/1.mkv', '/anime/2.mkv'];
      await repository.saveAnime(anime);

      await repository.savePlaybackPosition(anime.id, '/anime/1.mkv', 30);
      await repository.markEpisodeAsWatched(anime.id, '/anime/1.mkv');
      await repository.markAllEpisodesWatched(anime.id);

      final saved = await repository.getAnimeById(anime.id);
      expect(saved!.status, status);
    }
  });

  test('legacy planned records with progress normalize to watching', () async {
    final watched = Anime()
      ..title = 'Legacy watched'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv']
      ..watchedEpisodes = ['/anime/1.mkv'];
    final position = Anime()
      ..title = 'Legacy position'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv']
      ..playbackPositions = [
        PlaybackEntry()
          ..path = '/anime/1.mkv'
          ..position = 25,
      ];
    final cleanPlanned = Anime()
      ..title = 'Still planned'
      ..status = AnimeStatus.planned
      ..episodePaths = ['/anime/1.mkv']
      ..playbackPositions = [
        PlaybackEntry()
          ..path = '/anime/1.mkv'
          ..position = 0,
      ];
    final completed = Anime()
      ..title = 'Manual completed'
      ..status = AnimeStatus.completed
      ..episodePaths = ['/anime/1.mkv']
      ..watchedEpisodes = ['/anime/1.mkv'];
    for (final anime in [watched, position, cleanPlanned, completed]) {
      await repository.saveAnime(anime);
    }

    final promoted = await repository.normalizeProgressStatuses();

    expect(promoted, 2);
    expect(
      (await repository.getAnimeById(watched.id))!.status,
      AnimeStatus.watching,
    );
    expect(
      (await repository.getAnimeById(position.id))!.status,
      AnimeStatus.watching,
    );
    expect(
      (await repository.getAnimeById(cleanPlanned.id))!.status,
      AnimeStatus.planned,
    );
    expect(
      (await repository.getAnimeById(completed.id))!.status,
      AnimeStatus.completed,
    );
  });

  test(
    'persists anime state across actual Isar database close and disk reopen',
    () async {
      final root = databaseDirectory.path;
      final ep1 = '$root/Show/01.mkv';
      final ep2 = '$root/Show/02.mkv';
      final seeded = (await repository.reconcileScan(root, {
        'Original Name': [ep1, ep2],
      })).single;
      await repository.editAnimeDetails(seeded, 'Custom Display', '/cover.png');
      await repository.savePlaybackPosition(seeded.id, ep1, 42);
      await repository.markEpisodeAsWatched(seeded.id, ep1);
      await repository.addNote(seeded.id, ep1, 12, 'OP starts');
      await repository.addToCollection(seeded.id, 'Favorites');
      await repository.updateAmbientColor(seeded.id, '/cover.png', 0xFF336699);
      await repository.updateMetadata(seeded.id, shikimoriId: 42);
      await repository.cacheSkipData(
        seeded.id,
        expectedMalId: 42,
        EpisodeSkipData()
          ..episodePath = ep1
          ..intervals = [
            SkipIntervalDb()
              ..type = 'op'
              ..startTime = 10.0
              ..endTime = 100.0,
          ],
      );
      expect(
        await repository.cacheSkipData(
          seeded.id,
          EpisodeSkipData()..episodePath = ep1,
          expectedMalId: 42,
        ),
        isFalse,
      );

      // Close without deleting files and reopen from the same directory.
      await isar.close();
      isar = await Isar.open(
        [AnimeSchema],
        directory: databaseDirectory.path,
        inspector: false,
      );
      repository = AnimeRepository(isar);

      final reopened = await repository.getAnimeById(seeded.id);
      expect(reopened, isNotNull);
      expect(reopened!.title, 'Custom Display');
      expect(reopened.scanTitle, 'Original Name');
      expect(reopened.coverUrl, '/cover.png');
      expect(reopened.ambientColorValue, 0xFF336699);
      expect(reopened.status, AnimeStatus.watching);
      expect(reopened.watchedEpisodes, [ep1]);
      expect(reopened.savedSecondsFor(ep1), 42);
      expect(reopened.notes.single.text, 'OP starts');
      expect(reopened.customCollections, ['Favorites']);
      expect(reopened.skipData.single.intervals.single.endTime, 100.0);

      // Subsequent rescan matches by preserved scanTitle and keeps user state.
      await repository.reconcileScan(root, {
        'Original Name': [ep1, ep2],
      });
      final rescanned = await repository.getAnimeById(seeded.id);
      expect(rescanned!.title, 'Custom Display');
      expect(rescanned.savedSecondsFor(ep1), 42);
      expect(rescanned.notes.single.text, 'OP starts');
      expect(rescanned.customCollections, ['Favorites']);
    },
  );

  test('temporarily empty root preserves notes, collections and saved positions when files return', () async {
    final root = '${databaseDirectory.path}/root_a';
    final ep1 = '$root/Show/01.mkv';
    final seeded = (await repository.reconcileScan(root, {
      'Show': [ep1],
    })).single;
    await repository.savePlaybackPosition(seeded.id, ep1, 77);
    await repository.markEpisodeAsWatched(seeded.id, ep1);
    await repository.addNote(seeded.id, ep1, 30, 'keep note');
    await repository.addToCollection(seeded.id, 'Weekend');

    // Folder temporarily appears empty (e.g. unmounted subfolder).
    await repository.reconcileScan(root, {});
    final whileEmpty = await repository.getAnimeById(seeded.id);
    expect(whileEmpty!.episodePaths, isEmpty);
    expect(whileEmpty.savedSecondsFor(ep1), 77);
    expect(whileEmpty.notes.single.text, 'keep note');
    expect(whileEmpty.customCollections, ['Weekend']);

    // Files return on the next scan and progress/notes match again.
    await repository.reconcileScan(root, {
      'Show': [ep1],
    });
    final restored = await repository.getAnimeById(seeded.id);
    expect(restored!.episodePaths, [ep1]);
    expect(restored.savedSecondsFor(ep1), 77);
    expect(restored.watchedEpisodes, [ep1]);
    expect(restored.notes.single.text, 'keep note');
  });

  test('reconcileScan handles collision when a renamed anime matches an incoming scan title', () async {
    final rootA = '${databaseDirectory.path}/root_a';
    final rootB = '${databaseDirectory.path}/root_b';
    final seeded = (await repository.reconcileScan(rootA, {
      'Original Title': ['$rootA/01.mkv'],
    })).single;
    await repository.editAnimeDetails(seeded, 'Target Title', '');

    // Scanning another folder whose parsed title equals the manually renamed
    // title must not throw IsarError on Anime.title unique index.
    await repository.reconcileScan(rootB, {
      'Target Title': ['$rootB/01.mkv'],
    });

    final all = await isar.animes.where().findAll();
    expect(all, hasLength(2));
    final original = all.singleWhere((a) => a.id == seeded.id);
    expect(original.title, 'Target Title');
    expect(original.scanTitle, 'Original Title');
    expect(original.episodePaths, ['$rootA/01.mkv']);
    final incomer = all.singleWhere((a) => a.id != seeded.id);
    expect(incomer.title, 'Target Title (2)');
    expect(incomer.scanTitle, 'Target Title');
    expect(incomer.episodePaths, ['$rootB/01.mkv']);

    // A repeated scan resolves through scanTitle and creates no duplicates.
    await repository.reconcileScan(rootB, {
      'Target Title': ['$rootB/01.mkv'],
    });
    final rescanned = await isar.animes.where().findAll();
    expect(rescanned, hasLength(2));
    expect(
      rescanned.singleWhere((a) => a.id == seeded.id).title,
      'Target Title',
    );
  });
}

class _AnimeWithGuardedGetters extends Anime {
  Never _unexpectedGetter() => throw StateError('Derived getter was persisted');

  @override
  List<String> get sortedEpisodes => _unexpectedGetter();
  @override
  String? get nextEpisodeToPlay => _unexpectedGetter();
  @override
  double get watchProgress => _unexpectedGetter();
  @override
  String get progressFraction => _unexpectedGetter();
  @override
  String get progressPercentage => _unexpectedGetter();
}

Future<void> _initializeIsarCore() async {
  final packageConfigFile = File(
    Platform.packageConfig ??
        '${Directory.current.path}/.dart_tool/package_config.json',
  );
  final packageConfig =
      jsonDecode(await packageConfigFile.readAsString()) as Map;
  final packages = packageConfig['packages'] as List;
  final isarFlutterLibs = packages.cast<Map>().firstWhere(
    (package) => package['name'] == 'isar_community_flutter_libs',
  );
  final packageRoot = Directory.fromUri(
    Uri.parse(isarFlutterLibs['rootUri'] as String),
  );
  final libraryRelativePath = switch (Abi.current()) {
    Abi.linuxX64 || Abi.linuxArm64 => 'linux/libisar.so',
    Abi.macosX64 || Abi.macosArm64 => 'macos/libisar.dylib',
    Abi.windowsX64 || Abi.windowsArm64 => 'windows/isar.dll',
    _ => throw UnsupportedError('Isar tests do not support ${Abi.current()}.'),
  };

  await Isar.initializeIsarCore(
    libraries: {
      Abi.current():
          '${packageRoot.path}${Platform.pathSeparator}$libraryRelativePath',
    },
  );
}
