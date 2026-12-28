import 'dart:async';
import 'dart:collection';
import 'dart:io';

import '../../data/services/release_media_index.dart';

class ExternalMedia {
  const ExternalMedia(
    this.audioDirs,
    this.subDirs,
    this.fontsDir,
    this.subs, {
    this.index,
  });

  final List<String> audioDirs;
  final List<String> subDirs;
  final String? fontsDir;
  final Map<String, List<String>> subs;

  /// Complete release index when discovered through [ExternalMediaDiscovery].
  final ReleaseMediaIndex? index;

  factory ExternalMedia.fromIndex(ReleaseMediaIndex index) {
    final audioDirs = <String>{};
    final subDirs = <String>{};
    final subs = <String, List<String>>{};
    for (final file in index.audioTracks) {
      audioDirs.add(_parentPath(file.location));
    }
    for (final file in index.subtitles) {
      subDirs.add(_parentPath(file.location));
      subs
          .putIfAbsent(file.name, () => <String>[])
          .add(_legacySubtitleFolder(file.location));
    }
    final fontDirectories = index.fontDirectories;
    final fontsDir = fontDirectories.isEmpty
        ? null
        : index.resolve(fontDirectories.first);
    return ExternalMedia(
      audioDirs.toList()..sort(),
      subDirs.toList()..sort(),
      fontsDir,
      subs,
      index: index,
    );
  }
}

typedef DirectoryModifiedReader = DateTime? Function(String directory);

/// The active playback request was superseded; no partial listing is cached.
class ReleaseMediaDiscoveryCancelled implements Exception {
  const ReleaseMediaDiscoveryCancelled();

  @override
  String toString() => 'Release media discovery cancelled';
}

class _CachedExternalMedia {
  const _CachedExternalMedia(this.media, this.cachedAt, this.directoryStamps);

  final ExternalMedia media;
  final DateTime cachedAt;
  final Map<String, DateTime> directoryStamps;
}

/// Reuses recent complete release indexes for nearby episodes. The cache is a
/// small in-memory LRU; directory changes or explicit invalidation force a scan.
class ExternalMediaDiscovery {
  ExternalMediaDiscovery({
    this.cacheDuration = const Duration(seconds: 30),
    this.timeout = const Duration(seconds: 5),
    this.maxCachedDirectories = 4,
    Stream<FileSystemEntity> Function(Directory)? listDirectory,
    DirectoryModifiedReader? readDirectoryModified,
  }) : assert(maxCachedDirectories > 0),
       _listDirectory =
           listDirectory ??
           ((directory) => directory.list(recursive: true, followLinks: false)),
       _readDirectoryModified =
           readDirectoryModified ?? _defaultDirectoryModified;

  final Duration cacheDuration;
  final Duration timeout;
  final int maxCachedDirectories;
  final Stream<FileSystemEntity> Function(Directory) _listDirectory;
  final DirectoryModifiedReader _readDirectoryModified;
  final LinkedHashMap<String, _CachedExternalMedia> _cache = LinkedHashMap();

  static DateTime? _defaultDirectoryModified(String directory) {
    try {
      return Directory(directory).statSync().modified;
    } on FileSystemException {
      return null;
    } on UnsupportedError {
      return null;
    }
  }

  /// Scans at most the parent directory of [videoPath]. Set [refresh] to bypass
  /// a warm index. [cancellation] cancels an in-flight listing without caching.
  Future<ExternalMedia> discover(
    String videoPath, {
    bool refresh = false,
    Future<void>? cancellation,
  }) async {
    final directory = File(videoPath).parent;
    final key = _cacheKey(directory.path);
    final now = DateTime.now();
    final cached = _cache.remove(key);
    if (cached != null) {
      final fresh =
          !refresh &&
          now.difference(cached.cachedAt) < cacheDuration &&
          _stampsUnchanged(cached.directoryStamps);
      if (fresh) {
        _cache[key] = cached;
        return cached.media;
      }
    }

    final index = await _indexDirectory(directory, cancellation);
    final result = ExternalMedia.fromIndex(index);
    _cache[key] = _CachedExternalMedia(
      result,
      DateTime.now(),
      _captureStamps(index),
    );
    while (_cache.length > maxCachedDirectories) {
      _cache.remove(_cache.keys.first);
    }
    return result;
  }

  /// Drops one cached directory, or all cached indexes when omitted.
  void invalidate([String? directoryPath]) {
    if (directoryPath == null) {
      _cache.clear();
      return;
    }
    _cache.remove(_cacheKey(directoryPath));
  }

  Future<ReleaseMediaIndex> _indexDirectory(
    Directory directory,
    Future<void>? cancellation,
  ) async {
    final iterator = StreamIterator<FileSystemEntity>(
      _listDirectory(directory),
    );
    final builder = ReleaseMediaIndexBuilder(rootPath: directory.path);
    final cancelSignal = Completer<void>();
    if (cancellation != null) {
      cancellation.then(
        (_) {
          if (!cancelSignal.isCompleted) cancelSignal.complete();
        },
        onError: (Object _) {
          if (!cancelSignal.isCompleted) cancelSignal.complete();
        },
      );
    }

    Future<void> scan() async {
      const cancelled = Object();
      while (true) {
        var hasNext = false;
        if (cancellation == null) {
          hasNext = await iterator.moveNext();
        } else {
          final value = await Future.any<Object?>([
            iterator.moveNext(),
            cancelSignal.future.then<Object?>((_) => cancelled),
          ]);
          if (identical(value, cancelled)) {
            throw const ReleaseMediaDiscoveryCancelled();
          }
          hasNext = value as bool;
        }
        if (!hasNext) break;
        if (cancelSignal.isCompleted) {
          throw const ReleaseMediaDiscoveryCancelled();
        }
        builder.add(iterator.current);
      }
    }

    try {
      await scan().timeout(timeout);
    } finally {
      await iterator.cancel();
    }
    return builder.build();
  }

  Map<String, DateTime> _captureStamps(ReleaseMediaIndex index) {
    final stamps = <String, DateTime>{};
    final paths = <String>{
      index.rootPath,
      for (final directory in index.directories) index.resolve(directory),
    };
    for (final path in paths) {
      final modified = _readDirectoryModified(path);
      if (modified != null) stamps[path] = modified;
    }
    return stamps;
  }

  bool _stampsUnchanged(Map<String, DateTime> stamps) {
    if (stamps.isEmpty) return true;
    for (final entry in stamps.entries) {
      if (_readDirectoryModified(entry.key) != entry.value) return false;
    }
    return true;
  }
}

String _cacheKey(String directory) {
  final normalized = Directory(directory).absolute.path.replaceAll('\\', '/');
  final trimmed = normalized.length > 1 && normalized.endsWith('/')
      ? normalized.substring(0, normalized.length - 1)
      : normalized;
  return Platform.isWindows ? trimmed.toLowerCase() : trimmed;
}

String _parentPath(String location) => File(location).parent.path;

String _legacySubtitleFolder(String location) {
  final parts = File(location).parent.path.replaceAll('\\', '/').split('/');
  var folderName = parts.last;
  if (parts.length > 1 &&
      (folderName.toLowerCase() == 'надписи' ||
          folderName.toLowerCase() == 'signs')) {
    folderName = '${parts[parts.length - 2]} $folderName';
  }
  return folderName;
}
