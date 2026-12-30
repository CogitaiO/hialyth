import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/services/manga_archive_reader.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';
import 'package:nekaido_pre/data/services/manga_image_limits.dart';
import 'package:nekaido_pre/data/services/manga_metadata_service.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';
import 'package:nekaido_pre/data/services/manga_zip_archive.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

class _Documents extends MangaDocuments {
  final started = Completer<void>();
  final release = Completer<void>();
  final pins = <List<String>>[];
  final copies = <bool>[];
  int trims = 0;
  late String archive;
  final reads = <String>[];
  final unblockReads = Completer<void>();

  @override
  Future<Uint8List> readBytes(String uri) async {
    reads.add(uri);
    await unblockReads.future;
    return testPngBytes;
  }

  @override
  Future<String> materialize(
    String uri, {
    required String cacheKey,
    bool overwrite = false,
  }) async {
    copies.add(overwrite);
    return archive;
  }

  @override
  Future<void> setCachePins(List<String> cacheKeys) async {
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    pins.add(cacheKeys);
  }

  @override
  Future<void> trimCache() async {
    trims++;
  }
}

class _CoverClient extends http.BaseClient {
  int calls = 0;
  int status = 200;
  int? length;
  int chunks = 0;
  String? location;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    expect(request.followRedirects, isFalse);
    Stream<List<int>> body() async* {
      if (status >= 300) {
        throw http.ClientException('body reset');
      }
      for (var i = 0; i < 100; i++) {
        chunks++;
        yield Uint8List(256 * 1024);
      }
    }

