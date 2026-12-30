import 'dart:io';

import 'package:isar_community/isar.dart';

import '../../domain/manga.dart';
import '../../domain/media_status.dart';
import '../services/manga_archive_types.dart';
import '../services/manga_content_hash.dart';
import '../services/manga_cover_cache.dart';
import '../services/manga_duplicates.dart';
import '../services/manga_fingerprints.dart';

/// Per-Isar mutation epoch for optimistic snapshot validation. All repository
/// write transactions in this isolate bump it before commit. This protocol
/// assumes writes go through `MangaRepository`; direct Isar writes bypass it.
final Expando<int> _mutationEpochs = Expando<int>(
  'mangaRepositoryMutationEpoch',
);

class _PageIdentityMatch {
  const _PageIdentityMatch(this.match, {this.ambiguous = false});

  final ({int chapter, int page})? match;
  final bool ambiguous;
}

class MangaProgress {
  const MangaProgress({
    this.chapterKey = '',
    required this.chapter,
    required this.page,
    this.completed = false,
    this.unresolved = false,
  });

  /// Stable chapter key when available. Empty for legacy index progress.
  final String chapterKey;

  /// Resolved chapter index, or the legacy index when [chapterKey] is empty or
  /// unresolved.
  final int chapter;
  final int page;
  final bool completed;
  final bool unresolved;

  @override
  bool operator ==(Object other) =>
      other is MangaProgress &&
      other.chapterKey == chapterKey &&
      other.chapter == chapter &&
      other.page == page &&
      other.completed == completed &&
      other.unresolved == unresolved;

  @override
  int get hashCode =>
      Object.hash(chapterKey, chapter, page, completed, unresolved);

  @override
  String toString() =>
      'MangaProgress($chapterKey:$chapter:$page, completed=$completed, '
      'unresolved=$unresolved)';
}

class MangaRepository {
  MangaRepository(this.db);

  final Isar db;

  int _mutationEpoch() => _mutationEpochs[db] ?? 0;

  void _markMutated() {
    _mutationEpochs[db] = _mutationEpoch() + 1;
  }

  Future<T> _writeTxn<T>(Future<T> Function() action) => db.writeTxn(() async {
    final result = await action();
    _markMutated();
    return result;
  });

  static MangaProgress clampProgress(
    List<MangaChapter> chapters,
    int chapter,
    int page,
  ) {
    if (chapters.isEmpty) return const MangaProgress(chapter: 0, page: 0);
    final safeChapter = chapter.clamp(0, chapters.length - 1);
    final pages = chapters[safeChapter].pages;
    final safePage = pages.isEmpty ? 0 : page.clamp(0, pages.length - 1);
    return MangaProgress(chapter: safeChapter, page: safePage);
  }

  static MangaProgress progressFor(Manga manga) {
    final key = manga.currentChapterKey;
    if (key.isNotEmpty) {
      final index = manga.chapterIndexByKey(key);
      if (index != null) {
        final pages = manga.chapters[index].pages;
        final page = pages.isEmpty
            ? 0
            : manga.currentPage.clamp(0, pages.length - 1);
        return MangaProgress(
          chapterKey: key,
          chapter: index,
          page: page,
          completed: manga.completed,
        );
      }
      return MangaProgress(
        chapterKey: key,
        chapter: manga.chapters.isEmpty
            ? 0
            : manga.currentChapter.clamp(0, manga.chapters.length - 1),
        page: manga.currentPage < 0 ? 0 : manga.currentPage,
        completed: manga.completed,
        unresolved: manga.hasReadingProgress,
      );
    }
    final index = manga.clampedChapter;
    return MangaProgress(
      chapter: index,
      page: manga.clampedPage,
      completed: manga.completed,
    );
  }

  static String normalizeRoot(String path) {
    if (Uri.tryParse(path)?.scheme == 'content') return path;
    final normalized = Directory(path).absolute.uri
        .normalizePath()
        .toFilePath();
    return normalized == Platform.pathSeparator ||
            RegExp(r'^[A-Za-z]:[/\\]$').hasMatch(normalized)
        ? normalized
        : normalized.replaceFirst(RegExp(r'[/\\]+$'), '');
  }

  Stream<List<Manga>> watchLibrary() =>
      db.mangas.where().watch(fireImmediately: true).map(_sorted);

  Stream<Manga?> watchMangaById(Id id) =>
      db.mangas.watchObject(id, fireImmediately: true);

  Future<List<Manga>> getAllMangas() async =>
      _sorted(await db.mangas.where().findAll());

  Future<Set<String>> manualCoverPaths() async {
    final paths = await db.mangas
        .filter()
        .coverSourceKeyEqualTo('manual')
        .or()
        .coverSourceKeyStartsWith('manual:')
        .coverCachePathProperty()
        .findAll();
    return paths.whereType<String>().toSet();
  }

  Future<Manga?> getMangaById(Id id) => db.mangas.get(id);

  Future<Manga?> getMangaBySourceKey(String sourceKey) =>
      db.mangas.filter().sourceKeyEqualTo(sourceKey).findFirst();

  Future<MangaProgress?> getProgress(Id id) async {
    final manga = await db.mangas.get(id);
    if (manga == null) return null;
    return progressFor(manga);
  }

  List<Manga> _sorted(List<Manga> mangas) =>
      List<Manga>.from(mangas)
        ..sort((a, b) => compareMangaNames(a.title, b.title));

  static const String _seriesMarker = '::series:';
  static const String _comicInfoSource = 'ComicInfo';

  static String _seriesBaseKey(String key) {
    final index = key.indexOf(_seriesMarker);
    return index < 0 ? key : key.substring(0, index);
  }

  static String? _seriesSuffix(String key) {
    final index = key.indexOf(_seriesMarker);
    if (index < 0) return null;
    return key.substring(index + _seriesMarker.length);
  }

  static String _normalizeLabel(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9а-яё]+', caseSensitive: false), ' ')
      .trim();

  static Set<String> _recordAliasKeys(Manga manga) => {
    if (manga.sourceKey.isNotEmpty) manga.sourceKey,
    for (final key in manga.mergedSourceKeys)
      if (key.isNotEmpty) key,
  };

  static Set<String> _chapterAliasKeys(MangaChapter chapter) => {
    if (chapter.stableKey.isNotEmpty) chapter.stableKey,
    for (final key in chapter.mergedSourceKeys)
      if (key.isNotEmpty) key,
    for (final key in chapter.duplicateKeys)
      if (key.isNotEmpty) key,
  };

  static Set<String> _chapterPrimaryKeys(Manga manga) => {
    for (final chapter in manga.chapters)
      if (chapter.stableKey.isNotEmpty) chapter.stableKey,
  };

  static bool _sameSourceFamily(Manga previous, Manga incoming) {
    final incomingKey = incoming.sourceKey;
    if (incomingKey.isEmpty) return false;
    final incomingBase = _seriesBaseKey(incomingKey);
    for (final alias in _recordAliasKeys(previous)) {
      if (alias == incomingKey) return true;
      if (_seriesBaseKey(alias) == incomingBase) return true;
    }
    return false;
  }

  static int _chapterOverlap(Manga previous, Manga incoming) {
    final previousKeys = <String>{
      for (final chapter in previous.chapters) ..._chapterAliasKeys(chapter),
    };
    if (previousKeys.isEmpty) return 0;
    var overlap = 0;
    for (final chapter in incoming.chapters) {
      if (_chapterAliasKeys(chapter).any(previousKeys.contains)) overlap++;
    }
    return overlap;
  }

