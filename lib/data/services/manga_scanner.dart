import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../../core/operation.dart';
import '../../domain/manga.dart';
import '../repositories/manga_repository.dart';
import 'manga_archive_reader.dart';
import 'manga_content_hash.dart';
import 'manga_cover_cache.dart';
import 'manga_cover_selector.dart';
import 'manga_documents.dart';
import 'manga_duplicates.dart';
import 'manga_filename_parser.dart';
import 'manga_fingerprints.dart';
import 'manga_scan_metrics.dart';
import 'manga_source.dart';

class MangaScanException implements Exception, ClassifiedFailure {
  const MangaScanException(this.message, {this.reason = FailureReason.unknown});

  final String message;
  @override
  final FailureReason reason;

  @override
  String toString() => message;
}

class MangaScanCancelled implements Exception {
  const MangaScanCancelled([this.message = 'Manga scan cancelled']);

  final String message;

  @override
  String toString() => message;
}

void _throwIfCancelled(bool Function()? isCancelled) {
  if (isCancelled?.call() ?? false) {
    throw const MangaScanCancelled();
  }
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
    this.hashMismatches = const {},
    this.decisionMigrations = const {},
    this.readingDirections = const {},
  });

  final List<Manga> mangas;
  final List<String> warnings;
  final List<MangaScanFailure> failures;
  final Set<String> hashMismatches;
  final Map<String, String> decisionMigrations;
  final Map<String, String> readingDirections;

  Set<String> get failedLocations => {
    for (final failure in failures) failure.location,
  };
}

class MangaScanner {
  MangaScanner({
    required this._coverCache,
    this._sourceAccessFactory,
    this._background = true,
    this._scanOptions = const MangaScanOptions(),
  });

  final MangaCoverCache _coverCache;
  final MangaSourceAccess Function(String root)? _sourceAccessFactory;
  final bool _background;
  final MangaScanOptions _scanOptions;

  static String sourceKeyFor(String rootPath, String relativePath) =>
      '$rootPath::${relativePath.isEmpty ? '.' : relativePath}';

