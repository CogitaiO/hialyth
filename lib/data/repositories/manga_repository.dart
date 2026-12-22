import 'dart:io';

import 'package:isar_community/isar.dart';

import '../../domain/manga.dart';
import '../services/manga_archive_types.dart';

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
    final normalized = Directory(
      path,
    ).absolute.uri.normalizePath().toFilePath();
    return normalized == Platform.pathSeparator ||
            RegExp(r'^[A-Za-z]:[/\\]$').hasMatch(normalized)
        ? normalized
        : normalized.replaceFirst(RegExp(r'[/\\]+$'), '');
  }

  Stream<List<Manga>> watchLibrary() =>
      db.mangas.where().watch(fireImmediately: true).map(_sorted);

  Future<List<Manga>> getAllMangas() async =>
      _sorted(await db.mangas.where().findAll());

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

  Manga _copyIncoming(Manga incoming, {Id? id}) => Manga()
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
    ..dateAdded = incoming.dateAdded
    ..lastReadAt = incoming.lastReadAt;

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

  static MangaChapter? _matchLegacyChapter(
    MangaChapter oldChapter,
    List<MangaChapter> newChapters,
  ) {
    final oldKey = oldChapter.stableKey;
    if (oldKey.isNotEmpty) {
      for (final chapter in newChapters) {
        if (chapter.stableKey == oldKey) return chapter;
      }
      return null;
    }
    final bySource = <MangaChapter>[];
    for (final chapter in newChapters) {
      if (oldChapter.source.isNotEmpty &&
          _sameLocation(chapter.source, oldChapter.source)) {
        bySource.add(chapter);
      }
    }
    return bySource.length == 1 ? bySource.single : null;
  }

  static ({int chapter, int page})? _findPageByIdentity(
    List<MangaChapter> chapters,
    MangaChapter oldChapter,
    int oldPage,
  ) {
    if (oldPage < 0 || oldPage >= oldChapter.pages.length) return null;
    final target = oldChapter.pages[oldPage];
    final matches = <({int chapter, int page})>[];
    for (var chapterIndex = 0; chapterIndex < chapters.length; chapterIndex++) {
      final pages = chapters[chapterIndex].pages;
      for (var pageIndex = 0; pageIndex < pages.length; pageIndex++) {
        final candidate = pages[pageIndex];
        final bool same;
        if (target.isArchiveEntry) {
          same =
              candidate.isArchiveEntry &&
              _sameLocation(candidate.source, target.source) &&
              normalizeArchivePath(candidate.archiveEntry!) ==
                  normalizeArchivePath(target.archiveEntry!);
        } else {
          same =
              !candidate.isArchiveEntry &&
              _sameLocation(candidate.source, target.source);
        }
        if (same) matches.add((chapter: chapterIndex, page: pageIndex));
      }
    }
    return matches.length == 1 ? matches.single : null;
  }

  static MangaChapter? _chapterForOldProgress(Manga previous) {
    if (previous.chapters.isEmpty) return null;
    final key = previous.currentChapterKey;
    if (key.isNotEmpty) {
      final byKey = previous.chapterIndexByKey(key);
      if (byKey != null) return previous.chapters[byKey];
    }
    if (previous.currentChapter >= 0 &&
        previous.currentChapter < previous.chapters.length) {
      return previous.chapters[previous.currentChapter];
    }
    return null;
  }

  static void _applyProgress(Manga updated, Manga previous) {
    updated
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
      final mapped = _findPageByIdentity(
        updated.chapters,
        oldChapter,
        previous.currentPage,
      );
      if (mapped == null) return;
      resolvedIndex = mapped.chapter;
      resolvedKey = updated.chapters[mapped.chapter].stableKey;
      page = mapped.page;
      unresolved = false;
    }

    if (previous.currentChapterKey.isNotEmpty) {
      resolvedKey = previous.currentChapterKey;
      resolvedIndex = updated.chapterIndexByKey(resolvedKey);
      unresolved = resolvedIndex == null;
      if (unresolved) migrateByPageIdentity();
    } else {
      final oldIndex = previous.currentChapter;
      if (oldChapter != null) {
        final match = _matchLegacyChapter(oldChapter, updated.chapters);
        if (match != null) {
          resolvedIndex = updated.chapters.indexOf(match);
          resolvedKey = match.stableKey;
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
      final pages = updated.chapters[chapterIndex].pages;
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
  }) => db.writeTxn(() async {
    final normalizedRoot = normalizeRoot(root);
    final existing = await db.mangas.where().findAll();
    final rootRecords = existing
        .where((manga) => normalizeRoot(manga.rootPath) == normalizedRoot)
        .toList();
    final byKey = <String, Manga>{
      for (final manga in rootRecords) manga.sourceKey: manga,
    };
    final seenKeys = <String>{};
    final result = <Manga>[];
    for (final incoming in scanned) {
      final key = incoming.sourceKey;
      if (!seenKeys.add(key)) continue;
      _ensureStableKeys(incoming.chapters);
      final current = byKey[key];
      if (current != null) {
        final mergedChapters = List<MangaChapter>.from(incoming.chapters);
        if (failedLocations.isNotEmpty) {
          for (var i = 0; i < current.chapters.length; i++) {
            final oldChapter = current.chapters[i];
            if (!_isFailedSource(oldChapter.source, failedLocations)) continue;
            final present = mergedChapters.any(
              (chapter) =>
                  chapter.stableKey == oldChapter.stableKey ||
                  chapter.source == oldChapter.source,
            );
            if (!present) {
              final insertAt = i.clamp(0, mergedChapters.length);
              mergedChapters.insert(insertAt, oldChapter);
            }
          }
        }
        _ensureStableKeys(mergedChapters);
        incoming.chapters = mergedChapters;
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
      final failed =
          failedLocations.isNotEmpty &&
          (stale.chapters.any(
                (chapter) => _isFailedSource(chapter.source, failedLocations),
              ) ||
              (stale.folderPath != null &&
                  _isFailedSource(stale.folderPath!, failedLocations)));
      if (failed) {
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

  /// Legacy index-based save used by older callers and migration tests.
  Future<MangaProgress?> saveProgress(Id id, int chapter, int page) =>
      db.writeTxn(() async {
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
  ) => db.writeTxn(() async {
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
  Future<MangaProgress?> completeManga(Id id) => db.writeTxn(() async {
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
      ..completedAt = now
      ..lastReadAt = now;
    await db.mangas.put(manga);
    return progressFor(manga);
  });

  Future<void> removeRoot(String root) => db.writeTxn(() async {
    final normalizedRoot = normalizeRoot(root);
    final records = await db.mangas.where().findAll();
    for (final manga in records) {
      if (normalizeRoot(manga.rootPath) == normalizedRoot) {
        await db.mangas.delete(manga.id);
      }
    }
  });

  Future<void> deleteManga(Id id) => db.writeTxn(() async {
    await db.mangas.delete(id);
  });

  Future<void> clearAll() => db.writeTxn(() async {
    await db.mangas.clear();
  });
}
