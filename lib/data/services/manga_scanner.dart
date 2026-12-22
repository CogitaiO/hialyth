import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../../domain/manga.dart';
import '../repositories/manga_repository.dart';
import 'manga_archive_reader.dart';
import 'manga_cover_cache.dart';
import 'manga_documents.dart';
import 'manga_source.dart';

class MangaScanException implements Exception {
  const MangaScanException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MangaScanFailure {
  const MangaScanFailure({
    required this.location,
    required this.relativePath,
    required this.message,
  });

  final String location;
  final String relativePath;
  final String message;

  @override
  String toString() => message;
}

class MangaScanResult {
  const MangaScanResult({
    required this.mangas,
    this.warnings = const [],
    this.failures = const [],
  });

  final List<Manga> mangas;
  final List<String> warnings;
  final List<MangaScanFailure> failures;

  Set<String> get failedLocations => {
    for (final failure in failures) failure.location,
  };
}

class MangaScanner {
  MangaScanner({
    required MangaCoverCache coverCache,
    MangaSourceAccess Function(String root)? sourceAccessFactory,
    bool background = true,
  }) : _coverCache = coverCache,
       _sourceAccessFactory = sourceAccessFactory,
       _background = background;

  final MangaCoverCache _coverCache;
  final MangaSourceAccess Function(String root)? _sourceAccessFactory;
  final bool _background;

  static String sourceKeyFor(String rootPath, String relativePath) =>
      '$rootPath::${relativePath.isEmpty ? '.' : relativePath}';

  Future<MangaScanResult> scan(String root) async {
    final normalizedRoot = MangaRepository.normalizeRoot(root);
    final source =
        _sourceAccessFactory?.call(normalizedRoot) ??
        (MangaDocuments.isDocumentUri(normalizedRoot)
            ? AndroidMangaSourceAccess()
            : const LocalMangaSourceAccess());
    if (_background &&
        _sourceAccessFactory == null &&
        source.isLocalLocation(normalizedRoot)) {
      final coverDirectory = _coverCache.directory.path;
      return Isolate.run(
        () => _scanLocalRootInIsolate((normalizedRoot, coverDirectory)),
      );
    }
    return _scanInternal(normalizedRoot, source);
  }

  Future<MangaScanResult> _scanInternal(
    String normalizedRoot,
    MangaSourceAccess source,
  ) async {
    final warnings = <String>[];
    final failures = <MangaScanFailure>[];
    try {
      final rootNode = await _loadTree(
        normalizedRoot,
        source,
        warnings,
        failures,
      );
      final archives = MangaArchiveRegistry(source);
      final mangas = <Manga>[];

      final subfolders = _sorted(
        rootNode.children
            .where((node) => node.isDirectory && !isIgnoredMangaPath(node.name))
            .toList(),
      );
      final volumeCollection =
          subfolders.isNotEmpty &&
          subfolders.every((folder) => _isVolumeName(folder.name));
      if (volumeCollection) {
        // A folder such as `Vagabond` mixing archive volumes and extracted
        // volume folders is one series; each volume contributes its chapters.
        final series = await _buildManga(
          node: rootNode,
          rootPath: normalizedRoot,
          relativePath: '',
          includeSubfolders: true,
          source: source,
          archives: archives,
          warnings: warnings,
          failures: failures,
        );
        if (series != null) mangas.add(series);
      } else {
        var hasSubfolderManga = false;
        for (final folder in subfolders) {
          final manga = await _buildManga(
            node: folder,
            rootPath: normalizedRoot,
            relativePath: folder.relativePath,
            includeSubfolders: true,
            source: source,
            archives: archives,
            warnings: warnings,
            failures: failures,
          );
          if (manga != null) {
            mangas.add(manga);
            hasSubfolderManga = true;
          }
        }

        final hasRootLooseContent = _hasLooseRootContent(rootNode);
        if (!hasSubfolderManga || hasRootLooseContent) {
          final rootManga = await _buildManga(
            node: rootNode,
            rootPath: normalizedRoot,
            relativePath: '',
            includeSubfolders: !hasSubfolderManga,
            source: source,
            archives: archives,
            warnings: warnings,
            failures: failures,
          );
          if (rootManga != null) mangas.add(rootManga);
        }
      }

      mangas.sort((a, b) {
        final byTitle = compareMangaNames(a.title, b.title);
        return byTitle != 0
            ? byTitle
            : compareMangaNames(a.sourceKey, b.sourceKey);
      });
      return MangaScanResult(
        mangas: mangas,
        warnings: warnings,
        failures: failures,
      );
    } on MangaScanException {
      rethrow;
    } on MangaSourceException catch (error) {
      throw MangaScanException(error.message);
    } catch (error) {
      throw MangaScanException(
        'Unable to scan manga folder "$normalizedRoot": $error',
      );
    }
  }