  Future<MangaScanResult> scan(
    String root, {
    MangaScanOptions? options,
    List<Manga>? cachedLibrary,
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) async {
    _throwIfCancelled(isCancelled);
    final normalizedRoot = MangaRepository.normalizeRoot(root);
    final effectiveOptions = options ?? _scanOptions;
    final cached = cachedLibrary ?? const <Manga>[];
    final source =
        _sourceAccessFactory?.call(normalizedRoot) ??
        (MangaDocuments.isDocumentUri(normalizedRoot)
            ? AndroidMangaSourceAccess(MangaDocuments(isCancelled: isCancelled))
            : const LocalMangaSourceAccess());
    if (_background &&
        _sourceAccessFactory == null &&
        source.isLocalLocation(normalizedRoot)) {
      final coverDirectory = _coverCache.directory.path;
      final done = await _scanLocalRootInBackground(
        normalizedRoot,
        coverDirectory,
        effectiveOptions,
        cached,
        isCancelled: isCancelled,
        cancellation: cancellation,
      );
      _throwIfCancelled(isCancelled);
      MangaScanMetrics.current?.mergeTransferable(done.$2);
      return done.$1;
    }
    final result = await _scanInternal(
      normalizedRoot,
      source,
      effectiveOptions,
      cached,
      isCancelled,
    );
    _throwIfCancelled(isCancelled);
    return result;
  }

  Future<MangaScanResult> _scanInternal(
    String normalizedRoot,
    MangaSourceAccess source, [
    MangaScanOptions options = const MangaScanOptions(),
    List<Manga> cachedLibrary = const <Manga>[],
    bool Function()? isCancelled,
  ]) async {
    final warnings = <String>[];
    final failures = <MangaScanFailure>[];
    try {
      final rootNode = await measureMangaScanStage(
        MangaScanStage.scanTree,
        () =>
            _loadTree(normalizedRoot, source, warnings, failures, isCancelled),
      );
      _throwIfCancelled(isCancelled);
      final archives = MangaArchiveRegistry(source);
      final cache = _ScanChapterCache(cachedLibrary);
      final directions = <String, String>{};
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
        final series = await _buildMangas(
          directions: directions,
          node: rootNode,
          rootPath: normalizedRoot,
          relativePath: '',
          includeSubfolders: true,
          source: source,
          archives: archives,
          cache: cache,
          warnings: warnings,
          failures: failures,
          isCancelled: isCancelled,
        );
        mangas.addAll(series);
      } else {
        var hasSubfolderManga = false;
        for (final folder in subfolders) {
          final titles = await _buildMangas(
            directions: directions,
            node: folder,
            rootPath: normalizedRoot,
            relativePath: folder.relativePath,
            includeSubfolders: true,
            source: source,
            archives: archives,
            cache: cache,
            warnings: warnings,
            failures: failures,
            isCancelled: isCancelled,
          );
          _throwIfCancelled(isCancelled);
          if (titles.isNotEmpty) {
            mangas.addAll(titles);
            hasSubfolderManga = true;
          }
        }

        final hasRootLooseContent = _hasLooseRootContent(rootNode);
        if (!hasSubfolderManga || hasRootLooseContent) {
          final rootTitles = await _buildMangas(
            directions: directions,
            node: rootNode,
            rootPath: normalizedRoot,
            relativePath: '',
            includeSubfolders: !hasSubfolderManga,
            source: source,
            archives: archives,
            cache: cache,
            warnings: warnings,
            failures: failures,
            isCancelled: isCancelled,
          );
          mangas.addAll(rootTitles);
        }
      }

      _throwIfCancelled(isCancelled);
      final contentHasher = MangaContentHashService(
        source: source,
        archives: archives,
      );
      final resolution = await resolveMangaDuplicatesAsync(
        mangas,
        options,
        hashChapter: (chapter) async {
          _throwIfCancelled(isCancelled);
          // A collapsed copy has no separate Isar chapter on the next scan.
          // Only reuse its verified page hashes for the same stamped source.
          final stamp = chapter.sourceStamp;
          final copy =
              chapter.isArchive &&
              stamp != null &&
              parseMangaFilename(_leafName(chapter.stableKey)).isDuplicateCopy;
          if (copy && await _restoreCopyHashes(chapter)) {
            return chapter.contentHash;
          }
          final hash = await contentHasher.hashChapter(chapter);
          _throwIfCancelled(isCancelled);
          if (copy && hash != null) {
            _throwIfCancelled(isCancelled);
            await _rememberCopyHashes(chapter);
            _throwIfCancelled(isCancelled);
          }
          return hash;
        },
      );
      _throwIfCancelled(isCancelled);
      final resolved = resolution.mangas;
      resolved.sort((a, b) {
        final byTitle = compareMangaNames(a.title, b.title);
        return byTitle != 0
            ? byTitle
            : compareMangaNames(a.sourceKey, b.sourceKey);
      });
      return MangaScanResult(
        mangas: resolved,
        warnings: warnings,
        failures: failures,
        hashMismatches: resolution.newMismatches,
        decisionMigrations: resolution.decisionMigrations,
        readingDirections: directions,
      );
    } on MangaScanCancelled {
      rethrow;
    } on MangaScanException {
      rethrow;
    } on MangaDocumentsException catch (error, stack) {
      _throwIfCancelled(isCancelled);
      Error.throwWithStackTrace(
        MangaScanException(error.message, reason: error.reason),
        stack,
      );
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
    bool Function()? isCancelled,
  ) async {
    _throwIfCancelled(isCancelled);
    if (!source.isLocalLocation(root)) {
      final tree = await source.scanTree(root);
      _throwIfCancelled(isCancelled);
      if (tree == null) {
        throw MangaScanException(
          'Manga folder is unavailable: $root',
          reason: FailureReason.unavailable,
        );
      }
      return _treeFromDocuments(root, tree, isCancelled);
    }
    final directory = Directory(root);
    if (!await directory.exists()) {
      throw MangaScanException(
        'Manga folder is unavailable: $root',
        reason: FailureReason.unavailable,
      );
    }
    _throwIfCancelled(isCancelled);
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
    _listLocal(directory, rootNode, warnings, failures, isCancelled);
    return rootNode;
  }

  void _listLocal(
    Directory directory,
    _Node parent,
    List<String> warnings,
    List<MangaScanFailure> failures,
    bool Function()? isCancelled,
  ) {
    _throwIfCancelled(isCancelled);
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
      _throwIfCancelled(isCancelled);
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
        _listLocal(entity, child, warnings, failures, isCancelled);
      } else if (entity is File) {
        if (!isMangaImageName(name) && !isMangaArchiveName(name)) continue;
        int? size;
        int? lastModified;
        try {
          final stat = entity.statSync();
          size = stat.size;
          lastModified = stat.modified.millisecondsSinceEpoch;
        } catch (_) {
          size = null;
          lastModified = null;
        }
        parent.children.add(
          _Node(
            name: name,
            relativePath: relative,
            isDirectory: false,
            location: entity.path,
            size: size,
            lastModified: lastModified,
          ),
        );
      }
    }
  }

  _Node _treeFromDocuments(
    String root,
    MangaDocumentTree tree,
    bool Function()? isCancelled,
  ) {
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
      _throwIfCancelled(isCancelled);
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
          lastModified: entry.lastModified,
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

  Future<List<Manga>> _buildMangas({
    required Map<String, String> directions,
    required _Node node,
    required String rootPath,
    required String relativePath,
    required bool includeSubfolders,
    required MangaSourceAccess source,
    required MangaArchiveRegistry archives,
    required _ScanChapterCache cache,
    required List<String> warnings,
    required List<MangaScanFailure> failures,
    required bool Function()? isCancelled,
  }) async {
    _throwIfCancelled(isCancelled);
    final candidates = <_ChapterCandidate>[];
    final names = <String, MangaFilename>{};
    final comicInfo = <String, MangaComicInfo>{};
    final generic = _genericFolder.hasMatch(node.name.trim());
    final mixed = node.children.any(
      (child) => child.isDirectory || isMangaArchiveName(child.name),
    );

    final rootImages = _sorted(
      node.children
          .where(
            (child) =>
                !child.isDirectory &&
                isMangaImageName(child.name) &&
                !_isCoverName(child.name) &&
                !(mixed && generic) &&
                !(mixed && _unrelatedImage.hasMatch(child.name)) &&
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
          sourceStamp: _folderStamp(rootImages),
          pages: [
            for (final image in rootImages)
              MangaPage.image(source: image.location!, size: image.size),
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
      _throwIfCancelled(isCancelled);
      final location = archive.location;
      if (location == null) continue;
      names[location] = parseMangaFilename(archive.name);
      final sourceStamp = mangaArchiveSourceStamp(
        size: archive.size,
        lastModified: archive.lastModified,
      );
      final cachedCandidates = _cachedArchiveCandidates(
        cache,
        archive,
        location,
        sourceStamp,
      );
      if (cachedCandidates != null) {
        _throwIfCancelled(isCancelled);
        candidates.addAll(cachedCandidates);
        continue;
      }
      try {
        final entries = await measureMangaScanStage(
          MangaScanStage.listPages,
          () => archives.listEntries(
            location,
            cacheKey: mangaStableHash('archive:$location'),
          ),
        );
        _throwIfCancelled(isCancelled);
        if (entries.isEmpty) {
          // A readable ZIP can be a temporary replacement. Protect the
          // indexed chapters through the same path as an unreadable archive.
          throw const MangaArchiveException('No images found in archive');
        }
        if (entries.first.hasComicInfo) {
          MangaComicInfo? info;
          try {
            info = await archives.readComicInfo(
              location,
              cacheKey: mangaStableHash('archive:$location'),
            );
          } on MangaArchiveException {
            warnings.add('Could not read ComicInfo.xml in "${archive.name}"');
          }
          _throwIfCancelled(isCancelled);
          if (info != null) comicInfo[location] = info;
        }
        _appendArchiveChapters(
          archive: archive,
          location: location,
          entries: entries,
          // A cached page list alone cannot reproduce embedded metadata.
          sourceStamp: entries.first.hasComicInfo ? null : sourceStamp,
          candidates: candidates,
          isCancelled: isCancelled,
        );
      } on MangaScanCancelled {
        rethrow;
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
        _throwIfCancelled(isCancelled);
        if (_isVolumeName(folder.name)) {
          names[folder.location ?? folder.relativePath] = parseMangaFilename(
            folder.name,
          );
          _appendFolderVolumeChapters(
            folder: folder,
            candidates: candidates,
            isCancelled: isCancelled,
          );
          continue;
        }
        final images = _collectImages(folder, isCancelled: isCancelled);
        if (images.isEmpty) continue;
        candidates.add(
          _ChapterCandidate(
            title: folder.name,
            source: folder.location ?? folder.relativePath,
            isArchive: false,
            stableKey: 'folder:${folder.relativePath}',
            sourceStamp: _folderStamp(images),
            pages: [
              for (final image in images)
                MangaPage.image(source: image.location!, size: image.size),
            ],
          ),
        );
      }
    }

    if (candidates.isEmpty) return [];
    final groups = <String, List<_ChapterCandidate>>{};
    final seriesNames = <String, String>{};
    for (final candidate in candidates) {
      final parsed = names[candidate.source];
      final series =
          comicInfo[candidate.source]?.series ??
          (parsed?.confident == true ? parsed?.seriesTitle : null);
      final key = series?.trim().toLowerCase() ?? '';
      if (key.isNotEmpty) seriesNames.putIfAbsent(key, () => series!.trim());
      groups.putIfAbsent(key, () => []).add(candidate);
    }
    // Keep bonus material in a dedicated series folder. In a download
    // directory, unrecognized files must not inherit another series' name.
    if (!generic && seriesNames.length == 1 && groups.containsKey('')) {
      groups[seriesNames.keys.single]!.addAll(groups.remove('')!);
    }
    final result = <Manga>[];
    final baseKey = sourceKeyFor(rootPath, relativePath);
    for (final group in groups.entries) {
      final series = seriesNames[group.key];
      final splitKey = '$baseKey::series:${group.key}';
      // Reserve the raw key for migration. Otherwise an unrecognized archive
      // would claim the previous folder's progress before its series can.
      final split = groups.length > 1 || cache.titles.containsKey(splitKey);
      final title =
          series != null &&
              (generic ||
                  split ||
                  (group.value.length > 1 &&
                      group.value.every(
                        (c) => names[c.source]?.seriesTitle != null,
                      )) ||
                  group.value.any((c) => comicInfo[c.source]?.series != null))
          ? series
          : node.name;
      final sourceKey = split ? splitKey : baseKey;
      final candidates = group.value;
      int? volume(_ChapterCandidate c) =>
          comicInfo[c.source]?.volume ?? names[c.source]?.volumeNumber;
      candidates.sort((a, b) {
        final av = volume(a);
        final bv = volume(b);
        if (av == null && bv != null) return 1;
        if (av != null && bv == null) return -1;
        if (av != null && bv != null) {
          final order = av.compareTo(bv);
          if (order != 0) return order;
          final aCopy = names[a.source]?.isDuplicateCopy ?? false;
          final bCopy = names[b.source]?.isDuplicateCopy ?? false;
          if (aCopy != bCopy) return aCopy ? 1 : -1;
        }
        final byVolume = compareMangaNames(a.orderVolume, b.orderVolume);
        if (byVolume != 0) return byVolume;
        final byChapter = compareMangaNames(a.sortChapter, b.sortChapter);
        if (byChapter != 0) return byChapter;
        final byTitle = compareMangaNames(a.title, b.title);
        return byTitle != 0 ? byTitle : compareMangaNames(a.source, b.source);
      });

      final chapters = <MangaChapter>[];
      for (final candidate in candidates) {
        _throwIfCancelled(isCancelled);
        final parsed = names[candidate.source];
        final info = comicInfo[candidate.source];
        var label = candidate.title;
        if (candidate.sortChapter.isEmpty) {
          if (info?.title?.isNotEmpty == true) {
            label = info!.title!;
          } else if (info?.number != null) {
            label = 'Ch. ${info!.number}';
          } else if (info?.volume != null) {
            label = 'Vol. ${info!.volume}';
          } else if (parsed?.confident == true && parsed?.seriesTitle != null) {
            label = parsed!.displayTitle;
          }
        }
        final chapter = MangaChapter.from(
          title: label,
          source: candidate.source,
          isArchive: candidate.isArchive,
          stableKey: candidate.stableKey,
          pages: candidate.pages,
        );
        chapter.sourceStamp = candidate.sourceStamp;
        applyMangaChapterFingerprints(chapter);
        if (candidate.cachedContentHash != null) {
          chapter.contentHash = candidate.cachedContentHash!;
        } else {
          _applyCachedChapterContentHash(chapter, cache, candidate);
        }
        chapters.add(chapter);
      }
      final manga = Manga()
        ..sourceKey = sourceKey
        ..title = title
        ..rootPath = rootPath
        ..relativePath = relativePath
        ..folderPath = node.location
        ..chapters = chapters;

      final metadataChapter = chapters
          .where((chapter) => comicInfo.containsKey(chapter.source))
          .firstOrNull;
      if (metadataChapter != null) {
        final metadata = comicInfo[metadataChapter.source]!;
        final direction = metadata.readingDirection?.toLowerCase().replaceAll(
          RegExp('[^a-z]'),
          '',
        );
        if (direction == 'rtl' || direction == 'righttoleft') {
          directions[sourceKey] = 'rtl';
        }
        if (direction == 'ltr' || direction == 'lefttoright') {
          directions[sourceKey] = 'ltr';
        }
        manga
          ..author = metadata.writer ?? ''
          ..description = metadata.summary
          ..genres = metadata.genres
          ..metadataSource = 'ComicInfo'
          ..externalId = metadataChapter.stableKey;
      }
      await _cacheCover(
        manga,
        previous: cache.titles[sourceKey],
        frontCoverIndex: comicInfo[chapters.first.source]?.frontCoverIndex,
        useFolderCover: groups.length == 1,
        node: node,
        source: source,
        archives: archives,
        warnings: warnings,
        isCancelled: isCancelled,
      );
      _throwIfCancelled(isCancelled);
      result.add(manga);
    }
    return result;
  }

  File _copyHashFile(MangaChapter chapter) => File(
    '${_coverCache.directory.path}/${mangaStableHash(chapter.stableKey + chapter.source)}.copy',
  );

  String _copySignature(MangaChapter chapter) =>
      '${chapter.sourceStamp}|${chapter.sizeSignature}|${chapter.fastHash}';

  Future<bool> _restoreCopyHashes(MangaChapter chapter) async {
    try {
      final lines = await _copyHashFile(chapter).readAsLines();
      if (lines.length != chapter.pages.length + 2 ||
          lines.first != _copySignature(chapter)) {
        return false;
      }
      final hashes = lines.skip(2).toList();
      final digest = mangaStableHash(
        'chapter:${hashes.length}:${hashes.join(',')}',
      );
      if (digest != lines[1]) return false;
      for (var i = 0; i < hashes.length; i++) {
        chapter.pages[i].contentHash = hashes[i];
      }
      chapter.contentHash = digest;
      return true;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }

  Future<void> _rememberCopyHashes(MangaChapter chapter) async {
    try {
      await _coverCache.directory.create(recursive: true);
      await _copyHashFile(chapter).writeAsString(
        [
          _copySignature(chapter),
          chapter.contentHash,
          for (final page in chapter.pages) page.contentHash,
        ].join('\n'),
      );
    } on FileSystemException {
      // Cache writes are optional. The next scan will verify the copy again.
    }
  }

  String? _folderStamp(Iterable<_Node> files) => mangaFolderSourceStamp([
    for (final file in files)
      (
        path: file.relativePath,
        size: file.size,
        lastModified: file.lastModified,
      ),
  ]);

  List<_ChapterCandidate>? _cachedArchiveCandidates(
    _ScanChapterCache cache,
    _Node archive,
    String location,
    String? sourceStamp,
  ) {
    if (sourceStamp == null) return null;
    final cached = cache.archiveChapters(location);
    if (cached == null || cached.isEmpty) return null;
    final archiveTitle = _stripExtension(archive.name);
    final result = <_ChapterCandidate>[];
    for (final chapter in cached) {
      if (chapter.sourceStamp != sourceStamp) return null;
      if (chapter.sizeSignature == null) return null;
      if (chapter.pages.isEmpty) return null;
      for (final page in chapter.pages) {
        if (!page.isArchiveEntry ||
            page.source != location ||
            page.size == null) {
          return null;
        }
      }
      final suffix = chapter.stableKey.contains('#')
          ? chapter.stableKey.substring(chapter.stableKey.indexOf('#') + 1)
          : '';
      result.add(
        _ChapterCandidate(
          title: chapter.title,
          source: location,
          isArchive: true,
          stableKey: chapter.stableKey,
          sortVolume: archiveTitle,
          sortChapter: suffix == '__root__' ? '\u{10FFFF}' : suffix,
          sourceStamp: sourceStamp,
          pages: [
            for (final page in chapter.pages)
              MangaPage.archive(
                source: location,
                entry: page.archiveEntry!,
                size: page.size,
                crc32: page.crc32,
              )..contentHash = page.contentHash,
          ],
          cachedContentHash: chapter.contentHash,
        ),
      );
    }
    return result;
  }

  void _applyCachedChapterContentHash(
    MangaChapter chapter,
    _ScanChapterCache cache,
    _ChapterCandidate candidate,
  ) {
    if (candidate.isArchive) return;
    final cached = cache.folderChapter(
      candidate.source,
      candidate.stableKey,
      candidate.sourceStamp,
    );
    if (cached == null || cached.contentHash.isEmpty) return;
    if (cached.pages.length != chapter.pages.length) return;
    for (var i = 0; i < chapter.pages.length; i++) {
      final a = chapter.pages[i];
      final b = cached.pages[i];
      if (a.source != b.source ||
          a.archiveEntry != b.archiveEntry ||
          a.size != b.size ||
          a.crc32 != b.crc32) {
        return;
      }
    }
    chapter.contentHash = cached.contentHash;
    for (var i = 0; i < chapter.pages.length; i++) {
      chapter.pages[i].contentHash = cached.pages[i].contentHash;
    }
  }

  void _appendArchiveChapters({
    required _Node archive,
    required String location,
    required List<MangaArchiveEntry> entries,
    required String? sourceStamp,
    required List<_ChapterCandidate> candidates,
    required bool Function()? isCancelled,
  }) {
    final archiveTitle = _stripExtension(archive.name);
    final entryByName = {
      for (final entry in entries) normalizeArchivePath(entry.name): entry,
    };
    final groups = _groupDetectedItems([
      for (final entry in entries)
        _DetectedItem(path: entry.name, entry: entry.name),
    ], archiveTitle);
    final multipleGroups = groups.length > 1;
    for (final group in groups) {
      _throwIfCancelled(isCancelled);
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
          sourceStamp: sourceStamp,
          pages: [
            for (final item in group.items)
              _archivePage(location, item.entry!, entryByName),
          ],
        ),
      );
    }
  }

  MangaPage _archivePage(
    String location,
    String entry,
    Map<String, MangaArchiveEntry> entryByName,
  ) {
    final metadata = entryByName[normalizeArchivePath(entry)];
    return MangaPage.archive(
      source: location,
      entry: entry,
      size: metadata?.size,
      crc32: metadata?.crc32,
    );
  }

  void _appendFolderVolumeChapters({
    required _Node folder,
    required List<_ChapterCandidate> candidates,
    required bool Function()? isCancelled,
  }) {
    final images = _collectImages(folder, isCancelled: isCancelled);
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
      final groupNodes = [
        for (final item in group.items)
          if (item.node != null) item.node!,
      ];
      candidates.add(
        _ChapterCandidate(
          title: group.isChaptered ? group.label : folder.name,
          source: folder.location ?? folder.relativePath,
          isArchive: false,
          stableKey: stableKey,
          sortVolume: folder.name,
          sortChapter: sortChapter,
          sourceStamp: _folderStamp(groupNodes),
          pages: [
            for (final item in group.items)
              MangaPage.image(
                source: item.node!.location!,
                size: item.node!.size,
              ),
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

  static final _genericFolder = RegExp(
    r'^(downloads?|exteragram|telegram(?: documents)?|загрузки|прочее)$',
    caseSensitive: false,
  );
  static final _unrelatedImage = RegExp(
    r'^(?:screenshot|screen[ _-]?shot|снимок экрана|скриншот|pxl_|img_\d{8}_)',
    caseSensitive: false,
  );
  static bool _isVolumeName(String name) =>
      RegExp(r'^(?:volume|vol|tom|том|tome|книга|book)(?:[\s._-]*\d.*)?$')
          .hasMatch(name.trim().toLowerCase()) ||
      parseMangaFilename(name).volumeNumber != null;

  static bool _isChapterDirectoryName(String name) =>
      RegExp(r'^(?:chapter|ch|глава|гл|episode|ep)(?:[\s._-]*\d.*)?$')
          .hasMatch(name.trim().toLowerCase());

  Future<void> _cacheCover(
    Manga manga, {
    required Manga? previous,
    required int? frontCoverIndex,
    required bool useFolderCover,
    required _Node node,
    required MangaSourceAccess source,
    required MangaArchiveRegistry archives,
    required List<String> warnings,
    required bool Function()? isCancelled,
  }) async {
    _throwIfCancelled(isCancelled);
    // Reconciliation preserves the current manual selection. Do not copy
    // a snapshot here: the user may reset it while the scan is running.
    if (MangaCoverCache.isManualCoverSourceKey(previous?.coverSourceKey) &&
        previous?.coverCachePath != null) {
      return;
    }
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
    final chapter = manga.chapters.first;
    if (frontCoverIndex != null &&
        (frontCoverIndex < 0 || frontCoverIndex >= chapter.pages.length)) {
      frontCoverIndex = null;
    }
    final sampled = <String, Uint8List>{};
    if (useFolderCover &&
        frontCoverIndex == null &&
        coverNodes.isNotEmpty &&
        coverNodes.first.location != null) {
      cover = _CoverSource.image(coverNodes.first.location!);
    } else if (chapter.pages.isNotEmpty) {
      var index = 0;
      if (chapter.isArchive) {
        final old = previous?.chapters.firstOrNull;
        if (chapter.sourceStamp != null &&
            old?.sourceStamp == chapter.sourceStamp &&
            old?.stableKey == chapter.stableKey &&
            previous?.coverSourceKey?.startsWith(
                  'archive:${chapter.source}#',
                ) ==
                true &&
            previous?.coverCachePath != null &&
            File(previous!.coverCachePath!).existsSync()) {
          manga
            ..coverCachePath = previous.coverCachePath
            ..coverSourceKey = previous.coverSourceKey;
          return;
        }
        try {
          index = await selectMangaCoverPage(
            chapter,
            frontCoverIndex: frontCoverIndex,
            read: (page) async {
              _throwIfCancelled(isCancelled);
              final entry = page.archiveEntry!;
              return sampled[entry] ??= await archives.readEntry(
                page.source,
                entry,
                cacheKey: mangaStableHash('archive:${page.source}'),
              );
            },
          );
        } on MangaScanCancelled {
          rethrow;
        } on MangaArchiveException {
          // An unreadable sample must not prevent using the first page.
        }
      }
      final first = chapter.pages[index];
      if (first.isArchiveEntry) {
        cover = _CoverSource.archive(first.source, first.archiveEntry!);
      } else {
        cover = _CoverSource.image(first.source);
      }
    }
    if (cover == null) return;

    final coverSourceKey =
        '${cover.kind}:${cover.location}${cover.entry == null ? '' : '#${cover.entry}'}';
    final cacheKey =
        'cover|${manga.sourceKey}|$coverSourceKey|${chapter.sourceStamp ?? ''}';
    if ((!cover.isArchive || chapter.sourceStamp != null) &&
        _coverCache.has(cacheKey)) {
      manga
        ..coverCachePath = _coverCache.pathFor(cacheKey)
        ..coverSourceKey = coverSourceKey;
      return;
    }
    try {
      final Uint8List bytes;
      if (cover.isArchive) {
        bytes =
            sampled[cover.entry] ??
            await archives.readEntry(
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
      _throwIfCancelled(isCancelled);
      final path = await _coverCache.store(cacheKey, bytes);
      if (path == null) {
        warnings.add('Could not cache cover for "${manga.title}"');
        return;
      }
      manga
        ..coverCachePath = path
        ..coverSourceKey = coverSourceKey;
    } on MangaScanCancelled {
      rethrow;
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

  List<_Node> _collectImages(_Node folder, {bool Function()? isCancelled}) {
    final images = <_Node>[];
    void visit(_Node node) {
      _throwIfCancelled(isCancelled);
      for (final child in _sorted(
        node.children
            .where((item) => !isIgnoredMangaPath(item.relativePath))
            .toList(),
      )) {
        _throwIfCancelled(isCancelled);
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
    this.lastModified,
  });

  String name;
  final String relativePath;
  bool isDirectory;
  String? location;
  int? size;
  int? lastModified;
  final List<_Node> children = [];
}

typedef _LocalScanRequest = (
  String,
  String,
  MangaScanOptions,
  List<Manga>,
  SendPort,
);

FailureReason _failureReasonByName(String name) {
  for (final reason in FailureReason.values) {
    if (reason.name == name) return reason;
  }
  return FailureReason.unknown;
}

Future<(MangaScanResult, Map<String, List<int>>)> _scanLocalRootInBackground(
  String root,
  String coverDirectory,
  MangaScanOptions options,
  List<Manga> cached, {
  bool Function()? isCancelled,
  Future<void>? cancellation,
}) async {
  final results = ReceivePort();
  final errors = ReceivePort();
  final exits = ReceivePort();
  final exit = Completer<void>();
  final message = Completer<List<Object?>>();
  Isolate? isolate;
  SendPort? cancelPort;
  var cancelRequested = false;
  Timer? poll;
  Timer? kill;
  Timer? exitGuard;

  void requestCancel() {
    if (!cancelRequested) {
      cancelRequested = true;
      cancelPort?.send(true);
    }
    kill ??= Timer(const Duration(milliseconds: 150), () {
      if (!message.isCompleted) {
        isolate?.kill(priority: Isolate.immediate);
      }
    });
  }

  exits.listen((_) {
    if (!exit.isCompleted) exit.complete();
    if (message.isCompleted) return;
    if (cancelRequested) {
      message.complete(const ['cancelled']);
      return;
    }
    // Final messages and the exit notification use different ports. Give a
    // returned result a chance to arrive, but never leave the scan pending.
    exitGuard = Timer(const Duration(milliseconds: 50), () {
      if (!message.isCompleted) {
        message.complete([
          'failure',
          'Manga scan worker stopped before returning a result',
          FailureReason.unknown.name,
        ]);
      }
    });
  });
  errors.listen((data) {
    if (!message.isCompleted) {
      message.complete([
        'failure',
        'Manga scan worker failed: $data',
        FailureReason.unknown.name,
      ]);
    }
  });
  results.listen((data) {
    if (data is List && data.isNotEmpty && data[0] == 'ready') {
      cancelPort = data[1] as SendPort;
      if (cancelRequested) cancelPort?.send(true);
      return;
    }
    if (data is List && !message.isCompleted) {
      message.complete(data.cast<Object?>());
    }
  });

  try {
    isolate = await Isolate.spawn<_LocalScanRequest>(
      _scanLocalRootWorker,
      (root, coverDirectory, options, cached, results.sendPort),
      onError: errors.sendPort,
      onExit: exits.sendPort,
      errorsAreFatal: true,
    );
    cancellation?.then((_) => requestCancel());
    if (isCancelled?.call() ?? false) requestCancel();
    poll = Timer.periodic(const Duration(milliseconds: 2), (_) {
      if (!cancelRequested && (isCancelled?.call() ?? false)) {
        requestCancel();
      }
    });

    final payload = await message.future;
    await exit.future;
    final kind = payload.isNotEmpty ? payload[0] : null;
    if (kind == 'failure') {
      final failureMessage = payload.length > 1 && payload[1] is String
          ? payload[1] as String
          : 'Unable to scan manga folder';
      final reason = payload.length > 2 && payload[2] is String
          ? _failureReasonByName(payload[2] as String)
          : FailureReason.unknown;
      throw MangaScanException(failureMessage, reason: reason);
    }
    if (kind == 'cancelled' ||
        cancelRequested ||
        (isCancelled?.call() ?? false)) {
      throw const MangaScanCancelled();
    }
    if (kind != 'result' || payload.length < 3) {
      throw const MangaScanException('Manga scan worker returned no result');
    }
    return (
      payload[1] as MangaScanResult,
      payload[2] as Map<String, List<int>>,
    );
  } finally {
    poll?.cancel();
    kill?.cancel();
    exitGuard?.cancel();
    results.close();
    errors.close();
    exits.close();
    final worker = isolate;
    if (worker != null && !exit.isCompleted) {
      worker.kill(priority: Isolate.immediate);
      await exit.future;
    }
  }
}

Future<void> _scanLocalRootWorker(_LocalScanRequest request) async {
  final commands = ReceivePort();
  request.$5.send(['ready', commands.sendPort]);
  var cancelled = false;
  commands.listen((_) {
    cancelled = true;
  });
  try {
    final metrics = MangaScanMetrics();
    final result = await runWithMangaScanMetrics(
      metrics,
      () => _scanLocalRootInIsolate((
        request.$1,
        request.$2,
        request.$3,
        request.$4,
      ), () => cancelled),
    );
    if (cancelled) {
      Isolate.exit(request.$5, const ['cancelled']);
    }
    Isolate.exit(request.$5, ['result', result, metrics.toTransferable()]);
  } on MangaScanCancelled {
    Isolate.exit(request.$5, const ['cancelled']);
  } on MangaScanException catch (error) {
    Isolate.exit(request.$5, ['failure', error.message, error.reason.name]);
  } catch (error) {
    Isolate.exit(request.$5, [
      'failure',
      'Unable to scan manga folder: $error',
      failureReason(error).name,
    ]);
  }
}

Future<MangaScanResult> _scanLocalRootInIsolate(
  (
    String root,
    String coverDirectory,
    MangaScanOptions options,
    List<Manga> cached,
  )
  request,
  bool Function()? isCancelled,
) async {
  final scanner = MangaScanner(
    coverCache: MangaCoverCache(Directory(request.$2)),
    background: false,
    scanOptions: request.$3,
  );
  return scanner._scanInternal(
    request.$1,
    const LocalMangaSourceAccess(),
    request.$3,
    request.$4,
    isCancelled,
  );
}

class _ScanChapterCache {
  _ScanChapterCache(List<Manga> mangas) {
    for (final manga in mangas) {
      titles[manga.sourceKey] = manga;
      for (final chapter in manga.chapters) {
        if (chapter.isArchive && chapter.source.isNotEmpty) {
          _archiveChapters.putIfAbsent(chapter.source, () => []).add(chapter);
        } else if (chapter.stableKey.isNotEmpty) {
          final key = _folderKey(chapter.source, chapter.stableKey);
          _folderChapters.putIfAbsent(key, () => []).add(chapter);
        }
      }
    }
  }

  final Map<String, Manga> titles = {};
  final Map<String, List<MangaChapter>> _archiveChapters = {};
  final Map<String, List<MangaChapter>> _folderChapters = {};

  static String _folderKey(String source, String stableKey) =>
      '$source::$stableKey';

  List<MangaChapter>? archiveChapters(String location) =>
      _archiveChapters[location];

  MangaChapter? folderChapter(
    String source,
    String stableKey,
    String? sourceStamp,
  ) {
    if (sourceStamp == null) return null;
    final candidates = _folderChapters[_folderKey(source, stableKey)];
    if (candidates == null || candidates.length != 1) return null;
    final chapter = candidates.single;
    if (chapter.sourceStamp == null || chapter.sourceStamp != sourceStamp) {
      return null;
    }
    if (chapter.sizeSignature == null) return null;
    if (chapter.isAssembled ||
        chapter.mergedSourceKeys.length > 1 ||
        chapter.pages.any((page) => page.alternatives.isNotEmpty)) {
      return null;
    }
    return chapter;
  }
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
    this.sourceStamp,
    this.cachedContentHash,
  });

  final String title;
  final String source;
  final bool isArchive;
  final String stableKey;
  final String? sortVolume;
  final String sortChapter;
  final List<MangaPage> pages;
  final String? sourceStamp;
  final String? cachedContentHash;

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
