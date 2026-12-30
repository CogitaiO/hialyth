import 'dart:io';

const releaseVideoExtensions = <String>{'mkv', 'mp4', 'avi'};
const releaseAudioExtensions = <String>{'mka', 'm4a', 'ac3', 'flac'};
const releaseSubtitleExtensions = <String>{'ass', 'srt'};
const releaseFontExtensions = <String>{'ttf', 'otf', 'ttc'};

enum ReleaseMediaKind { video, audio, subtitle, font }

/// One known file in a release directory. [location] identifies the actual
/// file; the relative path is used to retain folder hints for equal basenames.
class ReleaseMediaFile {
  const ReleaseMediaFile({
    required this.location,
    required this.relativePath,
    required this.kind,
    this.size,
    this.lastModified,
  });

  final String location;
  final String relativePath;
  final ReleaseMediaKind kind;
  final int? size;
  final DateTime? lastModified;

  String get name {
    final slash = relativePath.lastIndexOf('/');
    return slash < 0 ? relativePath : relativePath.substring(slash + 1);
  }

  String get stem {
    final name = this.name;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  String get extension {
    final name = this.name;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  String get relativeDirectory {
    final slash = relativePath.lastIndexOf('/');
    return slash < 0 ? '' : relativePath.substring(0, slash);
  }

  List<String> get folderSegments {
    final directory = relativeDirectory;
    return directory.isEmpty ? const <String>[] : directory.split('/');
  }

  @override
  bool operator ==(Object other) =>
      other is ReleaseMediaFile &&
      other.location == location &&
      other.relativePath == relativePath &&
      other.kind == kind &&
      other.size == size &&
      other.lastModified == lastModified;

  @override
  int get hashCode =>
      Object.hash(location, relativePath, kind, size, lastModified);
}

/// Bounded in-memory view of one release directory. Its records are
/// candidates for later track matching; no language or role parsing happens here.
class ReleaseMediaIndex {
  ReleaseMediaIndex({
    required this.rootPath,
    required Iterable<ReleaseMediaFile> files,
    Iterable<String> directories = const [],
  }) : files = List.unmodifiable(
         [...files]..sort((a, b) => a.relativePath.compareTo(b.relativePath)),
       ),
       directories = List.unmodifiable({...directories}.toList()..sort());

  final String rootPath;
  final List<ReleaseMediaFile> files;

  /// Relative directory paths using `/` separators, excluding the root itself.
  final List<String> directories;

  Iterable<ReleaseMediaFile> ofKind(ReleaseMediaKind kind) =>
      files.where((file) => file.kind == kind);

  List<ReleaseMediaFile> get videos =>
      List.unmodifiable(ofKind(ReleaseMediaKind.video));
  List<ReleaseMediaFile> get audioTracks =>
      List.unmodifiable(ofKind(ReleaseMediaKind.audio));
  List<ReleaseMediaFile> get subtitles =>
      List.unmodifiable(ofKind(ReleaseMediaKind.subtitle));
  List<ReleaseMediaFile> get fonts =>
      List.unmodifiable(ofKind(ReleaseMediaKind.font));

  /// Relative paths of directories directly named like a subtitle font folder.
  List<String> get fontDirectories => List.unmodifiable(
    directories.where((directory) {
      final name = directory.split('/').last.toLowerCase();
      return name == 'fonts' || name == 'шрифты';
    }),
  );

  List<ReleaseMediaFile> filesNamed(String name) =>
      files.where((file) => file.name == name).toList(growable: false);

  /// Resolves a relative index path using the root's path separator style.
  String resolve(String relativePath) {
    if (relativePath.isEmpty) return rootPath;
    final separator = rootPath.contains('\\') && !rootPath.contains('/')
        ? '\\'
        : '/';
    final clean = relativePath.replaceAll('/', separator);
    if (rootPath.endsWith('/') || rootPath.endsWith('\\')) {
      return '$rootPath$clean';
    }
    return '$rootPath$separator$clean';
  }
}

/// Builds an index from the complete listing of a release directory.
/// Incomplete streams are rejected by [ExternalMediaDiscovery] before build.
class ReleaseMediaIndexBuilder {
  ReleaseMediaIndexBuilder({required this.rootPath});

  final String rootPath;
  final Map<String, ReleaseMediaFile> _files = {};
  final Set<String> _directories = {};

  /// A provider entry already has a relative display path. The URI is only
  /// an opaque reference and must never be treated as a filesystem path.
  void addDocument(String location, String relativePath) {
    final kind = _kindForName(_baseName(relativePath));
    if (kind == null) return;
    _files[location] = ReleaseMediaFile(
      location: location,
      relativePath: relativePath,
      kind: kind,
    );
    _addAncestors(relativePath);
  }

  void add(FileSystemEntity entity) {
    final relative = _relativePath(rootPath, entity.path);
    if (relative.isEmpty) return;
    if (entity is Directory) {
      _addDirectory(relative);
    } else if (entity is File) {
      final kind = _kindForName(_baseName(relative));
      if (kind == null) return;
      int? size;
      DateTime? modified;
      try {
        final stat = entity.statSync();
        size = stat.size;
        modified = stat.modified;
      } on FileSystemException {
        // Metadata is optional; a virtual or concurrently removed entry still
        // remains useful as a filename candidate.
      }
      _files.putIfAbsent(
        entity.path,
        () => ReleaseMediaFile(
          location: entity.path,
          relativePath: relative,
          kind: kind,
          size: size,
          lastModified: modified,
        ),
      );
      _addAncestors(relative);
    }
  }

  ReleaseMediaIndex build() => ReleaseMediaIndex(
    rootPath: rootPath,
    files: _files.values,
    directories: _directories,
  );

  void _addDirectory(String relative) {
    var clean = relative.replaceAll('\\', '/');
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.isEmpty) return;
    _directories.add(clean);
    var slash = clean.lastIndexOf('/');
    while (slash > 0) {
      clean = clean.substring(0, slash);
      _directories.add(clean);
      slash = clean.lastIndexOf('/');
    }
  }

  void _addAncestors(String relative) {
    var slash = relative.lastIndexOf('/');
    while (slash > 0) {
      final directory = relative.substring(0, slash);
      _directories.add(directory);
      slash = directory.lastIndexOf('/');
    }
  }
}

ReleaseMediaKind? _kindForName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return null;
  final extension = name.substring(dot + 1).toLowerCase();
  if (releaseVideoExtensions.contains(extension)) return ReleaseMediaKind.video;
  if (releaseAudioExtensions.contains(extension)) return ReleaseMediaKind.audio;
  if (releaseSubtitleExtensions.contains(extension)) {
    return ReleaseMediaKind.subtitle;
  }
  if (releaseFontExtensions.contains(extension)) return ReleaseMediaKind.font;
  return null;
}

String _baseName(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(slash + 1);
}

String _relativePath(String root, String location) {
  var r = root.replaceAll('\\', '/');
  var p = location.replaceAll('\\', '/');
  while (r.length > 1 && r.endsWith('/')) {
    r = r.substring(0, r.length - 1);
  }
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  if (p == r) return '';
  final prefix = r.endsWith('/') ? r : '$r/';
  if (p.startsWith(prefix)) return p.substring(prefix.length);
  if (Platform.isWindows) {
    final lowerPrefix = prefix.toLowerCase();
    if (p.toLowerCase().startsWith(lowerPrefix)) {
      return p.substring(prefix.length);
    }
  }
  // A stream may be supplied by a platform adapter that only retained the
  // display name; keep the file under its basename rather than dropping it.
  return _baseName(p);
}
