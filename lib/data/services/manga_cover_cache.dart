import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/manga.dart';
import 'manga_archive_types.dart';
import 'manga_image_dimensions.dart';
import 'manga_image_limits.dart';

/// Lifecycle of a manga cover from the UI's point of view. Exactly one state
/// is active at a time; [error] is deliberately distinct from [missing].
enum MangaCoverStatus { missing, loading, error, ready }

/// Where the displayed cover came from.
enum MangaCoverOrigin { none, scanned, manual, metadata }

/// Why a cover could not be displayed.
enum MangaCoverFailure { fileMissing, unreadable, decodeFailed }

/// Horizontal focus used when cropping a landscape two-page spread into 2:3.
enum MangaCoverFocus { left, center, right }

/// Immutable cover state exposed to widgets and tests.
class MangaCoverState {
  const MangaCoverState._({
    required this.status,
    this.origin = MangaCoverOrigin.none,
    this.path,
    this.failure,
    this.focus = MangaCoverFocus.left,
    this.hasCachedFile = false,
    this.dimensions,
  });

  const MangaCoverState.missing() : this._(status: MangaCoverStatus.missing);

  const MangaCoverState.loading({
    required String path,
    required MangaCoverOrigin origin,
    MangaCoverFocus focus = MangaCoverFocus.left,
    bool hasCachedFile = true,
    MangaImageDimensions? dimensions,
  }) : this._(
         status: MangaCoverStatus.loading,
         path: path,
         origin: origin,
         focus: focus,
         hasCachedFile: hasCachedFile,
         dimensions: dimensions,
       );

  const MangaCoverState.ready({
    required String path,
    required MangaCoverOrigin origin,
    MangaCoverFocus focus = MangaCoverFocus.left,
    MangaImageDimensions? dimensions,
  }) : this._(
         status: MangaCoverStatus.ready,
         path: path,
         origin: origin,
         focus: focus,
         hasCachedFile: true,
         dimensions: dimensions,
       );

  const MangaCoverState.error({
    required MangaCoverFailure failure,
    String? path,
    MangaCoverOrigin origin = MangaCoverOrigin.none,
    MangaCoverFocus focus = MangaCoverFocus.left,
    bool hasCachedFile = false,
  }) : this._(
         status: MangaCoverStatus.error,
         path: path,
         origin: origin,
         failure: failure,
         focus: focus,
         hasCachedFile: hasCachedFile,
       );

  final MangaCoverStatus status;
  final MangaCoverOrigin origin;
  final String? path;
  final MangaCoverFailure? failure;
  final MangaCoverFocus focus;
  final bool hasCachedFile;
  final MangaImageDimensions? dimensions;

  bool get isMissing => status == MangaCoverStatus.missing;
  bool get isLoading => status == MangaCoverStatus.loading;
  bool get isError => status == MangaCoverStatus.error;
  bool get isReady => status == MangaCoverStatus.ready;

  MangaCoverState copyWith({
    MangaCoverStatus? status,
    MangaCoverOrigin? origin,
    String? path,
    MangaCoverFailure? failure,
    MangaCoverFocus? focus,
    bool? hasCachedFile,
    MangaImageDimensions? dimensions,
  }) => MangaCoverState._(
    status: status ?? this.status,
    origin: origin ?? this.origin,
    path: path ?? this.path,
    failure: failure ?? this.failure,
    focus: focus ?? this.focus,
    hasCachedFile: hasCachedFile ?? this.hasCachedFile,
    dimensions: dimensions ?? this.dimensions,
  );
}

/// Cache for generated manga covers. Files are keyed by a stable hash of the
/// cover source so unchanged libraries reuse covers on every rescan.
class MangaCoverCache {
  MangaCoverCache(this.directory);

  final Directory directory;

  static const int _probeBytes = 128 * 1024;
  static const int _probeCacheLimit = 256;
  static final LinkedHashMap<String, _CoverProbeCacheEntry> _probeCache =
      LinkedHashMap<String, _CoverProbeCacheEntry>();

  String pathFor(String key) =>
      '${directory.path}${Platform.pathSeparator}${mangaStableHash(key)}.cover';

  bool has(String key) => File(pathFor(key)).existsSync();

