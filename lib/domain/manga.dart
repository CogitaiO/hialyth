import 'package:isar_community/isar.dart';

import 'media_status.dart';

part 'manga.g.dart';

/// A locally scanned manga title. Stored in a dedicated Isar database
/// (`manga.isar`), fully separate from the anime library database.
@collection
class Manga {
  Id id = Isar.autoIncrement;

  /// Stable identity: normalized root + relative folder path.
  @Index(unique: true)
  String sourceKey = '';

  String title = '';
  String rootPath = '';
  String relativePath = '';
  String? folderPath;

  /// Cached cover image in the app support directory.
  String? coverCachePath;

  /// Identity of the page/cover currently cached, so rescans can refresh it.
  String? coverSourceKey;

  List<MangaChapter> chapters = [];

  /// Legacy chapter index kept for migration and old databases. New writes
  /// store [currentChapterKey] as the authoritative chapter identity.
  int currentChapter = 0;
  int currentPage = 0;

  /// Stable chapter key within [rootPath], e.g. `folder:Series/Ch 1` or
  /// `archive:Series/Vol 1.cbz`. Non-empty when the saved chapter cannot be
  /// found in the current scan, so its page can still be restored if the
  /// chapter reappears later.
  String currentChapterKey = '';

  bool completed = false;
  DateTime? completedAt;

  /// Older records and newly scanned titles follow the reader's progress
  /// until the user chooses a status. `status` below belongs to the publisher.
  @Enumerated(EnumType.name)
  MediaStatus? readingStatus;
  List<String> customCollections = [];

  @ignore
  MediaStatus get libraryStatus =>
      readingStatus ??
      (completed
          ? MediaStatus.completed
          : hasReadingProgress
          ? MediaStatus.active
          : MediaStatus.planned);

  DateTime addedAt = DateTime.now();
  DateTime dateAdded = DateTime.now();
  DateTime? lastReadAt;

  // ── Metadata (offline-first cache of the external source) ──

  String? description;
  List<String> genres = [];
  List<String> alternativeTitles = [];
  String author = '';
  String? status;
  int? year;
  String? metadataSource;
  String? externalId;
  String? metadataCoverUrl;
  String? metadataCoverCachePath;
  DateTime? metadataUpdatedAt;

  // ── Duplicate links persisted across rescans ──

  /// Non-empty when this title was linked with other duplicate titles.
  String duplicateGroup = '';

  /// Source keys of other linked duplicate titles.
  List<String> duplicateSourceKeys = [];

  /// Source keys of duplicate titles assembled into this record.
  List<String> mergedSourceKeys = [];

  @ignore
  bool get isDuplicate => duplicateSourceKeys.isNotEmpty;

  @ignore
  bool get isAssembledTitle => mergedSourceKeys.length > 1;

  @ignore
  bool get hasMetadata =>
      metadataSource != null &&
      metadataSource!.isNotEmpty &&
      externalId != null &&
      externalId!.isNotEmpty;

  @ignore
  DateTime get addedDate => dateAdded;

  set addedDate(DateTime value) {
    dateAdded = value;
    addedAt = value;
  }

  int? chapterIndexByKey(String key) {
    if (key.isEmpty) return null;
    for (var i = 0; i < chapters.length; i++) {
      if (chapters[i].stableKey == key) return i;
    }
    for (var i = 0; i < chapters.length; i++) {
      if (chapters[i].mergedSourceKeys.contains(key)) return i;
    }
    return null;
  }

  @ignore
  int? get resolvedChapterIndex =>
      currentChapterKey.isEmpty ? null : chapterIndexByKey(currentChapterKey);

  @ignore
  bool get isProgressUnresolved =>
      currentChapterKey.isNotEmpty &&
      resolvedChapterIndex == null &&
      hasReadingProgress;

  @ignore
  int get clampedChapter {
    if (chapters.isEmpty) return 0;
    final resolved = resolvedChapterIndex;
    return (resolved ?? currentChapter).clamp(0, chapters.length - 1);
  }

  @ignore
  int get clampedPage {
    if (chapters.isEmpty) return 0;
    final pages = chapters[clampedChapter].pages;
    if (pages.isEmpty) return 0;
    return currentPage.clamp(0, pages.length - 1);
  }

