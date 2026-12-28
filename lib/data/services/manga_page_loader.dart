import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../domain/manga.dart';
import 'manga_archive_reader.dart';
import 'manga_documents.dart';
import 'manga_image_limits.dart';
import 'manga_libarchive.dart';
import 'manga_source.dart';

String mangaPageFailureReason(Object error) => switch (error) {
  CorruptMangaEntry() => 'corruptEntry',
  MangaEntryTooLarge() => 'tooLarge',
  MangaImageException(:final reason) => reason.name,
  MangaArchiveException(:final cause) ||
  MangaSourceException(:final cause) => failureReason(cause ?? error).name,
  _ => failureReason(error).name,
};

/// Loads page bytes from local images, SAF content URIs or archive entries
/// with a bounded LRU cache. Failed loads are evicted so the reader's Retry
/// button can try again without rebuilding the whole chapter.
///
/// Each chapter starts a new generation: cached bytes and in-flight results
/// from the previous chapter are dropped and active SAF archive pins are
/// updated so disk cache eviction never removes files used for reading.
class MangaPageLoader {
  MangaPageLoader({
    this._native,
    this.maxBytes = 32 * 1024 * 1024,
    MangaDocuments? documents,
  }) : _documents = documents ?? const MangaDocuments();

  final MangaRarNative? _native;
  final MangaDocuments _documents;
  final int maxBytes;

  final LinkedHashMap<String, Uint8List> _cache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List>> _inFlight = {};
  final _failures = <String, OperationAttempt>{};
  final _decodeRejected = <String>{};
  final _servedVariants = <String, String>{};
  final _rejectedVariants = <String, Set<String>>{};
  final _rejectedContent = <String, Set<String>>{};
  final _lastServedContent = <String, String>{};
  int _cachedBytes = 0;
  int _generation = 0;
  bool _disposed = false;
  // Android exposes one pin set for the whole process. Order replacements
  // across readers so a late dispose cannot unpin a newly opened chapter.
  static Future<void> _pinQueue = Future.value();
  static Object? _pinOwner;
  static List<String> _currentPins = const [];
  final Object _owner = Object();
  Future<void>? _closing;
  int _reading = 0;
  final _waiting = Queue<Completer<void>>();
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

  Future<Uint8List> load(MangaPage page) => _read(page, refresh: false);

  Future<Uint8List> retry(MangaPage page) => _read(page, refresh: true);

  void reject(MangaPage page, Uint8List bytes) {
    if (_disposed) return;
    final key = _cacheKey(page);
    if (_decodeRejected.contains(key)) return;
    final content = _contentKey(bytes);
    final cached = _cache[key];
    if (cached == null) {
      if (_lastServedContent[key] != content) return;
    } else {
      if (!identical(cached, bytes) && _contentKey(cached) != content) return;
      _cachedBytes -= _cache.remove(key)!.length;
    }
    _decodeRejected.add(key);
    _lastServedContent[key] = content;
    (_rejectedContent[key] ??= <String>{}).add(content);
    final variant = _servedVariants[key];
    if (variant != null) {
      (_rejectedVariants[key] ??= <String>{}).add(variant);
    }
    _report(key, 'decode', 'malformed', retry: true);
  }

  static String _contentKey(Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (var i = 0; i < bytes.length; i++) {
      hash = ((hash ^ bytes[i]) * 0x01000193) & 0xffffffff;
    }
    return '${bytes.length}:$hash';
  }

  static String _variantKey(MangaPageSource variant) =>
      '${variant.source}#${variant.archiveEntry ?? ''}';

  void _forget(String key) {
    _decodeRejected.remove(key);
    _failures.remove(key);
    _servedVariants.remove(key);
    _rejectedVariants.remove(key);
    _rejectedContent.remove(key);
    _lastServedContent.remove(key);
  }

  void _report(String key, String stage, String reason, {required bool retry}) {
    final previous = _failures[key];
    if (!retry && previous != null) return;
    final attempt = OperationAttempt('readPage', retryOf: previous);
    _failures[key] = attempt;
    if (_failures.length > 64) {
      _forget(_failures.keys.first);
    }
    AppLog.warning(
      'Reader page unavailable.',
      event: 'manga.page.failed',
      source: 'reader',
      data: {...attempt.fields, 'stage': stage, 'reason': reason},
    );
  }

  Future<Uint8List> _read(MangaPage page, {required bool refresh}) {
    if (_disposed) {
      return Future<Uint8List>.error(
        const MangaSourceException('Reader was closed'),
      );
    }
    final key = _cacheKey(page);
    final effectiveRefresh = refresh || _decodeRejected.contains(key);
    final cached = _cache.remove(key);
    if (cached != null && !effectiveRefresh) {
      _cache[key] = cached;
      return Future.value(cached);
    }
    if (cached != null) _cachedBytes -= cached.length;
    if (effectiveRefresh) {
      _inFlight.remove(key);
      if (_nextChapterKey == key || _nextChapterLoadingKey == key) {
        _nextChapterToken++;
        _nextChapterLoadingKey = null;
        _nextChapterKey = null;
        _nextChapterBytes = null;
      }
    }
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final generation = _generation;
    final future = _load(page, refresh: effectiveRefresh);
    _inFlight[key] = future;
    future.then<void>(
      (bytes) {
        if (!identical(_inFlight[key], future)) return;
        _inFlight.remove(key);
        if (_disposed || generation != _generation) return;
        final rejectedContent = _rejectedContent[key];
        final content = rejectedContent == null || rejectedContent.isEmpty
            ? null
            : _contentKey(bytes);
        final knownBad =
            content != null &&
            rejectedContent != null &&
            rejectedContent.contains(content);
        _decodeRejected.remove(key);
        if (knownBad) {
          _lastServedContent[key] = content;
        } else {
          _lastServedContent.remove(key);
          _failures.remove(key);
          _store(key, bytes);
        }
      },
      onError: (Object error, StackTrace _) {
        if (!identical(_inFlight[key], future)) return;
        _inFlight.remove(key);
        _report(
          key,
          'read',
          mangaPageFailureReason(error),
          retry: effectiveRefresh,
        );
      },
    );
    return future;
  }

