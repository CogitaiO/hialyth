import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';
import 'package:nekaido_pre/data/services/manga_scan_metrics.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

const String _vualVol1Original = 'Kotteri_Manga-Vual_1_Vual-Tom-1.897105.cbz';
const String _vualVol1Copy = 'Kotteri_Manga-Vual_1_Vual-Tom-1.897105 (1).cbz';
const String _vualVol2Original = 'Kotteri_Manga-Vual_2_Vual-Tom-2.899707.cbz';
const String _vualVol2Copy = 'Kotteri_Manga-Vual_2_Vual-Tom-2.899707 (1).cbz';
const String _vualVol1StableKey = 'archive:$_vualVol1Original';
const String _vualVol2StableKey = 'archive:$_vualVol2Original';

const String _localFixtureDir = String.fromEnvironment('MANGA_CBZ_FIXTURE_DIR');

File _write(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

List<String> _volume1PageNames() => [
  for (var page = 1; page <= 260; page++)
    'veil${page.toString().padLeft(3, '0')}.jpg',
];

List<String> _volume2PageNames() => [
  for (var page = 1; page <= 260; page++)
    'ASTA00000000067491_${page.toString().padLeft(3, '0')}.jpg',
];

List<int> _smallPageBytes(int volume, int page) {
  final bytes = <int>[0x13, volume & 0xff, page & 0xff, (page >> 8) & 0xff];
  for (var i = 0; i < 12; i++) {
    bytes.add((volume * 53 + page * 17 + i * 29) & 0xff);
  }
  return bytes;
}

Uint8List _volumeCbz({
  required int volume,
  required String Function(int page) entryName,
}) {
  final files = <String, List<int>>{};
  // Insert pages in reverse so scanner ordering is verified independently of
  // ZIP central-directory order.
  for (var page = 260; page >= 1; page--) {
    files[entryName(page)] = _smallPageBytes(volume, page);
  }
  return buildCbz(files);
}

class _VualFixture {
  const _VualFixture({required this.root});

  final Directory root;
}

_VualFixture _writeVualFixture(Directory workDir) {
  final root = Directory('${workDir.path}/Downloads')
    ..createSync(recursive: true);
  final vol1Bytes = _volumeCbz(volume: 1, entryName: _volume1PageNumber);
  final vol2Bytes = _volumeCbz(volume: 2, entryName: _volume2PageNumber);
  _write('${root.path}/$_vualVol1Original', vol1Bytes);
  _write('${root.path}/$_vualVol1Copy', vol1Bytes);
  _write('${root.path}/$_vualVol2Original', vol2Bytes);
  _write('${root.path}/$_vualVol2Copy', vol2Bytes);
  _write(
    '${root.path}/Screenshot_2026-12-24-01-02-03-456_com.android.chrome.png',
    buildPng(width: 8, height: 8),
  );
  return _VualFixture(root: root);
}

String _volume1PageNumber(int page) =>
    'veil${page.toString().padLeft(3, '0')}.jpg';

String _volume2PageNumber(int page) =>
    'ASTA00000000067491_${page.toString().padLeft(3, '0')}.jpg';

void _expectMergedVual(Manga manga, Directory root) {
  expect(manga.title, 'Vual');
  expect(manga.relativePath, '');
  expect(manga.chapters, hasLength(2));
  expect(manga.chapters[0].title, 'Vol. 1');
  expect(manga.chapters[1].title, 'Vol. 2');
  _expectVolume(
    manga.chapters[0],
    root: root,
    originalName: _vualVol1Original,
    copyName: _vualVol1Copy,
    entries: _volume1PageNames(),
    volume: 1,
  );
  _expectVolume(
    manga.chapters[1],
    root: root,
    originalName: _vualVol2Original,
    copyName: _vualVol2Copy,
    entries: _volume2PageNames(),
    volume: 2,
  );
}

void _expectVolume(
  MangaChapter chapter, {
  required Directory root,
  required String originalName,
  required String copyName,
  required List<String> entries,
  required int volume,
}) {
  expect(chapter.title, endsWith('Vol. $volume'));
  expect(
    chapter.stableKey,
    volume == 1 ? _vualVol1StableKey : _vualVol2StableKey,
  );
  expect(chapter.isArchive, isTrue);
  expect(chapter.isAssembled, isTrue);
  expect(chapter.mergedSourceKeys, hasLength(2));
  expect(
    chapter.mergedSourceKeys,
    unorderedEquals(<String>['archive:$originalName', 'archive:$copyName']),
  );
  expect(chapter.pages, hasLength(260));
  expect(chapter.pages.map((page) => page.archiveEntry).toList(), entries);
  expect(chapter.pages.map((page) => page.source).toSet(), {
    '${root.path}/$originalName',
  });
  expect(chapter.pages.map((page) => page.alternatives.length).toSet(), {1});
  expect(chapter.pages.map((page) => page.alternatives.single.source).toSet(), {
    '${root.path}/$copyName',
  });
  expect(
    chapter.pages.map((page) => page.alternatives.single.archiveEntry).toList(),
    entries,
  );
}

void main() {
  late Directory temp;
  late Directory coverDirectory;
  late MangaScanner scanner;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hialyth_manga_series_');
    coverDirectory = await Directory.systemTemp.createTemp(
      'hialyth_manga_series_covers_',
    );
    scanner = MangaScanner(
      coverCache: MangaCoverCache(coverDirectory),
      background: false,
    );
  });

  tearDown(() async {
    await temp.delete(recursive: true);
    await coverDirectory.delete(recursive: true);
  });

  test(
    'groups Kotteri CBZ volumes in Downloads with a screenshot and merges duplicate copies',
    () async {
      final fixture = _writeVualFixture(temp);

      final result = await scanner.scan(fixture.root.path);

      expect(result.warnings, isEmpty);
      expect(result.failures, isEmpty);
      expect(result.mangas, hasLength(1));
      final manga = result.mangas.single;
      _expectMergedVual(manga, fixture.root);
      expect(
        manga.chapters.where((chapter) => chapter.isAssembled),
        hasLength(2),
      );
      expect(manga.coverCachePath, isNotNull);
      expect(File(manga.coverCachePath!).existsSync(), isTrue);
    },
  );

  test(
    'warm repeat keeps raw stable keys and avoids rehashing collapsed copies',
    () async {
      final fixture = _writeVualFixture(temp);

      MangaScanMetrics? coldMetrics;
      final first = await measureMangaScan(
        () => scanner.scan(fixture.root.path),
        onComplete: (value) => coldMetrics = value,
      );
      expect(coldMetrics!.calls(MangaScanStage.hash), greaterThan(0));
      final firstManga = first.mangas.single;
      _expectMergedVual(firstManga, fixture.root);
      final rawStableKeys = [
        for (final chapter in firstManga.chapters) chapter.stableKey,
      ];
      final mergedSourceKeys = [
        for (final chapter in firstManga.chapters)
          [...chapter.mergedSourceKeys],
      ];

      MangaScanMetrics? warmMetrics;
      final second = await measureMangaScan(
        () => scanner.scan(fixture.root.path, cachedLibrary: first.mangas),
        onComplete: (value) => warmMetrics = value,
      );

      expect(warmMetrics!.calls(MangaScanStage.hash), 0);
      expect(second.mangas, hasLength(1));
      final warmManga = second.mangas.single;
      _expectMergedVual(warmManga, fixture.root);
      expect(
        warmManga.chapters.map((chapter) => chapter.stableKey).toList(),
        rawStableKeys,
      );
      for (var i = 0; i < mergedSourceKeys.length; i++) {
        expect(
          warmManga.chapters[i].mergedSourceKeys,
          unorderedEquals(mergedSourceKeys[i]),
        );
      }
    },
  );

  test('an unrecognized archive cannot claim the old series key', () async {
    final fixture = _writeVualFixture(temp);
    final previous = await scanner.scan(fixture.root.path);
    final oldKey = previous.mangas.single.sourceKey;
    _write(
      '${fixture.root.path}/Unknown.cbz',
      buildCbz({
        '01.jpg': [42],
      }),
    );
    final result = await scanner.scan(
      fixture.root.path,
      cachedLibrary: previous.mangas,
    );
    expect(result.mangas, hasLength(2));
    expect(result.mangas.map((m) => m.sourceKey), isNot(contains(oldKey)));
    expect(
      result.mangas.singleWhere((m) => m.title == 'Vual').chapters,
      hasLength(2),
    );
  });

  test(
    'an unrelated Berserk volume in Downloads stays a separate manga',
    () async {
      final fixture = _writeVualFixture(temp);
      _write(
        '${fixture.root.path}/Berserk Vol. 1.cbz',
        buildCbz({
          '001.jpg': _smallPageBytes(3, 1),
          '002.jpg': _smallPageBytes(3, 2),
        }),
      );

      final result = await scanner.scan(fixture.root.path);

      expect(result.mangas.map((manga) => manga.title).toList(), [
        'Berserk',
        'Vual',
      ]);
      final berserk = result.mangas.singleWhere(
        (manga) => manga.title == 'Berserk',
      );
      expect(berserk.chapters, hasLength(1));
      final chapter = berserk.chapters.single;
      expect(chapter.stableKey, 'archive:Berserk Vol. 1.cbz');
      expect(chapter.title, endsWith('Vol. 1'));
      expect(chapter.pages.map((page) => page.archiveEntry).toList(), [
        '001.jpg',
        '002.jpg',
      ]);
      expect(chapter.mergedSourceKeys, isEmpty);
      final vual = result.mangas.singleWhere((manga) => manga.title == 'Vual');
      _expectMergedVual(vual, fixture.root);
    },
  );

  test(
    'local fixture: Kotteri volumes order, page-2 cover and copy fallback',
    () async {
      final sourceDir = Directory(_localFixtureDir);
      expect(
        sourceDir.existsSync(),
        isTrue,
        reason: 'MANGA_CBZ_FIXTURE_DIR does not exist: ${sourceDir.path}',
      );
      const fixtureNames = <String>[
        _vualVol1Original,
        _vualVol1Copy,
        _vualVol2Original,
        _vualVol2Copy,
      ];
      final sourceFiles = <String, File>{
        for (final name in fixtureNames) name: File('${sourceDir.path}/$name'),
      };
      for (final entry in sourceFiles.entries) {
        expect(
          entry.value.existsSync(),
          isTrue,
          reason: 'Missing local fixture file ${entry.key}',
        );
      }
      final sourceSnapshots = <String, (int, DateTime)>{
        for (final entry in sourceFiles.entries)
          entry.key: (entry.value.lengthSync(), entry.value.lastModifiedSync()),
      };

      final root = Directory('${temp.path}/Downloads')
        ..createSync(recursive: true);
      for (final entry in sourceFiles.entries) {
        entry.value.copySync('${root.path}/${entry.key}');
      }

      final result = await scanner.scan(root.path);
      expect(result.warnings, isEmpty);
      expect(result.failures, isEmpty);
      expect(result.mangas, hasLength(1));
      final manga = result.mangas.single;
      _expectMergedVual(manga, root);

      final coverPath = manga.coverCachePath;
      expect(coverPath, isNotNull);
      expect(File(coverPath!).existsSync(), isTrue);
      final loader = MangaPageLoader();
      addTearDown(loader.dispose);
      final vol1Page1 = await loader.load(manga.chapters[0].pages[0]);
      final vol1Page2 = await loader.load(manga.chapters[0].pages[1]);
      final vol2Page2 = await loader.load(manga.chapters[1].pages[1]);
      expect(vol1Page1, isNot(equals(vol1Page2)));
      expect(File(coverPath).readAsBytesSync(), equals(vol1Page2));
      expect(
        manga.coverSourceKey,
        'archive:${root.path}/$_vualVol1Original#veil002.jpg',
      );

      File('${root.path}/$_vualVol1Original').deleteSync();
      File('${root.path}/$_vualVol2Original').deleteSync();
      final fallbackLoader = MangaPageLoader();
      addTearDown(fallbackLoader.dispose);
      expect(
        await fallbackLoader.load(manga.chapters[0].pages[0]),
        equals(vol1Page1),
      );
      expect(
        await fallbackLoader.load(manga.chapters[0].pages[1]),
        equals(vol1Page2),
      );
      expect(
        await fallbackLoader.load(manga.chapters[1].pages[1]),
        equals(vol2Page2),
      );

      File('${root.path}/$_vualVol1Copy').deleteSync();
      final remaining = (await scanner.scan(
        root.path,
        cachedLibrary: result.mangas,
      )).mangas.single;
      expect(remaining.chapters.single.title, 'Vol. 2');
      expect(remaining.chapters.single.pages.first.alternatives, isEmpty);
      expect(File(remaining.coverCachePath!).readAsBytesSync(), vol2Page2);

      for (final entry in sourceSnapshots.entries) {
        final file = File('${sourceDir.path}/${entry.key}');
        expect(file.existsSync(), isTrue, reason: entry.key);
        expect(file.lengthSync(), entry.value.$1, reason: entry.key);
        expect(file.lastModifiedSync(), entry.value.$2, reason: entry.key);
      }
    },
    skip: _localFixtureDir.isEmpty
        ? 'Set --dart-define=MANGA_CBZ_FIXTURE_DIR=<Downloads fixture dir>'
        : false,
  );
}
