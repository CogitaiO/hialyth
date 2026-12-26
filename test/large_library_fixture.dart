import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

/// Deterministic disposable large-library fixture used by A5 measurements.
///
/// Layout: 300 series titles, 2,400 physical files, 2,300 chapter pages.
/// Each title has a cover, two loose-image chapters and a third chapter that
/// is either a CBZ archive (every third title) or a one-page folder chapter.
/// Every generated page has a distinct byte size so unrelated titles never
/// match duplicate fingerprints by accident.
const int largeLibraryTitleCount = 300;
const int largeLibraryPhysicalFileCount = 2400;
const int largeLibraryPageCount = 2300;

const int _archiveTitleEvery = 3;
const int _coverBytes = 16 * 1024;
final DateTime _fixedModified = DateTime.utc(2025, 1, 1);

class LargeLibraryFixture {
  LargeLibraryFixture._(this.root);

  final Directory root;
  final Map<String, String> _localPathsBySafUri = {};
  final List<MangaDocumentNode> _safEntries = [];
  late final String safRoot = Uri(
    scheme: 'content',
    host: 'provider',
    path: '/tree/primary:LargeLibrary',
  ).toString();

  static Future<LargeLibraryFixture> create() async {
    final root = await Directory.systemTemp.createTemp('hialyth_a5_large_');
    final fixture = LargeLibraryFixture._(root);
    fixture._generate();
    return fixture;
  }

  Future<void> dispose() async {
    if (await root.exists()) await root.delete(recursive: true);
  }

  void _write(String relativePath, List<int> bytes) {
    final file = File('${root.path}/$relativePath');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes, flush: false);
    file.setLastModifiedSync(_fixedModified);
  }

  void _generate() {
    final coverBase = buildPng(width: 300, height: 450);
    final coverPadding = _coverBytes - coverBase.length - 15;
    final cover = _pngWithText(coverBase, coverPadding);
    assert(cover.length == _coverBytes);
    final rootUri = safRoot;
    _addSafDirectory(rootUri, '', 'LargeLibrary');

    var pageSerial = 0;
    for (
      var titleIndex = 0;
      titleIndex < largeLibraryTitleCount;
      titleIndex++
    ) {
      final title = 'Series ${titleIndex.toString().padLeft(3, '0')}';
      final titleUri = _safUri(title);
      _addSafDirectory(titleUri, title, title);
      _write('$title/cover.png', cover);
      _addSafFile('$title/cover.png', cover.length, 'cover.png');

      for (final chapter in const ['Ch 1', 'Ch 2']) {
        final chapterRelative = '$title/$chapter';
        final chapterUri = _safUri(chapterRelative);
        _addSafDirectory(chapterUri, chapterRelative, chapter);
        for (var page = 1; page <= 3; page++) {
          final name = '${page.toString().padLeft(2, '0')}.png';
          final relative = '$chapterRelative/$name';
          final bytes = _pngWithText(testPngBytes, pageSerial++ + 1);
          _write(relative, bytes);
          _addSafFile(relative, bytes.length, name);
        }
      }

      if (titleIndex % _archiveTitleEvery == 0) {
        final entries = <String, List<int>>{};
        for (var page = 1; page <= 3; page++) {
          final name = '${page.toString().padLeft(2, '0')}.png';
          entries[name] = _pngWithText(testPngBytes, pageSerial++ + 1);
        }
        final relative = '$title/Ch 3.cbz';
        final bytes = buildCbz(entries);
        _write(relative, bytes);
        _addSafFile(relative, bytes.length, 'Ch 3.cbz');
      } else {
        final chapterRelative = '$title/Ch 3';
        final chapterUri = _safUri(chapterRelative);
        _addSafDirectory(chapterUri, chapterRelative, 'Ch 3');
        final relative = '$chapterRelative/01.png';
        final bytes = _pngWithText(testPngBytes, pageSerial++ + 1);
        _write(relative, bytes);
        _addSafFile(relative, bytes.length, '01.png');
      }
    }
  }

  static String _safUri(String relativePath) {
    final encoded = Uri.encodeComponent('LargeLibrary/$relativePath');
    return 'content://provider/tree/primary%3ALargeLibrary/document/$encoded';
  }

  void _addSafDirectory(String uri, String relativePath, String name) {
    _safEntries.add(
      MangaDocumentNode(
        relativePath: relativePath,
        name: name,
        isDirectory: true,
        uri: uri,
      ),
    );
  }

  void _addSafFile(String relativePath, int size, String name) {
    final uri = _safUri(relativePath);
    _localPathsBySafUri[uri] = '${root.path}/$relativePath';
    _safEntries.add(
      MangaDocumentNode(
        relativePath: relativePath,
        name: name,
        isDirectory: false,
        uri: uri,
        size: size,
        lastModified: _fixedModified.millisecondsSinceEpoch,
      ),
    );
  }

  MangaDocumentTree safTree() => MangaDocumentTree(
    name: 'LargeLibrary',
    entries: List<MangaDocumentNode>.unmodifiable(_safEntries),
  );

  MangaSourceAccess safSource() =>
      _SafFixtureSource(safTree(), _localPathsBySafUri);

  /// Synthetic library used by UI microbenchmarks: one cover per title, and
  /// enough pages in the first title to exercise repeated reader page turns.
  List<Manga> syntheticMangas() {
    final result = <Manga>[];
    for (
      var titleIndex = 0;
      titleIndex < largeLibraryTitleCount;
      titleIndex++
    ) {
      final title = 'Series ${titleIndex.toString().padLeft(3, '0')}';
      final pageCount = titleIndex == 0 ? 12 : 3;
      final pages = <MangaPage>[
        for (var page = 0; page < pageCount; page++)
          MangaPage.image(
            source:
                '${root.path}/$title/Ch 1/${((page % 3) + 1).toString().padLeft(2, '0')}.png',
            size: 100 + titleIndex * 1000 + page,
          ),
      ];
      result.add(
        Manga()
          ..sourceKey = '${root.path}::$title'
          ..title = title
          ..rootPath = root.path
          ..relativePath = title
          ..folderPath = '${root.path}/$title'
          ..coverCachePath = '${root.path}/$title/cover.png'
          ..coverSourceKey = 'image:${root.path}/$title/cover.png'
          ..chapters = [
            MangaChapter.from(
              title: 'Ch 1',
              source: '${root.path}/$title/Ch 1',
              stableKey: 'folder:$title/Ch 1',
              pages: pages,
            ),
          ],
      );
    }
    return result;
  }
}

