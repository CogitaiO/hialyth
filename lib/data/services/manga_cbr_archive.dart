import 'dart:isolate';
import 'dart:typed_data';

import 'manga_archive_types.dart';
import 'manga_libarchive.dart';
import 'manga_source.dart';

/// CBR (RAR4/RAR5) archive reader backed by native libarchive through FFI.
/// Native calls run in a worker isolate so a large archive never blocks the UI.
class CbrMangaArchiveReader implements MangaArchiveReader {
  CbrMangaArchiveReader(this.source, {MangaRarNative? native})
    : native = native ?? LibArchive();

  final MangaSourceAccess source;
  final MangaRarNative native;

  @override
  bool supports(String archiveLocation) {
    final extension = mangaFileExtension(archiveLocation);
    return extension == 'cbr' || extension == 'rar';
  }

  Future<String> _localPath(String archiveLocation, String cacheKey) async {
    try {
      return await source.localPath(archiveLocation, cacheKey: cacheKey);
    } on MangaSourceException catch (error, stack) {
      Error.throwWithStackTrace(
        MangaArchiveException(error.message, cause: error),
        stack,
      );
    }
  }

  @override
  Future<List<String>> listPages(
    String archiveLocation, {
    required String cacheKey,
  }) async => [
    for (final entry in await listEntries(archiveLocation, cacheKey: cacheKey))
      entry.name,
  ];

  @override
  Future<List<MangaArchiveEntry>> listEntries(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final path = await _localPath(archiveLocation, cacheKey);
    try {
      return await Isolate.run(() => _listCbrEntriesInIsolate(path));
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to open CBR archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }

  @override
  Future<Uint8List> readEntry(
    String archiveLocation,
    String entryName, {
    required String cacheKey,
  }) async {
    final path = await _localPath(archiveLocation, cacheKey);
    try {
      return await Isolate.run(() => _readCbrEntryInIsolate((path, entryName)));
    } on MangaArchiveException {
      rethrow;
    } catch (error, stack) {
      Error.throwWithStackTrace(
        MangaArchiveException(
          'Unable to read "$entryName" from CBR archive '
          '"${mangaLocationLeafName(archiveLocation)}": $error',
          cause: error,
        ),
        stack,
      );
    }
  }

  @override
  Future<Map<String, String>> hashEntries(
    String archiveLocation,
    List<String> entries, {
    required String cacheKey,
  }) async {
    final path = await _localPath(archiveLocation, cacheKey);
    try {
      final libArchive = native;
      if (libArchive is LibArchive) {
        return await Isolate.run(
          () => _hashCbrEntriesInIsolate((path, entries)),
        );
      }
      return libArchive.hashEntries(path, entries.toSet());
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read CBR archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }
}

Map<String, String> _hashCbrEntriesInIsolate((String, List<String>) request) =>
    LibArchive().hashEntries(request.$1, request.$2.toSet());

List<MangaArchiveEntry> _listCbrEntriesInIsolate(String path) {
  final entries = LibArchive().listEntries(path);
  final byName = <String, MangaArchiveEntry>{};
  for (final entry in entries) {
    final normalized = normalizeArchivePath(entry.name);
    if (!isMangaImageName(normalized) || isIgnoredMangaPath(normalized)) {
      continue;
    }
    byName.putIfAbsent(
      normalized,
      () => MangaArchiveEntry(
        name: normalized,
        size: entry.size,
        crc32: entry.crc32,
      ),
    );
  }
  return [for (final name in sortedMangaImagePages(byName.keys)) byName[name]!];
}

Uint8List _readCbrEntryInIsolate((String, String) request) =>
    LibArchive().readEntry(request.$1, request.$2);
