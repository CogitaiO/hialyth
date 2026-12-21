import 'dart:typed_data';

import 'manga_archive_types.dart';
import 'manga_libarchive.dart';
import 'manga_source.dart';

/// CBR (RAR4/RAR5) archive reader backed by native libarchive through FFI.
class CbrMangaArchiveReader implements MangaArchiveReader {
  CbrMangaArchiveReader(this.source, {MangaRarNative? native})
    : native = native ?? LibArchive();

  final MangaSourceAccess source;
  final MangaRarNative native;

  @override
  bool supports(String archiveLocation) =>
      mangaFileExtension(archiveLocation) == 'cbr';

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
      final entries = native.listEntries(path);
      final pages = sortedMangaImagePages(entries.map((entry) => entry.name));
      return pages;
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
      return native.readEntry(path, entryName);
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
