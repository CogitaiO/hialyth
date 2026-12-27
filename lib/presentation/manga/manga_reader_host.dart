import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../data/repositories/manga_repository.dart';
import '../../data/services/manga_cover_cache.dart';
import '../../data/services/manga_page_loader.dart';
import '../../data/services/manga_progress_saver.dart';
import '../../domain/manga.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../manga_reader/manga_image_page.dart';
import '../manga_reader/manga_reader_screen.dart';
import '../manga_reader/reader_behavior.dart';
import '../manga_reader/reader_page.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/artwork_theme_scope.dart';
import 'manga_chapter_sheet.dart';

/// Opens the local manga reader on the saved chapter/page (or a chosen
/// chapter when [chapterIndex] is passed from the chapter picker).
Future<void> openMangaReader(
  BuildContext context,
  Manga manga, {
  int? chapterIndex,
}) => Navigator.of(context).push(
  AppMotion.pageRoute(
    context,
    builder: (_) =>
        MangaReaderHost(mangaId: manga.id, initialChapter: chapterIndex),
  ),
);

class _ResolvedProgress {
  const _ResolvedProgress({
    required this.chapterIndex,
    required this.chapterKey,
    required this.page,
    this.unresolved = false,
  });

  final int chapterIndex;
  final String chapterKey;
  final int page;
  final bool unresolved;
}

class MangaReaderHost extends ConsumerStatefulWidget {
  const MangaReaderHost({
    super.key,
    required this.mangaId,
    this.initialChapter,
  });

  final int mangaId;
  final int? initialChapter;

  @override
  ConsumerState<MangaReaderHost> createState() => _MangaReaderHostState();
}

