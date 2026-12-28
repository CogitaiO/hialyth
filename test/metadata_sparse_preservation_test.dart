import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initializeIsarCoreForTests);

  group('anime applyMetadata sparse refresh', () {
    late Directory databaseDirectory;
    late Isar isar;
    late AnimeRepository repository;

    setUp(() async {
      databaseDirectory = await Directory.systemTemp.createTemp(
        'nekaido_sparse_anime_',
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

    Future<Anime> seedAnime() async {
      final anime = Anime()
        ..title = 'Sparse Anime'
        ..metadataSource = 'shikimori'
        ..metadataExternalId = '42'
        ..shikimoriId = 42
        ..genres = ['Action', 'Drama']
        ..descripion = 'Existing synopsis'
        ..coverUrl = 'https://example.test/existing.jpg'
        ..episodePaths = ['/anime/01.mkv'];
      await repository.saveAnime(anime);
      return anime;
    }

    test(
      'same-binding sparse refresh preserves genres, description and cover',
      () async {
        final anime = await seedAnime();
        const differentCover = MetadataDetails(
          source: 'shikimori',
          externalId: '42',
          title: 'Sparse Anime',
          malId: 42,
          description: '',
          genres: [],
          coverUrl: 'https://example.test/other.jpg',
        );
        expect(
          await repository.applyMetadata(anime.id, differentCover),
          isTrue,
        );
        var saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.genres, ['Action', 'Drama']);
        expect(saved.descripion, 'Existing synopsis');
        expect(saved.coverUrl, 'https://example.test/existing.jpg');

        const noCover = MetadataDetails(
          source: 'shikimori',
          externalId: '42',
          title: 'Sparse Anime',
          malId: 42,
        );
        expect(await repository.applyMetadata(anime.id, noCover), isTrue);
        saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.genres, ['Action', 'Drama']);
        expect(saved.descripion, 'Existing synopsis');
        expect(saved.coverUrl, 'https://example.test/existing.jpg');
      },
    );

    test('same-binding non-empty genres replace existing genres', () async {
      final anime = await seedAnime();
      const refreshed = MetadataDetails(
        source: 'shikimori',
        externalId: '42',
        title: 'Sparse Anime',
        malId: 42,
        description: 'Fresh synopsis',
        genres: [' Fantasy ', 'Mystery', 'Fantasy', ''],
      );
      expect(await repository.applyMetadata(anime.id, refreshed), isTrue);

      final saved = (await repository.getAnimeById(anime.id))!;
      expect(saved.genres, ['Fantasy', 'Mystery']);
      expect(saved.descripion, 'Fresh synopsis');
    });

    test('binding change with empty genres clears old genres', () async {
      final anime = await seedAnime();
      const rebound = MetadataDetails(
        source: 'anilist',
        externalId: '77',
        title: 'Sparse Anime',
        description: '',
        genres: [],
      );
      expect(await repository.applyMetadata(anime.id, rebound), isTrue);

      final saved = (await repository.getAnimeById(anime.id))!;
      expect(saved.genres, isEmpty);
      expect(saved.boundSource, 'anilist');
      expect(saved.boundExternalId, '77');
      expect(saved.metadataSource, 'anilist');
      expect(saved.metadataExternalId, '77');
    });

    test(
      'manual poster survives replaceCover refresh; title-only edit does not',
      () async {
        final anime = await seedAnime();
        // A title-only edit keeps the existing cover and its metadata origin.
        await repository.editAnimeDetails(
          anime,
          'Renamed Anime',
          'https://example.test/existing.jpg',
        );
        var saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.manualCover, isFalse);
        const refresh = MetadataDetails(
          source: 'shikimori',
          externalId: '42',
          title: 'Renamed Anime',
          malId: 42,
          genres: ['Comedy'],
          coverUrl: 'https://example.test/metadata.jpg',
        );
        expect(
          await repository.applyMetadata(anime.id, refresh, replaceCover: true),
          isTrue,
        );
        saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.coverUrl, 'https://example.test/metadata.jpg');
        expect(saved.manualCover, isFalse);

        await repository.editAnimeDetails(
          saved,
          'Renamed Anime',
          'https://example.test/manual.jpg',
        );
        saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.manualCover, isTrue);
        expect(
          await repository.applyMetadata(
            anime.id,
            const MetadataDetails(
              source: 'shikimori',
              externalId: '42',
              title: 'Renamed Anime',
              malId: 42,
              genres: ['Slice of Life'],
              coverUrl: 'https://example.test/other.jpg',
            ),
            replaceCover: true,
          ),
          isTrue,
        );
        saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.coverUrl, 'https://example.test/manual.jpg');
        expect(saved.manualCover, isTrue);
        expect(saved.genres, ['Slice of Life']);

        // Clearing the manual poster allows metadata to fill it again.
        await repository.editAnimeDetails(saved, 'Renamed Anime', '');
        saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.coverUrl, isNull);
        expect(saved.manualCover, isFalse);
        expect(
          await repository.applyMetadata(
            anime.id,
            const MetadataDetails(
              source: 'shikimori',
              externalId: '42',
              title: 'Renamed Anime',
              malId: 42,
              coverUrl: 'https://example.test/restored.jpg',
            ),
          ),
          isTrue,
        );
        saved = (await repository.getAnimeById(anime.id))!;
        expect(saved.coverUrl, 'https://example.test/restored.jpg');
        expect(saved.manualCover, isFalse);
      },
    );
  });

  group('manga updateMetadata sparse refresh', () {
    late Directory databaseDirectory;
    late Isar isar;
    late MangaRepository repository;

    setUp(() async {
      databaseDirectory = await Directory.systemTemp.createTemp(
        'nekaido_sparse_manga_',
      );
      isar = await Isar.open(
        [MangaSchema],
        name: 'manga',
        directory: databaseDirectory.path,
        inspector: false,
      );
      repository = MangaRepository(isar);
    });

    tearDown(() async {
      await isar.close(deleteFromDisk: true);
      await databaseDirectory.delete(recursive: true);
    });

    Future<Manga> seedManga() async {
      final root = databaseDirectory.path;
      final manga = Manga()
        ..sourceKey = '$root::Sparse'
        ..title = 'Sparse Manga'
        ..rootPath = root
        ..relativePath = 'Sparse'
        ..folderPath = '$root/Sparse'
        ..description = 'Existing synopsis'
        ..genres = ['Action', 'Adventure']
        ..alternativeTitles = ['Existing Alt']
        ..author = 'Existing Author'
        ..status = 'ongoing'
        ..year = 2020
        ..metadataSource = 'shikimori'
        ..externalId = '42'
        ..metadataCoverUrl = 'https://example.test/existing.jpg'
        ..metadataCoverCachePath = '/cache/existing.jpg'
        ..metadataUpdatedAt = DateTime(2025, 1, 1)
        ..coverCachePath = '/manual/cover.png'
        ..coverSourceKey = 'manual:left';
      await repository.saveManga(manga);
      return (await repository.getMangaBySourceKey(manga.sourceKey))!;
    }

    test(
      'same-binding sparse refresh preserves populated metadata and cover',
      () async {
        final seeded = await seedManga();
        final updatedAt = DateTime(2026, 2, 3, 4, 5, 6);
        final updated = await repository.updateMetadata(
          seeded.id,
          expected: seeded,
          description: null,
          genres: const [],
          alternativeTitles: const [],
          author: '',
          status: null,
          year: null,
          metadataSource: 'shikimori',
          externalId: '42',
          metadataCoverUrl: null,
          metadataCoverCachePath: null,
          metadataUpdatedAt: updatedAt,
        );
        expect(updated, isNotNull);

        var stored = (await repository.getMangaById(seeded.id))!;
        expect(stored.description, 'Existing synopsis');
        expect(stored.genres, ['Action', 'Adventure']);
        expect(stored.alternativeTitles, ['Existing Alt']);
        expect(stored.author, 'Existing Author');
        expect(stored.status, 'ongoing');
        expect(stored.year, 2020);
        expect(stored.metadataSource, 'shikimori');
        expect(stored.externalId, '42');
        expect(stored.metadataCoverUrl, 'https://example.test/existing.jpg');
        expect(stored.metadataCoverCachePath, '/cache/existing.jpg');
        expect(stored.metadataUpdatedAt, updatedAt);
        expect(stored.coverCachePath, '/manual/cover.png');
        expect(stored.coverSourceKey, 'manual:left');

        final secondUpdatedAt = DateTime(2026, 2, 4);
        expect(
          await repository.updateMetadata(
            seeded.id,
            expected: stored,
            description: '',
            genres: const [],
            alternativeTitles: const [],
            author: '',
            status: '',
            year: null,
            metadataSource: 'shikimori',
            externalId: '42',
            metadataCoverUrl: '',
            metadataCoverCachePath: '/cache/ignored.jpg',
            metadataUpdatedAt: secondUpdatedAt,
          ),
          isNotNull,
        );
        stored = (await repository.getMangaById(seeded.id))!;
        expect(stored.description, 'Existing synopsis');
        expect(stored.genres, ['Action', 'Adventure']);
        expect(stored.alternativeTitles, ['Existing Alt']);
        expect(stored.author, 'Existing Author');
        expect(stored.status, 'ongoing');
        expect(stored.year, 2020);
        expect(stored.metadataCoverUrl, 'https://example.test/existing.jpg');
        expect(stored.metadataCoverCachePath, '/cache/existing.jpg');
        expect(stored.metadataUpdatedAt, secondUpdatedAt);
      },
    );

    test('same-binding non-empty metadata replaces existing values', () async {
      final seeded = await seedManga();
      final updatedAt = DateTime(2026, 3, 4, 5, 6, 7);
      expect(
        await repository.updateMetadata(
          seeded.id,
          expected: seeded,
          description: 'Fresh synopsis',
          genres: const ['Fantasy'],
          alternativeTitles: const ['Fresh Alt'],
          author: 'Fresh Author',
          status: 'completed',
          year: 2025,
          metadataSource: 'shikimori',
          externalId: '42',
          metadataCoverUrl: 'https://example.test/fresh.jpg',
          metadataCoverCachePath: '/cache/fresh.jpg',
          metadataUpdatedAt: updatedAt,
        ),
        isNotNull,
      );

      final stored = (await repository.getMangaById(seeded.id))!;
      expect(stored.description, 'Fresh synopsis');
      expect(stored.genres, ['Fantasy']);
      expect(stored.alternativeTitles, ['Fresh Alt']);
      expect(stored.author, 'Fresh Author');
      expect(stored.status, 'completed');
      expect(stored.year, 2025);
      expect(stored.metadataSource, 'shikimori');
      expect(stored.externalId, '42');
      expect(stored.metadataCoverUrl, 'https://example.test/fresh.jpg');
      expect(stored.metadataCoverCachePath, '/cache/fresh.jpg');
      expect(stored.metadataUpdatedAt, updatedAt);
      expect(stored.coverCachePath, '/manual/cover.png');
      expect(stored.coverSourceKey, 'manual:left');
    });

    test(
      'binding change with sparse metadata clears old source fields',
      () async {
        final seeded = await seedManga();
        final updatedAt = DateTime(2026, 4, 5, 6, 7, 8);
        expect(
          await repository.updateMetadata(
            seeded.id,
            expected: seeded,
            description: null,
            genres: const [],
            alternativeTitles: const [],
            author: '',
            status: null,
            year: null,
            metadataSource: 'anilist',
            externalId: '77',
            metadataCoverUrl: null,
            metadataCoverCachePath: null,
            metadataUpdatedAt: updatedAt,
          ),
          isNotNull,
        );

        final stored = (await repository.getMangaById(seeded.id))!;
        expect(stored.description, isNull);
        expect(stored.genres, isEmpty);
        expect(stored.alternativeTitles, isEmpty);
        expect(stored.author, isEmpty);
        expect(stored.status, isNull);
        expect(stored.year, isNull);
        expect(stored.metadataSource, 'anilist');
        expect(stored.externalId, '77');
        expect(stored.metadataCoverUrl, isNull);
        expect(stored.metadataCoverCachePath, isNull);
        expect(stored.metadataUpdatedAt, updatedAt);
        expect(stored.coverCachePath, '/manual/cover.png');
        expect(stored.coverSourceKey, 'manual:left');
      },
    );

    test(
      'same-binding same cover URL with null cache path keeps cached cover',
      () async {
        final seeded = await seedManga();
        expect(
          await repository.updateMetadata(
            seeded.id,
            expected: seeded,
            description: null,
            genres: const [],
            alternativeTitles: const [],
            author: '',
            status: null,
            year: null,
            metadataSource: 'shikimori',
            externalId: '42',
            metadataCoverUrl: 'https://example.test/existing.jpg',
            metadataCoverCachePath: null,
            metadataUpdatedAt: DateTime(2026, 5, 6),
          ),
          isNotNull,
        );

        final stored = (await repository.getMangaById(seeded.id))!;
        expect(stored.metadataCoverUrl, 'https://example.test/existing.jpg');
        expect(stored.metadataCoverCachePath, '/cache/existing.jpg');
      },
    );

    test(
      'same-binding new cover URL with null cache path drops stale cache path',
      () async {
        final seeded = await seedManga();
        expect(
          await repository.updateMetadata(
            seeded.id,
            expected: seeded,
            description: null,
            genres: const [],
            alternativeTitles: const [],
            author: '',
            status: null,
            year: null,
            metadataSource: 'shikimori',
            externalId: '42',
            metadataCoverUrl: 'https://example.test/new.jpg',
            metadataCoverCachePath: null,
            metadataUpdatedAt: DateTime(2026, 6, 7),
          ),
          isNotNull,
        );

        final stored = (await repository.getMangaById(seeded.id))!;
        expect(stored.metadataCoverUrl, 'https://example.test/new.jpg');
        expect(stored.metadataCoverCachePath, isNull);
        expect(stored.coverCachePath, '/manual/cover.png');
        expect(stored.coverSourceKey, 'manual:left');
      },
    );
  });
}
