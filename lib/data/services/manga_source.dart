import 'dart:io';
import 'dart:typed_data';

import 'manga_image_limits.dart';

class MangaDocumentNode {
  const MangaDocumentNode({
    required this.relativePath,
    required this.name,
    required this.isDirectory,
    required this.uri,
    this.size,
    this.lastModified,
  });

  final String relativePath;
  final String name;
  final bool isDirectory;
  final String uri;
  final int? size;
  final int? lastModified;
}

class MangaDocumentTree {
  const MangaDocumentTree({required this.name, required this.entries});

  final String name;
  final List<MangaDocumentNode> entries;
}

/// Storage access used by manga scanners, cover extraction and archive/page
/// loaders. Desktop locations are local paths; Android tree/document
/// locations are `content://` URIs materialized into the app cache on demand.
abstract interface class MangaSourceAccess {
  bool isLocalLocation(String location);

  Future<MangaDocumentTree?> scanTree(String root);

  Future<Uint8List> readBytes(String location, {required String cacheKey});

  Future<String> localPath(String location, {required String cacheKey});
}

class LocalMangaSourceAccess implements MangaSourceAccess {
  const LocalMangaSourceAccess();

  @override
  bool isLocalLocation(String location) =>
      !(Uri.tryParse(location)?.scheme == 'content');

  @override
  Future<MangaDocumentTree?> scanTree(String root) async => null;

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    try {
      return await readMangaFile(File(location));
    } on FileSystemException catch (error, stack) {
      Error.throwWithStackTrace(
        MangaSourceException(
          'Unable to read "$location": ${error.message}',
          cause: error,
        ),
        stack,
      );
    }
  }

  @override
  Future<String> localPath(String location, {required String cacheKey}) async =>
      location;
}

class MangaSourceException implements Exception {
  const MangaSourceException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}