  @ignore
  MangaChapter? get currentChapterData =>
      chapters.isEmpty ? null : chapters[clampedChapter];

  @ignore
  MangaPage? get currentPageData {
    final chapter = currentChapterData;
    if (chapter == null || chapter.pages.isEmpty) return null;
    return chapter.pages[clampedPage];
  }

  @ignore
  int get totalPages =>
      chapters.fold(0, (total, chapter) => total + chapter.pages.length);

  @ignore
  bool get hasReadingProgress =>
      lastReadAt != null ||
      completed ||
      currentChapterKey.isNotEmpty ||
      currentChapter > 0 ||
      currentPage > 0;

  @ignore
  double get progressFraction {
    if (completed) return 1;
    final total = totalPages;
    if (total == 0) return 0;
    final chapterIndex = clampedChapter;
    var before = 0;
    for (var i = 0; i < chapterIndex && i < chapters.length; i++) {
      before += chapters[i].pages.length;
    }
    final pages = chapterIndex < chapters.length
        ? chapters[chapterIndex].pages.length
        : 0;
    final read = before + (pages == 0 ? 0 : clampedPage + 1);
    return (read / total).clamp(0.0, 1.0);
  }
}

@embedded
class MangaChapter {
  MangaChapter();

  MangaChapter.from({
    required this.title,
    required this.source,
    this.isArchive = false,
    this.stableKey = '',
    List<MangaPage>? pages,
  }) : pages = pages ?? [];

  String title = '';
  String source = '';
  bool isArchive = false;

  /// Stable key for reading progress: normalized relative path within the
  /// selected source root. Existing legacy records may have an empty key and
  /// are migrated by [MangaRepository.reconcileScan].
  String stableKey = '';

  List<MangaPage> pages = [];

  /// Stable content hash of the ordered page contents. Computed lazily only
  /// when a merge/migration needs the actual bytes.
  String contentHash = '';

  /// Ordered page-size fingerprint; null when any page size is unknown.
  String? sizeSignature;

  /// Ordered page-size + CRC32 fingerprint; null unless every page has CRC32.
  String? fastHash;

  /// Size + lastModified (plus parser version) of the source archive/folder.
  String? sourceStamp;

  /// Duplicate group identity (`chapter:<contentHash>`), persisted so links
  /// survive rescans.
  String duplicateGroup = '';

  /// Stable keys of sibling duplicate chapters in the same group.
  List<String> duplicateKeys = [];

  /// Stable keys of every source assembled into this chapter, including its
  /// own [stableKey] when merged.
  List<String> mergedSourceKeys = [];

  @ignore
  bool get isAssembled => mergedSourceKeys.length > 1;

  @ignore
  bool get isDuplicate =>
      duplicateGroup.isNotEmpty && duplicateKeys.isNotEmpty && !isAssembled;

  @ignore
  int get pageCount => pages.length;

  @ignore
  int get sourceCount => isAssembled ? mergedSourceKeys.length : 1;
}

@embedded
class MangaPage {
  MangaPage();

  MangaPage.image({required this.source, this.aspectRatio, this.size});

  MangaPage.archive({
    required this.source,
    required String entry,
    this.aspectRatio,
    this.size,
    this.crc32,
  }) : archiveEntry = entry;

  /// Local path or Android content URI: the image itself, or the archive.
  String source = '';
  String? archiveEntry;
  double? aspectRatio;

  /// Uncompressed page size in bytes, when available from listing metadata.
  int? size;

  /// CRC32 from the CBZ central directory; null for non-CBZ sources.
  int? crc32;

  /// Stable content hash of the page bytes when computed lazily.
  String contentHash = '';

  /// Alternative sources that contain the same page content (assembled
  /// duplicate units). The loader falls back through these in order.
  List<MangaPageSource> alternatives = [];

  @ignore
  bool get isArchiveEntry => archiveEntry != null;

  @ignore
  bool get hasAlternatives => alternatives.isNotEmpty;
}

@embedded
class MangaPageSource {
  MangaPageSource();

  MangaPageSource.from({required this.source, this.archiveEntry});

  String source = '';
  String? archiveEntry;

  @ignore
  bool get isArchiveEntry => archiveEntry != null;
}
