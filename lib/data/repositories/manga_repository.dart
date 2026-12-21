import 'dart:io';

import 'package:isar_community/isar.dart';

import '../../domain/manga.dart';
import '../services/manga_archive_types.dart';

class MangaProgress {
  const MangaProgress({required this.chapter, required this.page});

  final int chapter;
  final int page;

  @override
  bool operator ==(Object other) =>
      other is MangaProgress && other.chapter == chapter && other.page == page;

  @override
  int get hashCode => Object.hash(chapter, page);

  @override
  String toString() => 'MangaProgress(chapter: $chapter, page: $page)';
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
    return clampProgress(
      manga.chapters,
      manga.currentChapter,
      manga.currentPage,
    );
  }

  List<Manga> _sorted(List<Manga> mangas) => List<Manga>.from(mangas)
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
    ..dateAdded = incoming.dateAdded
    ..lastReadAt = incoming.lastReadAt;

  /// Replaces only records belonging to [root], preserving ids, dates and
  /// reading progress (clamped to the rescanned chapter/page structure).
  Future<List<Manga>> reconcileScan(String root, List<Manga> scanned) =>
      db.writeTxn(() async {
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
          final current = byKey[key];
          if (current != null) {
            final progress = clampProgress(
              incoming.chapters,
              current.currentChapter,
              current.currentPage,
            );
            final updated = _copyIncoming(incoming, id: current.id)
              ..currentChapter = progress.chapter
              ..currentPage = progress.page
              ..dateAdded = current.dateAdded
              ..lastReadAt = current.lastReadAt;
            await db.mangas.put(updated);
            result.add(updated);
          } else {
            final fresh = _copyIncoming(incoming)
              ..currentChapter = 0
              ..currentPage = 0
              ..dateAdded = incoming.dateAdded;
            await db.mangas.put(fresh);
            result.add(fresh);
          }
        }
        for (final stale in rootRecords) {
          if (!seenKeys.contains(stale.sourceKey)) {
            await db.mangas.delete(stale.id);
          }
        }
        return result;
      });

  /// Saves reading position atomically and returns the clamped value.
  Future<MangaProgress?> saveProgress(
    Id id,
    int chapter,
    int page,
  ) => db.writeTxn(() async {
    final manga = await db.mangas.get(id);
    if (manga == null) return null;
    final progress = clampProgress(manga.chapters, chapter, page);
    manga.currentChapter = progress.chapter;
    manga.currentPage = progress.page;
    manga.lastReadAt = DateTime.now();
    await db.mangas.put(manga);
    return progress;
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
