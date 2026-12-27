import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_metadata_service.dart';
import 'package:nekaido_pre/data/services/metadata_request.dart';
import 'package:nekaido_pre/providers/manga_metadata_provider.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

Map<String, dynamic> _searchItem({
  required int id,
  required String name,
  String? russian,
  String? image,
}) => {
  'id': id,
  'name': name,
  'russian': ?russian,
  'kind': 'manga',
  'status': 'released',
  'aired_on': '1998-01-01',
  'score': '8.7',
  'image': {'original': image ?? '/system/mangas/$id.jpg'},
};

Map<String, dynamic> _detailsItem({
  required int id,
  required String name,
  String? russian,
  String? description,
}) => {
  ..._searchItem(id: id, name: name, russian: russian),
  'description':
      description ??
      '[b]Summary[/b]\n[url=https://example.com]read more[/url]\n'
          '[[Миямото]] · [[outer [[inner]]]]\n&amp; notes',
  'japanese': ['Japanese $name'],
  'english': ['English $name'],
  'synonyms': ['Synonym $name'],
  'genres': [
    {'id': 1, 'name': 'Action', 'russian': 'Экшен'},
    {'id': 2, 'name': 'Drama'},
  ],
  'authors': [
    {'name': 'Author One', 'russian': 'Автор Один'},
    {'name': 'Author Two'},
  ],
};

