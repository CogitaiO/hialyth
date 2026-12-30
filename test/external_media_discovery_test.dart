import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/providers/player/external_media_discovery.dart';
import 'package:nekaido_pre/providers/player/missing_track_check.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const tree =
      'content://com.android.externalstorage.documents/tree/primary%3AShows';
  const channel = MethodChannel('hialyth/android_documents');
  String document(String path) =>
      '$tree/document/${Uri.encodeComponent('primary:Shows/$path')}';
  void mockDocuments(Future<Object?> Function(MethodCall) handler) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  test(
    'provider tracks retain document identity and cache only the release',
    () async {
      var scans = 0;
      mockDocuments((call) async {
        expect(call.method, 'scanRelease');
        scans++;
        return {
          'complete': true,
          'entries': [
            for (final name in [
              'Orbit - 01.mkv',
              'Orbit - 02.mkv',
              'RUS Subs/Studio A/Orbit - 01.ass',
              'RUS Sound/Studio A/Orbit - 02.mka',
            ])
              {
                'relativePath': name,
                'uri': document('Orbit/$name'),
                'isDirectory': false,
              },
          ],
        };
      });
      final discovery = ExternalMediaDiscovery(
        listDirectory: (_) => throw StateError('unexpected filesystem access'),
      );
      final first = document('Orbit/Orbit - 01.mkv');
      final second = document('Orbit/Orbit - 02.mkv');
      final media = await discovery.discover(first);
      expect(
        media.tracksFor(first).single.location,
        document('Orbit/RUS Subs/Studio A/Orbit - 01.ass'),
      );
      expect(
        (await discovery.discover(second)).tracksFor(second).single.audio,
        isTrue,
      );
      expect(scans, 1);
      await discovery.discover(document('Other/Orbit - 02.mkv'));
      expect(scans, 2);
      discovery.invalidate(tree);
      await discovery.discover(first);
      expect(scans, 3);
      final opaque = await discovery.discover(
        'content://provider/tree/a/document/42',
      );
      expect(opaque.index, isNull);
      expect(scans, 3);
    },
  );

  test(
    'missing-track check sees new provider files before cache expiry',
    () async {
      final video = document('Orbit/01.mkv');
      var scans = 0;
      mockDocuments((call) async {
        scans++;
        return {
          'complete': true,
          'entries': [
            for (final name in ['01.mkv', if (scans > 1) '01.srt'])
              {
                'relativePath': name,
                'uri': document('Orbit/$name'),
                'isDirectory': false,
              },
          ],
        };
      });
      final discovery = ExternalMediaDiscovery();
      expect((await discovery.discover(video)).tracksFor(video), isEmpty);
      final fresh = await discoverMediaForMissingTrackCheck(discovery, video);
      expect(fresh?.tracksFor(video).single.location, document('Orbit/01.srt'));
      expect(await discovery.discover(video), same(fresh));
      expect(scans, 2);
    },
  );

  test(
    'tree-root document URIs resolve release parent without trailing slash',
    () async {
      const rootTree =
          'content://com.android.externalstorage.documents/tree/primary%3A';
      String rootDoc(String path) =>
          '$rootTree/document/${Uri.encodeComponent('primary:$path')}';
      final requested = <String>[];
      mockDocuments((call) async {
        requested.add(call.arguments['uri'] as String);
        return {
          'complete': true,
          'entries': [
            {
              'relativePath': 'Orbit - 01.mkv',
              'uri': rootDoc('Orbit - 01.mkv'),
              'isDirectory': false,
            },
            {
              'relativePath': 'RUS Subs/Studio A/Orbit - 01.ass',
              'uri': rootDoc('RUS Subs/Studio A/Orbit - 01.ass'),
              'isDirectory': false,
            },
          ],
        };
      });
      final discovery = ExternalMediaDiscovery();
      final video = rootDoc('Orbit - 01.mkv');
      final media = await discovery.discover(video);
      expect(
        media.tracksFor(video).single.location,
        rootDoc('RUS Subs/Studio A/Orbit - 01.ass'),
      );
      expect(requested, [video]);
    },
  );

  test('an incomplete provider listing is never used or cached', () async {
    var scans = 0;
    mockDocuments((call) async {
      scans++;
      return {'complete': false, 'entries': []};
    });
    final discovery = ExternalMediaDiscovery();
    for (var i = 0; i < 2; i++) {
      await expectLater(
        discovery.discover(document('Orbit/01.mkv')),
        throwsA(isA<PlatformException>()),
      );
    }
    expect(scans, 2);
  });

  test(
    'index retains equal subtitle and audio basenames in sibling studios',
    () async {
      final root = '/anime';
      var scans = 0;
      final discovery = ExternalMediaDiscovery(
        listDirectory: (directory) {
          scans++;
          return Stream.fromIterable([
            File('$root/Orbit - 01.mkv'),
            File('$root/Orbit - 02.mkv'),
            File('$root/RUS Subs/Studio A/Orbit - 01.ass'),
            File('$root/RUS Subs/Studio B/Orbit - 01.ass'),
            File('$root/RUS Subs/Studio A/Orbit - 01.mka'),
            File('$root/RUS Sound/Studio B/Orbit - 01.mka'),
            Directory('$root/RUS Subs/Studio A'),
            Directory('$root/fonts'),
            File('$root/fonts/Test.ttf'),
          ]);
        },
      );

      final media = await discovery.discover('$root/Orbit - 01.mkv');
      final index = media.index!;
      expect(index.videos.map((file) => file.name), [
        'Orbit - 01.mkv',
        'Orbit - 02.mkv',
      ]);
      expect(index.subtitles.map((file) => file.location), [
        '$root/RUS Subs/Studio A/Orbit - 01.ass',
        '$root/RUS Subs/Studio B/Orbit - 01.ass',
      ]);
      expect(index.subtitles.map((file) => file.relativeDirectory), [
        'RUS Subs/Studio A',
        'RUS Subs/Studio B',
      ]);
      expect(index.subtitles.last.folderSegments, ['RUS Subs', 'Studio B']);
      expect(index.audioTracks.map((file) => file.location), [
        '$root/RUS Sound/Studio B/Orbit - 01.mka',
        '$root/RUS Subs/Studio A/Orbit - 01.mka',
      ]);
      expect(media.subs['Orbit - 01.ass'], ['Studio A', 'Studio B']);
      expect(media.fontsDir, '$root/fonts');
      expect(index.fontDirectories, ['fonts']);
      expect(index.fonts.single.name, 'Test.ttf');

      final second = await discovery.discover('$root/Orbit - 02.mkv');
      expect(second, same(media));
      expect(scans, 1);
    },
  );

  test(
    'index records available file metadata and nested folder hints',
    () async {
      final root = Directory.systemTemp.createTempSync('release_index_');
      addTearDown(() => root.deleteSync(recursive: true));
      final studio = Directory('${root.path}/RUS Subs/Studio A')
        ..createSync(recursive: true);
      final video = File('${root.path}/Show - 01.mkv')
        ..writeAsBytesSync([1, 2, 3]);
      File('${studio.path}/Show - 01.ass').writeAsStringSync('sub');

      final media = await ExternalMediaDiscovery().discover(video.path);
      final indexedVideo = media.index!.videos.single;
      expect(indexedVideo.size, 3);
      expect(indexedVideo.lastModified, isNotNull);
      expect(
        media.index!.subtitles.single.relativeDirectory,
        'RUS Subs/Studio A',
      );
      expect(media.subs['Show - 01.ass'], ['Studio A']);
    },
  );

  test(
    'cache keeps a bounded number of directories and refreshes LRU order',
    () async {
      final scans = <String>[];
      final discovery = ExternalMediaDiscovery(
        maxCachedDirectories: 2,
        listDirectory: (directory) {
          scans.add(directory.path);
          return Stream.fromIterable([File('${directory.path}/episode.mkv')]);
        },
      );

      final a = await discovery.discover('/lib/a/one.mkv');
      final b = await discovery.discover('/lib/b/one.mkv');
      expect(await discovery.discover('/lib/a/two.mkv'), same(a));
      await discovery.discover('/lib/c/one.mkv');
      expect(await discovery.discover('/lib/a/one.mkv'), same(a));
      final b2 = await discovery.discover('/lib/b/one.mkv');
      expect(b2, isNot(same(b)));
      expect(scans, ['/lib/a', '/lib/b', '/lib/c', '/lib/b']);
    },
  );

  test(
    'directory changes, invalidation and refresh rebuild the index',
    () async {
      var scans = 0;
      final modified = <String, DateTime>{'/lib/show': DateTime(2026, 1, 1)};
      final discovery = ExternalMediaDiscovery(
        listDirectory: (directory) {
          scans++;
          return Stream.fromIterable([File('${directory.path}/episode.ass')]);
        },
        readDirectoryModified: (path) => modified[path],
      );

      final first = await discovery.discover('/lib/show/one.mkv');
      modified['/lib/show'] = DateTime(2026, 1, 2);
      final changed = await discovery.discover('/lib/show/two.mkv');
      expect(changed, isNot(same(first)));
      expect(scans, 2);

      discovery.invalidate('/lib/show');
      await discovery.discover('/lib/show/one.mkv');
      expect(scans, 3);
      await discovery.discover('/lib/show/one.mkv', refresh: true);
      expect(scans, 4);
      discovery.invalidate();
      await discovery.discover('/lib/show/one.mkv');
      expect(scans, 5);
    },
  );

  test('cancellation stops a listing and never caches partial work', () async {
    var scans = 0;
    var cancelled = false;
    final started = Completer<void>();
    final cancel = Completer<void>();
    final discovery = ExternalMediaDiscovery(
      listDirectory: (directory) {
        scans++;
        if (scans > 1) {
          return Stream.fromIterable([File('${directory.path}/one.srt')]);
        }
        final controller = StreamController<FileSystemEntity>(
          onListen: () {
            if (!started.isCompleted) started.complete();
          },
          onCancel: () {
            cancelled = true;
          },
        );
        controller.add(File('${directory.path}/one.ass'));
        return controller.stream;
      },
    );

    final pending = discovery.discover(
      '/anime/one.mkv',
      cancellation: cancel.future,
    );
    await started.future;
    cancel.complete();
    await expectLater(pending, throwsA(isA<ReleaseMediaDiscoveryCancelled>()));
    expect(cancelled, isTrue);
    expect(scans, 1);

    final retry = await discovery.discover('/anime/one.mkv');
    expect(scans, 2);
    expect(retry.index!.subtitles.single.name, 'one.srt');
  });
  test('reuses complete scans only for the same directory', () async {
    var scans = 0;
    final discovery = ExternalMediaDiscovery(
      listDirectory: (directory) {
        scans++;
        return Stream.fromIterable([
          File('${directory.path}/audio/voice.mka'),
          File('${directory.path}/subs/signs/episode.ass'),
          Directory('${directory.path}/fonts'),
        ]);
      },
    );

    final first = await discovery.discover('/anime/one.mkv');
    final second = await discovery.discover('/anime/two.mkv');
    expect(scans, 1);
    expect(second, same(first));
    expect(first.audioDirs, ['/anime/audio']);
    expect(first.subDirs, ['/anime/subs/signs']);
    expect(first.subs['episode.ass'], ['subs signs']);
    expect(first.fontsDir, '/anime/fonts');
    await discovery.discover('/other/one.mkv');
    expect(scans, 2);
  });

  test('expires cached scans so new files can be discovered', () async {
    var scans = 0;
    final discovery = ExternalMediaDiscovery(
      cacheDuration: Duration.zero,
      listDirectory: (_) {
        scans++;
        return const Stream.empty();
      },
    );
    await discovery.discover('/anime/one.mkv');
    await discovery.discover('/anime/two.mkv');
    expect(scans, 2);
  });

  test(
    'timeout cancels the scan and does not cache incomplete results',
    () async {
      var scans = 0;
      var cancelled = false;
      final discovery = ExternalMediaDiscovery(
        timeout: const Duration(milliseconds: 20),
        listDirectory: (_) {
          scans++;
          if (scans > 1) return const Stream.empty();
          return StreamController<FileSystemEntity>(
            onCancel: () => cancelled = true,
          ).stream;
        },
      );
      await expectLater(
        discovery.discover('/anime/one.mkv'),
        throwsA(isA<TimeoutException>()),
      );
      expect(cancelled, isTrue);
      await discovery.discover('/anime/two.mkv');
      expect(scans, 2);
    },
  );
}
