import 'dart:math' as math;

import '../../domain/manga.dart';
import '../../domain/media_status.dart';
import 'manga_archive_types.dart';
import 'manga_content_hash.dart';
import 'manga_filename_parser.dart';
import 'manga_fingerprints.dart';

/// Options supplied by the indexer to the scanner. All defaults keep complete
/// raw scans (no auto-merge, nothing ignored).
class MangaScanOptions {
  const MangaScanOptions({
    this.autoMerge = false,
    this.collapseDownloadCopies = true,
    this.ignoredTitleKeys = const {},
    this.ignoredChapterKeys = const {},
    this.mergedGroups = const {},
    this.hashMismatches = const {},
  });

  final bool autoMerge;

  /// Collapses sibling flat archive download copies (`Name (1).cbz`, etc.)
  /// onto the original archive after full content hashes confirm they match.
  final bool collapseDownloadCopies;

  /// Manga source keys or `title:<sourceKey>` entries.
  final Set<String> ignoredTitleKeys;

  /// `chapter:<mangaSourceKey>::<chapterKey>` entries (or plain chapter keys).
  final Set<String> ignoredChapterKeys;

  /// Persisted merge decision group keys (including legacy contentHash keys).
  final Set<String> mergedGroups;

  /// Fingerprint-compatible chapter pairs already verified as different by a
  /// full content hash comparison.
  final Set<String> hashMismatches;
}

String mangaTitleIgnoreKey(String sourceKey) => 'title:$sourceKey';

String mangaChapterIgnoreKey(String mangaSourceKey, String chapterKey) =>
    'chapter:$mangaSourceKey::$chapterKey';

/// Legacy decision group key kept for migration from contentHash-keyed
/// decisions.
String mangaChapterDuplicateGroup(String contentHash) => 'chapter:$contentHash';

class MangaDuplicateResolution {
  const MangaDuplicateResolution({
    required this.mangas,
    this.newMismatches = const {},
    this.decisionMigrations = const {},
  });

  final List<Manga> mangas;
  final Set<String> newMismatches;

  /// Legacy decision group key -> new fingerprint group key.
  final Map<String, String> decisionMigrations;
}

const String _seriesSourceKeyMarker = '::series:';

/// Grouped titles use `<rawFolderKey>::series:<normalized>`, while persisted
/// ignore decisions from before grouping refer to `<rawFolderKey>`.
Iterable<String> _sourceKeyVariants(String sourceKey) sync* {
  if (sourceKey.isEmpty) return;
  var current = sourceKey;
  yield current;
  while (true) {
    final index = current.lastIndexOf(_seriesSourceKeyMarker);
    if (index <= 0) break;
    current = current.substring(0, index);
    yield current;
  }
}

Iterable<String> _mangaSourceKeyVariants(Manga manga) sync* {
  final seen = <String>{};
  for (final key in [manga.sourceKey, ...manga.mergedSourceKeys]) {
    for (final variant in _sourceKeyVariants(key)) {
      if (seen.add(variant)) yield variant;
    }
  }
}

bool _isIgnoredTitle(Manga manga, Set<String> keys) {
  if (keys.isEmpty) return false;
  for (final sourceKey in _mangaSourceKeyVariants(manga)) {
    if (keys.contains(sourceKey) ||
        keys.contains(mangaTitleIgnoreKey(sourceKey))) {
      return true;
    }
  }
  return false;
}

bool _isIgnoredChapter(Manga manga, MangaChapter chapter, Set<String> keys) {
  if (keys.isEmpty) return false;
  if (keys.contains(chapter.stableKey)) return true;
  for (final sourceKey in _mangaSourceKeyVariants(manga)) {
    if (keys.contains(mangaChapterIgnoreKey(sourceKey, chapter.stableKey))) {
      return true;
    }
  }
  return false;
}

String _pageVariantKey(MangaPageSource source) =>
    '${source.source}#${source.archiveEntry ?? ''}';

String _primaryVariantKey(MangaPage page) =>
    '${page.source}#${page.archiveEntry ?? ''}';

MangaPageSource _sourceFor(MangaPage page) =>
    MangaPageSource.from(source: page.source, archiveEntry: page.archiveEntry);

MangaPage _clonePage(MangaPage page) {
  final copy = page.isArchiveEntry
      ? MangaPage.archive(
          source: page.source,
          entry: page.archiveEntry!,
          aspectRatio: page.aspectRatio,
          size: page.size,
          crc32: page.crc32,
        )
      : MangaPage.image(
          source: page.source,
          aspectRatio: page.aspectRatio,
          size: page.size,
        );
  copy
    ..crc32 = page.crc32
    ..contentHash = page.contentHash
    ..alternatives = [
      for (final alternative in page.alternatives)
        MangaPageSource.from(
          source: alternative.source,
          archiveEntry: alternative.archiveEntry,
        ),
    ];
  return copy;
}