  Future<_Node> _loadTree(
    String root,
    MangaSourceAccess source,
    List<String> warnings,
    List<MangaScanFailure> failures,
  ) async {
    if (!source.isLocalLocation(root)) {
      final tree = await source.scanTree(root);
      if (tree == null) {
        throw MangaScanException('Manga folder is unavailable: $root');
      }
      return _treeFromDocuments(root, tree);
    }
    final directory = Directory(root);
    if (!await directory.exists()) {
      throw MangaScanException('Manga folder is unavailable: $root');
    }
    final rootNode = _Node(
      name: _rootName(root),
      relativePath: '',
      isDirectory: true,
      location: root,
    );
    try {
      directory.listSync(followLinks: false);
    } on FileSystemException catch (error) {
      throw MangaScanException(
        'Unable to read manga folder "$root": ${error.message}',
      );
    }
    _listLocal(directory, rootNode, warnings, failures);
    return rootNode;
  }

  void _listLocal(
    Directory directory,
    _Node parent,
    List<String> warnings,
    List<MangaScanFailure> failures,
  ) {
    List<FileSystemEntity> entities;
    try {
      entities = directory.listSync(followLinks: false);
    } on FileSystemException catch (error) {
      final message =
          'Skipped unreadable folder "${parent.relativePath.isEmpty ? parent.name : parent.relativePath}": '
          '${error.message}';
      warnings.add(message);
      failures.add(
        MangaScanFailure(
          location: directory.path,
          relativePath: parent.relativePath,
          message: message,
        ),
      );
      return;
    }
    for (final entity in entities) {
      final name = _leafName(entity.path);
      if (isIgnoredMangaPath(name)) continue;
      final relative = parent.relativePath.isEmpty
          ? name
          : '${parent.relativePath}/$name';
      if (entity is Directory) {
        final child = _Node(
          name: name,
          relativePath: relative,
          isDirectory: true,
          location: entity.path,
        );
        parent.children.add(child);
        _listLocal(entity, child, warnings, failures);
      } else if (entity is File) {
        if (!isMangaImageName(name) && !isMangaArchiveName(name)) continue;
        int? size;
        try {
          size = entity.statSync().size;
        } catch (_) {
          size = null;
        }
        parent.children.add(
          _Node(
            name: name,
            relativePath: relative,
            isDirectory: false,
            location: entity.path,
            size: size,
          ),
        );
      }
    }
  }

