import 'package:isar_community/isar.dart';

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

  int currentChapter = 0;
  int currentPage = 0;
  DateTime dateAdded = DateTime.now();
  DateTime? lastReadAt;

  @ignore
  int get clampedChapter {
    if (chapters.isEmpty) return 0;
    return currentChapter.clamp(0, chapters.length - 1);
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
      lastReadAt != null || currentChapter > 0 || currentPage > 0;

  @ignore
  double get progressFraction {
    final total = totalPages;
    if (total == 0) return 0;
    var before = 0;
    for (var i = 0; i < clampedChapter && i < chapters.length; i++) {
      before += chapters[i].pages.length;
    }
    final pages = clampedChapter < chapters.length
        ? chapters[clampedChapter].pages.length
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
    List<MangaPage>? pages,
  }) : pages = pages ?? [];

  String title = '';
  String source = '';
  bool isArchive = false;
  List<MangaPage> pages = [];

  @ignore
  int get pageCount => pages.length;
}

@embedded
class MangaPage {
  MangaPage();

  MangaPage.image({required this.source, this.aspectRatio});

  MangaPage.archive({
    required this.source,
    required String entry,
    this.aspectRatio,
  }) : archiveEntry = entry;

  /// Local path or Android content URI: the image itself, or the archive.
  String source = '';
  String? archiveEntry;
  double? aspectRatio;

  @ignore
  bool get isArchiveEntry => archiveEntry != null;
}