void _addAlternative(MangaPage page, MangaPageSource source) {
  final key = _pageVariantKey(source);
  if (key == _primaryVariantKey(page)) return;
  if (page.alternatives.any((item) => _pageVariantKey(item) == key)) return;
  page.alternatives = [...page.alternatives, source];
}

MangaChapter _cloneChapter(MangaChapter chapter) {
  return MangaChapter.from(
      title: chapter.title,
      source: chapter.source,
      isArchive: chapter.isArchive,
      stableKey: chapter.stableKey,
      pages: [for (final page in chapter.pages) _clonePage(page)],
    )
    ..contentHash = chapter.contentHash
    ..sizeSignature = chapter.sizeSignature
    ..fastHash = chapter.fastHash
    ..sourceStamp = chapter.sourceStamp
    ..duplicateGroup = chapter.duplicateGroup
    ..duplicateKeys = [...chapter.duplicateKeys]
    ..mergedSourceKeys = [...chapter.mergedSourceKeys];
}

/// Combines [other] into [target]: matching pages gain alternative sources,
/// extra pages are appended, and every stable source key becomes an alias so
/// saved progress resolves to the assembled chapter.
void mergeChapterInto(MangaChapter target, MangaChapter other) {
  final targetKeys = <String>{
    if (target.stableKey.isNotEmpty) target.stableKey,
    ...target.mergedSourceKeys,
  };
  final otherKeys = <String>{
    if (other.stableKey.isNotEmpty) other.stableKey,
    ...other.mergedSourceKeys,
  };
  target.mergedSourceKeys = <String>{...targetKeys, ...otherKeys}.toList();

  final pages = [...target.pages];
  for (final otherPage in other.pages) {
    var matched = false;
    for (final page in pages) {
      final sameHash =
          page.contentHash.isNotEmpty &&
          otherPage.contentHash.isNotEmpty &&
          page.contentHash == otherPage.contentHash;
      if (!sameHash) continue;
      matched = true;
      _addAlternative(
        page,
        MangaPageSource.from(
          source: otherPage.source,
          archiveEntry: otherPage.archiveEntry,
        ),
      );
      for (final alternative in otherPage.alternatives) {
        _addAlternative(page, alternative);
      }
      break;
    }
    if (!matched && otherPage.contentHash.isNotEmpty) {
      final clone = _clonePage(otherPage);
      _addAlternative(clone, _sourceFor(otherPage));
      pages.add(clone);
    } else if (!matched) {
      // No hashes (legacy fixtures): match by page index when counts agree.
      final index = other.pages.indexOf(otherPage);
      if (index >= 0 && index < pages.length) {
        _addAlternative(
          pages[index],
          MangaPageSource.from(
            source: otherPage.source,
            archiveEntry: otherPage.archiveEntry,
          ),
        );
      }
    }
  }
  target.pages = pages;
  target.duplicateKeys = [];
}

void mergeTitleInto(Manga target, Manga other) {
  target.customCollections = {
    ...target.customCollections,
    ...other.customCollections,
  }.toList();
  final primaryCompletion = target.completedAt;
  target.readingStatus ??= other.readingStatus;
  final existingKeys = <String>{
    if (target.sourceKey.isNotEmpty) target.sourceKey,
    ...target.mergedSourceKeys,
  };
  final otherKeys = <String>{
    if (other.sourceKey.isNotEmpty) other.sourceKey,
    ...other.mergedSourceKeys,
  };
  target.mergedSourceKeys = <String>{...existingKeys, ...otherKeys}.toList();

  for (final chapter in other.chapters) {
    MangaChapter? match;
    if (chapter.contentHash.isNotEmpty) {
      for (final candidate in target.chapters) {
        if (candidate.contentHash == chapter.contentHash) {
          match = candidate;
          break;
        }
      }
    }
    if (match != null) {
      mergeChapterInto(match, chapter);
    } else {
      target.chapters.add(_cloneChapter(chapter));
    }
  }

  if (!target.hasMetadata && other.hasMetadata) {
    target
      ..description = other.description
      ..genres = [...other.genres]
      ..alternativeTitles = [...other.alternativeTitles]
      ..author = other.author
      ..status = other.status
      ..year = other.year
      ..metadataSource = other.metadataSource
      ..externalId = other.externalId
      ..metadataCoverUrl = other.metadataCoverUrl
      ..metadataCoverCachePath = other.metadataCoverCachePath
      ..metadataUpdatedAt = other.metadataUpdatedAt;
  }

  if ((target.coverCachePath ?? '').trim().isEmpty &&
      (other.coverCachePath ?? '').trim().isNotEmpty) {
    target
      ..coverCachePath = other.coverCachePath
      ..coverSourceKey = other.coverSourceKey;
  }

  final targetProgress = target.hasReadingProgress
      ? target.lastReadAt ?? DateTime.fromMillisecondsSinceEpoch(0)
      : null;
  final otherProgress = other.hasReadingProgress
      ? other.lastReadAt ?? DateTime.fromMillisecondsSinceEpoch(0)
      : null;
  if (otherProgress != null &&
      (targetProgress == null || otherProgress.isAfter(targetProgress))) {
    target
      ..currentChapter = other.currentChapter
      ..currentPage = other.currentPage
      ..currentChapterKey = other.currentChapterKey
      ..completed = other.completed
      ..completedAt = other.completedAt
      ..lastReadAt = other.lastReadAt;
  }
  if (target.readingStatus != null) {
    target.completed = target.readingStatus == MediaStatus.completed;
    target.completedAt = target.completed
        ? primaryCompletion ?? other.completedAt
        : null;
  }
}

