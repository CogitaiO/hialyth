import 'dart:io';
import 'dart:typed_data';

/// Storage access used by manga scanners, cover extraction and archive/page
/// loaders. Desktop locations are local paths; Android tree/document
/// locations are `content://` URIs materialized into the app cache on demand.
abstract interface class MangaSourceAccess {
  bool isLocalLocation(String location);

  Future<Uint8List> readBytes(String location, {required String cacheKey});

  Future<String> localPath(String location, {required String cacheKey});
}

class LocalMangaSourceAccess implements MangaSourceAccess {
  const LocalMangaSourceAccess();

  @override
  bool isLocalLocation(String location) =>
      !(Uri.tryParse(location)?.scheme == 'content');

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    try {
      return await File(location).readAsBytes();
    } on FileSystemException catch (error) {
      throw MangaSourceException(
        'Unable to read "$location": ${error.message}',
      );
    }
  }

  @override
  Future<String> localPath(
    String location, {
    required String cacheKey,
  }) async => location;
}

class MangaSourceException implements Exception {
  const MangaSourceException(this.message);

  final String message;

  @override
  String toString() => message;
}
