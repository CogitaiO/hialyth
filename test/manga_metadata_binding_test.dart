import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_metadata_service.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/metadata_request.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/providers/manga_metadata_provider.dart';

import 'manga_test_support.dart';

class _RecordingSource implements MetadataSource {
  _RecordingSource(this.id, {this.details = const {}, this.detailsError});

  @override
  final String id;
  final Map<String, MetadataDetails> details;
  final Object? detailsError;
  final List<String> searches = [];
  final List<String> detailCalls = [];

  @override
  String get displayName => id;

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    searches.add(query);
    return const [];
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    detailCalls.add(externalId);
    if (detailsError != null) throw detailsError!;
    return details[externalId];
  }
}

Manga _boundManga({
  required String metadataSource,
  required String externalId,
  String? coverPath,
  String? metadataCoverPath,
  String? coverSourceKey,
}) => Manga()
  ..sourceKey = '/library::Series'
  ..title = 'Local Title'
  ..rootPath = '/library'
  ..relativePath = 'Series'
  ..description = 'Old description'
  ..genres = ['Old']
  ..author = 'Old Author'
  ..status = 'ongoing'
  ..year = 2020
  ..metadataSource = metadataSource
  ..externalId = externalId
  ..metadataCoverUrl = metadataCoverPath == null
      ? null
      : 'https://shikimori.one/system/mangas/old.jpg'
  ..metadataCoverCachePath = metadataCoverPath
  ..coverCachePath = coverPath
  ..coverSourceKey = coverSourceKey
  ..currentChapterKey = 'folder:Series/Ch 1'
  ..currentChapter = 0
  ..currentPage = 2
  ..completed = false
  ..lastReadAt = DateTime(2025, 1, 2, 3, 4, 5);