    return http.StreamedResponse(
      body(),
      status,
      contentLength: length,
      headers: {'location': ?location},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('image-retry-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'visible and speculative reads share slots; disposal stops queued reads',
    () async {
      final docs = _Documents();
      final loader = MangaPageLoader(documents: docs);
      final pages = List.generate(
        4,
        (i) => MangaPage.image(source: 'content://storage/$i.png'),
      );
      final current = loader.load(pages[0]);
      final neighbors = loader.prefetchPages(pages.skip(1).take(2));
      final next = loader.prefetchNextChapter(pages.last);
      expect(docs.reads, [pages[0].source, pages[1].source]);
      await loader.dispose();
      docs.unblockReads.complete();
      await current;
      await Future.wait([neighbors, next]);
      expect(docs.reads, hasLength(2));
      expect(loader.cachedBytes + loader.nextChapterCachedBytes, 0);
    },
  );

  test('a late close does not clear a newer reader’s pin set', () async {
    final docs = _Documents();
    final old = MangaPageLoader(documents: docs);
    final current = MangaPageLoader(documents: docs);
    final a = MangaPage.archive(
      source: 'content://storage/a.cbz',
      entry: '1.png',
    );
    final b = MangaPage.archive(
      source: 'content://storage/b.cbz',
      entry: '1.png',
    );
    final first = old.beginChapter([a]);
    await docs.started.future;
    final close = old.dispose();
    final second = current.beginChapter([b]);
    docs.release.complete();
    await Future.wait([first, close, second]);
    expect(docs.pins, [
      [mangaStableHash('archive:${a.source}')],
      [mangaStableHash('archive:${b.source}')],
    ]);
    await current.dispose();
    expect(docs.pins.last, isEmpty);
  });

  test(
    'decoder retry can read an alternative and cannot evict newer bytes',
    () async {
      final loader = MangaPageLoader();
      addTearDown(loader.dispose);
      final source = File('${dir.path}/page.png')
        ..writeAsBytesSync(testPngBytes.sublist(0, 24));
      final alternative = File('${dir.path}/other.png')
        ..writeAsBytesSync(testPngBytes);
      final page = MangaPage.image(source: source.path)
        ..alternatives = [MangaPageSource.from(source: alternative.path)];
      final rejected = await loader.load(page);
      loader.reject(page, rejected);
      expect(await loader.retry(page), testPngBytes);
      loader.reject(page, rejected);
      expect(loader.peek(page), testPngBytes);
    },
  );

  test(
    'oversize, empty and malformed sources never enter either cache',
    () async {
      final loader = MangaPageLoader();
      addTearDown(loader.dispose);
      final file = File('${dir.path}/page.png')..createSync();
      final page = MangaPage.image(source: file.path);
      final giant = Uint8List.fromList(testPngBytes);
      ByteData.sublistView(giant).setUint32(16, 10000000);
      for (final data in [
        <int>[],
        [1, 2, 3],
        giant,
      ]) {
        file.writeAsBytesSync(data);
        await expectLater(
          loader.load(page),
          throwsA(isA<MangaImageException>()),
        );
        await loader.prefetchNextChapter(page);
        expect(loader.nextChapterCachedBytes, 0);
        expect(loader.peek(page), isNull);
      }
      file.openSync(mode: FileMode.write)
        ..truncateSync(maxMangaImageBytes + 1)
        ..closeSync();
      await expectLater(loader.load(page), throwsA(isA<MangaImageException>()));
      file.writeAsBytesSync(testPngBytes);
      expect(await loader.retry(page), testPngBytes);
      final fallback = File('${dir.path}/fallback.png')
        ..writeAsBytesSync(testPngBytes);
      page.alternatives = [MangaPageSource.from(source: fallback.path)];
      file.writeAsBytesSync([1]);
      expect(await loader.retry(page), testPngBytes);
    },
  );

  test(
    'decode retries reach a third copy and never re-cache rejected bytes',
    () async {
      final loader = MangaPageLoader();
      addTearDown(loader.dispose);
      final primary = File('${dir.path}/primary.png');
      final first = File('${dir.path}/first.png');
      final second = File('${dir.path}/second.png');
      final primaryBytes = Uint8List.fromList([...testPngBytes, 1]);
      final firstBytes = Uint8List.fromList([...testPngBytes, 1, 2]);
      final secondBytes = Uint8List.fromList([...testPngBytes, 1, 2, 3]);
      primary.writeAsBytesSync(primaryBytes);
      first.writeAsBytesSync(firstBytes);
      second.writeAsBytesSync(secondBytes);
      final page = MangaPage.image(source: primary.path)
        ..alternatives = [
          MangaPageSource.from(source: first.path),
          MangaPageSource.from(source: second.path),
        ];
      expect(await loader.load(page), primaryBytes);
      loader.reject(page, primaryBytes);
      expect(loader.peek(page), isNull);
      expect(await loader.retry(page), firstBytes);
      loader.reject(page, firstBytes);
      expect(await loader.retry(page), secondBytes);
      expect(loader.peek(page), secondBytes);

      final single = MangaPageLoader();
      addTearDown(single.dispose);
      final bad = Uint8List.fromList(testPngBytes)..last ^= 1;
      final badFile = File('${dir.path}/repair.png')..writeAsBytesSync(bad);
      final one = MangaPage.image(source: badFile.path);
      expect(await single.load(one), bad);
      single.reject(one, bad);
      // A plain reload must not put the same rejected bytes back in the cache.
      expect(await single.load(one), bad);
      expect(single.peek(one), isNull);
      badFile.writeAsBytesSync(testPngBytes);
      expect(await single.retry(one), testPngBytes);
      expect(single.peek(one), testPngBytes);
    },
  );

  test('a loader without chapter pins still trims cache on dispose', () async {
    final documents = _Documents();
    final loader = MangaPageLoader(documents: documents);
    await loader.dispose();
    expect(documents.trims, 1);
    expect(documents.pins, isEmpty);
  });

  test(
    'abandoned preparation drains pins; stale restoration cannot repin',
    () async {
      final documents = _Documents();
      final loader = MangaPageLoader(documents: documents);
      final page = MangaPage.archive(
        source: 'content://storage/a.cbz',
        entry: '1.png',
      );
      final pending = expectLater(
        loader.prepareChapter([page], page),
        throwsA(isA<MangaSourceException>()),
      );
      await documents.started.future;
      final closing = loader.dispose();
      documents.release.complete();
      await Future.wait([pending, closing]);
      await loader.beginChapter([page]);
      expect(documents.pins, [isNotEmpty, isEmpty]);
      expect(documents.copies, isEmpty);
    },
  );

  test(
    'a falsely small directory size cannot bypass the inflation limit',
    () async {
      final bytes = buildCbz({'1.png': Uint8List(8192)});
      final data = ByteData.sublistView(bytes);
      final central = data.getUint32(bytes.length - 6, Endian.little);
      expect(data.getUint16(central + 10, Endian.little), 8);
      expect(data.getUint32(central + 20, Endian.little), lessThan(1024));
      data.setUint32(central + 24, 1, Endian.little);
      final archive = await MangaZipArchive.openBytes(bytes);
      addTearDown(archive.close);
      await expectLater(
        archive.readEntry('1.png', maxBytes: 1024),
        throwsA(isA<MangaEntryTooLarge>()),
      );
    },
  );

  test(
    'same-length corruption fails CRC; another entry and a refreshed copy work',
    () async {
      final file = File('${dir.path}/a.cbz');
      final good = buildCbz({'1.png': testPngBytes, '2.png': testPngBytes});
      // Reinterpret the compressed payload as a stored entry, set a correct
      // checksum, then damage one byte without changing either length.
      final bad = Uint8List.fromList(good);
      final data = ByteData.sublistView(bad);
      final central = data.getUint32(bad.length - 6, Endian.little);
      expect(data.getUint32(central, Endian.little), 0x02014b50);
      final size = data.getUint32(central + 20, Endian.little);
      data.setUint16(8, 0, Endian.little);
      data.setUint16(central + 10, 0, Endian.little);
      data.setUint32(22, size, Endian.little);
      data.setUint32(central + 24, size, Endian.little);
      final offset =
          30 +
          data.getUint16(26, Endian.little) +
          data.getUint16(28, Endian.little);
      final checksum = getCrc32(bad.sublist(offset, offset + size));
      data.setUint32(14, checksum, Endian.little);
      data.setUint32(central + 16, checksum, Endian.little);
      bad[offset] ^= 1;
      file.writeAsBytesSync(bad);
      final documents = _Documents()..archive = file.path;
      final loader = MangaPageLoader(documents: documents);
      addTearDown(loader.dispose);
      final page = MangaPage.archive(
        source: 'content://storage/a.cbz',
        entry: '1.png',
      );
      await expectLater(loader.load(page), throwsA(isA<CorruptMangaEntry>()));
      await AppLog.flush();
      expect(
        AppLog.recent
            .lastWhere((record) => record.event == 'manga.page.failed')
            .data?['reason'],
        'corruptEntry',
      );
      expect(loader.cachedEntries, 0);
      expect(
        await loader.load(
          MangaPage.archive(source: page.source, entry: '2.png'),
        ),
        testPngBytes,
      );
      file.writeAsBytesSync(good);
      expect(await loader.retry(page), testPngBytes);
      expect(documents.copies, [false, false, true]);
    },
  );

  test(
    'cover reads reject unsafe URLs, redirects and declared or streamed excess',
    () async {
      final client = _CoverClient();
      final service = MangaMetadataService(client: client);
      const url = 'https://shikimori.one/image.png';
      for (final unsafe in [
        'http://shikimori.one/image',
        'https://127.0.0.1/x',
        'https://shikimori.one@evil.example/x',
      ]) {
        expect(await service.downloadCover(unsafe), isNull);
      }
      expect(client.calls, 0);
      client.status = 302;
      expect(await service.downloadCover(url), isNull);
      client.status = 200;
      client.length = maxMangaImageBytes + 1;
      expect(await service.downloadCover(url), isNull);
      // Cancelling the subscription can race the first yield of each stream.
      expect(client.chunks, lessThanOrEqualTo(2));
      client.chunks = 0;
      client.length = null;
      expect(await service.downloadCover(url), isNull);
      expect(
        client.chunks,
        inInclusiveRange(1, maxMangaCoverBytes ~/ (256 * 1024) + 1),
      );
    },
  );

  test('cover redirects may only hop between allowed HTTPS hosts', () async {
    final client = _CoverClient()..status = 302;
    final service = MangaMetadataService(client: client);
    const url = 'https://shikimori.one/system/1.png';
    for (final location in [
      'http://shikimori.io/1.png',
      'https://127.0.0.1/1.png',
      'https://shikimori.io@evil.example/1.png',
      'https://evil.example/1.png',
    ]) {
      client.location = location;
      expect(await service.downloadCover(url), isNull);
    }
    client
      ..status = 200
      ..location = null
      ..length = 10;
    expect(await service.downloadCover(url), isNull);
    expect(client.calls, 5);
  });
}
