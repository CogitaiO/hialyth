import 'dart:io';
import 'dart:typed_data';

import 'manga_archive_types.dart';

/// Cache for generated manga covers. Files are keyed by a stable hash of the
/// cover source so unchanged libraries reuse covers on every rescan.
class MangaCoverCache {
  MangaCoverCache(this.directory);

  final Directory directory;

  String pathFor(String key) =>
      '${directory.path}${Platform.pathSeparator}${mangaStableHash(key)}.cover';

  bool has(String key) => File(pathFor(key)).existsSync();

  Future<String?> store(String key, Uint8List bytes) async {
    try {
      await directory.create(recursive: true);
      final target = File(pathFor(key));
      final temp = File('${target.path}.tmp');
      await temp.writeAsBytes(bytes, flush: true);
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    try {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (_) {
      // Best effort; stale covers are harmless.
    }
  }
}
