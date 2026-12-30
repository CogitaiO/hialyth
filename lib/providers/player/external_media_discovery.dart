import 'dart:async';
import 'dart:collection';
import 'dart:io';

import '../../data/services/document_access.dart';
import '../../data/services/external_track_matcher.dart';
import '../../data/services/release_media_index.dart';
import '../../data/services/track_label_parser.dart';
import 'playback_types.dart';

class ExternalMedia {
  ExternalMedia(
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
  late final _matcher = ExternalTrackMatcher(index!);

  ExternalTrackMatches? matchesFor(String videoPath) {
    final video = index
        ?.ofKind(ReleaseMediaKind.video)
        .where((file) => file.location == videoPath)
        .firstOrNull;
    return video == null ? null : _matcher.match(video);
  }

  List<PlaybackExternalTrack> tracksFor(String videoPath) {
    final matches = matchesFor(videoPath);
    if (matches == null) return const [];
    final seen = <String>{};
    return [
      for (final match in matches.matched)
        if (seen.add(match.file.location)) _candidate(match),
    ];
  }

  PlaybackExternalTrack _candidate(ExternalTrackMatch match) {
    final label = match.label;
    final studio = label.studio.value;
    final title = studio == null
        ? match.file.name
        : [
            studio,
            if (label.role.value == TrackRole.signsSongs) 'Signs & Songs',
            if (label.flag(TrackFlag.forced).value == true) 'Forced',
            if (label.flag(TrackFlag.sdh).value == true) 'SDH',
          ].join(' · ');
    return PlaybackExternalTrack(
      location: match.file.location,
      audio: match.file.kind == ReleaseMediaKind.audio,
      title: title,
      language: label.language.value,
      label: label,
    );
  }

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
    final document = DocumentAccess.isDocumentUri(videoPath);
    final key = document
        ? _documentKey(videoPath)
        : _cacheKey(File(videoPath).parent.path);
    if (key == null) return ExternalMedia(const [], const [], null, const {});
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

    final index = document
        ? await _indexDocuments(videoPath, key, cancellation)
        : await _indexDirectory(File(videoPath).parent, cancellation);
    final result = document
        ? ExternalMedia(const [], const [], null, const {}, index: index)
        : ExternalMedia.fromIndex(index);
    _cache[key] = _CachedExternalMedia(
      result,
      DateTime.now(),
      document ? const {} : _captureStamps(index),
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
    if (DocumentAccess.isDocumentUri(directoryPath)) {
      _cache.removeWhere((key, _) => key.startsWith('content:'));
    } else {
      _cache.remove(_cacheKey(directoryPath));
    }
  }

  // Only Android's external storage provider exposes a hierarchical document
  // ID. This is a cache key; the provider validates and lists the parent.
  String? _documentKey(String videoPath) {
    final uri = Uri.parse(videoPath);
    final parts = uri.pathSegments;
    if (uri.authority != 'com.android.externalstorage.documents' ||
        parts.length != 4 ||
        parts.first != 'tree' ||
        parts[2] != 'document') {
      return null;
    }
    final root = parts[1];
    final doc = parts.last;
    final prefix = root.endsWith(':') ? root : '$root/';
    if (!doc.startsWith(prefix) || doc.length <= prefix.length) {
      return null;
    }
    final slash = doc.lastIndexOf('/');
    final parent = slash >= 0
        ? doc.substring(0, slash)
        : doc.substring(0, doc.indexOf(':') + 1);
    return uri.replace(pathSegments: [...parts.take(3), parent]).toString();
  }

  Future<ReleaseMediaIndex> _indexDocuments(
    String video,
    String key,
    Future<void>? cancellation,
  ) async {
    final entries = await DocumentAccess.scanRelease(
      video,
      timeout: timeout,
      cancellation: cancellation,
    );
    final builder = ReleaseMediaIndexBuilder(rootPath: key);
    for (final entry in entries) {
      if (entry case {'isDirectory': true}) continue;
      if (entry
          case {
            'isDirectory': false,
            'relativePath': final String path,
            'uri': final String uri,
          }
          when path.isNotEmpty && DocumentAccess.isDocumentUri(uri)) {
        builder.addDocument(uri, path);
      } else {
        throw const FormatException('Incomplete release listing');
      }
    }
    return builder.build();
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