  Future<String?> store(String key, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxMangaImageBytes) return null;
    final dimensions = MangaImageDimensions.parse(bytes);
    if (dimensions != null && !safeMangaDimensions(dimensions)) return null;
    try {
      await directory.create(recursive: true);
      final target = File(pathFor(key));
      final temp = File(
        '${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      try {
        await temp.writeAsBytes(bytes, flush: true);
        await temp.rename(target.path);
      } catch (_) {
        if (await temp.exists()) await temp.delete();
        return null;
      }
      _probeCache.remove(target.path);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> clear({required Set<String> keepPaths}) async {
    if (!await directory.exists()) return;
    if (keepPaths.isEmpty) {
      await directory.delete(recursive: true);
      return;
    }
    // Manual selections share this flat directory with generated covers.
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is File && !keepPaths.contains(entry.path)) {
        await entry.delete();
      }
    }
  }

  /// Reads the image header synchronously and returns its intrinsic size.
  /// Throws [FileSystemException] when the cached file cannot be read; returns
  /// null when the header is unsupported or malformed.
  static MangaImageDimensions? probeDimensionsSync(String path) {
    final handle = File(path).openSync();
    try {
      final length = handle.lengthSync();
      if (length > maxMangaImageBytes) return null;
      final count = length < _probeBytes ? length : _probeBytes;
      final size = MangaImageDimensions.parse(handle.readSync(count));
      return size != null && safeMangaDimensions(size) ? size : null;
    } finally {
      handle.closeSync();
    }
  }

  /// Reads the image header without blocking the UI isolate and memoizes the
  /// result against the file's size/modified time in a bounded LRU cache.
  /// Throws [FileSystemException] when the file cannot be read; returns null
  /// when the header is unsupported or malformed.
  static Future<MangaImageDimensions?> probeDimensionsAsync(String path) async {
    final file = File(path);
    final stat = await file.stat();
    if (stat.size > maxMangaImageBytes) return null;
    if (stat.type == FileSystemEntityType.notFound) {
      throw FileSystemException('Cannot open file', path);
    }
    final cached = _probeCache[path];
    if (cached != null &&
        cached.length == stat.size &&
        cached.modifiedMicroseconds == stat.modified.microsecondsSinceEpoch) {
      _probeCache
        ..remove(path)
        ..[path] = cached;
      return cached.dimensions;
    }
    final handle = await file.open();
    final MangaImageDimensions? dimensions;
    try {
      final bytes = await handle.read(_probeBytes);
      final size = MangaImageDimensions.parse(bytes);
      dimensions = size != null && safeMangaDimensions(size) ? size : null;
    } finally {
      await handle.close();
    }
    _cacheProbe(path, stat, dimensions);
    return dimensions;
  }

  static void _cacheProbe(
    String path,
    FileStat stat,
    MangaImageDimensions? dimensions,
  ) {
    final entry = _CoverProbeCacheEntry(
      length: stat.size,
      modifiedMicroseconds: stat.modified.microsecondsSinceEpoch,
      dimensions: dimensions,
    );
    _probeCache
      ..remove(path)
      ..[path] = entry;
    while (_probeCache.length > _probeCacheLimit) {
      _probeCache.remove(_probeCache.keys.first);
    }
  }

  /// A valid header may still be followed by a truncated image. Keep the
  /// failed revision out of later palette, reader and action-sheet lookups.
  static void recordDecodeFailure(String path) {
    final cached = _probeCache[path];
    if (cached == null) return;
    _probeCache[path] = _CoverProbeCacheEntry(
      length: cached.length,
      modifiedMicroseconds: cached.modifiedMicroseconds,
      dimensions: null,
    );
  }

  static bool isManualCoverSourceKey(String? sourceKey) =>
      sourceKey == 'manual' ||
      (sourceKey != null && sourceKey.startsWith('manual:'));

  static MangaCoverFocus focusFromSourceKey(String? sourceKey) {
    if (sourceKey == 'manual:center') return MangaCoverFocus.center;
    if (sourceKey == 'manual:right') return MangaCoverFocus.right;
    return MangaCoverFocus.left;
  }

  static String manualSourceKeyFor(MangaCoverFocus focus) => switch (focus) {
    MangaCoverFocus.left => 'manual',
    MangaCoverFocus.center => 'manual:center',
    MangaCoverFocus.right => 'manual:right',
  };

  /// Resolves the explicit cover state from [manga] without decoding pixels.
  ///
  /// Precedence is: an explicit manual local page, then a valid cached
  /// metadata cover, then the scanned local cover. When several candidates
  /// exist, malformed cache headers are skipped so bad cached bytes never hide
  /// a valid local cover.
  ///
  /// Existing cached files resolve to [MangaCoverState.loading] with
  /// [MangaCoverState.hasCachedFile] set; missing files resolve to an error
  /// state (unless a usable fallback exists).
  static MangaCoverState resolveState(Manga manga, {bool probeHeaders = true}) {
    final candidates = _orderedCandidates(manga);
    if (candidates.isEmpty) return const MangaCoverState.missing();
    if (candidates.length == 1) {
      final only = candidates.single;
      if (_fileExists(only.path)) {
        return _loading(only);
      }
      return MangaCoverState.error(
        failure: MangaCoverFailure.fileMissing,
        path: only.path,
        origin: only.origin,
        focus: only.focus,
      );
    }
    if (probeHeaders) {
      for (final candidate in candidates) {
        if (_hasReadableImageHeader(candidate.path)) {
          return _loading(candidate);
        }
      }
    }
    // Keep the old loading -> decode-error path for a lone corrupt/occupied
    // file instead of reporting it as missing.
    for (final candidate in candidates) {
      if (_fileExists(candidate.path)) {
        return _loading(candidate);
      }
    }
    final first = candidates.first;
    return MangaCoverState.error(
      failure: MangaCoverFailure.fileMissing,
      path: first.path,
      origin: first.origin,
      focus: first.focus,
    );
  }

  /// Returns the next usable cover after [failedPaths] failed to probe or
  /// decode, or null when no other valid candidate remains.
  static MangaCoverState? resolveFallback(
    Manga manga, {
    required Set<String> failedPaths,
  }) {
    for (final candidate in _orderedCandidates(manga)) {
      if (failedPaths.contains(candidate.path)) continue;
      if (_fileExists(candidate.path)) {
        return _loading(candidate);
      }
    }
    return null;
  }

  static List<_MangaCoverCandidate> _orderedCandidates(Manga manga) {
    final focus = focusFromSourceKey(manga.coverSourceKey);
    final manual = isManualCoverSourceKey(manga.coverSourceKey);
    final primary = (manga.coverCachePath ?? '').trim();
    final metadata = (manga.metadataCoverCachePath ?? '').trim();
    final candidates = <_MangaCoverCandidate>[];
    void add(String path, MangaCoverOrigin origin, MangaCoverFocus cropFocus) {
      if (path.isEmpty) return;
      if (candidates.any((candidate) => candidate.path == path)) return;
      candidates.add(
        _MangaCoverCandidate(path: path, origin: origin, focus: cropFocus),
      );
    }

    if (manual) add(primary, MangaCoverOrigin.manual, focus);
    add(metadata, MangaCoverOrigin.metadata, MangaCoverFocus.left);
    if (!manual) add(primary, MangaCoverOrigin.scanned, focus);
    return candidates;
  }

  static MangaCoverState _loading(_MangaCoverCandidate candidate) =>
      MangaCoverState.loading(
        path: candidate.path,
        origin: candidate.origin,
        focus: candidate.focus,
        hasCachedFile: true,
      );

  static bool _fileExists(String path) {
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  static bool _hasReadableImageHeader(String path) {
    try {
      final stat = File(path).statSync();
      if (stat.type != FileSystemEntityType.file) return false;
      final cached = _probeCache[path];
      if (cached != null &&
          cached.length == stat.size &&
          cached.modifiedMicroseconds == stat.modified.microsecondsSinceEpoch) {
        return cached.dimensions != null;
      }
      final dimensions = probeDimensionsSync(path);
      _cacheProbe(path, stat, dimensions);
      return dimensions != null;
    } catch (_) {
      return false;
    }
  }
}

class _MangaCoverCandidate {
  const _MangaCoverCandidate({
    required this.path,
    required this.origin,
    required this.focus,
  });

  final String path;
  final MangaCoverOrigin origin;
  final MangaCoverFocus focus;
}

class _CoverProbeCacheEntry {
  const _CoverProbeCacheEntry({
    required this.length,
    required this.modifiedMicroseconds,
    required this.dimensions,
  });

  final int length;
  final int modifiedMicroseconds;
  final MangaImageDimensions? dimensions;
}