int _titleSize(Manga manga) =>
    manga.chapters.fold(0, (total, chapter) => total + chapter.pages.length);

Manga _pickPrimaryTitle(List<Manga> group) {
  final sorted = [...group];
  sorted.sort((a, b) {
    final pages = _titleSize(b).compareTo(_titleSize(a));
    if (pages != 0) return pages;
    final chapters = b.chapters.length.compareTo(a.chapters.length);
    if (chapters != 0) return chapters;
    final assembled = b.mergedSourceKeys.length.compareTo(
      a.mergedSourceKeys.length,
    );
    if (assembled != 0) return assembled;
    final added = a.dateAdded.compareTo(b.dateAdded);
    if (added != 0) return added;
    return compareMangaNames(a.sourceKey, b.sourceKey);
  });
  return sorted.first;
}

Future<String?> _hashCached(
  MangaChapter chapter,
  MangaChapterHasher hashChapter,
) async {
  if (chapter.contentHash.isNotEmpty) return chapter.contentHash;
  return hashChapter(chapter);
}

Set<String> _legacyChapterDecisionKeys(Set<String> groups) {
  final result = <String>{};
  for (final key in groups) {
    if (key.startsWith('chapter:fp:') || key.startsWith('title:')) continue;
    if (key.startsWith('chapter:')) {
      result.add(key);
      final raw = key.substring('chapter:'.length);
      if (raw.isNotEmpty) result.add(raw);
    } else if (!key.contains(':')) {
      result.add(key);
    }
  }
  return result;
}

Set<String> _legacyTitleDecisionKeys(Set<String> groups) => {
  for (final key in groups)
    if (key.startsWith('title:') && !key.startsWith('title:fp:')) key,
};

String _legacyTitleGroupKey(List<Manga> group) {
  Set<String>? shared;
  for (final manga in group) {
    final hashes = {
      for (final chapter in manga.chapters)
        if (chapter.contentHash.isNotEmpty) chapter.contentHash,
    };
    if (shared == null) {
      shared = {...hashes};
    } else {
      shared.retainAll(hashes);
    }
  }
  final sorted = (shared ?? const <String>{}).toList()..sort();
  return 'title:${mangaStableHash(sorted.join(','))}';
}

bool _titleContentHashesOverlapEnough(Manga a, Manga b) {
  final aHashes = {
    for (final chapter in a.chapters)
      if (chapter.contentHash.isNotEmpty) chapter.contentHash,
  };
  final bHashes = {
    for (final chapter in b.chapters)
      if (chapter.contentHash.isNotEmpty) chapter.contentHash,
  };
  if (aHashes.isEmpty || bHashes.isEmpty) return false;
  final shared = aHashes.intersection(bHashes);
  if (shared.isEmpty) return false;
  final smaller = math.min(aHashes.length, bHashes.length);
  return shared.length == smaller || shared.length * 2 >= smaller;
}

bool mangaTitlesContentHashesMatch(Manga a, Manga b) =>
    _titleContentHashesOverlapEnough(a, b);

class _DownloadCopyEntry {
  const _DownloadCopyEntry({
    required this.chapter,
    required this.parent,
    required this.stem,
    required this.extension,
    required this.isCopy,
  });

  final MangaChapter chapter;
  final String parent;
  final String stem;
  final String extension;
  final bool isCopy;

  String get groupKey => '$parent\u0000$stem\u0000$extension';
}