Uint8List _pngWithText(Uint8List png, int paddingBytes) {
  if (png.length < 12) throw ArgumentError('PNG too short');
  final iend = png.sublist(png.length - 12);
  final data = <int>[
    ...ascii.encode('A5'),
    0,
    ...List<int>.filled(paddingBytes, 0x78),
  ];
  final chunkBody = <int>[...ascii.encode('tEXt'), ...data];
  final crc = getCrc32(chunkBody) & 0xffffffff;
  final chunk = <int>[
    (data.length >> 24) & 0xff,
    (data.length >> 16) & 0xff,
    (data.length >> 8) & 0xff,
    data.length & 0xff,
    ...chunkBody,
    (crc >> 24) & 0xff,
    (crc >> 16) & 0xff,
    (crc >> 8) & 0xff,
    crc & 0xff,
  ];
  return Uint8List.fromList([
    ...png.sublist(0, png.length - 12),
    ...chunk,
    ...iend,
  ]);
}

class _SafFixtureSource implements MangaSourceAccess {
  _SafFixtureSource(this._tree, this._localPaths);

  final MangaDocumentTree _tree;
  final Map<String, String> _localPaths;

  @override
  bool isLocalLocation(String location) => false;

  @override
  Future<MangaDocumentTree?> scanTree(String root) async => _tree;

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    final path = _localPaths[location];
    if (path == null) throw MangaSourceException('Missing $location');
    return File(path).readAsBytes();
  }

  @override
  Future<String> localPath(String location, {required String cacheKey}) async {
    final path = _localPaths[location];
    if (path == null) throw MangaSourceException('Missing $location');
    return path;
  }
}
