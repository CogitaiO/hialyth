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
    } on MangaSourceException catch (error) {
      throw MangaArchiveException(error.message);
    }
  }

  @override
  Future<List<String>> listPages(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final path = await _localPath(archiveLocation, cacheKey);
    try {
      return await Isolate.run(() => _listCbrPagesInIsolate(path));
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
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read "$entryName" from CBR archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }
}

List<String> _listCbrPagesInIsolate(String path) {
  final entries = LibArchive().listEntries(path);
  return sortedMangaImagePages(entries.map((entry) => entry.name));
}

Uint8List _readCbrEntryInIsolate((String, String) request) =>
    LibArchive().readEntry(request.$1, request.$2);