/// Parses a flat archive chapter's raw stable key (`archive:<relativePath>`).
/// Chaptered archives (`archive:path#chapter`) and loose image chapters are
/// not download copies.
_DownloadCopyEntry? _parseDownloadCopy(MangaChapter chapter) {
  if (!chapter.isArchive) return null;
  final stableKey = chapter.stableKey;
  if (!stableKey.startsWith('archive:')) return null;
  final rawPath = stableKey.substring('archive:'.length);
  if (rawPath.isEmpty || rawPath.contains('#')) return null;
  final normalized = rawPath.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  final parent = slash < 0 ? '' : normalized.substring(0, slash);
  final fileName = slash < 0 ? normalized : normalized.substring(slash + 1);
  final dot = fileName.lastIndexOf('.');
  if (dot <= 0 || dot == fileName.length - 1) return null;
  final extension = fileName.substring(dot).toLowerCase();
  final parsed = parseMangaFilename(fileName);
  if (parsed.isDuplicateCopy &&
      !RegExp(r' \([1-9]\d*\)$').hasMatch(parsed.rawTitle)) {
    return null;
  }
  final stem = parsed.copyBase;
  if (stem.trim().isEmpty) return null;
  return _DownloadCopyEntry(
    chapter: chapter,
    parent: parent,
    stem: stem,
    extension: extension,
    isCopy: parsed.isDuplicateCopy,
  );
}

bool _sameOrderedPageHashes(MangaChapter a, MangaChapter b) {
  if (a.pages.isEmpty || a.pages.length != b.pages.length) return false;
  for (var i = 0; i < a.pages.length; i++) {
    final aHash = a.pages[i].contentHash;
    final bHash = b.pages[i].contentHash;
    if (aHash.isEmpty || bHash.isEmpty || aHash != bHash) return false;
  }
  return true;
}

/// Combines verified download copies by page position so repeated pages keep
/// distinct alternatives and no pages are appended or duplicated.
void _mergeDownloadCopyInto(MangaChapter target, MangaChapter other) {
  final targetKeys = <String>{
    if (target.stableKey.isNotEmpty) target.stableKey,
    ...target.mergedSourceKeys,
  };
  final otherKeys = <String>{
    if (other.stableKey.isNotEmpty) other.stableKey,
    ...other.mergedSourceKeys,
  };
  final alignedByPosition =
      target.pages.length == other.pages.length &&
      (_sameOrderedPageHashes(target, other) ||
          (target.contentHash.isNotEmpty &&
              target.contentHash == other.contentHash));
  if (!alignedByPosition) {
    mergeChapterInto(target, other);
    return;
  }
  target.mergedSourceKeys = <String>{...targetKeys, ...otherKeys}.toList();
  for (var i = 0; i < target.pages.length; i++) {
    final page = target.pages[i];
    final otherPage = other.pages[i];
    _addAlternative(page, _sourceFor(otherPage));
    for (final alternative in otherPage.alternatives) {
      _addAlternative(page, alternative);
    }
  }
  target.duplicateKeys = [];
}

/// Collapses only sibling flat archive download copies that share parent,
/// raw stem (ignoring a trailing `(1)`/`(2)` suffix), and extension, and only
/// when full content hashes confirm equality. The original archive (or the
/// first sorted copy when no original exists) stays primary.
Future<void> _collapseDownloadCopies(
  Manga manga,
  MangaChapterHasher hashChapter,
  Set<String> knownMismatches,
  Set<String> newMismatches,
) async {
  final groups = <String, List<_DownloadCopyEntry>>{};
  for (final chapter in manga.chapters) {
    final entry = _parseDownloadCopy(chapter);
    if (entry == null) continue;
    groups.putIfAbsent(entry.groupKey, () => []).add(entry);
  }
  if (groups.isEmpty) return;

  final remove = <MangaChapter>{};
  for (final entries in groups.values) {
    if (entries.length < 2) continue;
    if (!entries.any((entry) => entry.isCopy)) continue;
    entries.sort((a, b) {
      if (a.isCopy != b.isCopy) return a.isCopy ? 1 : -1;
      return compareMangaNames(a.chapter.stableKey, b.chapter.stableKey);
    });

    final hashes = <MangaChapter, String?>{};
    Future<String?> hashOf(MangaChapter chapter) async {
      if (hashes.containsKey(chapter)) return hashes[chapter];
      final hash = await _hashCached(chapter, hashChapter);
      hashes[chapter] = hash;
      return hash;
    }

    final representatives = <_DownloadCopyEntry>[entries.first];
    for (final copy in entries.skip(1)) {
      final other = copy.chapter;
      var merged = false;
      for (final representative in representatives) {
        final target = representative.chapter;
        if (target.pages.length != other.pages.length) continue;
        if (!mangaChapterFingerprintsMatch(target, other)) continue;
        final mismatchKey = mangaChapterMismatchKey(target, other);
        if (knownMismatches.contains(mismatchKey)) continue;
        final targetHash = await hashOf(target);
        final otherHash = await hashOf(other);
        if (targetHash != null &&
            otherHash != null &&
            targetHash.isNotEmpty &&
            otherHash.isNotEmpty) {
          if (targetHash == otherHash) {
            _mergeDownloadCopyInto(target, other);
            target
              ..duplicateGroup = ''
              ..duplicateKeys = [];
            remove.add(other);
            merged = true;
            break;
          }
          if (knownMismatches.add(mismatchKey)) {
            newMismatches.add(mismatchKey);
          }
        }
      }
      if (!merged) representatives.add(copy);
    }
  }

  if (remove.isNotEmpty) {
    manga.chapters = [
      for (final chapter in manga.chapters)
        if (!remove.contains(chapter)) chapter,
    ];
  }
}