class _MangaReaderHostState extends ConsumerState<MangaReaderHost>
    with WidgetsBindingObserver {
  final _loader = MangaPageLoader();
  MangaProgressSaver? _saver;
  Manga? _manga;
  Object? _error;
  bool _progressUnavailable = false;
  bool _progressCorrupt = false;
  bool _loading = true;
  bool _switchingChapter = false;
  bool _finishing = false;
  int _chapterIndex = 0;
  int _page = 0;
  ReadingMode _mode = ReadingMode.pagedRtl;
  bool _completed = false;
  String? _coverPath;
  final Map<int, double> _pageAspects = {};
  void _schedulePrefetch() {
    final manga = _manga;
    if (manga == null || _loading || _progressUnavailable) return;
    final chapterIndex = _chapterIndex;
    if (chapterIndex < 0 || chapterIndex >= manga.chapters.length) return;
    final chapter = manga.chapters[chapterIndex];
    if (chapter.pages.isEmpty) return;
    final pageIndex = _page.clamp(0, chapter.pages.length - 1);
    final neighbors = <MangaPage>[];
    for (var ahead = 1; ahead <= 2; ahead++) {
      final index = pageIndex + ahead;
      if (index < chapter.pages.length) neighbors.add(chapter.pages[index]);
    }
    if (pageIndex - 1 >= 0) neighbors.add(chapter.pages[pageIndex - 1]);
    if (neighbors.isNotEmpty) {
      unawaited(_loader.prefetchPages(neighbors));
    }
    final nextIndex = chapterIndex + 1;
    if (!_mode.isStrip &&
        nextIndex < manga.chapters.length &&
        manga.chapters[nextIndex].pages.isNotEmpty) {
      final nextPage = manga.chapters[nextIndex].pages.first;
      unawaited(_loader.prefetchNextChapter(nextPage));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  _ResolvedProgress _resolveProgress(Manga manga, MangaProgress? prefs) {
    final chapters = manga.chapters;
    if (chapters.isEmpty) {
      return const _ResolvedProgress(
        chapterIndex: 0,
        chapterKey: '',
        page: 0,
        unresolved: true,
      );
    }

    int clampPage(int index, int page) {
      final pages = chapters[index].pages;
      if (pages.isEmpty) return 0;
      return page < 0 ? 0 : page.clamp(0, pages.length - 1);
    }

    final storedKey = manga.currentChapterKey.isNotEmpty
        ? manga.currentChapterKey
        : (prefs?.chapterKey ?? '');
    if (storedKey.isNotEmpty) {
      final rawPage = manga.currentChapterKey.isNotEmpty
          ? manga.currentPage
          : prefs?.page ?? 0;
      final page = rawPage < 0 ? 0 : rawPage;
      final index = manga.chapterIndexByKey(storedKey);
      if (index == null) {
        return _ResolvedProgress(
          chapterIndex: manga.currentChapter.clamp(0, chapters.length - 1),
          chapterKey: storedKey,
          page: page,
          unresolved: true,
        );
      }
      return _ResolvedProgress(
        chapterIndex: index,
        chapterKey: storedKey,
        page: clampPage(index, page),
      );
    }

    // Legacy keyless progress: prefer the old preferences value when present,
    // otherwise fall back to Isar's indexed fields.
    final legacyIndex = prefs?.chapter ?? manga.currentChapter;
    final legacyPage = prefs?.page ?? manga.currentPage;
    final index = legacyIndex.clamp(0, chapters.length - 1);
    return _ResolvedProgress(
      chapterIndex: index,
      chapterKey: chapters[index].stableKey,
      page: clampPage(index, legacyPage),
    );
  }

  Future<void> _load() async {
    final repository = ref.read(mangaRepoProvider);
    final preferences = ref.read(mangaPreferencesProvider);
    try {
      final manga = await repository.getMangaById(widget.mangaId);
      if (!mounted) return;
      if (manga == null || manga.chapters.isEmpty) {
        setState(() {
          _error = StateError('Manga is unavailable');
          _loading = false;
        });
        return;
      }
      final progressState = preferences.readProgressState(manga.id);
      final requested = widget.initialChapter;
      if (progressState.isCorrupt) {
        await preferences.quarantineCorruptProgress(manga.id);
        if (!mounted) return;
        if (requested == null) {
          setState(() {
            _manga = manga;
            _progressCorrupt = true;
            _error = null;
            _loading = false;
          });
          return;
        }
      }
      final prefs = progressState.value;
      final resolved = _resolveProgress(manga, prefs);
      if (requested == null && resolved.unresolved) {
        setState(() {
          _manga = manga;
          _progressUnavailable = true;
          _error = null;
          _loading = false;
        });
        return;
      }

      var chapterIndex = resolved.chapterIndex;
      var page = resolved.page;
      if (requested != null) {
        chapterIndex = requested.clamp(0, manga.chapters.length - 1);
        page = !resolved.unresolved && chapterIndex == resolved.chapterIndex
            ? resolved.page
            : 0;
      }
      final clamped = MangaRepository.clampProgress(
        manga.chapters,
        chapterIndex,
        page,
      );
      final chapter = manga.chapters[clamped.chapter];
      final initialMode =
          preferences.readReaderMode() == null &&
              preferences.archiveDirection(manga.sourceKey) == 'ltr'
          ? ReadingMode.pagedLtr
          : ref.read(mangaReaderModeProvider);
      await _loader.beginChapter(chapter.pages);
      if (!mounted) {
        unawaited(_loader.dispose());
        return;
      }
      final saver = MangaProgressSaver(
        writer: (mangaId, chapterKey, chapterIndex, page) async {
          final MangaProgress? saved;
          if (chapterKey.isNotEmpty) {
            saved = await repository.saveProgressByKey(
              mangaId,
              chapterKey,
              page,
            );
          } else {
            saved = await repository.saveProgress(mangaId, chapterIndex, page);
          }
          if (saved != null) {
            await preferences.writeProgress(mangaId, saved);
          }
        },
      )..bind(manga.id);
      saver.schedule(chapter.stableKey, clamped.chapter, clamped.page);
      setState(() {
        _manga = manga;
        _chapterIndex = clamped.chapter;
        _page = clamped.page;
        _mode = initialMode;
        _completed = manga.completed || (prefs?.completed ?? false);
        _saver = saver;
        _error = null;
        _progressUnavailable = false;
        _progressCorrupt = false;
        _loading = false;
      });
      _schedulePrefetch();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _saver?.flush();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_saver?.dispose() ?? Future.value());
    unawaited(_loader.dispose());
    super.dispose();
  }

  Future<void> _openChapter(int index) async {
    final manga = _manga;
    if (manga == null ||
        _switchingChapter ||
        index < 0 ||
        index >= manga.chapters.length ||
        index == _chapterIndex) {
      return;
    }
    _switchingChapter = true;
    try {
      await _saver?.flush();
      if (!mounted) return;
      final next = manga.chapters[index];
      if (next.pages.isEmpty) {
        _showMessage(context.l10n.mangaReaderImageError);
        return;
      }
      final previous = manga.chapters[_chapterIndex].pages;
      try {
        await _loader.prepareChapter(next.pages, next.pages.first);
      } catch (_) {
        await _loader.beginChapter(previous);
        if (mounted) _showMessage(context.l10n.mangaReaderImageError);
        return;
      }
      if (!mounted) return;
      setState(() {
        _chapterIndex = index;
        _page = 0;
        _pageAspects.clear();
      });
      _saver?.schedule(next.stableKey, index, 0);
      _schedulePrefetch();
    } finally {
      _switchingChapter = false;
    }
  }

  Future<void> _finishManga() async {
    final manga = _manga;
    if (manga == null || _finishing) return;
    _finishing = true;
    try {
      final repository = ref.read(mangaRepoProvider);
      final preferences = ref.read(mangaPreferencesProvider);
      await _saver?.flush();
      final progress = await repository.completeManga(manga.id);
      if (progress == null) return;
      await preferences.writeProgress(manga.id, progress);
      final updated = await repository.getMangaById(manga.id);
      if (!mounted) return;
      setState(() {
        _completed = true;
        if (updated != null) _manga = updated;
      });
    } finally {
      _finishing = false;
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showChapterSheet() async {
    final manga = _manga;
    if (manga == null) return;
    final scan = ref.read(mangaScanProvider.notifier);
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: _chapterIndex,
      artworkSource: _coverPath,
      onRemoveChapter: (item, chapter) =>
          scan.removeChapterFromLibrary(item, chapter),
      onMergeDuplicate: (item, chapter) => scan.mergeDuplicateChapters(
        item,
        chapter.duplicateGroup,
        contentHash: chapter.contentHash,
      ),
      onHideDuplicate: (item, chapter) =>
          scan.hideDuplicateChapter(item, chapter),
    );
    if (!mounted) return;
    if (selected != null) {
      await _openChapter(selected);
    } else {
      await _reloadManga();
    }
  }

  Future<void> _reloadManga() async {
    final updated = await ref
        .read(mangaRepoProvider)
        .getMangaById(widget.mangaId);
    if (!mounted || updated == null || updated.chapters.isEmpty) return;
    final chapterIndex = _chapterIndex.clamp(0, updated.chapters.length - 1);
    final pages = updated.chapters[chapterIndex].pages;
    setState(() {
      _manga = updated;
      _chapterIndex = chapterIndex;
      _page = pages.isEmpty ? 0 : _page.clamp(0, pages.length - 1);
    });
  }

  void _handleAspectRatio(
    int chapterIndex,
    String chapterKey,
    int pageIndex,
    double ratio,
  ) {
    final manga = _manga;
    if (manga == null ||
        !mounted ||
        chapterIndex != _chapterIndex ||
        pageIndex < 0 ||
        pageIndex >= manga.chapters[chapterIndex].pages.length) {
      return;
    }
    if (!ratio.isFinite || ratio <= 0) return;
    final previous = _pageAspects[pageIndex];
    if (previous != null && (previous - ratio).abs() < .0005) return;
    setState(() {
      _pageAspects[pageIndex] = ratio;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      final l10n = context.l10n;
      return Scaffold(
        backgroundColor: context.appTheme.pageSurface,
        body: Center(
          child: Text(
            l10n.mangaReaderLoading,
            style: TextStyle(color: context.appTheme.textMuted),
          ),
        ),
      );
    }
    final manga = _manga;
    if (_progressCorrupt) {
      final l10n = context.l10n;
      return Scaffold(
        backgroundColor: context.appTheme.pageSurface,
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: const AppBackButton(),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.mangaProgressCorrupt,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          l10n.mangaProgressCorruptBody,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: context.appTheme.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_progressUnavailable) {
      final l10n = context.l10n;
      return Scaffold(
        backgroundColor: context.appTheme.pageSurface,
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: const AppBackButton(),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.mangaProgressUnavailable,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          l10n.mangaProgressUnavailableBody,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: context.appTheme.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (manga == null || _error != null) {
      final l10n = context.l10n;
      return Scaffold(
        backgroundColor: context.appTheme.pageSurface,
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: const AppBackButton(),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      l10n.detailsError(_error ?? 'Manga is unavailable'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final chapterIndex = _chapterIndex.clamp(0, manga.chapters.length - 1);
    final chapter = manga.chapters[chapterIndex];
    if (chapter.pages.isEmpty) {
      final l10n = context.l10n;
      return Scaffold(
        backgroundColor: context.appTheme.pageSurface,
        body: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: const AppBackButton(),
              ),
              Expanded(child: Center(child: Text(l10n.mangaReaderImageError))),
            ],
          ),
        ),
      );
    }
    final pages = <ReaderPage>[
      for (var index = 0; index < chapter.pages.length; index++)
        ReaderPage(
          aspectRatio:
              _pageAspects[index] ?? chapter.pages[index].aspectRatio ?? .72,
          builder: (pageContext) => MangaImagePage(
            key: ValueKey(
              'manga-page-${chapter.stableKey}-${chapter.pages[index].source}-${chapter.pages[index].archiveEntry}-$index',
            ),
            loadBytes: () => _loader.load(chapter.pages[index]),
            peekBytes: () => _loader.peek(chapter.pages[index]),
            semanticLabel: pageContext.l10n.mangaReaderPageSemantics(index + 1),
            onAspectRatio: (ratio) => _handleAspectRatio(
              chapterIndex,
              chapter.stableKey,
              index,
              ratio,
            ),
          ),
        ),
    ];
    final initialPage = _page.clamp(0, pages.length - 1);
    final nextIndex = chapterIndex + 1;
    final hasNext = nextIndex < manga.chapters.length;
    final chapterIdentity = chapter.stableKey.isEmpty
        ? '$chapterIndex'
        : chapter.stableKey;
    final coverState = MangaCoverCache.resolveState(manga);
    final coverPath = coverState.isError ? null : coverState.path;
    _coverPath = coverPath;
    return ArtworkThemeScope(
      artworkSource: coverPath,
      builder: (context) => MangaReaderScreen(
        key: ValueKey('${manga.id}:$chapterIdentity'),
        title: manga.title,
        chapterTitle: chapter.title,
        chapterIndex: chapterIndex,
        chapterCount: manga.chapters.length,
        pages: pages,
        initialPage: initialPage,
        initialMode: _mode,
        onChooseChapter: _showChapterSheet,
        onPageChanged: (page) {
          setState(() => _page = page);
          _saver?.schedule(chapter.stableKey, chapterIndex, page);
          _schedulePrefetch();
        },
        onModeChanged: (mode) {
          _mode = mode;
          ref.read(mangaReaderModeProvider.notifier).setMode(mode);
          _schedulePrefetch();
        },
        onNextChapter: hasNext ? () => _openChapter(nextIndex) : null,
        onFinishManga: hasNext ? null : _finishManga,
        isLastChapter: !hasNext,
        isCompleted: _completed,
      ),
    );
  }
}
