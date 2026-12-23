import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import 'manga_archive_types.dart';
import 'manga_scan_metrics.dart';
import 'manga_source.dart';

class MangaDocumentsException implements Exception {
  const MangaDocumentsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Dart side of the `hialyth/manga_documents` SAF channel. Reads manga trees
/// and copies selected files (cover/page images or archives) into the app
/// cache so Flutter's image loader and libarchive can open them as files.
class MangaDocuments {
  const MangaDocuments();

  static const channel = MethodChannel('hialyth/manga_documents');

  static bool isDocumentUri(String value) =>
      Uri.tryParse(value)?.scheme == 'content';

  static Future<String?> pickFolder() => FilePicker.getDirectoryPath(
    androidOptions: const FilePickerAndroidOptions(
      safOptions: AndroidSAFOptions(grant: AndroidSAFGrant.lifetime),
    ),
  );

  /// SAF tree picker on Android, native directory picker on desktop.
  static Future<String?> pickMangaFolder() =>
      Platform.isAndroid ? pickFolder() : FilePicker.getDirectoryPath();

  Future<MangaDocumentTree> scanTree(String uri) async {
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        'scanTree',
        {'uri': uri},
      );
      if (result == null) {
        throw const MangaDocumentsException(
          'Could not read the selected manga folder',
        );
      }
      final entries = <MangaDocumentNode>[];
      final rawEntries = result['entries'];
      if (rawEntries is List) {
        for (final raw in rawEntries) {
          if (raw is! Map) continue;
          final map = Map<String, dynamic>.from(raw);
          final relativePath = (map['relativePath'] as String? ?? '').trim();
          final name = (map['name'] as String? ?? '').trim();
          final entryUri = map['uri'] as String?;
          if (relativePath.isEmpty || name.isEmpty || entryUri == null) {
            continue;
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
      final path = await channel.invokeMethod<String>('materialize', {
        'uri': uri,
        'cacheKey': cacheKey,
        'overwrite': overwrite,
      });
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
      final bytes = await channel.invokeMethod<Uint8List>('readBytes', {
        'uri': uri,
      });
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
    await channel.invokeMethod<void>('setCachePins', {'keys': cacheKeys});
  }

  Future<void> trimCache() async {
    await channel.invokeMethod<void>('trimCache');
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
