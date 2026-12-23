import '../../domain/manga.dart';
import 'manga_archive_reader.dart';
import 'manga_documents.dart';
import 'manga_scan_metrics.dart';
import 'manga_source.dart';

typedef MangaChapterHasher = Future<String?> Function(MangaChapter chapter);

/// Computes full page/chapter content hashes lazily. Uses the existing hash
/// algorithm, returns null on any read error, and never produces a fallback
/// hash that could confirm a merge.
class MangaContentHashService {
  MangaContentHashService({
    MangaSourceAccess? source,
    MangaArchiveRegistry? archives,
  }) : _source = source,
       _archives = archives;

  final MangaSourceAccess? _source;
  final MangaArchiveRegistry? _archives;

  static MangaSourceAccess _defaultSource(MangaChapter chapter) {
    final usesDocuments = chapter.pages.any(
      (page) => MangaDocuments.isDocumentUri(page.source),
    );
    return usesDocuments
        ? AndroidMangaSourceAccess()
        : const LocalMangaSourceAccess();
  }

  Future<String?> hashChapter(MangaChapter chapter) async {
    if (chapter.contentHash.isNotEmpty) return chapter.contentHash;
    final pages = chapter.pages;
    if (pages.isEmpty) {
      final hash = mangaStableHash('chapter:0:');
      chapter.contentHash = hash;
      return hash;
    }

    final source = _source ?? _defaultSource(chapter);
    final archives = _archives ?? MangaArchiveRegistry(source);

    final archiveEntries = <String, Set<String>>{};
    for (final page in pages) {
      if (!page.isArchiveEntry) continue;
      archiveEntries
          .putIfAbsent(page.source, () => <String>{})
          .add(normalizeArchivePath(page.archiveEntry!));
    }

    final archiveHashes = <String, Map<String, String>>{};
    for (final entry in archiveEntries.entries) {
      try {
        final hashes = await measureMangaScanStage(
          MangaScanStage.hash,
          () => archives.hashEntries(
            entry.key,
            entry.value.toList(growable: false),
            cacheKey: mangaStableHash('archive:${entry.key}'),
          ),
        );
        final normalized = <String, String>{
          for (final item in hashes.entries)
            normalizeArchivePath(item.key): item.value,
        };
        for (final name in entry.value) {
          final value = normalized[name];
          if (value == null || value.isEmpty) return null;
        }
        archiveHashes[entry.key] = normalized;
      } catch (_) {
        return null;
      }
    }

    final looseHashes = <String, String>{};
    for (final page in pages) {
      if (page.isArchiveEntry) continue;
      if (looseHashes.containsKey(page.source)) continue;
      try {
        final bytes = await measureMangaScanStage(
          MangaScanStage.hash,
          () => source.readBytes(
            page.source,
            cacheKey: mangaStableHash('image:${page.source}'),
          ),
        );
        looseHashes[page.source] = mangaContentHash(bytes);
      } catch (_) {
        return null;
      }
    }

    final pageHashes = <String>[];
    for (final page in pages) {
      final String hash;
      if (page.isArchiveEntry) {
        hash =
            archiveHashes[page.source]![normalizeArchivePath(
              page.archiveEntry!,
            )]!;
      } else {
        hash = looseHashes[page.source]!;
      }
      pageHashes.add(hash);
    }

    final chapterHash = mangaStableHash(
      'chapter:${pages.length}:${pageHashes.join(',')}',
    );
    for (var i = 0; i < pages.length; i++) {
      pages[i].contentHash = pageHashes[i];
    }
    chapter.contentHash = chapterHash;
    return chapterHash;
  }

  Future<void> hashChapters(Iterable<MangaChapter> chapters) async {
    for (final chapter in chapters) {
      await hashChapter(chapter);
    }
  }
}
