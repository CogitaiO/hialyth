import 'dart:typed_data';

import 'manga_archive_types.dart';
import 'manga_cbr_archive.dart';
import 'manga_cbz_archive.dart';
import 'manga_comic_info.dart';
import 'manga_libarchive.dart';
import 'manga_source.dart';

export 'manga_archive_types.dart';
export 'manga_comic_info.dart';

/// Dispatches archive locations to a reader by extension. Unknown or damaged
/// archives produce a readable [MangaArchiveException], never a crash.
class MangaArchiveRegistry {
  MangaArchiveRegistry(this.source, {MangaRarNative? native})
    : readers = [
        CbzMangaArchiveReader(source),
        CbrMangaArchiveReader(source, native: native ?? LibArchive()),
      ];

  final MangaSourceAccess source;
  final List<MangaArchiveReader> readers;

  MangaArchiveReader? readerFor(String archiveLocation) {
    for (final reader in readers) {
      if (reader.supports(archiveLocation)) return reader;
    }
    return null;
  }

  MangaArchiveReader _requireReader(String archiveLocation) {
    final reader = readerFor(archiveLocation);
    if (reader == null) {
      throw MangaArchiveException(
        'Unsupported archive format "${mangaFileExtension(archiveLocation)}" '
        'for "${mangaLocationLeafName(archiveLocation)}". '
        'Supported formats: .cbz, .cbr, .rar.',
      );
    }
    return reader;
  }

  Future<List<String>> listPages(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final reader = _requireReader(archiveLocation);
    try {
      return await reader.listPages(archiveLocation, cacheKey: cacheKey);
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }

  Future<List<MangaArchiveEntry>> listEntries(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final reader = _requireReader(archiveLocation);
    try {
      return await reader.listEntries(archiveLocation, cacheKey: cacheKey);
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }

  Future<Map<String, String>> hashEntries(
    String archiveLocation,
    List<String> entries, {
    required String cacheKey,
  }) async {
    final reader = _requireReader(archiveLocation);
    try {
      return await reader.hashEntries(
        archiveLocation,
        entries,
        cacheKey: cacheKey,
      );
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }

  Future<Uint8List> readEntry(
    String archiveLocation,
    String entryName, {
    required String cacheKey,
  }) async {
    final reader = _requireReader(archiveLocation);
    try {
      return await reader.readEntry(
        archiveLocation,
        entryName,
        cacheKey: cacheKey,
      );
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read "$entryName" from archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }

  /// Reads optional `ComicInfo.xml` metadata. CBZ archives are supported;
  /// other formats and archives without valid metadata return `null`.
  Future<MangaComicInfo?> readComicInfo(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final reader = _requireReader(archiveLocation);
    if (reader is! CbzMangaArchiveReader) return null;
    try {
      return await reader.readComicInfo(archiveLocation, cacheKey: cacheKey);
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }
}
