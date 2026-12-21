import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../data/repositories/manga_repository.dart';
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
  bool _loading = true;
  int _chapterIndex = 0;
  int _page = 0;
  ReadingMode _mode = ReadingMode.pagedRtl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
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
      final stored =
          preferences.readProgress(manga.id) ??
          MangaProgress(
            chapter: manga.currentChapter,
            page: manga.currentPage,
          );
      var chapter = stored.chapter;
      var page = stored.page;
      final requestedChapter = widget.initialChapter;
      if (requestedChapter != null) {
        chapter = requestedChapter.clamp(0, manga.chapters.length - 1);
        page = chapter == stored.chapter ? stored.page : 0;
      }
      final clamped = MangaRepository.clampProgress(
        manga.chapters,
        chapter,
        page,
      );
      final initialMode = ref.read(mangaReaderModeProvider);
      final saver = MangaProgressSaver(
        writer: (mangaId, chapter, page) async {
          final saved = await repository.saveProgress(mangaId, chapter, page);
          if (saved != null) {
            await preferences.writeProgress(
              mangaId,
              saved.chapter,
              saved.page,
            );
          } else {
            await preferences.writeProgress(mangaId, chapter, page);
          }
        },
      )..bind(manga.id);
      saver.schedule(clamped.chapter, clamped.page);
      if (!mounted) {
        await saver.dispose();
        return;
      }
      setState(() {
        _manga = manga;
        _chapterIndex = clamped.chapter;
        _page = clamped.page;
        _mode = initialMode;
        _saver = saver;
        _error = null;
        _loading = false;
      });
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
    super.dispose();
  }

  Future<void> _chooseChapter(int index) async {
    final manga = _manga;
    if (manga == null || index < 0 || index >= manga.chapters.length) return;
    if (index == _chapterIndex) return;
    await _saver?.flush();
    if (!mounted) return;
    setState(() {
      _chapterIndex = index;
      _page = 0;
    });
    _saver?.schedule(index, 0);
  }

  Future<void> _showChapterSheet() async {
    final manga = _manga;
    if (manga == null) return;
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: _chapterIndex,
    );
    if (selected != null && mounted) await _chooseChapter(selected);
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
    if (manga == null || _error != null) {
      final l10n = context.l10n;
      return Scaffold(
        backgroundColor: context.appTheme.pageSurface,
        body: SafeArea(
          child: Column(
            children: [
              Align(alignment: Alignment.centerLeft, child: const BackButton()),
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
              Align(alignment: Alignment.centerLeft, child: const BackButton()),
              Expanded(
                child: Center(
                  child: Text(l10n.mangaReaderImageError),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final pages = <ReaderPage>[
      for (var index = 0; index < chapter.pages.length; index++)
        ReaderPage(
          aspectRatio: chapter.pages[index].aspectRatio ?? .72,
          builder: (pageContext) => MangaImagePage(
            key: ValueKey(
              'manga-page-${chapter.pages[index].source}-${chapter.pages[index].archiveEntry}-$index',
            ),
            loadBytes: () => _loader.load(chapter.pages[index]),
            semanticLabel: pageContext.l10n.mangaReaderPageSemantics(index + 1),
          ),
        ),
    ];
    final initialPage = _page.clamp(0, pages.length - 1);
    return MangaReaderScreen(
      key: ValueKey('${manga.id}:$chapterIndex'),
      title: manga.title,
      pages: pages,
      initialPage: initialPage,
      initialMode: _mode,
      onChooseChapter: _showChapterSheet,
      onPageChanged: (page) {
        setState(() => _page = page);
        _saver?.schedule(chapterIndex, page);
      },
      onModeChanged: (mode) {
        _mode = mode;
        ref.read(mangaReaderModeProvider.notifier).setMode(mode);
      },
    );
  }
}
