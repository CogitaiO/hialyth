import 'package:flutter/services.dart';

/// SAF wire contract. The picker owns acquisition of persisted tree grants.
/// Tree scans batch children and metadata in one call per library root.
abstract final class DocumentAccess {
  static const _channel = MethodChannel('hialyth/android_documents');

  static bool isDocumentUri(String value) =>
      Uri.tryParse(value)?.scheme == 'content';

  static Future<List<dynamic>?> scanVideos(String uri) =>
      _channel.invokeListMethod('scan', {'uri': uri});

  static Future<Map<String, dynamic>?> scanTree(String uri) =>
      _channel.invokeMapMethod('scanTree', {'uri': uri});

  static Future<bool> exists(String uri) async =>
      await _channel.invokeMethod<bool>('exists', {'uri': uri}) ?? false;

  static Future<bool> checkPermission(String tree) async =>
      await _channel.invokeMethod<bool>('checkPermission', {'uri': tree}) ??
      false;

  /// Explicit only: removing a folder from one library must never revoke
  /// another library's read access to the same tree.
  static Future<void> releasePermission(String tree) =>
      _channel.invokeMethod<void>('releasePermission', {'uri': tree});

  static Future<Uint8List?> readBytes(String uri) =>
      _channel.invokeMethod<Uint8List>('readBytes', {'uri': uri});

  static Future<String?> materialize(
    String uri, {
    required String cacheKey,
    required bool overwrite,
  }) => _channel.invokeMethod<String>('materialize', {
    'uri': uri,
    'cacheKey': cacheKey,
    'overwrite': overwrite,
  });

  static Future<void> setCachePins(List<String> keys) =>
      _channel.invokeMethod<void>('setCachePins', {'keys': keys});

  static Future<void> trimCache() => _channel.invokeMethod<void>('trimCache');

  /// Deletes all materialized archive/page copies from the app cache. User
  /// media on the selected storage is never touched.
  static Future<void> clearCache() => _channel.invokeMethod<void>('clearCache');
}