http.Client _metadataClient({
  Map<String, List<Map<String, dynamic>>> searchByQuery = const {},
  Map<int, Map<String, dynamic>> detailsById = const {},
  List<int> coverBytes = const [9, 8, 7],
  int searchStatus = 200,
  int detailsStatus = 200,
}) {
  return MockClient((request) async {
    final path = request.url.path;
    if (path == '/api/mangas') {
      if (searchStatus != 200) return http.Response('error', searchStatus);
      final query = request.url.queryParameters['search'] ?? '';
      final data = searchByQuery[query] ?? const [];
      return http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    final match = RegExp(r'^/api/mangas/(\d+)$').firstMatch(path);
    if (match != null) {
      if (detailsStatus != 200) return http.Response('error', detailsStatus);
      final id = int.parse(match.group(1)!);
      final data = detailsById[id];
      if (data == null) return http.Response('not found', 404);
      return http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (path.startsWith('/system/mangas/')) {
      return http.Response.bytes(coverBytes, 200);
    }
    return http.Response('not found', 404);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed directory, invalid cover and retry preserve only confirmed cache paths', () async {
    final root = Directory.systemTemp.createTempSync('metadata_cache_');
    addTearDown(() => root.deleteSync(recursive: true));
    final blocker = File('${root.path}/blocked')..writeAsStringSync('keep');
    final repository = MemoryMangaRepository();
    final saved = (await repository.reconcileScan('/library', [
      Manga()
        ..title = 'Title'
        ..rootPath = '/library'
        ..sourceKey = '/library::Title'
        ..coverCachePath = 'manual',
    ])).single;
    Future<MangaLookupResult> lookup(
      Directory directory,
      List<int> bytes,
    ) async {
      final service = MangaMetadataService(
        client: _metadataClient(
          searchByQuery: {
            'Title': [_searchItem(id: 1, name: 'Title')],
          },
          detailsById: {1: _detailsItem(id: 1, name: 'Title')},
          coverBytes: bytes,
        ),
      );
      addTearDown(service.dispose);
      return MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: MangaCoverCache(directory),
      ).lookup(saved);
    }

    final png = buildPng(width: 2, height: 3);
    final blocked = await lookup(Directory(blocker.path), png);
    expect(blocked.applied, isTrue);
    expect(blocked.issue?.reason, MetadataReason.coverUnavailable);
    expect(blocked.manga!.metadataCoverCachePath, isNull);
    final invalid = await lookup(root, [9, 8, 7]);
    expect(invalid.issue?.reason, MetadataReason.coverUnavailable);
    expect(invalid.manga!.metadataCoverCachePath, isNull);
    final good = await lookup(root, png);
    expect(good.issue, isNull);
    final path = good.manga!.metadataCoverCachePath!;
    final partial = await lookup(root, [1, 2, 3]);
    expect(partial.issue?.reason, MetadataReason.coverUnavailable);
    expect(partial.manga!.metadataCoverCachePath, path);
    expect(partial.manga!.coverCachePath, 'manual');
    expect(File(path).readAsBytesSync(), png);
    expect(blocker.readAsStringSync(), 'keep');
  });

  test('Shikimori service parses search, details, BBCode and titles', () async {
    final service = MangaMetadataService(
      client: _metadataClient(
        searchByQuery: {
          'Berserk': [
            _searchItem(id: 2, name: 'Berserk', russian: 'Берсерк'),
            _searchItem(id: 3, name: 'Berserk: Other', russian: 'Другой'),
          ],
        },
        detailsById: {
          2: _detailsItem(id: 2, name: 'Berserk', russian: 'Берсерк'),
        },
      ),
    );

    final results = await service.search(' Berserk ');
    expect(results, hasLength(2));
    expect(results.first.title, 'Берсерк');
    expect(results.first.alternativeTitles, contains('Berserk'));
    expect(results.first.coverUrl, contains('/system/mangas/2.jpg'));
    expect(results.first.year, 1998);

    final details = await service.fetchDetails('2');
    expect(details, isNotNull);
    expect(details.title, 'Берсерк');
    expect(details.description, contains('Summary'));
    expect(details.description, isNot(contains('[b]')));
    expect(details.description, isNot(contains('[[')));
    expect(details.description, isNot(contains(']]')));
    expect(details.description, contains('Миямото'));
    expect(details.description, contains('outer inner'));
    expect(details.description, contains('& notes'));
    expect(details.genres, ['Экшен', 'Drama']);
    expect(details.author, 'Автор Один, Author Two');
    expect(details.status, 'released');
    expect(details.year, 1998);
    expect(
      details.alternativeTitles,
      containsAll([
        'Berserk',
        'English Berserk',
        'Japanese Berserk',
        'Synonym Berserk',
      ]),
    );

    final best = await service.fetchBestMatch('Berserk');
    expect(best?.externalId, '2');
    service.dispose();
  });

  test(
    'metadata controller caches poster separately and keeps local cover',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_meta_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final localCover = File('${temp.path}/local.cover')
        ..writeAsBytesSync([1, 2, 3]);
      final repository = MemoryMangaRepository();
      final saved = (await repository.reconcileScan('/library', [
        Manga()
          ..sourceKey = '/library::Series'
          ..title = 'Berserk'
          ..rootPath = '/library'
          ..relativePath = 'Series'
          ..coverCachePath = localCover.path
          ..chapters = [
            MangaChapter.from(
              title: 'Ch 1',
              source: '/library/Series/Ch 1',
              stableKey: 'folder:Series/Ch 1',
              pages: [MangaPage.image(source: '/library/Series/Ch 1/1.jpg')],
            ),
          ],
      ])).single;
      final coverCache = MangaCoverCache(Directory('${temp.path}/covers'));
      final service = MangaMetadataService(
        client: _metadataClient(
          searchByQuery: {
            'Berserk': [
              _searchItem(id: 2, name: 'Berserk', russian: 'Берсерк'),
            ],
          },
          detailsById: {
            2: _detailsItem(id: 2, name: 'Berserk', russian: 'Берсерк'),
          },
          coverBytes: buildPng(width: 2, height: 3),
        ),
      );
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: coverCache,
      );

      final updated = await controller.autoLookup(saved);
      expect(updated, isNotNull);
      expect(updated!.metadataSource, 'shikimori');
      expect(updated.externalId, '2');
      expect(updated.metadataUpdatedAt, isNotNull);
      expect(updated.description, contains('Summary'));
      expect(updated.genres, contains('Экшен'));
      expect(updated.author, contains('Автор'));
      expect(updated.metadataCoverCachePath, isNotNull);
      expect(
        File(updated.metadataCoverCachePath!).readAsBytesSync(),
        buildPng(width: 2, height: 3),
      );
      // The user's local cover cache was not overwritten.
      expect(updated.coverCachePath, localCover.path);
      expect(localCover.readAsBytesSync(), [1, 2, 3]);
      expect(updated.coverSourceKey, isNull);
      service.dispose();
    },
  );

  test(
    'ambiguous titles require manual selection and offline keeps cache',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_meta_off_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final repository = MemoryMangaRepository();
      final saved = (await repository.reconcileScan('/library', [
        Manga()
          ..sourceKey = '/library::Title'
          ..title = 'Same'
          ..rootPath = '/library'
          ..relativePath = 'Title'
          ..chapters = [
            MangaChapter.from(
              title: 'Ch 1',
              source: '/library/Title/Ch 1',
              stableKey: 'folder:Title/Ch 1',
              pages: [MangaPage.image(source: '/library/Title/Ch 1/1.jpg')],
            ),
          ],
      ])).single;
      final coverCache = MangaCoverCache(Directory('${temp.path}/covers'));
      final service = MangaMetadataService(
        client: _metadataClient(
          searchByQuery: {
            'Same': [
              _searchItem(id: 10, name: 'Different A', russian: 'Другой A'),
              _searchItem(id: 11, name: 'Different B', russian: 'Другой B'),
            ],
          },
          detailsById: {
            11: _detailsItem(id: 11, name: 'Different B', russian: 'Другой B'),
          },
        ),
      );
      final controller = MangaMetadataController(
        repository: repository,
        service: service,
        coverCache: coverCache,
      );

      final ambiguous = await controller.autoLookup(saved);
      expect(ambiguous, isNull);
      expect(repository.mangasForTest.single.hasMetadata, isFalse);

      final candidates = await controller.search('Same');
      expect(candidates, hasLength(2));
      final chosen = (await controller.selectCandidate(
        saved,
        candidates.last,
      )).manga;
      expect(chosen?.externalId, '11');
      expect(chosen?.metadataSource, 'shikimori');
      expect(repository.mangasForTest.single.description, contains('Summary'));
      service.dispose();

      // A server failure remains distinct from an empty search.
      final offlineService = MangaMetadataService(
        client: _metadataClient(searchStatus: 500, detailsStatus: 500),
      );
      final offline = MangaMetadataController(
        repository: repository,
        service: offlineService,
        coverCache: coverCache,
      );
      await expectLater(
        offline.search('Same'),
        throwsA(
          isA<MetadataFailure>().having(
            (e) => e.reason,
            'reason',
            MetadataReason.remoteFailure,
          ),
        ),
      );
      expect(await offline.autoLookup(saved), isNull);
      final kept = repository.mangasForTest.single;
      expect(kept.externalId, '11');
      expect(kept.description, contains('Summary'));
      offlineService.dispose();
    },
  );
}