  _Node _treeFromDocuments(String root, MangaDocumentTree tree) {
    final rootName = tree.name.trim().isEmpty
        ? _rootName(root)
        : tree.name.trim();
    final rootNode = _Node(
      name: rootName,
      relativePath: '',
      isDirectory: true,
      location: root,
    );
    final nodes = <String, _Node>{'': rootNode};

    _Node ensureDirectory(String relativePath) {
      if (relativePath.isEmpty) return rootNode;
      final existing = nodes[relativePath];
      if (existing != null) return existing;
      final slash = relativePath.lastIndexOf('/');
      final parentPath = slash < 0 ? '' : relativePath.substring(0, slash);
      final leaf = slash < 0 ? relativePath : relativePath.substring(slash + 1);
      final parent = ensureDirectory(parentPath);
      final node = _Node(
        name: leaf,
        relativePath: relativePath,
        isDirectory: true,
      );
      parent.children.add(node);
      nodes[relativePath] = node;
      return node;
    }

    for (final entry in tree.entries) {
      final relative = normalizeArchivePath(entry.relativePath);
      if (relative.isEmpty || isIgnoredMangaPath(relative)) continue;
      final leaf = entry.name.trim().isEmpty
          ? relative.split('/').last
          : entry.name.trim();
      if (entry.isDirectory) {
        final existing = nodes[relative];
        if (existing != null) {
          existing
            ..name = leaf
            ..location = entry.uri;
          continue;
        }
        final slash = relative.lastIndexOf('/');
        final parent = ensureDirectory(
          slash < 0 ? '' : relative.substring(0, slash),
        );
        final node = _Node(
          name: leaf,
          relativePath: relative,
          isDirectory: true,
          location: entry.uri,
        );
        parent.children.add(node);
        nodes[relative] = node;
      } else {
        if (!isMangaImageName(leaf) && !isMangaArchiveName(leaf)) continue;
        final slash = relative.lastIndexOf('/');
        final parent = ensureDirectory(
          slash < 0 ? '' : relative.substring(0, slash),
        );
        final node = _Node(
          name: leaf,
          relativePath: relative,
          isDirectory: false,
          location: entry.uri,
          size: entry.size,
        );
        parent.children.add(node);
        nodes[relative] = node;
      }
    }
    return rootNode;
  }

  bool _hasLooseRootContent(_Node root) {
    for (final child in root.children) {
      if (child.isDirectory) continue;
      if (isMangaArchiveName(child.name)) return true;
      if (isMangaImageName(child.name) && !_isCoverName(child.name)) {
        return true;
      }
    }
    return false;
  }

  Future<Manga?> _buildManga({
    required _Node node,
    required String rootPath,
    required String relativePath,
    required bool includeSubfolders,
    required MangaSourceAccess source,
    required MangaArchiveRegistry archives,
    required List<String> warnings,
    required List<MangaScanFailure> failures,
  }) async {
    final candidates = <_ChapterCandidate>[];

    final rootImages = _sorted(
      node.children
          .where(
            (child) =>
                !child.isDirectory &&
                isMangaImageName(child.name) &&
                !_isCoverName(child.name) &&
                !isIgnoredMangaPath(child.relativePath),
          )
          .toList(),
    );
    if (rootImages.isNotEmpty) {
      candidates.add(
        _ChapterCandidate(
          title: 'Chapter',
          source: node.location ?? rootPath,
          isArchive: false,
          stableKey:
              'root-images:${node.relativePath.isEmpty ? '.' : node.relativePath}',
          pages: [
            for (final image in rootImages)
              MangaPage.image(source: image.location!),
          ],
        ),
      );
    }

    final archiveNodes = _sorted(
      node.children
          .where(
            (child) =>
                !child.isDirectory &&
                isMangaArchiveName(child.name) &&
                !isIgnoredMangaPath(child.relativePath),
          )
          .toList(),
    );
    for (final archive in archiveNodes) {
      final location = archive.location;
      if (location == null) continue;
      try {
        final entries = await archives.listPages(
          location,
          cacheKey: mangaStableHash('archive:$location'),
        );
        if (entries.isEmpty) {
          warnings.add('No images found in archive "${archive.name}"');
          continue;
        }
        _appendArchiveChapters(
          archive: archive,
          location: location,
          entries: entries,
          candidates: candidates,
        );
      } on MangaArchiveException catch (error) {
        final message = 'Skipped archive "${archive.name}": ${error.message}';
        warnings.add(message);
        failures.add(
          MangaScanFailure(
            location: location,
            relativePath: archive.relativePath,
            message: message,
          ),
        );
      } catch (error) {
        final message = 'Skipped archive "${archive.name}": $error';
        warnings.add(message);
        failures.add(
          MangaScanFailure(
            location: location,
            relativePath: archive.relativePath,
            message: message,
          ),
        );
      }
    }

    if (includeSubfolders) {
      final subfolders = _sorted(
        node.children
            .where(
              (child) =>
                  child.isDirectory && !isIgnoredMangaPath(child.relativePath),
            )
            .toList(),
      );
      for (final folder in subfolders) {
        if (_isVolumeName(folder.name)) {
          _appendFolderVolumeChapters(folder: folder, candidates: candidates);
          continue;
        }
        final images = _collectImages(folder);
        if (images.isEmpty) continue;
        candidates.add(
          _ChapterCandidate(
            title: folder.name,
            source: folder.location ?? folder.relativePath,
            isArchive: false,
            stableKey: 'folder:${folder.relativePath}',
            pages: [
              for (final image in images)
                MangaPage.image(source: image.location!),
            ],
          ),
        );
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final byVolume = compareMangaNames(a.orderVolume, b.orderVolume);
      if (byVolume != 0) return byVolume;
      final byChapter = compareMangaNames(a.sortChapter, b.sortChapter);
      if (byChapter != 0) return byChapter;
      final byTitle = compareMangaNames(a.title, b.title);
      return byTitle != 0 ? byTitle : compareMangaNames(a.source, b.source);
    });

    final title = node.name;
    final sourceKey = sourceKeyFor(rootPath, relativePath);
    final manga = Manga()
      ..sourceKey = sourceKey
      ..title = title
      ..rootPath = rootPath
      ..relativePath = relativePath
      ..folderPath = node.location
      ..chapters = [
        for (final candidate in candidates)
          MangaChapter.from(
            title: candidate.title,
            source: candidate.source,
            isArchive: candidate.isArchive,
            stableKey: candidate.stableKey,
            pages: candidate.pages,
          ),
      ];

    await _cacheCover(
      manga,
      node: node,
      source: source,
      archives: archives,
      warnings: warnings,
    );
    return manga;
  }

