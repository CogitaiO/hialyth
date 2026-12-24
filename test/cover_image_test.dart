import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file/file.dart' as fs;
import 'package:file/local.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/core/artwork_source.dart';
import 'package:nekaido_pre/providers/color_provider.dart';
import 'package:nekaido_pre/widgets/cover_image.dart';

import 'manga_test_support.dart';

class _Files implements FileSystem {
  _Files(this.root);
  final Directory root;

  @override
  Future<fs.File> createFile(String name) async =>
      const LocalFileSystem().directory(root.path).childFile(name);
}

class _DelayedCover extends ImageProvider<_DelayedCover> {
  final frame = Completer<ImageInfo>();

  @override
  Future<_DelayedCover> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _DelayedCover key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(frame.future);
}

Future<({int width, int height, bool sync})> _decode(
  ImageProvider provider,
) async {
  final stream = provider.resolve(ImageConfiguration.empty);
  final ready = Completer<({int width, int height, bool sync})>();
  final listener = ImageStreamListener((info, sync) {
    if (!ready.isCompleted) {
      ready.complete((
        width: info.image.width,
        height: info.image.height,
        sync: sync,
      ));
    }
    info.dispose();
  }, onError: ready.completeError);
  stream.addListener(listener);
  try {
    return await ready.future.timeout(const Duration(seconds: 10));
  } finally {
    stream.removeListener(listener);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'posters use DPR once, share nearby sizes and cap oversized layouts',
    () {
      int width(double w, double h, double dpr) =>
          coverDecodeWidth(BoxConstraints.tightFor(width: w, height: h), dpr);
      expect(width(54, 76, 1), 64);
      expect(width(54, 76, 3), 192);
      expect(width(55, 77, 3), 192);
      expect(width(120, 172, 3), 384);
      expect(width(80, 240, 2), 320);
      expect(width(2048, 4096, 4), 768);
      expect(coverDecodeWidth(const BoxConstraints(), 3), 384);
    },
  );

  test(
    'reader logical and physical sizes share a decode key at integral zoom',
    () async {
      final source = MemoryImage(testPngBytes);
      for (final dpr in [1.0, 2.0, 2.75, 3.0]) {
        for (final zoom in [1, 2, 3]) {
          final config = ImageConfiguration(devicePixelRatio: dpr);
          final physical = ResizeImage(
            source,
            width: (390 * zoom * dpr).ceil(),
            height: (800 * zoom * dpr).ceil(),
            policy: ResizeImagePolicy.fit,
          );
          final logical = ResizeImage(
            source,
            width: 390 * zoom,
            height: 800 * zoom,
            policy: ResizeImagePolicy.fit,
            useLogicalSize: true,
          );
          expect(
            await physical.obtainKey(config),
            await logical.obtainKey(config),
          );
        }
      }
    },
  );

  testWidgets('a late cover cannot replace a new title or a disposed image', (
    tester,
  ) async {
    Future<ImageInfo> frame(int width) async => ImageInfo(
      image: (await tester.runAsync(() => createTestImage(width: width)))!,
    );
    final old = _DelayedCover();
    final current = _DelayedCover();
    final removed = _DelayedCover();
    Widget show(ImageProvider source) => MediaQuery(
      data: const MediaQueryData(devicePixelRatio: 3),
      child: Center(
        child: SizedBox(
          width: 54,
          height: 76,
          child: CoverImage(source: source, placeholder: const Placeholder()),
        ),
      ),
    );
    await tester.pumpWidget(show(old));
    final resize =
        tester.widget<Image>(find.byType(Image)).image as ResizeImage;
    expect(resize.width, 192);
    await tester.pumpWidget(show(current));
    current.frame.complete(await frame(20));
    await tester.pump();
    await tester.pump();
    int? shown() => tester.widget<RawImage>(find.byType(RawImage)).image?.width;
    expect(shown(), 20);
    old.frame.complete(await frame(10));
    await tester.pump();
    expect(shown(), 20);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(show(current));
    expect(shown(), 20);
    await tester.pumpWidget(show(removed));
    expect(find.byType(Placeholder), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    removed.frame.complete(await frame(30));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposing a palette releases its pending image listener', (
    tester,
  ) async {
    const url = 'https://covers.test/pending.png';
    final provider = ResizeImage(
      artworkSource(url),
      width: 48,
      height: 72,
      policy: ResizeImagePolicy.fit,
    );
    final key = await provider.obtainKey(ImageConfiguration.empty);
    final stream = OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
    final cache = PaintingBinding.instance.imageCache;
    cache.putIfAbsent(key, () => stream);
    var released = false;
    stream.addOnLastListenerRemovedCallback(() => released = true);
    final container = ProviderContainer();
    container.listen(
      animeColorProvider((id: 1, coverUrl: url, ambientColorValue: null)),
      (_, _) {},
    );
    await tester.pump();
    // Drop the cache's own listener; the palette still needs the frame.
    cache.evict(key);
    expect(released, isFalse);
    container.dispose();
    await tester.pump();
    expect(released, isTrue);
  });

  test(
    'network covers reuse decoded frames, reload offline and clear both caches',
    () async {
      final directory = Directory.systemTemp.createTempSync('cover_test_');
      var requests = 0;
      var online = true;
      final bytes = buildPng(width: 720, height: 1080);
      final client = MockClient((request) async {
        requests++;
        if (!online) throw const SocketException('offline');
        return http.Response.bytes(
          bytes,
          200,
          headers: {
            'content-type': 'image/png',
            'cache-control': 'max-age=3600',
          },
        );
      });
      final cache = CacheManager(
        Config(
          'covers',
          repo: JsonCacheInfoRepository(path: '${directory.path}/files.json'),
          fileSystem: _Files(directory),
          fileService: HttpFileService(httpClient: client),
        ),
      );
      addTearDown(() async {
        await cache.dispose();
        client.close();
        directory.deleteSync(recursive: true);
      });
      const url = 'https://covers.test/1.png';
      expect(artworkSource(url), isA<CachedNetworkImageProvider>());
      final source = CachedNetworkImageProvider(url, cacheManager: cache);
      final width = coverDecodeWidth(
        const BoxConstraints.tightFor(width: 54, height: 76),
        3,
      );
      ResizeImage cover() => ResizeImage(
        source,
        width: width,
        height: width * 2,
        policy: ResizeImagePolicy.fit,
      );
      final first = await _decode(cover());
      expect((first.width, first.height), (192, 288));
      expect((await _decode(cover())).sync, isTrue);
      online = false;
      final old = ResizeImage(source, width: 360);
      final baseline = await _decode(old);
      expect((baseline.width, baseline.height), (360, 540));
      await old.evict();
      expect(await cover().evict(), isTrue);
      expect((await _decode(cover())).width, 192);
      expect(requests, 1);
      await cover().evict();
      await cache.emptyCache();
      expect(await cache.getFileFromCache(url), isNull);
      await expectLater(_decode(cover()), throwsA(isA<SocketException>()));
      expect(requests, 2);
    },
  );
}