  static int _progressMatchScore(Manga previous, Manga incoming) {
    if (previous.currentChapterKey.isEmpty &&
        !previous.hasReadingProgress &&
        previous.currentChapter <= 0) {
      return 0;
    }
    final oldKey = previous.currentChapterKey;
    final resolvedOld = oldKey.isEmpty
        ? null
        : previous.chapterIndexByKey(oldKey);
    final oldChapter = _chapterForOldProgress(previous);
    final candidateKeys = <String>{};
    if (oldKey.isNotEmpty) candidateKeys.add(oldKey);
    final canUseOldChapter =
        oldKey.isEmpty || resolvedOld != null || oldChapter == null;
    if (oldChapter != null && canUseOldChapter) {
      candidateKeys.addAll(_chapterAliasKeys(oldChapter));
    }
    if (candidateKeys.isEmpty) return 0;
    for (final chapter in incoming.chapters) {
      if (_chapterAliasKeys(chapter).any(candidateKeys.contains)) return 2;
    }
    if (oldChapter != null && previous.hasReadingProgress) {
      if (_matchChapterByIdentity(oldChapter, incoming.chapters) != null) {
        return 1;
      }
    }
    return 0;
  }

  static bool _titlesOrSeriesMatch(Manga previous, Manga incoming) {
    final previousTitle = _normalizeLabel(previous.title);
    final incomingTitle = _normalizeLabel(incoming.title);
    if (previousTitle.isNotEmpty && previousTitle == incomingTitle) return true;
    final previousSeries = _seriesSuffix(previous.sourceKey);
    final incomingSeries = _seriesSuffix(incoming.sourceKey);
    final previousSeriesLabel = previousSeries == null
        ? ''
        : _normalizeLabel(previousSeries);
    final incomingSeriesLabel = incomingSeries == null
        ? ''
        : _normalizeLabel(incomingSeries);
    if (incomingSeriesLabel.isNotEmpty &&
        previousTitle == incomingSeriesLabel) {
      return true;
    }
    if (previousSeriesLabel.isNotEmpty &&
        incomingTitle == previousSeriesLabel) {
      return true;
    }
    return previousSeriesLabel.isNotEmpty &&
        previousSeriesLabel == incomingSeriesLabel;
  }

  static bool _previousChaptersContained(Manga previous, Manga incoming) {
    final previousKeys = _chapterPrimaryKeys(previous);
    if (previousKeys.isEmpty) return false;
    final incomingKeys = <String>{
      for (final chapter in incoming.chapters) ..._chapterAliasKeys(chapter),
    };
    return previousKeys.every(incomingKeys.contains);
  }

  static int? _migrationScore(Manga previous, Manga incoming) {
    if (!_sameSourceFamily(previous, incoming)) return null;
    final overlap = _chapterOverlap(previous, incoming);
    final progress = _progressMatchScore(previous, incoming);
    if (progress > 0) return 100000 + progress * 10000 + overlap;
    if (_recordAliasKeys(previous).contains(incoming.sourceKey)) {
      return 80000 + overlap;
    }
    final previousChapters = _chapterPrimaryKeys(previous);
    final incomingChapters = _chapterPrimaryKeys(incoming);
    if (previousChapters.isNotEmpty &&
        previousChapters.length == incomingChapters.length &&
        previousChapters.every(incomingChapters.contains)) {
      return 70000 + overlap;
    }
    if (_titlesOrSeriesMatch(previous, incoming)) return 60000 + overlap;
    if (_seriesSuffix(previous.sourceKey) != null &&
        _seriesSuffix(incoming.sourceKey) != null &&
        _previousChaptersContained(previous, incoming)) {
      return 50000 + overlap;
    }
    return null;
  }