  void _appendArchiveChapters({
    required _Node archive,
    required String location,
    required List<String> entries,
    required List<_ChapterCandidate> candidates,
  }) {
    final archiveTitle = _stripExtension(archive.name);
    final groups = _groupDetectedItems([
      for (final entry in entries) _DetectedItem(path: entry, entry: entry),
    ], archiveTitle);
    final multipleGroups = groups.length > 1;
    for (final group in groups) {
      final suffix = group.isChaptered
          ? group.folderPath
          : (multipleGroups ? '__root__' : '');
      final stableKey = suffix.isEmpty
          ? 'archive:${archive.relativePath}'
          : 'archive:${archive.relativePath}#$suffix';
      final sortChapter = group.isChaptered
          ? group.folderPath
          : (multipleGroups ? '\u{10FFFF}' : '');
      candidates.add(
        _ChapterCandidate(
          title: group.isChaptered ? group.label : archiveTitle,
          source: location,
          isArchive: true,
          stableKey: stableKey,
          sortVolume: archiveTitle,
          sortChapter: sortChapter,
          pages: [
            for (final item in group.items)
              MangaPage.archive(source: location, entry: item.entry!),
          ],
        ),
      );
    }
  }

  void _appendFolderVolumeChapters({
    required _Node folder,
    required List<_ChapterCandidate> candidates,
  }) {
    final images = _collectImages(folder);
    if (images.isEmpty) return;
    final prefix = folder.relativePath.isEmpty ? '' : '${folder.relativePath}/';
    final groups = _groupDetectedItems([
      for (final image in images)
        _DetectedItem(
          path: prefix.isNotEmpty && image.relativePath.startsWith(prefix)
              ? image.relativePath.substring(prefix.length)
              : image.relativePath,
          node: image,
        ),
    ], folder.name);
    final multipleGroups = groups.length > 1;
    for (final group in groups) {
      final suffix = group.isChaptered
          ? group.folderPath
          : (multipleGroups ? '__root__' : '');
      final stableKey = suffix.isEmpty
          ? 'folder:${folder.relativePath}'
          : 'folder:${folder.relativePath}/$suffix';
      final sortChapter = group.isChaptered
          ? group.folderPath
          : (multipleGroups ? '\u{10FFFF}' : '');
      candidates.add(
        _ChapterCandidate(
          title: group.isChaptered ? group.label : folder.name,
          source: folder.location ?? folder.relativePath,
          isArchive: false,
          stableKey: stableKey,
          sortVolume: folder.name,
          sortChapter: sortChapter,
          pages: [
            for (final item in group.items)
              MangaPage.image(source: item.node!.location!),
          ],
        ),
      );
    }
  }

