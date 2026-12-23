import '../../domain/manga.dart';
import 'manga_archive_types.dart';

/// Version of archive/folder parsing and fingerprint rules. Bump when listing
/// or chapter grouping behavior changes so cached source stamps invalidate.
const int kMangaScanParserVersion = 1;

/// Ordered page-size fingerprint; null when any page size is unknown.
String? mangaChapterSizeSignature(List<MangaPage> pages) {
  final buffer = StringBuffer('size:${pages.length}');
  for (final page in pages) {
    final size = page.size;
    if (size == null || size < 0) return null;
    buffer.write(':$size');
  }
  return mangaStableHash(buffer.toString());
}

/// Ordered page-size + CRC32 fingerprint; null unless every page has CRC32.
String? mangaChapterFastHash(List<MangaPage> pages) {
  final buffer = StringBuffer('fast:${pages.length}');
  for (final page in pages) {
    final size = page.size;
    final crc32 = page.crc32;
    if (size == null || size < 0 || crc32 == null) return null;
    buffer.write(':$size:$crc32');
  }
  return mangaStableHash(buffer.toString());
}

void applyMangaChapterFingerprints(MangaChapter chapter) {
  chapter.sizeSignature = mangaChapterSizeSignature(chapter.pages);
  chapter.fastHash = mangaChapterFastHash(chapter.pages);
}

String? mangaArchiveSourceStamp({
  required int? size,
  required int? lastModified,
}) {
  if (size == null || size < 0 || lastModified == null || lastModified <= 0) {
    return null;
  }
  return 'v$kMangaScanParserVersion:archive:$size:$lastModified';
}

String? mangaFolderSourceStamp(
  Iterable<({String path, int? size, int? lastModified})> files,
) {
  final list = files.toList();
  if (list.isEmpty) return null;
  list.sort((a, b) => a.path.compareTo(b.path));
  final buffer = StringBuffer(
    'v$kMangaScanParserVersion:folder:${list.length}',
  );
  for (final file in list) {
    final size = file.size;
    final lastModified = file.lastModified;
    if (size == null || size < 0 || lastModified == null || lastModified <= 0) {
      return null;
    }
    buffer.write('|${file.path}:$size:$lastModified');
  }
  return mangaStableHash(buffer.toString());
}

bool mangaChapterFingerprintsMatch(MangaChapter a, MangaChapter b) {
  if (a.sizeSignature == null || b.sizeSignature == null) return false;
  if (a.fastHash != null && b.fastHash != null) {
    return a.fastHash == b.fastHash;
  }
  return a.sizeSignature == b.sizeSignature;
}

String _mismatchChapterPart(MangaChapter chapter) {
  final key = chapter.stableKey.isNotEmpty ? chapter.stableKey : chapter.source;
  return '$key|${chapter.sizeSignature ?? ''}|${chapter.fastHash ?? ''}';
}

/// Stable key for a fingerprint-compatible pair whose full content hashes
/// were verified to differ. Used to avoid re-reading the pair on every scan.
String mangaChapterMismatchKey(MangaChapter a, MangaChapter b) {
  final aPart = _mismatchChapterPart(a);
  final bPart = _mismatchChapterPart(b);
  return aPart.compareTo(bPart) <= 0 ? '$aPart||$bPart' : '$bPart||$aPart';
}

Set<String> mangaTitleSharedFingerprintTokens(
  Manga a,
  Manga b, {
  Set<String> knownMismatches = const {},
}) {
  final tokens = <String>{};
  for (final chapterA in a.chapters) {
    for (final chapterB in b.chapters) {
      if (!mangaChapterFingerprintsMatch(chapterA, chapterB)) continue;
      if (knownMismatches.contains(
        mangaChapterMismatchKey(chapterA, chapterB),
      )) {
        continue;
      }
      if (chapterA.fastHash != null && chapterB.fastHash != null) {
        tokens.add('f:${chapterA.fastHash}');
      } else {
        tokens.add('s:${chapterA.sizeSignature}');
      }
    }
  }
  return tokens;
}

int mangaUniqueFingerprintChapterCount(Manga manga) {
  final keys = <String>{};
  for (final chapter in manga.chapters) {
    if (chapter.sizeSignature == null) continue;
    keys.add(
      chapter.fastHash != null
          ? 'f:${chapter.fastHash}'
          : 's:${chapter.sizeSignature}',
    );
  }
  return keys.length;
}

bool mangaTitlesMatchByFingerprint(
  Manga a,
  Manga b, {
  Set<String> knownMismatches = const {},
}) {
  final shared = mangaTitleSharedFingerprintTokens(
    a,
    b,
    knownMismatches: knownMismatches,
  );
  if (shared.isEmpty) return false;
  final aCount = mangaUniqueFingerprintChapterCount(a);
  final bCount = mangaUniqueFingerprintChapterCount(b);
  if (aCount == 0 || bCount == 0) return false;
  final smaller = aCount <= bCount ? aCount : bCount;
  return shared.length == smaller || shared.length * 2 >= smaller;
}

String mangaChapterFingerprintGroup(String sizeSignature) =>
    'chapter:fp:$sizeSignature';

String mangaTitleFingerprintGroup(
  List<Manga> group, {
  Set<String> knownMismatches = const {},
}) {
  Set<String>? shared;
  for (var i = 1; i < group.length; i++) {
    final pair = mangaTitleSharedFingerprintTokens(
      group.first,
      group[i],
      knownMismatches: knownMismatches,
    );
    if (shared == null) {
      shared = {...pair};
    } else {
      shared.retainAll(pair);
    }
  }
  final tokens = (shared ?? const <String>{}).toList()..sort();
  return 'title:fp:${mangaStableHash(tokens.join(','))}';
}
