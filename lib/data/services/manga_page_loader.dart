import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../../domain/manga.dart';
import 'manga_archive_reader.dart';
import 'manga_documents.dart';
import 'manga_libarchive.dart';
import 'manga_source.dart';

/// Loads page bytes from local images, SAF content URIs or archive entries
/// with a bounded LRU cache. Failed loads are evicted so the reader's Retry
/// button can try again without rebuilding the whole chapter.
///
/// Each chapter starts a new generation: cached bytes and in-flight results
/// from the previous chapter are dropped and active SAF archive pins are
/// updated so disk cache eviction never removes files used for reading.
class MangaPageLoader {
  MangaPageLoader({
    MangaRarNative? native,
    this.maxBytes = 32 * 1024 * 1024,
    MangaDocuments? documents,
  }) : _native = native,
       _documents = documents ?? const MangaDocuments();

  final MangaRarNative? _native;
  final MangaDocuments _documents;
  final int maxBytes;

  final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List>> _inFlight = {};
  int _cachedBytes = 0;
  int _generation = 0;
  bool _disposed = false;
  List<String> _pinnedKeys = const [];

  int get cachedBytes => _cachedBytes;
  int get cachedEntries => _cache.length;
  int get generation => _generation;
  bool get isDisposed => _disposed;

  String _cacheKey(MangaPage page) =>
      page.isArchiveEntry ? '${page.source}#${page.archiveEntry}' : page.source;

  Future<Uint8List> load(MangaPage page) {
    if (_disposed) {
      return Future<Uint8List>.error(
        const MangaSourceException('Reader was closed'),
      );
    }
    final key = _cacheKey(page);
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return Future.value(cached);
    }
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final generation = _generation;
    final future = _load(page);
    _inFlight[key] = future;
    future.then<void>(
      (bytes) {
        if (identical(_inFlight[key], future)) _inFlight.remove(key);
        if (_disposed || generation != _generation) return;
        _store(key, bytes);
      },
      onError: (Object _, StackTrace _) {
        if (identical(_inFlight[key], future)) _inFlight.remove(key);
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

  void _store(String key, Uint8List bytes) {
    if (bytes.length > maxBytes) return;
    final old = _cache.remove(key);
    if (old != null) _cachedBytes -= old.length;
    _cache[key] = bytes;
    _cachedBytes += bytes.length;
    while (_cachedBytes > maxBytes && _cache.isNotEmpty) {
      final oldest = _cache.keys.first;
      final removed = _cache.remove(oldest);
      if (removed != null) _cachedBytes -= removed.length;
    }
  }

  /// Drops bytes and stale in-flight results for the previous chapter.
  void clear() {
    _generation++;
    _cache.clear();
    _cachedBytes = 0;
    _inFlight.clear();
  }

  /// Starts reading [pages]: old chapter bytes are discarded, SAF archive pins
  /// are switched to the new chapter and the disk cache is trimmed.
  Future<void> beginChapter(List<MangaPage> pages) async {
    clear();
    final keys = <String>{};
    for (final page in pages) {
      if (page.isArchiveEntry && MangaDocuments.isDocumentUri(page.source)) {
        keys.add(mangaStableHash('archive:${page.source}'));
      }
    }
    await _setPins(keys.toList(growable: false));
    await _trimCache();
  }

  /// Validates the next chapter by loading its first page before switching.
  Future<Uint8List> prepareChapter(
    List<MangaPage> pages,
    MangaPage firstPage,
  ) async {
    await beginChapter(pages);
    return load(firstPage);
  }

  Future<void> _setPins(List<String> keys) async {
    if (_sameKeys(keys, _pinnedKeys)) return;
    try {
      await _documents.setCachePins(keys);
      _pinnedKeys = keys;
    } catch (_) {
      // Cache pinning is best effort in tests/desktop and must not break
      // reading if the platform channel is unavailable.
    }
  }

  static bool _sameKeys(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _trimCache() async {
    try {
      await _documents.trimCache();
    } catch (_) {
      // Best effort.
    }
  }

  /// Releases bytes and active cache pins. Safe to call more than once.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    clear();
    await _setPins(const []);
    await _trimCache();
  }
}