  List<_ChapterGroup> _groupDetectedItems(
    List<_DetectedItem> items,
    String fallbackTitle,
  ) {
    final grouped = <String, _ChapterGroupBuilder>{};
    for (final item in items) {
      final normalized = normalizeArchivePath(item.path);
      final segments = normalized.split('/');
      final directories = segments.length > 1
          ? segments.sublist(0, segments.length - 1)
          : const <String>[];
      var chapterIndex = -1;
      for (var i = 0; i < directories.length; i++) {
        if (_isChapterDirectoryName(directories[i])) {
          chapterIndex = i;
          break;
        }
      }
      if (chapterIndex >= 0) {
        final folderPath = directories.sublist(0, chapterIndex + 1).join('/');
        final key = 'chapter:$folderPath';
        grouped
            .putIfAbsent(
              key,
              () => _ChapterGroupBuilder(
                label: directories[chapterIndex],
                folderPath: folderPath,
                isChaptered: true,
              ),
            )
            .items
            .add(item);
      } else {
        grouped
            .putIfAbsent(
              'loose',
              () => _ChapterGroupBuilder(
                label: fallbackTitle,
                folderPath: '',
                isChaptered: false,
              ),
            )
            .items
            .add(item);
      }
    }
    final groups = <_ChapterGroup>[
      for (final builder in grouped.values)
        _ChapterGroup(
          label: builder.label,
          folderPath: builder.folderPath,
          isChaptered: builder.isChaptered,
          items: builder.items
            ..sort((a, b) => compareMangaNames(a.path, b.path)),
        ),
    ];
    groups.sort((a, b) {
      if (a.isChaptered != b.isChaptered) return a.isChaptered ? -1 : 1;
      final byPath = compareMangaNames(a.folderPath, b.folderPath);
      if (byPath != 0) return byPath;
      return compareMangaNames(a.label, b.label);
    });
    return groups;
  }

  static bool _isVolumeName(String name) => RegExp(
    r'^(?:volume|vol|том|tome|книга|book)(?:[\s._-]*\d.*)?$',
  ).hasMatch(name.trim().toLowerCase());

  static bool _isChapterDirectoryName(String name) => RegExp(
    r'^(?:chapter|ch|глава|гл|episode|ep)(?:[\s._-]*\d.*)?$',
  ).hasMatch(name.trim().toLowerCase());

  Future<void> _cacheCover(
    Manga manga, {
    required _Node node,
    required MangaSourceAccess source,
    required MangaArchiveRegistry archives,
    required List<String> warnings,
  }) async {
    final coverNodes = _sorted(
      node.children
          .where(
            (child) =>
                !child.isDirectory &&
                isMangaImageName(child.name) &&
                _isCoverName(child.name) &&
                !isIgnoredMangaPath(child.relativePath),
          )
          .toList(),
    );
    _CoverSource? cover;
    if (coverNodes.isNotEmpty && coverNodes.first.location != null) {
      cover = _CoverSource.image(coverNodes.first.location!);
    } else if (manga.chapters.isNotEmpty &&
        manga.chapters.first.pages.isNotEmpty) {
      final first = manga.chapters.first.pages.first;
      if (first.isArchiveEntry) {
        cover = _CoverSource.archive(first.source, first.archiveEntry!);
      } else {
        cover = _CoverSource.image(first.source);
      }
    }
    if (cover == null) return;

    final coverSourceKey =
        '${cover.kind}:${cover.location}${cover.entry == null ? '' : '#${cover.entry}'}';
    final cacheKey = 'cover|${manga.sourceKey}|$coverSourceKey';
    if (_coverCache.has(cacheKey)) {
      manga
        ..coverCachePath = _coverCache.pathFor(cacheKey)
        ..coverSourceKey = coverSourceKey;
      return;
    }
    try {
      final Uint8List bytes;
      if (cover.isArchive) {
        bytes = await archives.readEntry(
          cover.location,
          cover.entry!,
          cacheKey: mangaStableHash('archive:${cover.location}'),
        );
      } else {
        bytes = await source.readBytes(
          cover.location,
          cacheKey: mangaStableHash('image:${cover.location}'),
        );
      }
      final path = await _coverCache.store(cacheKey, bytes);
      if (path == null) {
        warnings.add('Could not cache cover for "${manga.title}"');
        return;
      }
      manga
        ..coverCachePath = path
        ..coverSourceKey = coverSourceKey;
    } on MangaArchiveException catch (error) {
      warnings.add(
        'Could not read cover for "${manga.title}": ${error.message}',
      );
    } on MangaSourceException catch (error) {
      warnings.add(
        'Could not read cover for "${manga.title}": ${error.message}',
      );
    } catch (error) {
      warnings.add('Could not read cover for "${manga.title}": $error');
    }
  }

