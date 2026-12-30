import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/operation.dart';
import 'document_access.dart';
import 'manga_archive_types.dart';
import 'manga_image_limits.dart';
import 'manga_scan_metrics.dart';
import 'manga_source.dart';

class MangaDocumentsException extends MangaSourceException
    implements ClassifiedFailure {
  const MangaDocumentsException(
    super.message, {
    super.cause,
    this.reason = FailureReason.unavailable,
  });
  @override
  final FailureReason reason;

  static Never propagate(Object error, StackTrace stack) {
    final reason = failureReason(error);
    final message = switch (reason) {
      FailureReason.accessDenied => 'Folder access denied',
      FailureReason.incomplete => 'Incomplete manga folder scan',
      FailureReason.missing => 'Manga folder is unavailable',
      FailureReason.timeout => 'Document access timed out',
      _ => 'Manga storage unavailable',
    };
    Error.throwWithStackTrace(
      MangaDocumentsException(message, cause: error, reason: reason),
      stack,
    );
  }
}

/// Manga adapter for the shared SAF channel. Reads manga trees
/// and copies selected files (cover/page images or archives) into the app
/// cache so Flutter's image loader and libarchive can open them as files.
class MangaDocuments {
  const MangaDocuments({this.isCancelled});
  final bool Function()? isCancelled;

  static bool isDocumentUri(String value) =>
      DocumentAccess.isDocumentUri(value);

  Future<MangaDocumentTree> scanTree(String uri) async {
    try {
      final result = await DocumentAccess.scanTree(
        uri,
        isCancelled: isCancelled,
      );
      final entries = <MangaDocumentNode>[];
      final rawEntries = result['entries'];
      // An incomplete platform response must never reconcile as an empty scan.
      const invalid = MangaDocumentsException(
        'Incomplete manga folder scan',
        reason: FailureReason.incomplete,
      );
      if (rawEntries is! List) throw invalid;
      for (final raw in rawEntries) {
        if (raw is! Map) throw invalid;
        final relativePath = raw['relativePath'];
        final name = raw['name'];
        final entryUri = raw['uri'];
        if (relativePath is! String ||
            relativePath.trim().isEmpty ||
            name is! String ||
            name.trim().isEmpty ||
            entryUri is! String ||
            !isDocumentUri(entryUri) ||
            raw['isDirectory'] is! bool) {
          throw invalid;
        }
        entries.add(
          MangaDocumentNode(
            relativePath: relativePath.replaceAll('\\', '/'),
            name: name,
            isDirectory: raw['isDirectory'] as bool,
            uri: entryUri,
            size: raw['size'] as int?,
            lastModified: raw['lastModified'] as int?,
          ),
        );
      }
      final rawName = (result['name'] as String? ?? '').trim();
      return MangaDocumentTree(
        name: rawName.isEmpty ? mangaLocationLeafName(uri) : rawName,
        entries: entries,
      );
    } on MangaDocumentsException {
      rethrow;
    } catch (error, stack) {
      if (error is PlatformException && error.code == 'cancelled') {
        throw const MangaDocumentsException('Manga scan cancelled');
      }
      MangaDocumentsException.propagate(error, stack);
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
        isCancelled: isCancelled,
      );
      if (path == null || path.isEmpty) {
        throw const MangaDocumentsException(
          'Could not copy the selected file into app cache',
        );
      }
      return path;
    } on MangaDocumentsException {
      rethrow;
    } catch (error, stack) {
      if (error is PlatformException && error.code == 'cancelled') {
        throw const MangaDocumentsException('Archive copy cancelled');
      }
      MangaDocumentsException.propagate(error, stack);
    }
  }

  /// Reads a document directly into memory without leaving a persistent file
  /// in `manga_cache` (used for loose page/cover images).
  Future<Uint8List> readBytes(String uri) async {
    try {
      final bytes = await DocumentAccess.readBytes(
        uri,
        isCancelled: isCancelled,
      );
      if (bytes == null) {
        throw const MangaDocumentsException(
          'Could not read the selected document',
        );
      }
      return bytes;
    } on MangaDocumentsException {
      rethrow;
    } catch (error, stack) {
      if (error is PlatformException && error.code == 'image_too_large') {
        Error.throwWithStackTrace(
          MangaImageException(MangaImageFailure.tooLarge, cause: error),
          stack,
        );
      }
      if (error is PlatformException && error.code == 'cancelled') {
        throw const MangaDocumentsException('Document read cancelled');
      }
      MangaDocumentsException.propagate(error, stack);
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
        reason: failureReason(error),
      );
    }
  }
}

/// [MangaSourceAccess] for Android SAF tree/document URIs. Local paths are
/// delegated to [LocalMangaSourceAccess] so one code path serves mixed input.
class AndroidMangaSourceAccess implements MangaSourceAccess {
  AndroidMangaSourceAccess([MangaDocuments? documents])
    : _documents = documents ?? const MangaDocuments(),
      _refresh = false;

  AndroidMangaSourceAccess.refresh(this._documents) : _refresh = true;

  final MangaDocuments _documents;
  final bool _refresh;
  static const _local = LocalMangaSourceAccess();

  @override
  bool isLocalLocation(String location) =>
      !MangaDocuments.isDocumentUri(location);

  @override
  Future<MangaDocumentTree?> scanTree(String root) async {
    if (!MangaDocuments.isDocumentUri(root)) return null;
    return _documents.scanTree(root);
  }

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    if (!MangaDocuments.isDocumentUri(location)) {
      return _local.readBytes(location, cacheKey: cacheKey);
    }
    return _documents.readBytes(location);
  }

  @override
  Future<String> localPath(String location, {required String cacheKey}) async {
    if (!MangaDocuments.isDocumentUri(location)) {
      return _local.localPath(location, cacheKey: cacheKey);
    }
    return measureMangaScanStage(
      MangaScanStage.materialize,
      () => _documents.materialize(
        location,
        cacheKey: cacheKey,
        overwrite: _refresh,
      ),
    );
  }
}

/// Convenience for choosing the right [MangaSourceAccess] for a location.
MangaSourceAccess mangaSourceFor(String location) =>
    MangaDocuments.isDocumentUri(location)
    ? AndroidMangaSourceAccess()
    : const LocalMangaSourceAccess();