  Future<Uint8List> _loadVariant(MangaPageSource variant, bool refresh) {
    final source = refresh
        ? AndroidMangaSourceAccess.refresh(_documents)
        : AndroidMangaSourceAccess(_documents);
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

  Future<Uint8List> _load(MangaPage page, {bool refresh = false}) async {
    // Visible pages, neighbors and next-chapter prefetch share two slots.
    final generation = _generation;
    if (_reading >= 2) {
      final waiter = Completer<void>();
      _waiting.add(waiter);
      await waiter.future;
    } else {
      _reading++;
    }
    try {
      if (_disposed || generation != _generation) {
        throw const MangaSourceException('Reader chapter changed');
      }
      return await _loadVariants(page, refresh, generation);
    } finally {
      if (_waiting.isEmpty) {
        _reading--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  Future<Uint8List> _loadVariants(
    MangaPage page,
    bool refresh,
    int generation,
  ) async {
    final pageKey = _cacheKey(page);
    final variants = <MangaPageSource>[
      MangaPageSource.from(
        source: page.source,
        archiveEntry: page.archiveEntry,
      ),
      ...page.alternatives,
    ];
    // A plausible header can still fail at the platform decoder. Try copies
    // that have not failed decoding before retrying rejected variants.
    final rejected = _rejectedVariants[pageKey];
    if (refresh && rejected != null && rejected.isNotEmpty) {
      final fresh = <MangaPageSource>[];
      final retried = <MangaPageSource>[];
      for (final variant in variants) {
        (rejected.contains(_variantKey(variant)) ? retried : fresh).add(
          variant,
        );
      }
      variants
        ..clear()
        ..addAll(fresh)
        ..addAll(retried);
    }
    Object? lastError;
    StackTrace? lastStack;
    final seen = <String>{};
    for (final variant in variants) {
      final key = _variantKey(variant);
      if (!seen.add(key)) continue;
      try {
        final bytes = await _loadVariant(variant, refresh);
        checkMangaImage(bytes);
        _servedVariants[pageKey] = key;
        return bytes;
      } catch (error, stack) {
        if (_disposed || _generation != generation) rethrow;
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
    _failures.clear();
    _decodeRejected.clear();
    _servedVariants.clear();
    _rejectedVariants.clear();
    _rejectedContent.clear();
    _lastServedContent.clear();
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
    if (_disposed) return;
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
    _failures.clear();
    _decodeRejected.clear();
    _servedVariants.clear();
    _rejectedVariants.clear();
    _rejectedContent.clear();
    _lastServedContent.clear();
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
    final keyList = keys.toList(growable: false);
    if (keyList.isEmpty && _pinOwner == null && _currentPins.isEmpty) {
      return;
    }
    final generation = _generation;
    _pinOwner = _owner;
    await (_pinQueue = _pinQueue.then((_) async {
      if (_disposed || _generation != generation || _pinOwner != _owner) return;
      if (await _setPins(keyList)) _currentPins = keyList;
      if (!_disposed && _generation == generation && _pinOwner == _owner) {
        await _trimCache();
      }
    }));
  }

  /// Validates the next chapter by loading its first page before switching.
  Future<Uint8List> prepareChapter(
    List<MangaPage> pages,
    MangaPage firstPage,
  ) async {
    final preparation = beginChapter(pages);
    final generation = _generation;
    await preparation;
    if (_disposed ||
        generation != _generation ||
        (_pinOwner != null && _pinOwner != _owner)) {
      throw const MangaSourceException('Reader chapter changed');
    }
    final bytes = await load(firstPage);
    if (_disposed ||
        generation != _generation ||
        (_pinOwner != null && _pinOwner != _owner)) {
      throw const MangaSourceException('Reader chapter changed');
    }
    return bytes;
  }

  Future<bool> _setPins(List<String> keys) async {
    try {
      await _documents.setCachePins(keys);
      return true;
    } catch (_) {
      // Cache pinning is best effort in tests/desktop and must not break
      // reading if the platform channel is unavailable.
      return false;
    }
  }

  Future<void> _trimCache() async {
    try {
      await _documents.trimCache();
    } catch (_) {
      // Best effort.
    }
  }

  /// Releases bytes and active cache pins. Safe to call more than once.
  Future<void> dispose() => _closing ??= _close();

  Future<void> _close() async {
    _disposed = true;
    clear();
    if (_pinOwner != _owner) {
      await _trimCache();
      return;
    }
    await (_pinQueue = _pinQueue.then((_) async {
      if (_pinOwner == _owner) {
        _pinOwner = null;
        if (await _setPins(const [])) _currentPins = const [];
      }
      await _trimCache();
    }));
  }
}
