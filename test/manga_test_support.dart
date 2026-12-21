import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_archive_types.dart';
import 'package:nekaido_pre/domain/manga.dart';

/// A valid 1x1 white PNG used by reader/library widget tests.
final Uint8List testPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Uint8List buildCbz(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

List<int> _u16(int value) => [value & 0xff, (value >> 8) & 0xff];

List<int> _u32(int value) => [
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];

List<int> _rarHeader(int type, int flags, List<int> body) {
  final header = <int>[
    type,
    ..._u16(flags),
    ..._u16(body.length + 7),
    ...body,
  ];
  final crc = getCrc32(header) & 0xffff;
  return [..._u16(crc), ...header];
}

List<int> _rar4FileHeader(String name, List<int> content) {
  final nameBytes = utf8.encode(name);
  final body = <int>[
    ..._u32(content.length),
    ..._u32(content.length),
    3, // HOST_OS: Unix
    ..._u32(getCrc32(content)),
    ..._u32(0x3eda76b7), // stable timestamp
    20, // UNP_VER 2.0
    0x30, // METHOD: store
    ..._u16(nameBytes.length),
    ..._u32(0x81a4), // 0100644
    ...nameBytes,
  ];
  return _rarHeader(0x74, 0x8000, body);
}

/// Minimal store-only RAR4 writer used to build test CBR archives.
Uint8List buildRar4(Map<String, List<int>> files) {
  final out = <int>[0x52, 0x61, 0x72, 0x21, 0x1a, 0x07, 0x00];
  out.addAll(_rarHeader(0x73, 0, List<int>.filled(6, 0)));
  for (final entry in files.entries) {
    out.addAll(_rar4FileHeader(entry.key, entry.value));
    out.addAll(entry.value);
  }
  out.addAll(_rarHeader(0x7b, 0x4000, const []));
  return Uint8List.fromList(out);
}

/// In-memory repository for widget tests (the real Isar implementation is
/// covered by manga_repository_test.dart).
class MemoryMangaRepository extends Fake implements MangaRepository {
  final List<Manga> _mangas = [];
  final _controller = StreamController<List<Manga>>.broadcast(sync: true);
  int _nextId = 1;

  List<Manga> _sorted() => List<Manga>.from(_mangas)
    ..sort((a, b) => compareMangaNames(a.title, b.title));

  List<Manga> get mangasForTest => _sorted();

  void _notify() {
    if (!_controller.isClosed) _controller.add(_sorted());
  }

  @override
  Stream<List<Manga>> watchLibrary() async* {
    yield _sorted();
    yield* _controller.stream;
  }

  @override
  Future<List<Manga>> getAllMangas() async => _sorted();

  @override
  Future<Manga?> getMangaById(Id id) async =>
      _mangas.where((manga) => manga.id == id).firstOrNull;

  @override
  Future<Manga?> getMangaBySourceKey(String sourceKey) async =>
      _mangas.where((manga) => manga.sourceKey == sourceKey).firstOrNull;

  @override
  Future<MangaProgress?> getProgress(Id id) async {
    final manga = await getMangaById(id);
    if (manga == null) return null;
    return MangaRepository.clampProgress(
      manga.chapters,
      manga.currentChapter,
      manga.currentPage,
    );
  }

  @override
  Future<List<Manga>> reconcileScan(String root, List<Manga> scanned) async {
    final normalized = MangaRepository.normalizeRoot(root);
    final existingRoot = _mangas
        .where(
          (manga) => MangaRepository.normalizeRoot(manga.rootPath) == normalized,
        )
        .toList();
    final seen = <String>{};
    final result = <Manga>[];
    for (final incoming in scanned) {
      if (!seen.add(incoming.sourceKey)) continue;
      final current = existingRoot
          .where((manga) => manga.sourceKey == incoming.sourceKey)
          .firstOrNull;
      if (current != null) {
        final progress = MangaRepository.clampProgress(
          incoming.chapters,
          current.currentChapter,
          current.currentPage,
        );
        current
          ..title = incoming.title
          ..rootPath = incoming.rootPath
          ..relativePath = incoming.relativePath
          ..folderPath = incoming.folderPath
          ..coverCachePath = incoming.coverCachePath
          ..coverSourceKey = incoming.coverSourceKey
          ..chapters = incoming.chapters
          ..currentChapter = progress.chapter
          ..currentPage = progress.page;
        result.add(current);
      } else {
        incoming.id = _nextId++;
        _mangas.add(incoming);
        result.add(incoming);
      }
    }
    for (final stale in existingRoot.where(
      (manga) => !seen.contains(manga.sourceKey),
    )) {
      _mangas.remove(stale);
    }
    _notify();
    return result;
  }

  @override
  Future<MangaProgress?> saveProgress(Id id, int chapter, int page) async {
    final manga = await getMangaById(id);
    if (manga == null) return null;
    final progress = MangaRepository.clampProgress(
      manga.chapters,
      chapter,
      page,
    );
    manga
      ..currentChapter = progress.chapter
      ..currentPage = progress.page
      ..lastReadAt = DateTime.now();
    _notify();
    return progress;
  }

  @override
  Future<void> removeRoot(String root) async {
    final normalized = MangaRepository.normalizeRoot(root);
    _mangas.removeWhere(
      (manga) => MangaRepository.normalizeRoot(manga.rootPath) == normalized,
    );
    _notify();
  }

  @override
  Future<void> deleteManga(Id id) async {
    _mangas.removeWhere((manga) => manga.id == id);
    _notify();
  }

  @override
  Future<void> clearAll() async {
    _mangas.clear();
    _notify();
  }
}

Future<void> initializeIsarCoreForTests() async {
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