  /// Maps each incoming record key to the previous record that owns its
  /// reading identity: exact keys always win, then progress/chapter matches
  /// inside one raw/series source family. Each previous record and id is
  /// claimed at most once so progress, metadata and completion never leak to
  /// a different series when a raw folder splits or series regroup.
  static Map<String, Manga> _mapPreviousByIncoming(
    List<Manga> existing,
    List<Manga> scanned,
    String normalizedRoot,
  ) {
    final rootRecords = [
      for (final manga in existing)
        if (normalizeRoot(manga.rootPath) == normalizedRoot) manga,
    ];
    final byKey = <String, Manga>{};
    for (final manga in rootRecords) {
      if (manga.sourceKey.isEmpty) continue;
      byKey.putIfAbsent(manga.sourceKey, () => manga);
    }
    final incomingByKey = <String, Manga>{};
    for (final manga in scanned) {
      if (manga.sourceKey.isEmpty) continue;
      incomingByKey.putIfAbsent(manga.sourceKey, () => manga);
    }
    final result = <String, Manga>{};
    final claimedPreviousIds = <int>{};
    for (final key in incomingByKey.keys) {
      final exact = byKey[key];
      if (exact == null) continue;
      result[key] = exact;
      claimedPreviousIds.add(exact.id);
    }
    final edges =
        <({String incomingKey, Manga previous, int score, String prevKey})>[];
    for (final entry in incomingByKey.entries) {
      if (result.containsKey(entry.key)) continue;
      for (final previous in rootRecords) {
        if (claimedPreviousIds.contains(previous.id)) continue;
        final score = _migrationScore(previous, entry.value);
        if (score == null) continue;
        edges.add((
          incomingKey: entry.key,
          previous: previous,
          score: score,
          prevKey: previous.sourceKey,
        ));
      }
    }
    edges.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byIncoming = a.incomingKey.compareTo(b.incomingKey);
      if (byIncoming != 0) return byIncoming;
      return a.prevKey.compareTo(b.prevKey);
    });
    for (final edge in edges) {
      if (result.containsKey(edge.incomingKey)) continue;
      if (claimedPreviousIds.contains(edge.previous.id)) continue;
      result[edge.incomingKey] = edge.previous;
      claimedPreviousIds.add(edge.previous.id);
    }
    return result;
  }

  static Manga _copyIncoming(Manga incoming, {Id? id}) => Manga()
    ..id = id ?? Isar.autoIncrement
    ..sourceKey = incoming.sourceKey
    ..title = incoming.title
    ..rootPath = incoming.rootPath
    ..relativePath = incoming.relativePath
    ..folderPath = incoming.folderPath
    ..coverCachePath = incoming.coverCachePath
    ..coverSourceKey = incoming.coverSourceKey
    ..chapters = incoming.chapters
    ..currentChapter = incoming.currentChapter
    ..currentPage = incoming.currentPage
    ..currentChapterKey = incoming.currentChapterKey
    ..completed = incoming.completed
    ..completedAt = incoming.completedAt
    ..readingStatus = incoming.readingStatus
    ..customCollections = [...incoming.customCollections]
    ..addedAt = incoming.dateAdded
    ..dateAdded = incoming.dateAdded
    ..lastReadAt = incoming.lastReadAt
    ..description = incoming.description
    ..genres = [...incoming.genres]
    ..alternativeTitles = [...incoming.alternativeTitles]
    ..author = incoming.author
    ..status = incoming.status
    ..year = incoming.year
    ..metadataSource = incoming.metadataSource
    ..externalId = incoming.externalId
    ..metadataCoverUrl = incoming.metadataCoverUrl
    ..metadataCoverCachePath = incoming.metadataCoverCachePath
    ..metadataUpdatedAt = incoming.metadataUpdatedAt
    ..duplicateGroup = incoming.duplicateGroup
    ..duplicateSourceKeys = [...incoming.duplicateSourceKeys]
    ..mergedSourceKeys = [...incoming.mergedSourceKeys];

  static bool _isComicInfoMetadata(Manga manga) =>
      manga.hasMetadata && manga.metadataSource == _comicInfoSource;

  static bool _hasExplicitMetadata(Manga manga) =>
      manga.hasMetadata && manga.metadataSource != _comicInfoSource;

  static void _copyMetadata(Manga target, Manga source) {
    target
      ..description = source.description
      ..genres = [...source.genres]
      ..alternativeTitles = [...source.alternativeTitles]
      ..author = source.author
      ..status = source.status
      ..year = source.year
      ..metadataSource = source.metadataSource
      ..externalId = source.externalId
      ..metadataCoverUrl = source.metadataCoverUrl
      ..metadataCoverCachePath = source.metadataCoverCachePath
      ..metadataUpdatedAt = source.metadataUpdatedAt;
  }

  static void _preserveMetadata(Manga updated, Manga previous) {
    if (MangaCoverCache.isManualCoverSourceKey(previous.coverSourceKey) &&
        previous.coverCachePath != null) {
      updated
        ..coverCachePath = previous.coverCachePath
        ..coverSourceKey = previous.coverSourceKey;
    }
    if (_hasExplicitMetadata(previous) &&
        (!updated.hasMetadata || _isComicInfoMetadata(updated))) {
      _copyMetadata(updated, previous);
    }
    // A previous ComicInfo block is deliberately not restored when the new
    // scan has no metadata or metadata was removed, so stale ComicInfo fields
    // can clear instead of sticking to the record forever.
  }

  static bool _sameLocation(String a, String b) {
    if (a == b) return true;
    return normalizeRoot(a) == normalizeRoot(b);
  }

  static bool _isFailedSource(String source, Set<String> failedLocations) {
    if (source.isEmpty || failedLocations.isEmpty) return false;
    for (final failed in failedLocations) {
      if (_sameLocation(source, failed)) return true;
      if (!failed.contains('://') &&
          (source.startsWith('$failed${Platform.pathSeparator}') ||
              source.startsWith('$failed/'))) {
        return true;
      }
    }
    return false;
  }

  static void _invalidatePreservedChapter(MangaChapter chapter) {
    chapter
      ..sourceStamp = null
      ..contentHash = '';
  }

  /// Shared helpers used by lightweight test repositories as well.
  static void invalidatePreservedChapter(MangaChapter chapter) =>
      _invalidatePreservedChapter(chapter);

  static void applyProgressMigration(Manga updated, Manga previous) =>
      _applyProgress(updated, previous);

  static Future<void> prepareProgressMigration(
    List<Manga> existing,
    List<Manga> scanned,
    String normalizedRoot,
    MangaChapterHasher hashChapter,
  ) =>
      _prepareProgressMigration(existing, scanned, normalizedRoot, hashChapter);

  static void _ensureStableKeys(List<MangaChapter> chapters) {
    final used = <String>{};
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      var key = chapter.stableKey;
      if (key.isEmpty) {
        key = chapter.source.isNotEmpty
            ? 'legacy:${chapter.source}'
            : 'legacy:index:$i';
      }
      if (!used.add(key)) {
        var suffix = 1;
        while (!used.add('$key#$suffix')) {
          suffix++;
        }
        key = '$key#$suffix';
      }
      chapter.stableKey = key;
    }
  }

  static int? _chapterNumber(MangaChapter chapter) {
    final titleMatch = RegExp(r'(\d+)').firstMatch(chapter.title);
    if (titleMatch != null) return int.tryParse(titleMatch.group(1)!);
    int? value;
    for (final match in RegExp(r'(\d+)').allMatches(chapter.stableKey)) {
      final parsed = int.tryParse(match.group(1)!);
      if (parsed != null) value = parsed;
    }
    return value;
  }

  static List<MangaChapter> _chapterAliasCandidates(
    MangaChapter oldChapter,
    List<MangaChapter> chapters,
  ) {
    final oldKey = oldChapter.stableKey;
    if (oldKey.isNotEmpty) {
      final exact = [
        for (final chapter in chapters)
          if (chapter.stableKey == oldKey) chapter,
      ];
      if (exact.isNotEmpty) return exact;
    } else if (oldChapter.source.isNotEmpty) {
      final bySource = [
        for (final chapter in chapters)
          if (_sameLocation(chapter.source, oldChapter.source)) chapter,
      ];
      if (bySource.isNotEmpty) return bySource;
    }
    final merged = [
      for (final chapter in chapters)
        if ((oldKey.isNotEmpty &&
                (chapter.mergedSourceKeys.contains(oldKey) ||
                    oldChapter.mergedSourceKeys.contains(chapter.stableKey))) ||
            chapter.mergedSourceKeys.any(oldChapter.mergedSourceKeys.contains))
          chapter,
    ];
    if (merged.isNotEmpty) return merged;
    final duplicates = [
      for (final chapter in chapters)
        if ((oldKey.isNotEmpty &&
                (chapter.duplicateKeys.contains(oldKey) ||
                    oldChapter.duplicateKeys.contains(chapter.stableKey))) ||
            chapter.duplicateKeys.any(oldChapter.duplicateKeys.contains))
          chapter,
    ];
    if (duplicates.isNotEmpty) return duplicates;
    return const [];
  }

  static List<MangaChapter> _chapterFingerprintCandidates(
    MangaChapter oldChapter,
    List<MangaChapter> chapters,
  ) => [
    for (final chapter in chapters)
      if (mangaChapterFingerprintsMatch(oldChapter, chapter)) chapter,
  ];

  static List<MangaChapter> _chapterContentHashCandidates(
    MangaChapter oldChapter,
    List<MangaChapter> chapters,
  ) {
    if (oldChapter.contentHash.isEmpty) return const [];
    return [
      for (final chapter in chapters)
        if (chapter.contentHash.isNotEmpty &&
            chapter.contentHash == oldChapter.contentHash)
          chapter,
    ];
  }

  static MangaChapter? _chooseChapterCandidate(
    MangaChapter oldChapter,
    List<MangaChapter> candidates,
  ) {
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.single;
    var narrowed = candidates;
    final oldNumber = _chapterNumber(oldChapter);
    if (oldNumber != null) {
      final byNumber = [
        for (final candidate in narrowed)
          if (_chapterNumber(candidate) == oldNumber) candidate,
      ];
      if (byNumber.isNotEmpty) narrowed = byNumber;
    }
    if (narrowed.length > 1) {
      final oldTitle = oldChapter.title.trim().toLowerCase();
      if (oldTitle.isNotEmpty) {
        final byName = [
          for (final candidate in narrowed)
            if (candidate.title.trim().toLowerCase() == oldTitle) candidate,
        ];
        if (byName.isNotEmpty) narrowed = byName;
      }
    }
    return narrowed.length == 1 ? narrowed.single : null;
  }

  static MangaChapter? _matchChapterByIdentity(
    MangaChapter oldChapter,
    List<MangaChapter> chapters, {
    bool includeContentHash = true,
  }) {
    final alias = _chapterAliasCandidates(oldChapter, chapters);
    if (alias.isNotEmpty) return _chooseChapterCandidate(oldChapter, alias);
    final fingerprint = _chapterFingerprintCandidates(oldChapter, chapters);
    if (fingerprint.isNotEmpty) {
      return _chooseChapterCandidate(oldChapter, fingerprint);
    }
    if (includeContentHash) {
      final hashes = _chapterContentHashCandidates(oldChapter, chapters);
      if (hashes.isNotEmpty) return _chooseChapterCandidate(oldChapter, hashes);
    }
    return null;
  }

  static bool _pagesMatchSizeOrCrc(MangaPage target, MangaPage candidate) {
    final targetSize = target.size;
    final candidateSize = candidate.size;
    if (targetSize == null || candidateSize == null) return false;
    if (targetSize != candidateSize) return false;
    final targetCrc = target.crc32;
    final candidateCrc = candidate.crc32;
    if (targetCrc != null && candidateCrc != null) {
      return targetCrc == candidateCrc;
    }
    return true;
  }

  static ({int chapter, int page})? _pickPageMatch(
    List<({int chapter, int page})> matches,
  ) => matches.length == 1 ? matches.single : null;

  static _PageIdentityMatch _findPageByIdentity(
    List<MangaChapter> chapters,
    MangaChapter oldChapter,
    int oldPage, {
    int? onlyChapter,
  }) {
    if (oldPage < 0 || oldPage >= oldChapter.pages.length) {
      return const _PageIdentityMatch(null);
    }
    final target = oldChapter.pages[oldPage];

    List<({int chapter, int page})> search(
      bool Function(MangaPage candidate) matches,
    ) {
      final result = <({int chapter, int page})>[];
      final start = onlyChapter ?? 0;
      final end = onlyChapter == null ? chapters.length : onlyChapter + 1;
      for (var chapterIndex = start; chapterIndex < end; chapterIndex++) {
        if (chapterIndex < 0 || chapterIndex >= chapters.length) continue;
        final pages = chapters[chapterIndex].pages;
        for (var pageIndex = 0; pageIndex < pages.length; pageIndex++) {
          if (matches(pages[pageIndex])) {
            result.add((chapter: chapterIndex, page: pageIndex));
          }
        }
      }
      return result;
    }

    final sourceMatches = search((candidate) {
      if (target.isArchiveEntry) {
        return candidate.isArchiveEntry &&
            _sameLocation(candidate.source, target.source) &&
            normalizeArchivePath(candidate.archiveEntry!) ==
                normalizeArchivePath(target.archiveEntry!);
      }
      return !candidate.isArchiveEntry &&
          _sameLocation(candidate.source, target.source);
    });
    if (sourceMatches.isNotEmpty) {
      return _PageIdentityMatch(
        _pickPageMatch(sourceMatches),
        ambiguous: sourceMatches.length > 1,
      );
    }

    if (target.size != null) {
      final metadataMatches = search(
        (candidate) => _pagesMatchSizeOrCrc(target, candidate),
      );
      if (metadataMatches.isNotEmpty) {
        return _PageIdentityMatch(
          _pickPageMatch(metadataMatches),
          ambiguous: metadataMatches.length > 1,
        );
      }
    }

    if (target.contentHash.isNotEmpty) {
      final hashMatches = search(
        (candidate) =>
            candidate.contentHash.isNotEmpty &&
            candidate.contentHash == target.contentHash,
      );
      if (hashMatches.isNotEmpty) {
        return _PageIdentityMatch(
          _pickPageMatch(hashMatches),
          ambiguous: hashMatches.length > 1,
        );
      }
    }
    return const _PageIdentityMatch(null);
  }

  static MangaChapter? _chapterForOldProgress(Manga previous) {
    if (previous.chapters.isEmpty) return null;
    final key = previous.currentChapterKey;
    if (key.isNotEmpty) {
      final byKey = previous.chapterIndexByKey(key);
      return byKey == null ? null : previous.chapters[byKey];
    }
    // Positional fallback is only valid for legacy keyless progress. A
    // non-empty unresolved key must never be remapped to a neighbouring
    // chapter through the display index.
    if (previous.currentChapter >= 0 &&
        previous.currentChapter < previous.chapters.length) {
      return previous.chapters[previous.currentChapter];
    }
    return null;
  }

  static bool _chapterMatchedToOldWithoutHash(
    MangaChapter oldChapter,
    MangaChapter candidate,
  ) {
    if (_chapterAliasCandidates(oldChapter, [candidate]).isNotEmpty) {
      return true;
    }
    return mangaChapterFingerprintsMatch(oldChapter, candidate);
  }

  /// One-time migration hashing: when an old record without fingerprints has a
  /// contentHash and its progress cannot be matched by keys/fingerprints,
  /// compute contentHash only for unmatched incoming chapters so progress can
  /// be restored by full content hash. Performed before the write transaction.
  static Future<void> _prepareProgressMigration(
    List<Manga> existing,
    List<Manga> scanned,
    String normalizedRoot,
    MangaChapterHasher hashChapter, {
    Map<String, Manga>? previousByIncoming,
  }) async {
    final byKey =
        previousByIncoming ??
        _mapPreviousByIncoming(existing, scanned, normalizedRoot);
    for (final incoming in scanned) {
      final old = byKey[incoming.sourceKey];
      if (old == null || !old.hasReadingProgress) continue;
      final oldChapter = _chapterForOldProgress(old);
      if (oldChapter == null) continue;
      final oldPage =
          old.currentPage >= 0 && old.currentPage < oldChapter.pages.length
          ? oldChapter.pages[old.currentPage]
          : null;

      int? resolvedIndex;
      if (old.currentChapterKey.isNotEmpty) {
        resolvedIndex = incoming.chapterIndexByKey(old.currentChapterKey);
      }
      if (resolvedIndex == null) {
        final match = _matchChapterByIdentity(
          oldChapter,
          incoming.chapters,
          includeContentHash: false,
        );
        if (match != null) resolvedIndex = incoming.chapters.indexOf(match);
      }

      final needsLegacyChapterHash =
          resolvedIndex == null &&
          oldChapter.contentHash.isNotEmpty &&
          oldChapter.fastHash == null &&
          oldChapter.sizeSignature == null;

      var needsPageHash = false;
      if (oldPage != null &&
          oldPage.contentHash.isNotEmpty &&
          oldPage.size == null &&
          oldPage.crc32 == null) {
        final found = _findPageByIdentity(
          incoming.chapters,
          oldChapter,
          old.currentPage,
          onlyChapter: resolvedIndex,
        );
        if (found.match == null && !found.ambiguous) needsPageHash = true;
      }

      if (!needsLegacyChapterHash && !needsPageHash) continue;
      final toHash = <MangaChapter>[];
      if (needsLegacyChapterHash) {
        for (final chapter in incoming.chapters) {
          if (chapter.contentHash.isNotEmpty) continue;
          final matchedElsewhere = old.chapters.any(
            (oldCandidate) =>
                !identical(oldCandidate, oldChapter) &&
                _chapterMatchedToOldWithoutHash(oldCandidate, chapter),
          );
          if (matchedElsewhere) continue;
          toHash.add(chapter);
        }
      }
      if (needsPageHash) {
        if (resolvedIndex != null) {
          final chapter = incoming.chapters[resolvedIndex];
          if (chapter.contentHash.isEmpty) toHash.add(chapter);
        } else {
          for (final chapter in incoming.chapters) {
            if (chapter.contentHash.isEmpty) toHash.add(chapter);
          }
        }
      }
      for (final chapter in toHash.toSet()) {
        try {
          await hashChapter(chapter);
        } catch (_) {
          // Keep contentHash empty; progress stays unresolved on read errors.
        }
      }
    }
  }

  static void _applyProgress(Manga updated, Manga previous) {
    updated
      ..readingStatus = previous.readingStatus
      ..customCollections = [...previous.customCollections]
      ..dateAdded = previous.dateAdded
      ..lastReadAt = previous.lastReadAt
      ..completed = previous.completed
      ..completedAt = previous.completedAt;

    if (!previous.hasReadingProgress) {
      updated
        ..currentChapter = 0
        ..currentPage = 0
        ..currentChapterKey = '';
      return;
    }

    var page = previous.currentPage < 0 ? 0 : previous.currentPage;
    int? resolvedIndex;
    var resolvedKey = '';
    var unresolved = false;
    final oldChapter = _chapterForOldProgress(previous);

    void migrateByPageIdentity() {
      if (oldChapter == null) return;
      final found = _findPageByIdentity(
        updated.chapters,
        oldChapter,
        previous.currentPage,
      );
      final mapped = found.match;
      if (mapped == null) return;
      resolvedIndex = mapped.chapter;
      resolvedKey = updated.chapters[mapped.chapter].stableKey;
      page = mapped.page;
      unresolved = false;
    }

    if (previous.currentChapterKey.isNotEmpty) {
      resolvedKey = previous.currentChapterKey;
      resolvedIndex = updated.chapterIndexByKey(resolvedKey);
      if (resolvedIndex == null) {
        final byDuplicateKey = <int>[
          for (var i = 0; i < updated.chapters.length; i++)
            if (updated.chapters[i].duplicateKeys.contains(resolvedKey)) i,
        ];
        if (byDuplicateKey.length == 1) {
          final index = byDuplicateKey.single;
          resolvedIndex = index;
          resolvedKey = updated.chapters[index].stableKey;
        }
      }
      final matchedByKey = resolvedIndex != null;
      if (resolvedIndex == null && oldChapter != null) {
        final match = _matchChapterByIdentity(oldChapter, updated.chapters);
        if (match != null) {
          resolvedIndex = updated.chapters.indexOf(match);
          resolvedKey = match.stableKey;
        }
      }
      var ambiguousPage = false;
      if (resolvedIndex != null && oldChapter != null) {
        final found = _findPageByIdentity(
          updated.chapters,
          oldChapter,
          previous.currentPage,
          onlyChapter: resolvedIndex,
        );
        if (found.ambiguous && !matchedByKey) {
          // Could not choose between multiple matching pages for a renamed
          // chapter: keep the saved position unresolved rather than guessing.
          ambiguousPage = true;
          resolvedIndex = null;
          resolvedKey = previous.currentChapterKey;
          unresolved = true;
        } else if (found.match != null) {
          page = found.match!.page;
        }
      }
      if (resolvedIndex == null && !ambiguousPage) {
        unresolved = true;
        migrateByPageIdentity();
      }
      if (resolvedIndex != null) unresolved = false;
    } else {
      final oldIndex = previous.currentChapter;
      if (oldChapter != null) {
        final match = _matchChapterByIdentity(oldChapter, updated.chapters);
        if (match != null) {
          var candidateIndex = updated.chapters.indexOf(match);
          final found = _findPageByIdentity(
            updated.chapters,
            oldChapter,
            previous.currentPage,
            onlyChapter: candidateIndex,
          );
          if (found.ambiguous) {
            resolvedIndex = null;
            resolvedKey = oldChapter.stableKey.isNotEmpty
                ? oldChapter.stableKey
                : 'legacy:${oldChapter.source.isNotEmpty ? oldChapter.source : oldChapter.title}';
            unresolved = true;
          } else {
            resolvedIndex = candidateIndex;
            resolvedKey = match.stableKey;
            if (found.match != null) page = found.match!.page;
          }
        } else {
          resolvedKey = oldChapter.stableKey.isNotEmpty
              ? oldChapter.stableKey
              : 'legacy:${oldChapter.source.isNotEmpty ? oldChapter.source : oldChapter.title}';
          unresolved = true;
          migrateByPageIdentity();
        }
      } else {
        resolvedKey = 'legacy:index:$oldIndex';
        unresolved = true;
      }
    }

    final chapterIndex = resolvedIndex;
    if (chapterIndex != null) {
      final chapter = updated.chapters[chapterIndex];
      // Keep the previously saved key as an alias when progress migrated to a
      // different primary key. A later scan can still resolve the old key
      // without guessing from the clamped display index.
      if (previous.currentChapterKey.isNotEmpty &&
          resolvedKey != previous.currentChapterKey &&
          !chapter.mergedSourceKeys.contains(previous.currentChapterKey)) {
        chapter.mergedSourceKeys = [
          ...chapter.mergedSourceKeys,
          previous.currentChapterKey,
        ];
      }
      final pages = chapter.pages;
      updated
        ..currentChapter = chapterIndex
        ..currentPage = pages.isEmpty ? 0 : page.clamp(0, pages.length - 1)
        ..currentChapterKey = resolvedKey;
    } else if (unresolved) {
      updated
        ..currentChapter = updated.chapters.isEmpty
            ? 0
            : previous.currentChapter.clamp(0, updated.chapters.length - 1)
        ..currentPage = page
        ..currentChapterKey = resolvedKey;
    } else {
      updated
        ..currentChapter = 0
        ..currentPage = 0
        ..currentChapterKey = '';
    }
  }

  /// Replaces records belonging to [root], preserving ids, dates, reading
  /// progress and completion. [failedLocations] identifies sources that could
  /// not be read in this scan; their previous chapters/records stay intact so
  /// a transient archive error cannot erase the last successful index.
  Future<List<Manga>> reconcileScan(
    String root,
    List<Manga> scanned, {
    Set<String> failedLocations = const {},
    MangaChapterHasher? hashChapter,
  }) async {
    final normalizedRoot = normalizeRoot(root);
    final existingBefore = await db.mangas.where().findAll();
    final plannedPrevious = _mapPreviousByIncoming(
      existingBefore,
      scanned,
      normalizedRoot,
    );
    await _prepareProgressMigration(
      existingBefore,
      scanned,
      normalizedRoot,
      hashChapter ?? MangaContentHashService().hashChapter,
      previousByIncoming: plannedPrevious,
    );
    return _writeTxn(() async {
      final existing = await db.mangas.where().findAll();
      final rootRecords = existing
          .where((manga) => normalizeRoot(manga.rootPath) == normalizedRoot)
          .toList();
      final previousByKey = _mapPreviousByIncoming(
        existing,
        scanned,
        normalizedRoot,
      );
      final claimedPreviousIds = <int>{};
      final seenKeys = <String>{};
      final result = <Manga>[];
      for (final incoming in scanned) {
        final key = incoming.sourceKey;
        if (!seenKeys.add(key)) continue;
        _ensureStableKeys(incoming.chapters);
        final current = previousByKey[key];
        if (current != null) {
          claimedPreviousIds.add(current.id);
          final mergedChapters = List<MangaChapter>.from(incoming.chapters);
          if (failedLocations.isNotEmpty) {
            for (var i = 0; i < current.chapters.length; i++) {
              final oldChapter = current.chapters[i];
              if (!_isFailedSource(oldChapter.source, failedLocations)) {
                continue;
              }
              final present = mergedChapters.any(
                (chapter) =>
                    chapter.stableKey == oldChapter.stableKey ||
                    chapter.source == oldChapter.source,
              );
              if (!present) {
                final insertAt = i.clamp(0, mergedChapters.length);
                _invalidatePreservedChapter(oldChapter);
                mergedChapters.insert(insertAt, oldChapter);
              }
            }
          }
          _ensureStableKeys(mergedChapters);
          incoming.chapters = mergedChapters;
          _preserveMetadata(incoming, current);
          final updated = _copyIncoming(incoming, id: current.id);
          _applyProgress(updated, current);
          await db.mangas.put(updated);
          result.add(updated);
        } else {
          final fresh = _copyIncoming(incoming)
            ..currentChapter = 0
            ..currentPage = 0;
          await db.mangas.put(fresh);
          result.add(fresh);
        }
      }
      for (final stale in rootRecords) {
        if (seenKeys.contains(stale.sourceKey)) continue;
        if (claimedPreviousIds.contains(stale.id)) continue;
        final failed =
            failedLocations.isNotEmpty &&
            (stale.chapters.any(
                  (chapter) => _isFailedSource(chapter.source, failedLocations),
                ) ||
                (stale.folderPath != null &&
                    _isFailedSource(stale.folderPath!, failedLocations)));
        if (failed) {
          for (final chapter in stale.chapters) {
            if (_isFailedSource(chapter.source, failedLocations)) {
              _invalidatePreservedChapter(chapter);
            }
          }
          await db.mangas.put(stale);
          result.add(stale);
        } else {
          await db.mangas.delete(stale.id);
        }
      }
      result.sort((a, b) {
        final byTitle = compareMangaNames(a.title, b.title);
        return byTitle != 0
            ? byTitle
            : compareMangaNames(a.sourceKey, b.sourceKey);
      });
      return result;
    });
  }

  Future<bool> addToCollection(Id id, String name) => _writeTxn(() async {
    final trimmed = name.trim();
    final manga = await db.mangas.get(id);
    if (manga == null || trimmed.isEmpty) return false;
    if (!manga.customCollections.contains(trimmed)) {
      manga.customCollections = [...manga.customCollections, trimmed];
      await db.mangas.put(manga);
    }
    return true;
  });

  /// Change the library label without moving the bookmark or recording a read.
  Future<bool> updateReadingStatus(Id id, MediaStatus status) =>
      _writeTxn(() async {
        final manga = await db.mangas.get(id);
        if (manga == null) return false;
        manga
          ..readingStatus = status
          ..completed = status == MediaStatus.completed;
        manga.completedAt = manga.completed
            ? manga.completedAt ?? DateTime.now()
            : null;
        await db.mangas.put(manga);
        return true;
      });

  /// Legacy index-based save used by older callers and migration tests.
  Future<MangaProgress?> saveProgress(Id id, int chapter, int page) =>
      _writeTxn(() async {
        final manga = await db.mangas.get(id);
        if (manga == null) return null;
        if (manga.chapters.isEmpty) {
          return progressFor(manga);
        }
        final index = chapter.clamp(0, manga.chapters.length - 1);
        final target = manga.chapters[index];
        final pages = target.pages;
        final safePage = pages.isEmpty ? 0 : page.clamp(0, pages.length - 1);
        manga
          ..currentChapter = index
          ..currentPage = safePage
          ..currentChapterKey = target.stableKey
          ..lastReadAt = DateTime.now();
        await db.mangas.put(manga);
        return progressFor(manga);
      });

  /// Saves reading position by stable chapter key. Returns null if the key no
  /// longer exists in the current scan; callers must not overwrite progress in
  /// that case.
  Future<MangaProgress?> saveProgressByKey(
    Id id,
    String chapterKey,
    int page,
  ) => _writeTxn(() async {
    final manga = await db.mangas.get(id);
    if (manga == null) return null;
    final index = manga.chapterIndexByKey(chapterKey);
    if (index == null) return null;
    final pages = manga.chapters[index].pages;
    final safePage = pages.isEmpty ? 0 : page.clamp(0, pages.length - 1);
    manga
      ..currentChapter = index
      ..currentPage = safePage
      ..currentChapterKey = chapterKey
      ..lastReadAt = DateTime.now();
    await db.mangas.put(manga);
    return progressFor(manga);
  });

  /// Marks the manga as completed, preserving its last saved reading position.
  Future<MangaProgress?> completeManga(Id id) => _writeTxn(() async {
    final manga = await db.mangas.get(id);
    if (manga == null) return null;
    final now = DateTime.now();
    if (manga.chapters.isNotEmpty) {
      if (manga.currentChapterKey.isNotEmpty &&
          manga.chapterIndexByKey(manga.currentChapterKey) == null) {
        // Keep the unresolved chapter key intact.
      } else {
        final index = manga.currentChapterKey.isNotEmpty
            ? manga.chapterIndexByKey(manga.currentChapterKey)!
            : manga.currentChapter.clamp(0, manga.chapters.length - 1);
        final chapter = manga.chapters[index];
        final pages = chapter.pages;
        manga
          ..currentChapter = index
          ..currentPage = pages.isEmpty
              ? 0
              : manga.currentPage.clamp(0, pages.length - 1)
          ..currentChapterKey = chapter.stableKey;
      }
    }
    manga
      ..completed = true
      ..readingStatus = MediaStatus.completed
      ..completedAt = now
      ..lastReadAt = now;
    await db.mangas.put(manga);
    return progressFor(manga);
  });

  static bool _sameChapterIdentity(MangaChapter a, MangaChapter b) {
    if (a.stableKey != b.stableKey ||
        a.source != b.source ||
        a.sourceStamp != b.sourceStamp ||
        a.sizeSignature != b.sizeSignature ||
        a.fastHash != b.fastHash ||
        a.pages.length != b.pages.length) {
      return false;
    }
    for (var i = 0; i < a.pages.length; i++) {
      final pageA = a.pages[i];
      final pageB = b.pages[i];
      if (pageA.source != pageB.source ||
          pageA.archiveEntry != pageB.archiveEntry ||
          pageA.size != pageB.size ||
          pageA.crc32 != pageB.crc32) {
        return false;
      }
    }
    return true;
  }

  static MangaChapter _chapterIdentitySnapshot(MangaChapter chapter) =>
      MangaChapter()
        ..stableKey = chapter.stableKey
        ..source = chapter.source
        ..sourceStamp = chapter.sourceStamp
        ..sizeSignature = chapter.sizeSignature
        ..fastHash = chapter.fastHash
        ..pages = [
          for (final page in chapter.pages)
            MangaPage()
              ..source = page.source
              ..archiveEntry = page.archiveEntry
              ..size = page.size
              ..crc32 = page.crc32,
        ];

  /// Persists hashes computed on a fetched snapshot without writing stale
  /// progress, metadata, completion or chapter structure over newer data.
  static void _mergeComputedHashesInto(Manga stored, Manga incoming) {
    final incomingByKey = <String, MangaChapter>{
      for (final chapter in incoming.chapters)
        if (chapter.stableKey.isNotEmpty) chapter.stableKey: chapter,
    };
    for (final chapter in stored.chapters) {
      if (chapter.stableKey.isEmpty) continue;
      final incomingChapter = incomingByKey[chapter.stableKey];
      if (incomingChapter == null ||
          !_sameChapterIdentity(chapter, incomingChapter)) {
        continue;
      }
      if (chapter.contentHash.isEmpty &&
          incomingChapter.contentHash.isNotEmpty) {
        chapter.contentHash = incomingChapter.contentHash;
      }
      for (var i = 0; i < chapter.pages.length; i++) {
        final page = chapter.pages[i];
        final incomingPage = incomingChapter.pages[i];
        if (page.contentHash.isEmpty && incomingPage.contentHash.isNotEmpty) {
          page.contentHash = incomingPage.contentHash;
        }
      }
    }
  }

  /// Persists computed chapter/page hashes from a possibly stale snapshot.
  /// Existing fresh records keep their progress, metadata, completion and
  /// chapter structure; deleted records are never resurrected.
  Future<void> saveManga(Manga manga) => db.writeTxn(() async {
    if (manga.id == Isar.autoIncrement) {
      await db.mangas.put(manga);
      _markMutated();
      return;
    }
    final stored = await db.mangas.get(manga.id);
    if (stored == null) return;
    _mergeComputedHashesInto(stored, manga);
    await db.mangas.put(stored);
    _markMutated();
  });

  /// Removes a single chapter/source from a title, migrating progress to a
  /// duplicate sibling when one remains or keeping it unresolved otherwise.
  Future<Manga?> removeChapter(Id mangaId, String chapterKey) =>
      _writeTxn(() async {
        final manga = await db.mangas.get(mangaId);
        if (manga == null) return null;
        final index = manga.chapterIndexByKey(chapterKey);
        if (index == null) return manga;
        final removed = manga.chapters[index];
        final duplicates = <MangaChapter>[
          for (final chapter in manga.chapters)
            if (!identical(chapter, removed) &&
                ((removed.contentHash.isNotEmpty &&
                        chapter.contentHash.isNotEmpty &&
                        chapter.contentHash == removed.contentHash) ||
                    ((removed.contentHash.isEmpty ||
                            chapter.contentHash.isEmpty) &&
                        mangaChapterFingerprintsMatch(removed, chapter))))
              chapter,
        ];
        final nextChapters = [
          for (var i = 0; i < manga.chapters.length; i++)
            if (i != index) manga.chapters[i],
        ];
        manga.chapters = nextChapters;
        final currentKey = manga.currentChapterKey;
        final pointsToRemoved = currentKey.isEmpty
            ? manga.currentChapter == index
            : (currentKey == removed.stableKey ||
                  removed.mergedSourceKeys.contains(currentKey));
        if (pointsToRemoved && duplicates.isNotEmpty) {
          final replacement = duplicates.first;
          manga
            ..currentChapterKey = replacement.stableKey
            ..currentChapter = nextChapters
                .indexOf(replacement)
                .clamp(0, nextChapters.isEmpty ? 0 : nextChapters.length - 1)
            ..currentPage = replacement.pages.isEmpty
                ? 0
                : manga.currentPage.clamp(0, replacement.pages.length - 1);
        } else if (pointsToRemoved) {
          // Keep the saved key and raw page so the exact position restores if
          // the source returns. Only the visible hint index is clamped.
          if (currentKey.isEmpty) {
            manga.currentChapterKey = removed.stableKey.isNotEmpty
                ? removed.stableKey
                : 'legacy:index:$index';
          }
          manga.currentChapter = nextChapters.isEmpty
              ? 0
              : manga.currentChapter.clamp(0, nextChapters.length - 1);
          if (manga.currentPage < 0) manga.currentPage = 0;
        } else if (currentKey.isEmpty && manga.currentChapter > index) {
          // A keyless bookmark on a later chapter follows its chapter after an
          // earlier chapter is removed.
          manga.currentChapter = manga.currentChapter - 1;
        }
        await db.mangas.put(manga);
        return manga;
      });

  /// Merges chapters in [groupKey] whose confirmed [contentHash] matches now
  /// and keeps the progress key resolvable through
  /// [MangaChapter.mergedSourceKeys].
  Future<Manga?> mergeChapters(
    Id mangaId,
    String groupKey, {
    String contentHash = '',
  }) => _writeTxn(() async {
    final manga = await db.mangas.get(mangaId);
    if (manga == null) return null;
    final hash = contentHash.isNotEmpty
        ? contentHash
        : (groupKey.startsWith('chapter:') &&
                  !groupKey.startsWith('chapter:fp:')
              ? groupKey.substring(8)
              : '');
    final matches = <MangaChapter>[];
    for (final chapter in manga.chapters) {
      final inGroup =
          chapter.duplicateGroup == groupKey ||
          (hash.isNotEmpty && chapter.duplicateGroup == 'chapter:$hash');
      if (!inGroup) continue;
      if (contentHash.isNotEmpty && chapter.contentHash != contentHash) {
        continue;
      }
      matches.add(chapter);
    }
    if (matches.length < 2) return manga;
    final target = matches.first;
    for (final other in matches.skip(1)) {
      mergeChapterInto(target, other);
    }
    target
      ..duplicateGroup = groupKey.isEmpty ? target.duplicateGroup : groupKey
      ..duplicateKeys = [];
    final remove = matches.skip(1).toSet();
    manga.chapters = [
      for (final chapter in manga.chapters)
        if (!remove.contains(chapter)) chapter,
    ];
    await db.mangas.put(manga);
    return manga;
  });

  /// Merges [duplicateId] into [primaryId] and removes the duplicate record.
  Future<Manga?> mergeTitles(Id primaryId, Id duplicateId) =>
      _writeTxn(() async {
        final primary = await db.mangas.get(primaryId);
        final duplicate = await db.mangas.get(duplicateId);
        if (primary == null) return null;
        if (duplicate == null || duplicate.id == primary.id) return primary;
        mergeTitleInto(primary, duplicate);
        primary.duplicateSourceKeys = [
          for (final key in primary.duplicateSourceKeys)
            if (key != duplicate.sourceKey) key,
        ];
        await db.mangas.put(primary);
        await db.mangas.delete(duplicate.id);
        return primary;
      });

  static void _writeSignatureValue(StringBuffer buffer, Object? value) {
    if (value == null) {
      buffer.write('-;');
      return;
    }
    final text = value.toString();
    buffer
      ..write(text.length)
      ..write(':')
      ..write(text)
      ..write(';');
  }

  static void _writeSignatureList(
    StringBuffer buffer,
    List<Object?> values,
    void Function(StringBuffer, Object?) writeValue,
  ) {
    buffer
      ..write(values.length)
      ..write(':');
    for (final value in values) {
      writeValue(buffer, value);
    }
  }

  static String _mangaSignature(Manga manga) {
    final buffer = StringBuffer();
    void write(Object? value) => _writeSignatureValue(buffer, value);
    void writePage(MangaPage page) {
      write(page.source);
      write(page.archiveEntry);
      write(page.aspectRatio);
      write(page.size);
      write(page.crc32);
      write(page.contentHash);
      _writeSignatureList(buffer, page.alternatives, (buffer, alternative) {
        final value = alternative as MangaPageSource;
        _writeSignatureValue(buffer, value.source);
        _writeSignatureValue(buffer, value.archiveEntry);
      });
    }

    write(manga.sourceKey);
    write(manga.title);
    write(manga.rootPath);
    write(manga.relativePath);
    write(manga.folderPath);
    write(manga.coverCachePath);
    write(manga.coverSourceKey);
    write(manga.currentChapter);
    write(manga.currentPage);
    write(manga.currentChapterKey);
    write(manga.completed);
    write(manga.readingStatus?.name);
    _writeSignatureList(buffer, manga.customCollections, _writeSignatureValue);
    write(manga.completedAt?.microsecondsSinceEpoch);
    write(manga.addedAt.microsecondsSinceEpoch);
    write(manga.dateAdded.microsecondsSinceEpoch);
    write(manga.lastReadAt?.microsecondsSinceEpoch);
    write(manga.description);
    _writeSignatureList(buffer, manga.genres, _writeSignatureValue);
    _writeSignatureList(buffer, manga.alternativeTitles, _writeSignatureValue);
    write(manga.author);
    write(manga.status);
    write(manga.year);
    write(manga.metadataSource);
    write(manga.externalId);
    write(manga.metadataCoverUrl);
    write(manga.metadataCoverCachePath);
    write(manga.metadataUpdatedAt?.microsecondsSinceEpoch);
    write(manga.duplicateGroup);
    _writeSignatureList(
      buffer,
      manga.duplicateSourceKeys,
      _writeSignatureValue,
    );
    _writeSignatureList(buffer, manga.mergedSourceKeys, _writeSignatureValue);
    _writeSignatureList(buffer, manga.chapters, (buffer, chapter) {
      final value = chapter as MangaChapter;
      _writeSignatureValue(buffer, value.title);
      _writeSignatureValue(buffer, value.source);
      _writeSignatureValue(buffer, value.isArchive);
      _writeSignatureValue(buffer, value.stableKey);
      _writeSignatureValue(buffer, value.contentHash);
      _writeSignatureValue(buffer, value.sizeSignature);
      _writeSignatureValue(buffer, value.fastHash);
      _writeSignatureValue(buffer, value.sourceStamp);
      _writeSignatureValue(buffer, value.duplicateGroup);
      _writeSignatureList(buffer, value.duplicateKeys, _writeSignatureValue);
      _writeSignatureList(buffer, value.mergedSourceKeys, _writeSignatureValue);
      _writeSignatureList(buffer, value.pages, (buffer, page) {
        writePage(page as MangaPage);
      });
    });
    return buffer.toString();
  }

  /// Applies fingerprint duplicate links and confirmed merge decisions across
  /// every stored title (including duplicates coming from different roots).
  Future<List<Manga>> resolveLibraryDuplicates(
    MangaScanOptions options, {
    Set<String> knownMismatches = const {},
    Set<String>? discoveredMismatches,
    Map<String, String>? decisionMigrations,
  }) async {
    // Small retry budget: if writes keep invalidating snapshots, return the
    // latest records without applying stale decisions or publishing outputs.
    const maxAttempts = 4;
    final hasher = MangaContentHashService();
    final computedHashes = <({MangaChapter identity, String hash})>[];

    void sortMangas(List<Manga> mangas) {
      mangas.sort((a, b) {
        final byTitle = compareMangaNames(a.title, b.title);
        return byTitle != 0
            ? byTitle
            : compareMangaNames(a.sourceKey, b.sourceKey);
      });
    }

    void applyCachedHashes(List<Manga> mangas) {
      if (computedHashes.isEmpty) return;
      final byChapterKey =
          <String, List<({MangaChapter identity, String hash})>>{};
      for (final cached in computedHashes) {
        byChapterKey
            .putIfAbsent(
              '${cached.identity.stableKey}\u0000${cached.identity.source}',
              () => [],
            )
            .add(cached);
      }
      for (final manga in mangas) {
        for (final chapter in manga.chapters) {
          if (chapter.contentHash.isNotEmpty) continue;
          final candidates =
              byChapterKey['${chapter.stableKey}\u0000${chapter.source}'];
          if (candidates == null) continue;
          for (final cached in candidates) {
            if (!_sameChapterIdentity(chapter, cached.identity)) continue;
            chapter.contentHash = cached.hash;
            break;
          }
        }
      }
    }

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      // Capture epoch and records in one short write transaction so the
      // snapshot cannot see a torn state while another writer commits.
      final snapshot = await db.writeTxn(() async {
        return (
          epoch: _mutationEpoch(),
          mangas: await db.mangas.where().findAll(),
        );
      });
      final snapshotIds = {for (final manga in snapshot.mangas) manga.id};
      final before = <Id, String>{
        for (final manga in snapshot.mangas) manga.id: _mangaSignature(manga),
      };
      applyCachedHashes(snapshot.mangas);

      final resolution = await resolveMangaDuplicatesAsync(
        snapshot.mangas,
        options,
        hashChapter: (chapter) async {
          final identity = _chapterIdentitySnapshot(chapter);
          final hash = await hasher.hashChapter(chapter);
          if (hash != null && hash.isNotEmpty) {
            computedHashes.add((identity: identity, hash: hash));
          }
          return hash;
        },
        knownMismatches: knownMismatches,
      );

      final resolved = resolution.mangas;
      final resolvedIds = {for (final manga in resolved) manga.id};
      final toDelete = [
        for (final id in snapshotIds)
          if (!resolvedIds.contains(id)) id,
      ];
      final toPut = <Manga>[
        for (final manga in resolved)
          if (before[manga.id] != _mangaSignature(manga)) manga,
      ];
      final out = List<Manga>.from(resolved);
      sortMangas(out);

      var committed = false;
      var saved = const <Manga>[];
      await db.writeTxn(() async {
        if (_mutationEpoch() != snapshot.epoch) return;
        for (final id in toDelete) {
          await db.mangas.delete(id);
        }
        for (final manga in toPut) {
          await db.mangas.put(manga);
        }
        if (toDelete.isNotEmpty || toPut.isNotEmpty) _markMutated();
        saved = out;
        committed = true;
      });

      if (committed) {
        discoveredMismatches?.addAll(resolution.newMismatches);
        decisionMigrations?.addAll(resolution.decisionMigrations);
        return saved;
      }
    }

    final latest = await db.mangas.where().findAll();
    sortMangas(latest);
    return latest;
  }

  /// Selects a manual cover image for [id]. Passing null clears the manual
  /// cover so a subsequent scan can populate the scanner cover again.
  Future<void> setManualCover(
    int id,
    String? path, {
    MangaCoverFocus focus = MangaCoverFocus.left,
  }) => _writeTxn(() async {
    final manga = await db.mangas.get(id);
    if (manga == null) return;
    if (path == null) {
      manga
        ..coverSourceKey = null
        ..coverCachePath = null;
    } else {
      manga
        ..coverSourceKey = MangaCoverCache.manualSourceKeyFor(focus)
        ..coverCachePath = path;
    }
    await db.mangas.put(manga);
  });

  /// Updates metadata fields without touching reading progress, chapters or
  /// the user's local cover cache.
  Future<Manga?> updateMetadata(
    Id id, {
    Manga? expected,
    required String? description,
    required List<String> genres,
    required List<String> alternativeTitles,
    required String author,
    required String? status,
    required int? year,
    required String? metadataSource,
    required String? externalId,
    required String? metadataCoverUrl,
    required String? metadataCoverCachePath,
    required DateTime? metadataUpdatedAt,
  }) => _writeTxn(() async {
    final manga = await db.mangas.get(id);
    if (manga == null) return null;
    if (expected != null &&
        (manga.sourceKey != expected.sourceKey ||
            manga.metadataSource != expected.metadataSource ||
            manga.externalId != expected.externalId ||
            manga.metadataUpdatedAt != expected.metadataUpdatedAt)) {
      return null;
    }
    // A sparse refresh from the same binding preserves previously resolved
    // metadata instead of clearing it. A binding change replaces every
    // source-owned field so old-source metadata cannot leak to the new source.
    final sameBinding =
        manga.metadataSource == metadataSource &&
        manga.externalId == externalId;
    if (sameBinding) {
      if (description != null && description.trim().isNotEmpty) {
        manga.description = description;
      }
      if (genres.isNotEmpty) manga.genres = genres;
      if (alternativeTitles.isNotEmpty) {
        manga.alternativeTitles = alternativeTitles;
      }
      if (author.trim().isNotEmpty) manga.author = author;
      if (status != null && status.trim().isNotEmpty) manga.status = status;
      if (year != null) manga.year = year;
      final incomingCoverUrl = metadataCoverUrl;
      if (incomingCoverUrl != null && incomingCoverUrl.trim().isNotEmpty) {
        final sameCoverUrl = incomingCoverUrl == manga.metadataCoverUrl;
        manga.metadataCoverUrl = incomingCoverUrl;
        if (metadataCoverCachePath != null) {
          manga.metadataCoverCachePath = metadataCoverCachePath;
        } else if (!sameCoverUrl) {
          // A new URL without downloaded bytes must not reuse stale artwork.
          manga.metadataCoverCachePath = null;
        }
      }
      manga
        ..metadataSource = metadataSource
        ..externalId = externalId
        ..metadataUpdatedAt = metadataUpdatedAt;
    } else {
      manga
        ..description = description
        ..genres = genres
        ..alternativeTitles = alternativeTitles
        ..author = author
        ..status = status
        ..year = year
        ..metadataSource = metadataSource
        ..externalId = externalId
        ..metadataCoverUrl = metadataCoverUrl
        ..metadataCoverCachePath = metadataCoverCachePath
        ..metadataUpdatedAt = metadataUpdatedAt;
    }
    await db.mangas.put(manga);
    return manga;
  });

  Future<void> removeRoot(String root) => _writeTxn(() async {
    final normalizedRoot = normalizeRoot(root);
    final records = await db.mangas.where().findAll();
    for (final manga in records) {
      if (normalizeRoot(manga.rootPath) == normalizedRoot) {
        await db.mangas.delete(manga.id);
      }
    }
  });

  Future<void> deleteManga(Id id) => _writeTxn(() async {
    await db.mangas.delete(id);
  });

  Future<void> clearAll() => _writeTxn(() async {
    await db.mangas.clear();
  });
}
