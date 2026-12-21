import 'dart:typed_data';

import '../../domain/manga.dart';
import 'manga_archive_reader.dart';
import 'manga_documents.dart';
import 'manga_libarchive.dart';

/// Loads page bytes from local images, SAF content URIs or archive entries.
/// Failed loads are evicted from the cache so the reader's Retry button can
/// try again without rebuilding the whole chapter.
class MangaPageLoader {
  MangaPageLoader({MangaRarNative? native}) : _native = native;

  final MangaRarNative? _native;
  final Map<String, Future<Uint8List>> _cache = {};

  String _cacheKey(MangaPage page) => page.isArchiveEntry
      ? '${page.source}#${page.archiveEntry}'
      : page.source;

  Future<Uint8List> load(MangaPage page) {
    final key = _cacheKey(page);
    final existing = _cache[key];
    if (existing != null) return existing;
    final future = _load(page);
    _cache[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {
        if (identical(_cache[key], future)) _cache.remove(key);
      },
    );
    return future;
  }

  Future<Uint8List> _load(MangaPage page) async {
    final source = mangaSourceFor(page.source);
    if (page.isArchiveEntry) {
      final registry = MangaArchiveRegistry(source, native: _native);
      return registry.readEntry(
        page.source,
        page.archiveEntry!,
        cacheKey: mangaStableHash('archive:${page.source}'),
      );
    }
    return source.readBytes(
      page.source,
      cacheKey: mangaStableHash('image:${page.source}'),
    );
  }

  void clear() => _cache.clear();
}
