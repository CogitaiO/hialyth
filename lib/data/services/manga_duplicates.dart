import 'dart:math' as math;

import '../../domain/manga.dart';
import 'manga_archive_types.dart';
import 'manga_content_hash.dart';
import 'manga_fingerprints.dart';

/// Options supplied by the indexer to the scanner. All defaults keep complete
/// raw scans (no auto-merge, nothing ignored).
class MangaScanOptions {
  const MangaScanOptions({
    this.autoMerge = false,
    this.ignoredTitleKeys = const {},
    this.ignoredChapterKeys = const {},
    this.mergedGroups = const {},
    this.hashMismatches = const {},
  });

  final bool autoMerge;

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

bool _isIgnoredTitle(Manga manga, Set<String> keys) {
  if (keys.isEmpty) return false;
  return keys.contains(manga.sourceKey) ||
      keys.contains(mangaTitleIgnoreKey(manga.sourceKey));
}

bool _isIgnoredChapter(Manga manga, MangaChapter chapter, Set<String> keys) {
  if (keys.isEmpty) return false;
  return keys.contains(
        mangaChapterIgnoreKey(manga.sourceKey, chapter.stableKey),
      ) ||
      keys.contains(chapter.stableKey);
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

  for (var i = 0; i < list.length; i++) {
    if (visited.contains(i)) continue;
    final groupIndices = <int>[i];
    visited.add(i);
    for (var j = i + 1; j < list.length; j++) {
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