(http.Client, _RecordingSource, _RecordingSource) _sources({
  required Map<String, MetadataDetails> anilistDetails,
  Map<String, MetadataDetails> shikimoriDetails = const {},
  Object? anilistError,
  bool coverFails = false,
}) {
  final shikimori = _RecordingSource('shikimori', details: shikimoriDetails);
  final anilist = _RecordingSource(
    'anilist',
    details: anilistDetails,
    detailsError: anilistError,
  );
  final client = MockClient((request) async {
    if (request.url.host == 'shikimori.one') {
      if (coverFails) return http.Response('unavailable', 503);
      return http.Response.bytes(buildPng(width: 2, height: 3), 200);
    }
    return http.Response('not found', 404);
  });
  return (client, shikimori, anilist);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'existing binding refreshes by bound source and id without searching',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_bound_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final manual = File('${temp.path}/manual.png')
        ..writeAsBytesSync(buildPng(width: 4, height: 6));
      final repository = MemoryMangaRepository();
      final manga = _boundManga(
        metadataSource: 'anilist',
        externalId: '77',
        coverPath: manual.path,
        coverSourceKey: 'manual:center',
      );
      await repository.saveManga(manga);
      final saved = (await repository.getMangaById(manga.id))!;

      final details = <String, MetadataDetails>{
        '77': const MetadataDetails(
          source: 'anilist',
          externalId: '77',
          title: 'Manga 77',
          description: 'Updated summary',
          genres: ['Action'],
          author: 'New Author',
          status: 'completed',
          year: 2024,
        ),
      };
      final (client, shikimori, anilist) = _sources(anilistDetails: details);
      final registry = MetadataRegistry(shikimori, [anilist]);
      final service = MangaMetadataService(registry: registry, client: client);
      addTearDown(() {
        service.dispose();
        client.close();
      });
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: MangaCoverCache(Directory('${temp.path}/covers')),
        sourceId: 'shikimori',
      );

      final result = await controller.lookup(saved);
      expect(result.applied, isTrue);
      expect(result.issue, isNull);
      expect(shikimori.searches, isEmpty);
      expect(anilist.searches, isEmpty);
      expect(shikimori.detailCalls, isEmpty);
      expect(anilist.detailCalls, ['77']);
      expect(result.manga!.metadataSource, 'anilist');
      expect(result.manga!.externalId, '77');
      expect(result.manga!.description, 'Updated summary');
      expect(result.manga!.genres, ['Action']);
      expect(result.manga!.author, 'New Author');
      expect(result.manga!.status, 'completed');
      expect(result.manga!.year, 2024);

      final stored = (await repository.getMangaById(saved.id))!;
      expect(stored.coverSourceKey, 'manual:center');
      expect(stored.coverCachePath, manual.path);
      expect(stored.currentChapterKey, 'folder:Series/Ch 1');
      expect(stored.currentPage, 2);
      expect(stored.completed, isFalse);
      expect(stored.lastReadAt, DateTime(2025, 1, 2, 3, 4, 5));
      expect(
        File(manual.path).readAsBytesSync(),
        buildPng(width: 4, height: 6),
      );
    },
  );

  test(
    'offline bound refresh keeps cached metadata, cover and local progress',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_bound_off_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final covers = Directory('${temp.path}/covers')..createSync();
      final previous = File('${covers.path}/previous.cover')
        ..writeAsBytesSync(buildPng(width: 2, height: 3));
      final manual = File('${temp.path}/manual.png')
        ..writeAsBytesSync(buildPng(width: 4, height: 6));
      final repository = MemoryMangaRepository();
      final manga = _boundManga(
        metadataSource: 'anilist',
        externalId: '77',
        coverPath: manual.path,
        coverSourceKey: 'manual',
        metadataCoverPath: previous.path,
      );
      await repository.saveManga(manga);
      final saved = (await repository.getMangaById(manga.id))!;

      final (client, shikimori, anilist) = _sources(
        anilistDetails: const {},
        anilistError: SocketException('offline'),
      );
      final registry = MetadataRegistry(shikimori, [anilist]);
      final service = MangaMetadataService(registry: registry, client: client);
      addTearDown(() {
        service.dispose();
        client.close();
      });
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: MangaCoverCache(covers),
        sourceId: 'shikimori',
      );

      final result = await controller.lookup(saved);
      expect(result.applied, isFalse);
      expect(result.issue?.reason, MetadataReason.offline);
      expect(anilist.detailCalls, ['77']);
      expect(shikimori.searches, isEmpty);

      final stored = (await repository.getMangaById(saved.id))!;
      expect(stored.description, 'Old description');
      expect(stored.genres, ['Old']);
      expect(stored.metadataSource, 'anilist');
      expect(stored.externalId, '77');
      expect(stored.metadataCoverCachePath, previous.path);
      expect(stored.coverSourceKey, 'manual');
      expect(stored.coverCachePath, manual.path);
      expect(stored.currentChapterKey, 'folder:Series/Ch 1');
      expect(stored.currentPage, 2);
      final resolved = MangaCoverCache.resolveState(stored);
      expect(resolved.origin, MangaCoverOrigin.manual);
      expect(resolved.path, manual.path);
    },
  );

  test(
    'cover download failure reuses a valid same-binding metadata cache',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_bound_cov_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final covers = Directory('${temp.path}/covers')..createSync();
      final previousBytes = buildPng(width: 2, height: 3);
      final previous = File('${covers.path}/previous.cover')
        ..writeAsBytesSync(previousBytes);
      final manual = File('${temp.path}/manual.png')
        ..writeAsBytesSync(buildPng(width: 4, height: 6));
      final repository = MemoryMangaRepository();
      final manga = _boundManga(
        metadataSource: 'anilist',
        externalId: '77',
        coverPath: manual.path,
        coverSourceKey: 'manual:left',
        metadataCoverPath: previous.path,
      );
      await repository.saveManga(manga);
      final saved = (await repository.getMangaById(manga.id))!;

      final details = <String, MetadataDetails>{
        '77': const MetadataDetails(
          source: 'anilist',
          externalId: '77',
          title: 'Manga 77',
          description: 'Updated summary',
          genres: ['Action'],
          coverUrl: 'https://shikimori.one/system/mangas/2.jpg',
        ),
      };
      final (client, shikimori, anilist) = _sources(
        anilistDetails: details,
        coverFails: true,
      );
      final registry = MetadataRegistry(shikimori, [anilist]);
      final service = MangaMetadataService(registry: registry, client: client);
      addTearDown(() {
        service.dispose();
        client.close();
      });
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: MangaCoverCache(covers),
        sourceId: 'shikimori',
      );

      final result = await controller.lookup(saved);
      expect(result.applied, isTrue);
      expect(result.issue?.reason, MetadataReason.coverUnavailable);
      final updated = result.manga!;
      expect(updated.metadataCoverCachePath, previous.path);
      expect(
        updated.metadataCoverUrl,
        'https://shikimori.one/system/mangas/old.jpg',
      );
      expect(updated.description, 'Updated summary');
      expect(updated.coverCachePath, manual.path);
      expect(updated.coverSourceKey, 'manual:left');
      expect(updated.currentPage, 2);
      expect(File(previous.path).readAsBytesSync(), previousBytes);
    },
  );

  test(
    'bad previous metadata bytes fall back to a valid scanned local cover',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_bound_bad_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final covers = Directory('${temp.path}/covers')..createSync();
      final previous = File('${covers.path}/previous.cover')
        ..writeAsBytesSync([1, 2, 3]);
      final scanned = File('${temp.path}/scanned.png')
        ..writeAsBytesSync(buildPng(width: 4, height: 6));
      final repository = MemoryMangaRepository();
      final manga = _boundManga(
        metadataSource: 'anilist',
        externalId: '77',
        coverPath: scanned.path,
        coverSourceKey: 'image:cover.png',
        metadataCoverPath: previous.path,
      );
      await repository.saveManga(manga);
      final saved = (await repository.getMangaById(manga.id))!;

      final details = <String, MetadataDetails>{
        '77': const MetadataDetails(
          source: 'anilist',
          externalId: '77',
          title: 'Manga 77',
          description: 'Updated summary',
          genres: ['Action'],
          coverUrl: 'https://shikimori.one/system/mangas/2.jpg',
        ),
      };
      final (client, shikimori, anilist) = _sources(
        anilistDetails: details,
        coverFails: true,
      );
      final registry = MetadataRegistry(shikimori, [anilist]);
      final service = MangaMetadataService(registry: registry, client: client);
      addTearDown(() {
        service.dispose();
        client.close();
      });
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: MangaCoverCache(covers),
        sourceId: 'shikimori',
      );

      final result = await controller.lookup(saved);
      expect(result.applied, isTrue);
      expect(result.issue?.reason, MetadataReason.coverUnavailable);
      final updated = result.manga!;
      expect(updated.metadataCoverCachePath, isNull);
      final resolved = MangaCoverCache.resolveState(updated);
      expect(resolved.origin, MangaCoverOrigin.scanned);
      expect(resolved.path, scanned.path);
      expect(updated.coverCachePath, scanned.path);
      expect(updated.coverSourceKey, 'image:cover.png');
    },
  );

  test(
    'manual selection can explicitly rebind a manga with an existing binding',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_rebind_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final manual = File('${temp.path}/manual.png')
        ..writeAsBytesSync(buildPng(width: 4, height: 6));
      final repository = MemoryMangaRepository();
      final manga = _boundManga(
        metadataSource: 'anilist',
        externalId: '77',
        coverPath: manual.path,
        coverSourceKey: 'manual:right',
      );
      await repository.saveManga(manga);
      final saved = (await repository.getMangaById(manga.id))!;

      final (client, shikimori, anilist) = _sources(
        anilistDetails: const {},
        shikimoriDetails: const {
          '2': MetadataDetails(
            source: 'shikimori',
            externalId: '2',
            title: 'Rebound',
            description: 'Rebound summary',
            genres: ['Drama'],
            author: 'Rebound Author',
          ),
        },
      );
      final registry = MetadataRegistry(shikimori, [anilist]);
      final service = MangaMetadataService(registry: registry, client: client);
      addTearDown(() {
        service.dispose();
        client.close();
      });
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: MangaCoverCache(Directory('${temp.path}/covers')),
        sourceId: 'shikimori',
      );

      final result = await controller.selectCandidate(
        saved,
        const MetadataCandidate(
          source: 'shikimori',
          externalId: '2',
          title: 'Rebound',
        ),
      );
      expect(result.applied, isTrue);
      expect(result.issue, isNull);
      expect(shikimori.detailCalls, ['2']);
      expect(anilist.detailCalls, isEmpty);
      expect(result.manga!.metadataSource, 'shikimori');
      expect(result.manga!.externalId, '2');
      expect(result.manga!.description, 'Rebound summary');
      expect(result.manga!.genres, ['Drama']);
      expect(result.manga!.coverSourceKey, 'manual:right');
      expect(result.manga!.coverCachePath, manual.path);
      expect(result.manga!.currentPage, 2);
      expect(result.manga!.lastReadAt, DateTime(2025, 1, 2, 3, 4, 5));
    },
  );
}
