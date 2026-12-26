import 'dart:io';

import 'package:flutter/services.dart';

import 'document_access.dart';
import 'manga_archive_types.dart';
import 'manga_scan_metrics.dart';
import 'manga_source.dart';

class MangaDocumentsException implements Exception {
  const MangaDocumentsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Manga adapter for the shared SAF channel. Reads manga trees
/// and copies selected files (cover/page images or archives) into the app
/// cache so Flutter's image loader and libarchive can open them as files.
class MangaDocuments {
  const MangaDocuments();

  static bool isDocumentUri(String value) =>
      DocumentAccess.isDocumentUri(value);

  Future<MangaDocumentTree> scanTree(String uri) async {
    try {
      final result = await DocumentAccess.scanTree(uri);
      if (result == null) {
        throw const MangaDocumentsException(
          'Could not read the selected manga folder',
        );
      }
      final entries = <MangaDocumentNode>[];
      final rawEntries = result['entries'];
      // An incomplete platform response must never reconcile as an empty scan.
      const invalid = MangaDocumentsException('Incomplete manga folder scan');
      if (rawEntries is! List) throw invalid;
      for (final raw in rawEntries) {
        if (raw is! Map) throw invalid;
        final map = Map<String, dynamic>.from(raw);
        final relativePath = (map['relativePath'] as String? ?? '').trim();
        final name = (map['name'] as String? ?? '').trim();
        final entryUri = map['uri'] as String?;
        if (relativePath.isEmpty ||
            name.isEmpty ||
            entryUri == null ||
            entryUri.isEmpty) {
          throw invalid;
        }
        entries.add(
          MangaDocumentNode(
            relativePath: relativePath.replaceAll('\\', '/'),
            name: name,
            isDirectory: map['isDirectory'] == true,
            uri: entryUri,
            size: (map['size'] as num?)?.toInt(),
            lastModified: (map['lastModified'] as num?)?.toInt(),
          ),
        );
      }
      final rawName = (result['name'] as String? ?? '').trim();
      return MangaDocumentTree(
        name: rawName.isEmpty ? mangaLocationLeafName(uri) : rawName,
        entries: entries,
      );
    } on PlatformException catch (error) {
      throw MangaDocumentsException(
        error.message ?? 'Could not read the selected manga folder',
      );
    } on MissingPluginException {
      throw const MangaDocumentsException(
        'Manga document access is unavailable on this device',
      );
    }
  }

  Future<String> materialize(
    String uri, {
    required String cacheKey,
    bool overwrite = false,
  }) async {
    try {
      final path = await DocumentAccess.materialize(
        uri,
        cacheKey: cacheKey,
        overwrite: overwrite,
      );
      if (path == null || path.isEmpty) {
        throw const MangaDocumentsException(
          'Could not copy the selected file into app cache',
        );
      }
      return path;
    } on PlatformException catch (error) {
      throw MangaDocumentsException(
        error.message ?? 'Could not copy the selected file into app cache',
      );
    } on MissingPluginException {
      throw const MangaDocumentsException(
        'Manga document access is unavailable on this device',
      );
    }
  }

  /// Reads a document directly into memory without leaving a persistent file
  /// in `manga_cache` (used for loose page/cover images).
  Future<Uint8List> readBytes(String uri) async {
    try {
      final bytes = await DocumentAccess.readBytes(uri);
      if (bytes == null) {
        throw const MangaDocumentsException(
          'Could not read the selected document',
        );
      }
      return bytes;
    } on PlatformException catch (error) {
      throw MangaDocumentsException(
        error.message ?? 'Could not read the selected document',
      );
    } on MissingPluginException {
      throw const MangaDocumentsException(
        'Manga document access is unavailable on this device',
      );
    }
  }

  /// Replaces the set of archive cache keys pinned by the active chapter.
  Future<void> setCachePins(List<String> cacheKeys) async {
    await DocumentAccess.setCachePins(cacheKeys);
  }

  Future<void> trimCache() async {
    await DocumentAccess.trimCache();
  }

  /// Deletes all materialized archive/page cache files in the app cache.
  Future<void> clearCache() async {
    try {
      await DocumentAccess.clearCache();
    } on MissingPluginException {
      if (Platform.isAndroid) rethrow;
      // Desktop/no SAF host: there is no materialized archive cache.
    } on PlatformException catch (error) {
      throw MangaDocumentsException(
        error.message ?? 'Could not clear the archive cache',
      );
    }
  }
}

/// [MangaSourceAccess] for Android SAF tree/document URIs. Local paths are
/// delegated to [LocalMangaSourceAccess] so one code path serves mixed input.
class AndroidMangaSourceAccess implements MangaSourceAccess {
  AndroidMangaSourceAccess([MangaDocuments? documents])
    : _documents = documents ?? const MangaDocuments();

  final MangaDocuments _documents;
  static const _local = LocalMangaSourceAccess();

  @override
  bool isLocalLocation(String location) =>
      !MangaDocuments.isDocumentUri(location);

  @override
  Future<MangaDocumentTree?> scanTree(String root) async {
    if (!MangaDocuments.isDocumentUri(root)) return null;
    try {
      return await _documents.scanTree(root);
    } on MangaDocumentsException catch (error) {
      throw MangaSourceException(error.message);
    }
  }

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    if (!MangaDocuments.isDocumentUri(location)) {
      return _local.readBytes(location, cacheKey: cacheKey);
    }
    try {
      return await _documents.readBytes(location);
    } on MangaDocumentsException catch (error) {
      throw MangaSourceException(error.message);
    }
  }

  @override
  Future<String> localPath(String location, {required String cacheKey}) async {
    if (!MangaDocuments.isDocumentUri(location)) {
      return _local.localPath(location, cacheKey: cacheKey);
    }
    try {
      return await measureMangaScanStage(
        MangaScanStage.materialize,
        () => _documents.materialize(location, cacheKey: cacheKey),
      );
    } on MangaDocumentsException catch (error) {
      throw MangaSourceException(error.message);
    }
  }
}

/// Convenience for choosing the right [MangaSourceAccess] for a location.
MangaSourceAccess mangaSourceFor(String location) =>
    MangaDocuments.isDocumentUri(location)
    ? AndroidMangaSourceAccess()
    : const LocalMangaSourceAccess();