  List<_Node> _collectImages(_Node folder) {
    final images = <_Node>[];
    void visit(_Node node) {
      for (final child in _sorted(
        node.children
            .where((item) => !isIgnoredMangaPath(item.relativePath))
            .toList(),
      )) {
        if (child.isDirectory) {
          visit(child);
        } else if (isMangaImageName(child.name) && child.location != null) {
          images.add(child);
        }
      }
    }

    visit(folder);
    images.sort((a, b) => compareMangaNames(a.relativePath, b.relativePath));
    return images;
  }

  List<_Node> _sorted(List<_Node> nodes) =>
      List<_Node>.from(nodes)..sort((a, b) {
        final byName = compareMangaNames(a.name, b.name);
        return byName != 0
            ? byName
            : compareMangaNames(a.relativePath, b.relativePath);
      });

  static bool _isCoverName(String name) {
    final lower = name.toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot <= 0) return false;
    return lower.substring(0, dot) == 'cover';
  }

  static String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  static String _leafName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final parts = normalized.split('/');
    return parts.isEmpty ? normalized : parts.last;
  }

  static String _rootName(String root) {
    final leaf = mangaLocationLeafName(root);
    final colon = leaf.lastIndexOf(':');
    final name = colon >= 0 && colon < leaf.length - 1
        ? leaf.substring(colon + 1)
        : leaf;
    return name.isEmpty ? root : name;
  }
}

class _Node {
  _Node({
    required this.name,
    required this.relativePath,
    required this.isDirectory,
    this.location,
    this.size,
  });

  String name;
  final String relativePath;
  bool isDirectory;
  String? location;
  int? size;
  final List<_Node> children = [];
}

Future<MangaScanResult> _scanLocalRootInIsolate(
  (String root, String coverDirectory) request,
) async {
  final scanner = MangaScanner(
    coverCache: MangaCoverCache(Directory(request.$2)),
    background: false,
  );
  return scanner._scanInternal(request.$1, const LocalMangaSourceAccess());
}

class _ChapterCandidate {
  const _ChapterCandidate({
    required this.title,
    required this.source,
    required this.isArchive,
    required this.stableKey,
    required this.pages,
    this.sortVolume,
    this.sortChapter = '',
  });

  final String title;
  final String source;
  final bool isArchive;
  final String stableKey;
  final String? sortVolume;
  final String sortChapter;
  final List<MangaPage> pages;

  String get orderVolume => sortVolume ?? title;
}

class _DetectedItem {
  const _DetectedItem({required this.path, this.node, this.entry});

  final String path;
  final _Node? node;
  final String? entry;
}

class _ChapterGroup {
  const _ChapterGroup({
    required this.label,
    required this.folderPath,
    required this.isChaptered,
    required this.items,
  });

  final String label;
  final String folderPath;
  final bool isChaptered;
  final List<_DetectedItem> items;
}

class _ChapterGroupBuilder {
  _ChapterGroupBuilder({
    required this.label,
    required this.folderPath,
    required this.isChaptered,
  });

  final String label;
  final String folderPath;
  final bool isChaptered;
  final List<_DetectedItem> items = [];
}

class _CoverSource {
  const _CoverSource.image(this.location) : entry = null, kind = 'image';
  const _CoverSource.archive(this.location, String this.entry)
    : kind = 'archive';

  final String kind;
  final String location;
  final String? entry;

  bool get isArchive => entry != null;
}
