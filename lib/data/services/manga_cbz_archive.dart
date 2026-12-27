import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'manga_archive_types.dart';
import 'manga_comic_info.dart';
import 'manga_source.dart';
import 'manga_zip_archive.dart';

/// CBZ (ZIP) archive reader backed by a file-backed ZIP index so large volumes
/// never load the whole archive into memory for every page.
class CbzMangaArchiveReader implements MangaArchiveReader {
  CbzMangaArchiveReader(this.source);

  final MangaSourceAccess source;

  @override
  bool supports(String archiveLocation) =>
      mangaFileExtension(archiveLocation) == 'cbz';

  Future<String?> _filePath(String archiveLocation, String cacheKey) async {
    try {
      return await source.localPath(archiveLocation, cacheKey: cacheKey);
    } on UnsupportedError {
      // In-memory test sources may not support local files; fall back to bytes.
      return null;
    } on MangaSourceException catch (error, stack) {
      Error.throwWithStackTrace(
        MangaArchiveException(error.message, cause: error),
        stack,
      );
    }
  }

  Future<Uint8List> _bytes(String archiveLocation, String cacheKey) async {
    try {
      return await source.readBytes(archiveLocation, cacheKey: cacheKey);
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
    final path = await _filePath(archiveLocation, cacheKey);
    try {
      if (path != null) {
        return await Isolate.run(() => _listCbzFileInIsolate(path));
      }
      final bytes = await _bytes(archiveLocation, cacheKey);
      final archive = await MangaZipArchive.openBytes(bytes);
      try {
        return archive.listImageEntries();
      } finally {
        await archive.close();
      }
    } on MangaArchiveException {
      rethrow;
    } on MangaZipException catch (error) {
      throw MangaArchiveException(
        'Unable to open CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}": ${error.message}',
      );
    } catch (error) {
      throw MangaArchiveException(
        'Unable to open CBZ archive '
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
    final path = await _filePath(archiveLocation, cacheKey);
    try {
      final Uint8List bytes;
      if (path != null) {
        bytes = await Isolate.run(
          () => _readCbzEntryInIsolate((path, entryName)),
        );
      } else {
        final archiveBytes = await _bytes(archiveLocation, cacheKey);
        final archive = await MangaZipArchive.openBytes(archiveBytes);
        try {
          bytes = await archive.readEntry(entryName);
        } finally {
          await archive.close();
        }
      }
      return bytes;
    } on MangaArchiveException {
      rethrow;
    } catch (error, stack) {
      Error.throwWithStackTrace(
        MangaArchiveException(
          'Unable to read "$entryName" from CBZ archive '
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
    final path = await _filePath(archiveLocation, cacheKey);
    try {
      if (path != null) {
        return await Isolate.run(
          () => _hashCbzEntriesInIsolate((path, entries)),
        );
      }
      final archiveBytes = await _bytes(archiveLocation, cacheKey);
      final archive = await MangaZipArchive.openBytes(archiveBytes);
      try {
        return await _hashCbzArchive(archive, entries);
      } finally {
        await archive.close();
      }
    } on MangaArchiveException {
      rethrow;
    } on MangaZipException catch (error) {
      throw MangaArchiveException(
        'Unable to read CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}": ${error.message}',
      );
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }

  Future<MangaComicInfo?> readComicInfo(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final path = await _filePath(archiveLocation, cacheKey);
    try {
      if (path != null) {
        return await Isolate.run(() => _readCbzComicInfoInIsolate(path));
      }
      final archiveBytes = await _bytes(archiveLocation, cacheKey);
      final archive = await MangaZipArchive.openBytes(archiveBytes);
      try {
        return await archive.readComicInfo();
      } finally {
        await archive.close();
      }
    } on MangaArchiveException {
      rethrow;
    } on MangaZipException catch (error) {
      throw MangaArchiveException(
        'Unable to read ComicInfo from CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}": ${error.message}',
      );
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read ComicInfo from CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }
}

Future<Map<String, String>> _hashCbzEntriesInIsolate(
  (String, List<String>) request,
) async {
  final archive = await MangaZipArchive.openFile(request.$1);
  try {
    return await _hashCbzArchive(archive, request.$2);
  } finally {
    await archive.close();
  }
}

Future<Map<String, String>> _hashCbzArchive(
  MangaZipArchive archive,
  List<String> entries,
) async {
  final result = <String, String>{};
  for (final entry in entries) {
    final normalized = normalizeArchivePath(entry);
    if (result.containsKey(normalized)) continue;
    final bytes = await archive.readEntry(normalized);
    result[normalized] = mangaContentHash(bytes);
  }
  return result;
}

Future<List<MangaArchiveEntry>> _listCbzFileInIsolate(String path) async {
  final archive = await MangaZipArchive.openFile(path);
  try {
    return archive.listImageEntries();
  } finally {
    await archive.close();
  }
}

Future<Uint8List> _readCbzEntryInIsolate((String, String) request) async {
  final archive = await MangaZipArchive.openFile(request.$1);
  try {
    return await archive.readEntry(request.$2);
  } finally {
    await archive.close();
  }
}

Future<MangaComicInfo?> _readCbzComicInfoInIsolate(String path) async {
  final archive = await MangaZipArchive.openFile(path);
  try {
    return await archive.readComicInfo();
  } finally {
    await archive.close();
  }
}