/// Resolves ignore-list entries, marks fingerprint-compatible duplicates as
/// possible duplicates, and only merges after full content hashes match.
Future<MangaDuplicateResolution> resolveMangaDuplicatesAsync(
  List<Manga> mangas,
  MangaScanOptions options, {
  required MangaChapterHasher hashChapter,
  Set<String> knownMismatches = const {},
}) async {
  final known = <String>{...options.hashMismatches, ...knownMismatches};
  final newMismatches = <String>{};
  final migrations = <String, String>{};

  final list = <Manga>[];
  for (final manga in mangas) {
    if (_isIgnoredTitle(manga, options.ignoredTitleKeys)) continue;
    final keptChapters = <MangaChapter>[];
    for (final chapter in manga.chapters) {
      if (_isIgnoredChapter(manga, chapter, options.ignoredChapterKeys)) {
        continue;
      }
      keptChapters.add(chapter);
    }
    manga.chapters = keptChapters;
    if (manga.chapters.isEmpty) continue;
    manga
      ..duplicateGroup = ''
      ..duplicateSourceKeys = [];
    for (final chapter in manga.chapters) {
      chapter
        ..duplicateGroup = ''
        ..duplicateKeys = [];
    }
    list.add(manga);
  }

  final legacyChapterKeys = _legacyChapterDecisionKeys(options.mergedGroups);

  // Chapter-level candidates and confirmed merges within each title.
  for (final manga in list) {
    if (options.collapseDownloadCopies) {
      await _collapseDownloadCopies(manga, hashChapter, known, newMismatches);
    }
    final buckets = <String, List<MangaChapter>>{};
    for (final chapter in manga.chapters) {
      final signature = chapter.sizeSignature;
      if (signature == null) continue;
      buckets.putIfAbsent(signature, () => []).add(chapter);
    }
    final remove = <MangaChapter>{};
    final mergedTargets = <MangaChapter>{};

    for (final entry in buckets.entries) {
      final bucket = entry.value;
      if (bucket.length < 2) continue;
      final groupKey = mangaChapterFingerprintGroup(entry.key);

      bool pairIsCandidate(MangaChapter a, MangaChapter b) {
        if (identical(a, b)) return false;
        if (!mangaChapterFingerprintsMatch(a, b)) return false;
        return !known.contains(mangaChapterMismatchKey(a, b));
      }

      final candidatePairs = <(MangaChapter, MangaChapter)>[];
      for (var i = 0; i < bucket.length; i++) {
        for (var j = i + 1; j < bucket.length; j++) {
          if (pairIsCandidate(bucket[i], bucket[j])) {
            candidatePairs.add((bucket[i], bucket[j]));
          }
        }
      }
      if (candidatePairs.isEmpty) continue;

      var shouldMerge =
          options.autoMerge ||
          options.mergedGroups.contains(groupKey) ||
          options.mergedGroups.contains(entry.key);
      final hashes = <MangaChapter, String?>{};

      if (!shouldMerge && legacyChapterKeys.isNotEmpty) {
        final involved = <MangaChapter>{
          for (final pair in candidatePairs) ...[pair.$1, pair.$2],
        };
        for (final chapter in involved) {
          hashes[chapter] = await _hashCached(chapter, hashChapter);
        }
        for (final chapter in involved) {
          final hash = hashes[chapter];
          if (hash == null || hash.isEmpty) continue;
          for (final legacyKey in ['chapter:$hash', hash]) {
            if (options.mergedGroups.contains(legacyKey)) {
              shouldMerge = true;
              migrations[legacyKey] = groupKey;
            }
          }
        }
      }

      if (!shouldMerge) {
        final partners = <MangaChapter, Set<String>>{};
        for (final pair in candidatePairs) {
          partners.putIfAbsent(pair.$1, () => {}).add(pair.$2.stableKey);
          partners.putIfAbsent(pair.$2, () => {}).add(pair.$1.stableKey);
        }
        for (final chapter in bucket) {
          final keys = partners[chapter];
          if (keys == null || keys.isEmpty) continue;
          chapter
            ..duplicateGroup = groupKey
            ..duplicateKeys = (keys.toList()..sort(compareMangaNames));
        }
        continue;
      }

      final involved = <MangaChapter>{
        for (final pair in candidatePairs) ...[pair.$1, pair.$2],
      };
      for (final chapter in involved) {
        hashes[chapter] ??= await _hashCached(chapter, hashChapter);
      }

      final viablePairs = <(MangaChapter, MangaChapter)>[];
      final confirmedEdges = <(MangaChapter, MangaChapter)>[];
      for (final pair in candidatePairs) {
        final hashA = hashes[pair.$1];
        final hashB = hashes[pair.$2];
        if (hashA == null || hashB == null || hashA.isEmpty || hashB.isEmpty) {
          viablePairs.add(pair);
          continue;
        }
        if (hashA == hashB) {
          confirmedEdges.add(pair);
        } else {
          final mismatchKey = mangaChapterMismatchKey(pair.$1, pair.$2);
          if (known.add(mismatchKey)) {
            newMismatches.add(mismatchKey);
          }
        }
      }

      if (confirmedEdges.isNotEmpty) {
        final parent = <MangaChapter, MangaChapter>{};
        MangaChapter find(MangaChapter chapter) {
          final current = parent[chapter] ?? chapter;
          if (identical(current, chapter)) return chapter;
          final root = find(current);
          parent[chapter] = root;
          return root;
        }

        for (final pair in confirmedEdges) {
          final rootA = find(pair.$1);
          final rootB = find(pair.$2);
          if (!identical(rootA, rootB)) parent[rootB] = rootA;
        }

        final components = <MangaChapter, List<MangaChapter>>{};
        final confirmedChapters = <MangaChapter>{
          for (final pair in confirmedEdges) ...[pair.$1, pair.$2],
        };
        for (final chapter in bucket) {
          if (!confirmedChapters.contains(chapter)) continue;
          components.putIfAbsent(find(chapter), () => []).add(chapter);
        }
        for (final component in components.values) {
          if (component.length < 2) continue;
          final ordered = [
            for (final chapter in bucket)
              if (component.contains(chapter)) chapter,
          ];
          final target = ordered.first;
          for (final other in ordered.skip(1)) {
            mergeChapterInto(target, other);
            remove.add(other);
          }
          target
            ..duplicateGroup = groupKey
            ..duplicateKeys = [];
          mergedTargets.add(target);
        }
      }

      final partnerMap = <MangaChapter, Set<String>>{};
      for (final pair in viablePairs) {
        if (remove.contains(pair.$1) || remove.contains(pair.$2)) continue;
        if (mergedTargets.contains(pair.$1) ||
            mergedTargets.contains(pair.$2)) {
          continue;
        }
        partnerMap.putIfAbsent(pair.$1, () => {}).add(pair.$2.stableKey);
        partnerMap.putIfAbsent(pair.$2, () => {}).add(pair.$1.stableKey);
      }
      for (final chapter in bucket) {
        if (remove.contains(chapter) || mergedTargets.contains(chapter)) {
          continue;
        }
        chapter
          ..duplicateGroup = ''
          ..duplicateKeys = [];
        final keys = partnerMap[chapter];
        if (keys != null && keys.isNotEmpty) {
          chapter
            ..duplicateGroup = groupKey
            ..duplicateKeys = (keys.toList()..sort(compareMangaNames));
        }
      }
    }

    if (remove.isNotEmpty) {
      manga.chapters = [
        for (final chapter in manga.chapters)
          if (!remove.contains(chapter)) chapter,
      ];
    }
  }

  // Title-level candidates across the whole snapshot (all saved roots).
  final legacyTitleKeys = _legacyTitleDecisionKeys(options.mergedGroups);
  final visited = <int>{};
  final mergedAway = <Manga>{};
  final titleTokens = <Set<String>>[];
  final tokenIndex = <String, List<int>>{};
  for (var index = 0; index < list.length; index++) {
    final tokens = <String>{};
    for (final chapter in list[index].chapters) {
      final signature = chapter.sizeSignature;
      if (signature == null) continue;
      tokens.add('s:$signature');
      if (chapter.fastHash != null) tokens.add('f:${chapter.fastHash}');
    }
    titleTokens.add(tokens);
    for (final token in tokens) {
      tokenIndex.putIfAbsent(token, () => []).add(index);
    }
  }

  for (var i = 0; i < list.length; i++) {
    if (visited.contains(i)) continue;
    final groupIndices = <int>[i];
    visited.add(i);
    final candidateIndices = <int>{};
    for (final token in titleTokens[i]) {
      candidateIndices.addAll(tokenIndex[token]!);
    }
    final candidates =
        candidateIndices
            .where((index) => index > i && !visited.contains(index))
            .toList()
          ..sort();
    for (final j in candidates) {
      if (visited.contains(j)) continue;
      if (mangaTitlesMatchByFingerprint(
        list[i],
        list[j],
        knownMismatches: known,
      )) {
        groupIndices.add(j);
        visited.add(j);
      }
    }
    if (groupIndices.length < 2) continue;
    final groupMangas = [for (final index in groupIndices) list[index]];
    final groupKey = mangaTitleFingerprintGroup(
      groupMangas,
      knownMismatches: known,
    );

    var shouldMerge =
        options.autoMerge ||
        options.mergedGroups.contains(groupKey) ||
        options.mergedGroups.contains('title-duplicate:$groupKey');

    Future<void> hashAllChapters() async {
      for (final manga in groupMangas) {
        for (final chapter in manga.chapters) {
          await _hashCached(chapter, hashChapter);
        }
      }
    }

    if (!shouldMerge && legacyTitleKeys.isNotEmpty) {
      await hashAllChapters();
      final legacyKey = _legacyTitleGroupKey(groupMangas);
      for (final candidate in [legacyKey, 'title-duplicate:$legacyKey']) {
        if (options.mergedGroups.contains(candidate)) {
          shouldMerge = true;
          migrations[candidate] = groupKey;
        }
      }
    }

    if (!shouldMerge) {
      for (final manga in groupMangas) {
        manga
          ..duplicateGroup = groupKey
          ..duplicateSourceKeys = ([
            for (final other in groupMangas)
              if (!identical(other, manga)) other.sourceKey,
          ]..sort(compareMangaNames));
      }
      continue;
    }

    await hashAllChapters();

    var hadHashFailure = false;
    for (final manga in groupMangas) {
      for (final chapter in manga.chapters) {
        if (chapter.contentHash.isEmpty) hadHashFailure = true;
      }
    }

    // Remember chapter-level fingerprint pairs whose full hashes differ.
    for (var a = 0; a < groupMangas.length; a++) {
      for (var b = a + 1; b < groupMangas.length; b++) {
        final mangaA = groupMangas[a];
        final mangaB = groupMangas[b];
        for (final chapterA in mangaA.chapters) {
          for (final chapterB in mangaB.chapters) {
            if (!mangaChapterFingerprintsMatch(chapterA, chapterB)) continue;
            final hashA = chapterA.contentHash;
            final hashB = chapterB.contentHash;
            if (hashA.isEmpty || hashB.isEmpty || hashA == hashB) continue;
            final mismatchKey = mangaChapterMismatchKey(chapterA, chapterB);
            if (known.add(mismatchKey)) {
              newMismatches.add(mismatchKey);
            }
          }
        }
      }
    }

    if (hadHashFailure) {
      // Unavailable file/source: keep possible-duplicate markers, do not merge.
      for (final manga in groupMangas) {
        manga
          ..duplicateGroup = groupKey
          ..duplicateSourceKeys = ([
            for (final other in groupMangas)
              if (!identical(other, manga)) other.sourceKey,
          ]..sort(compareMangaNames));
      }
      continue;
    }

    // Only merge titles whose full content hashes satisfy the same overlap
    // threshold as before.
    final groupParent = <int, int>{};
    int findIndex(int index) {
      final current = groupParent[index] ?? index;
      if (current == index) return index;
      final root = findIndex(current);
      groupParent[index] = root;
      return root;
    }

    for (var a = 0; a < groupMangas.length; a++) {
      for (var b = a + 1; b < groupMangas.length; b++) {
        if (!_titleContentHashesOverlapEnough(groupMangas[a], groupMangas[b])) {
          continue;
        }
        final rootA = findIndex(a);
        final rootB = findIndex(b);
        if (rootA != rootB) groupParent[rootB] = rootA;
      }
    }

    final components = <int, List<Manga>>{};
    for (var index = 0; index < groupMangas.length; index++) {
      components
          .putIfAbsent(findIndex(index), () => [])
          .add(groupMangas[index]);
    }
    final mergedInGroup = <Manga>{};
    for (final component in components.values) {
      if (component.length < 2) continue;
      final primary = _pickPrimaryTitle(component);
      primary
        ..duplicateGroup = groupKey
        ..duplicateSourceKeys = [];
      for (final other in component) {
        if (identical(other, primary)) continue;
        mergeTitleInto(primary, other);
        mergedAway.add(other);
        mergedInGroup.add(other);
      }
    }

    for (final manga in groupMangas) {
      if (mergedAway.contains(manga) || mergedInGroup.contains(manga)) continue;
      final stillCandidate = groupMangas.any(
        (other) =>
            !identical(other, manga) &&
            !mergedAway.contains(other) &&
            mangaTitlesMatchByFingerprint(manga, other, knownMismatches: known),
      );
      if (!stillCandidate) {
        manga
          ..duplicateGroup = ''
          ..duplicateSourceKeys = [];
      } else if (manga.duplicateSourceKeys.isEmpty) {
        manga
          ..duplicateGroup = groupKey
          ..duplicateSourceKeys = ([
            for (final other in groupMangas)
              if (!identical(other, manga) && !mergedAway.contains(other))
                other.sourceKey,
          ]..sort(compareMangaNames));
      }
    }
  }

  if (mergedAway.isNotEmpty) {
    list.removeWhere(mergedAway.contains);
  }
  list.sort((a, b) {
    final byTitle = compareMangaNames(a.title, b.title);
    return byTitle != 0 ? byTitle : compareMangaNames(a.sourceKey, b.sourceKey);
  });

  return MangaDuplicateResolution(
    mangas: list,
    newMismatches: newMismatches,
    decisionMigrations: migrations,
  );
}

