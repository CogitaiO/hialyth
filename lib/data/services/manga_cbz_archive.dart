import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'manga_archive_types.dart';
import 'manga_source.dart';

/// CBZ (ZIP) archive reader backed by package:archive.
class CbzMangaArchiveReader implements MangaArchiveReader {
  CbzMangaArchiveReader(this.source);

  final MangaSourceAccess source;

  @override
  bool supports(String archiveLocation) =>
      mangaFileExtension(archiveLocation) == 'cbz';

  Future<Archive> _decode(String archiveLocation, String cacheKey) async {
    final Uint8List bytes;
    try {
      bytes = await source.readBytes(archiveLocation, cacheKey: cacheKey);
    } on MangaSourceException catch (error) {
      throw MangaArchiveException(error.message);
    }
    final looksLikeZip =
        bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        ((bytes[2] == 0x03 && bytes[3] == 0x04) ||
            (bytes[2] == 0x05 && bytes[3] == 0x06) ||
            (bytes[2] == 0x07 && bytes[3] == 0x08));
    if (!looksLikeZip) {
      throw MangaArchiveException(
        'Unable to open CBZ archive "${mangaLocationLeafName(archiveLocation)}": '
        'not a ZIP archive.',
      );
    }
    try {
      return ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw MangaArchiveException(
        'Unable to open CBZ archive "${mangaLocationLeafName(archiveLocation)}": '
        '$error',
      );
    }
  }

  @override
  Future<List<String>> listPages(
    String archiveLocation, {
    required String cacheKey,
  }) async {
    final archive = await _decode(archiveLocation, cacheKey);
    final pages = <String>[];
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (!isMangaImageName(file.name) || isIgnoredMangaPath(file.name)) {
        continue;
      }
      final normalized = normalizeArchivePath(file.name);
      if (!pages.contains(normalized)) pages.add(normalized);
    }
    pages.sort(compareMangaNames);
    return pages;
  }

  @override
  Future<Uint8List> readEntry(
    String archiveLocation,
    String entryName, {
    required String cacheKey,
  }) async {
    final archive = await _decode(archiveLocation, cacheKey);
    final target = normalizeArchivePath(entryName);
    ArchiveFile? found;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (normalizeArchivePath(file.name) == target) {
        found = file;
        break;
      }
    }
    if (found == null) {
      throw MangaArchiveException(
        'Page "$entryName" was not found in CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}".',
      );
    }
    try {
      final bytes = found.readBytes();
      if (bytes == null) {
        throw MangaArchiveException(
          'Unable to extract "$entryName" from CBZ archive '
          '"${mangaLocationLeafName(archiveLocation)}".',
        );
      }
      return Uint8List.fromList(bytes);
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to extract "$entryName" from CBZ archive '
        '"${mangaLocationLeafName(archiveLocation)}": $error',
      );
    }
  }
}
