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
  int _prefetchToken = 0;
  int _nextChapterToken = 0;
  String? _nextChapterKey;
  Uint8List? _nextChapterBytes;
  String? _nextChapterLoadingKey;

  int get cachedBytes => _cachedBytes;
  int get cachedEntries => _cache.length;
  int get generation => _generation;
  bool get isDisposed => _disposed;
  int get nextChapterCachedBytes => _nextChapterBytes?.length ?? 0;

  /// Synchronously returns cached bytes for a page, used to avoid placeholder
  /// flicker on prefetched or prevalidated pages.
  Uint8List? peek(MangaPage page) => _cache[_cacheKey(page)];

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

  Future<Uint8List> _loadVariant(MangaPageSource variant) {
    final source = mangaSourceFor(variant.source);
    if (variant.isArchiveEntry) {
      final registry = MangaArchiveRegistry(source, native: _native);
      return registry.readEntry(
        variant.source,
        variant.archiveEntry!,
        cacheKey: mangaStableHash('archive:${variant.source}'),
      );
    }
    return source.readBytes(
      variant.source,
      cacheKey: mangaStableHash('image:${variant.source}'),
    );
  }

  Future<Uint8List> _load(MangaPage page) async {
    final variants = <MangaPageSource>[
      MangaPageSource.from(
        source: page.source,
        archiveEntry: page.archiveEntry,
      ),
      ...page.alternatives,
    ];
    Object? lastError;
    StackTrace? lastStack;
    final seen = <String>{};
    for (final variant in variants) {
      final key = '${variant.source}#${variant.archiveEntry ?? ''}';
      if (!seen.add(key)) continue;
      try {
        return await _loadVariant(variant);
      } catch (error, stack) {
        lastError = error;
        lastStack = stack;
      }
    }
    Error.throwWithStackTrace(
      lastError ?? const MangaSourceException('No page source available'),
      lastStack ?? StackTrace.current,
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
    final nextBytes = _nextChapterBytes;
    if (nextBytes != null && _cachedBytes + nextBytes.length > maxBytes) {
      _nextChapterBytes = null;
      _nextChapterKey = null;
      _nextChapterToken++;
    }
  }

  /// Drops bytes and stale in-flight results for the previous chapter.
  void clear() {
    _generation++;
    _prefetchToken++;
    _nextChapterToken++;
    _nextChapterKey = null;
    _nextChapterBytes = null;
    _nextChapterLoadingKey = null;
    _cache.clear();
    _cachedBytes = 0;
    _inFlight.clear();
  }

  /// Prefetches pages in the provided order (usually forward neighbors first)
  /// without surfacing errors. A newer call or chapter change cancels the
  /// remaining queue; the bounded LRU still enforces [maxBytes].
  Future<void> prefetchPages(Iterable<MangaPage> pages) async {
    if (_disposed) return;
    final generation = _generation;
    final token = ++_prefetchToken;
    for (final page in pages) {
      if (_disposed || generation != _generation || token != _prefetchToken) {
        return;
      }
      final key = _cacheKey(page);
      if (_cache.containsKey(key) || _inFlight.containsKey(key)) continue;
      if (_cachedBytes >= maxBytes) return;
      try {
        // Warm the cache; errors stay silent so the reader's Retry remains the
        // only error surface.
        await load(page);
      } catch (_) {
        // Ignore prefetch failures.
      }
    }
  }

  /// Prefetches the first page of the next chapter into a small one-page
  /// buffer that [beginChapter] promotes when that chapter is opened.
  Future<void> prefetchNextChapter(MangaPage page) async {
    if (_disposed) return;
    final key = _cacheKey(page);
    if (_cache.containsKey(key) ||
        _nextChapterKey == key ||
        _nextChapterLoadingKey == key) {
      return;
    }
    final generation = _generation;
    final token = ++_nextChapterToken;
    _nextChapterLoadingKey = key;
    try {
      final bytes = await _load(page);
      if (_disposed ||
          generation != _generation ||
          token != _nextChapterToken) {
        return;
      }
      if (bytes.length > maxBytes || _cachedBytes + bytes.length > maxBytes) {
        return;
      }
      _nextChapterKey = key;
      _nextChapterBytes = bytes;
    } catch (_) {
      // Best effort; opening the chapter will load it normally.
    } finally {
      if (_nextChapterLoadingKey == key && token == _nextChapterToken) {
        _nextChapterLoadingKey = null;
      }
    }
  }

  /// Starts reading [pages]: old chapter bytes are discarded, SAF archive pins
  /// are switched to the new chapter and the disk cache is trimmed. A
  /// prefetched first page for the new chapter is promoted into the cache.
  Future<void> beginChapter(List<MangaPage> pages) async {
    final preservedKey = _nextChapterKey;
    final preservedBytes = _nextChapterBytes;
    final pageKeys = {for (final page in pages) _cacheKey(page)};
    _generation++;
    _prefetchToken++;
    _nextChapterToken++;
    _nextChapterKey = null;
    _nextChapterBytes = null;
    _nextChapterLoadingKey = null;
    _cache.clear();
    _cachedBytes = 0;
    _inFlight.clear();
    if (preservedKey != null &&
        preservedBytes != null &&
        pageKeys.contains(preservedKey)) {
      _store(preservedKey, preservedBytes);
    }
    final keys = <String>{};
    for (final page in pages) {
      if (page.isArchiveEntry && MangaDocuments.isDocumentUri(page.source)) {
        keys.add(mangaStableHash('archive:${page.source}'));
      }
      for (final alternative in page.alternatives) {
        if (alternative.isArchiveEntry &&
            MangaDocuments.isDocumentUri(alternative.source)) {
          keys.add(mangaStableHash('archive:${alternative.source}'));
        }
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