/// Synchronous candidate-only compatibility entry point. Formatting callers
/// use [resolveMangaDuplicatesAsync] so full hashes can be verified lazily.
List<Manga> resolveMangaDuplicates(
  List<Manga> mangas,
  MangaScanOptions options,
) {
  final list = <Manga>[];
  for (final manga in mangas) {
    if (_isIgnoredTitle(manga, options.ignoredTitleKeys)) continue;
    manga.chapters = [
      for (final chapter in manga.chapters)
        if (!_isIgnoredChapter(manga, chapter, options.ignoredChapterKeys))
          chapter,
    ];
    if (manga.chapters.isEmpty) continue;
    manga
      ..duplicateGroup = ''
      ..duplicateSourceKeys = [];
    for (final chapter in manga.chapters) {
      chapter
        ..duplicateGroup = ''
        ..duplicateKeys = [];
    }
    list.add(manga);
  }
  for (final manga in list) {
    final buckets = <String, List<MangaChapter>>{};
    for (final chapter in manga.chapters) {
      final signature = chapter.sizeSignature;
      if (signature == null) continue;
      buckets.putIfAbsent(signature, () => []).add(chapter);
    }
    for (final entry in buckets.entries) {
      final bucket = entry.value;
      if (bucket.length < 2) continue;
      final groupKey = mangaChapterFingerprintGroup(entry.key);
      final partners = <MangaChapter, Set<String>>{};
      for (var i = 0; i < bucket.length; i++) {
        for (var j = i + 1; j < bucket.length; j++) {
          if (!mangaChapterFingerprintsMatch(bucket[i], bucket[j])) continue;
          partners.putIfAbsent(bucket[i], () => {}).add(bucket[j].stableKey);
          partners.putIfAbsent(bucket[j], () => {}).add(bucket[i].stableKey);
        }
      }
      for (final chapter in bucket) {
        final keys = partners[chapter];
        if (keys == null || keys.isEmpty) continue;
        chapter
          ..duplicateGroup = groupKey
          ..duplicateKeys = (keys.toList()..sort(compareMangaNames));
      }
    }
  }
  final visited = <int>{};
  for (var i = 0; i < list.length; i++) {
    if (visited.contains(i)) continue;
    final groupIndices = <int>[i];
    visited.add(i);
    for (var j = i + 1; j < list.length; j++) {
      if (visited.contains(j)) continue;
      if (mangaTitlesMatchByFingerprint(list[i], list[j])) {
        groupIndices.add(j);
        visited.add(j);
      }
    }
    if (groupIndices.length < 2) continue;
    final groupMangas = [for (final index in groupIndices) list[index]];
    final groupKey = mangaTitleFingerprintGroup(groupMangas);
    for (final manga in groupMangas) {
      manga
        ..duplicateGroup = groupKey
        ..duplicateSourceKeys = ([
          for (final other in groupMangas)
            if (!identical(other, manga)) other.sourceKey,
        ]..sort(compareMangaNames));
    }
  }
  list.sort((a, b) {
    final byTitle = compareMangaNames(a.title, b.title);
    return byTitle != 0 ? byTitle : compareMangaNames(a.sourceKey, b.sourceKey);
  });
  return list;
}
