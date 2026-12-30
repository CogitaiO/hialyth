import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../data/repositories/manga_repository.dart';
import '../../data/services/manga_cover_cache.dart';
import '../../data/services/manga_page_loader.dart';
import '../../data/services/manga_preferences.dart';
import '../../data/services/manga_progress_saver.dart';
import '../../domain/manga.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../library/direct_storage_actions.dart';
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

class _ChapterIdentity {
  const _ChapterIdentity({
    required this.key,
    required this.aliases,
    required this.source,
    required this.title,
  });

  factory _ChapterIdentity.of(MangaChapter chapter) => _ChapterIdentity(
    key: chapter.stableKey,
    aliases: {
      if (chapter.stableKey.isNotEmpty) chapter.stableKey,
      for (final key in chapter.mergedSourceKeys)
        if (key.isNotEmpty) key,
    },
    source: chapter.source,
    title: chapter.title,
  );

  final String key;
  final Set<String> aliases;
  final String source;
  final String title;
}

enum _ReaderLoadProblem { loadFailed, unavailable }

class MangaReaderHost extends ConsumerStatefulWidget {
  const MangaReaderHost({
    super.key,
    required this.mangaId,
    this.initialChapter,
    this.loader,
  });

  final int mangaId;
  final int? initialChapter;

  /// Optional loader used by focused tests; production creates one per host.
  final MangaPageLoader? loader;

  @override
  ConsumerState<MangaReaderHost> createState() => _MangaReaderHostState();
}

class _MangaReaderHostState extends ConsumerState<MangaReaderHost>
    with WidgetsBindingObserver {
  late final MangaPageLoader _loader;
  MangaProgressSaver? _saver;
  MangaRepository? _repository;
  MangaPreferences? _preferences;
  Manga? _manga;
  _ReaderLoadProblem? _loadProblem;
  bool _progressUnavailable = false;
  bool _progressCorrupt = false;
  bool _emptyChapter = false;
  bool _loading = true;
  bool _switchingChapter = false;
  bool _finishing = false;
  bool _disposed = false;
  bool _loadInFlight = false;
  bool _saveFailureVisible = false;
  int _loadGeneration = 0;
  int _chapterGeneration = 0;
  int _chapterIndex = 0;
  int _page = 0;
  String _unresolvedKey = '';
  ReadingMode _mode = ReadingMode.pagedRtl;
  bool _completed = false;
  String? _coverPath;
  _ChapterIdentity? _activeIdentity;
  MangaProgress? _pendingMirrorProgress;
  final Map<int, double> _pageAspects = {};

  bool _isChapterLive(int generation) =>
      mounted && !_disposed && generation == _chapterGeneration;

  bool _isLoadLive(int generation) =>
      mounted && !_disposed && generation == _loadGeneration;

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
    _loader = widget.loader ?? MangaPageLoader();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  _ResolvedProgress _resolveProgress(
    Manga manga,
    MangaProgress? prefs, {
    MangaProgressPosition? pending,
  }) {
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

    if (pending != null) {
      final pendingPage = pending.page < 0 ? 0 : pending.page;
      if (pending.chapterKey.isNotEmpty) {
        final index = manga.chapterIndexByKey(pending.chapterKey);
        if (index == null) {
          return _ResolvedProgress(
            chapterIndex: manga.currentChapter.clamp(0, chapters.length - 1),
            chapterKey: pending.chapterKey,
            page: pendingPage,
            unresolved: true,
          );
        }
        return _ResolvedProgress(
          chapterIndex: index,
          chapterKey: pending.chapterKey,
          page: clampPage(index, pendingPage),
        );
      }
      final index = pending.chapter.clamp(0, chapters.length - 1);
      return _ResolvedProgress(
        chapterIndex: index,
        chapterKey: chapters[index].stableKey,
        page: clampPage(index, pendingPage),
      );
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

  int? _findChapterIndex(Manga manga, _ChapterIdentity identity) {
    final chapters = manga.chapters;
    if (identity.key.isNotEmpty) {
      for (var i = 0; i < chapters.length; i++) {
        if (chapters[i].stableKey == identity.key) return i;
      }
    }
    if (identity.aliases.isNotEmpty) {
      for (var i = 0; i < chapters.length; i++) {
        final chapter = chapters[i];
        if (identity.aliases.contains(chapter.stableKey)) return i;
        if (chapter.mergedSourceKeys.any(identity.aliases.contains)) return i;
      }
    }
    if (identity.source.isNotEmpty) {
      for (var i = 0; i < chapters.length; i++) {
        if (chapters[i].source == identity.source) return i;
      }
    }
    if (identity.title.isNotEmpty) {
      final matches = <int>[
        for (var i = 0; i < chapters.length; i++)
          if (chapters[i].title == identity.title) i,
      ];
      if (matches.length == 1) return matches.first;
    }
    return null;
  }

  _ChapterIdentity? _currentChapterIdentity() {
    final manga = _manga;
    if (manga == null) return null;
    if (_progressUnavailable && _unresolvedKey.isNotEmpty) {
      return _ChapterIdentity(
        key: _unresolvedKey,
        aliases: {_unresolvedKey},
        source: '',
        title: '',
      );
    }
    if (_progressCorrupt || manga.chapters.isEmpty) return null;
    final active = _activeIdentity;
    if (active != null) return active;
    if (_chapterIndex < 0 || _chapterIndex >= manga.chapters.length) {
      return null;
    }
    return _ChapterIdentity.of(manga.chapters[_chapterIndex]);
  }

  MangaRepository _resolveRepository() {
    final existing = _repository;
    if (existing != null) return existing;
    final repository = ref.read(mangaRepoProvider);
    _repository = repository;
    return repository;
  }

  MangaPreferences _resolvePreferences() {
    final existing = _preferences;
    if (existing != null) return existing;
    final preferences = ref.read(mangaPreferencesProvider);
    _preferences = preferences;
    return preferences;
  }

  MangaProgressSaver _ensureSaver() {
    final existing = _saver;
    if (existing != null) return existing;
    final MangaRepository repository = _resolveRepository();
    final MangaPreferences preferences = _resolvePreferences();
    final saver = MangaProgressSaver(
      onFailure: _handleSaveFailure,
      writer: (mangaId, chapterKey, chapterIndex, page) => _persistProgress(
        repository,
        preferences,
        mangaId,
        chapterKey,
        chapterIndex,
        page,
      ),
    )..bind(widget.mangaId);
    _saver = saver;
    return saver;
  }

  // Renew only the current book's grant. A rescan during reading could
  // change the active chapter list and invalidate the saved position.
  Future<bool> _reconnect(String root) => reconnectMediaFolder(context, [
    root,
  ], picker: ref.read(mangaFolderPickerProvider));

  Future<void> _load() async {
    if (_disposed || _loadInFlight) return;
    _loadInFlight = true;
    final generation = ++_loadGeneration;
    if (mounted && !_loading) {
      setState(() {
        _loading = true;
        _loadProblem = null;
      });
    } else {
      _loading = true;
      _loadProblem = null;
    }
    final MangaRepository repository = _resolveRepository();
    final MangaPreferences preferences = _resolvePreferences();
    try {
      await MangaProgressSaver.drain(widget.mangaId);
      if (!_isLoadLive(generation)) return;
      final pending = MangaProgressSaver.pendingFor(widget.mangaId);
      final manga = await repository.getMangaById(widget.mangaId);
      if (!_isLoadLive(generation)) return;
      if (manga == null || manga.chapters.isEmpty) {
        final missing = manga == null;
        _logReaderFailure(
          operation: 'openReader',
          stage: 'load',
          event: 'manga.reader.load.failed',
          cause: StateError(
            missing ? 'Manga record is missing' : 'Manga has no chapters',
          ),
          stack: StackTrace.current,
          reason: FailureReason.missing,
        );
        setState(() {
          _manga = manga;
          _loadProblem = _ReaderLoadProblem.unavailable;
          _progressUnavailable = false;
          _progressCorrupt = false;
          _loading = false;
        });
        return;
      }
      final progressState = preferences.readProgressState(manga.id);
      final requested = widget.initialChapter;
      if (progressState.isCorrupt) {
        await preferences.quarantineCorruptProgress(manga.id);
        if (!_isLoadLive(generation)) return;
        if (requested == null) {
          setState(() {
            _manga = manga;
            _progressCorrupt = true;
            _progressUnavailable = false;
            _loadProblem = null;
            _loading = false;
          });
          return;
        }
      }
      final prefs = progressState.value;
      final resolved = _resolveProgress(
        manga,
        prefs,
        pending: requested == null ? pending : null,
      );
      if (requested == null && resolved.unresolved) {
        setState(() {
          _manga = manga;
          _progressUnavailable = true;
          _progressCorrupt = false;
          _unresolvedKey = resolved.chapterKey;
          _loadProblem = null;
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
      if (!_isLoadLive(generation)) return;
      final saver = _ensureSaver();
      saver.schedule(chapter.stableKey, clamped.chapter, clamped.page);
      setState(() {
        _manga = manga;
        _chapterIndex = clamped.chapter;
        _page = clamped.page;
        _mode = initialMode;
        // A manual change in details takes precedence over an old mirror.
        _completed =
            manga.completed ||
            (manga.readingStatus == null && (prefs?.completed ?? false));
        _saver = saver;
        _loadProblem = null;
        _progressUnavailable = false;
        _progressCorrupt = false;
        _emptyChapter = false;
        _unresolvedKey = '';
        _activeIdentity = _ChapterIdentity.of(chapter);
        _loading = false;
      });
      _schedulePrefetch();
    } catch (error, stack) {
      if (!_isLoadLive(generation)) return;
      _logReaderFailure(
        operation: 'openReader',
        stage: 'load',
        event: 'manga.reader.load.failed',
        cause: error,
        stack: stack,
      );
      setState(() {
        _loadProblem = _ReaderLoadProblem.loadFailed;
        _loading = false;
      });
    } finally {
      if (generation == _loadGeneration) _loadInFlight = false;
    }
  }

  Future<MangaProgressWriteResult> _persistProgress(
    MangaRepository repository,
    MangaPreferences preferences,
    int mangaId,
    String chapterKey,
    int chapterIndex,
    int page,
  ) async {
    final MangaProgress? saved;
    try {
      if (chapterKey.isNotEmpty) {
        saved = await repository.saveProgressByKey(mangaId, chapterKey, page);
      } else {
        saved = await repository.saveProgress(mangaId, chapterIndex, page);
      }
    } catch (error, stack) {
      Error.throwWithStackTrace(
        MangaProgressSaveFailure(MangaProgressSaveStage.primary, error, stack),
        stack,
      );
    }
    if (saved == null) {
      throw MangaProgressSaveFailure(
        MangaProgressSaveStage.primary,
        StateError('Manga progress target is missing'),
        StackTrace.current,
        FailureReason.missing,
      );
    }
    try {
      final mirrored = await preferences.writeProgress(mangaId, saved);
      if (!mirrored) {
        return const MangaProgressWriteResult.mirrorFailed(WriteRejected());
      }
      return const MangaProgressWriteResult.saved();
    } catch (error, stack) {
      return MangaProgressWriteResult.mirrorFailed(error, stack);
    }
  }

  void _handleSaveFailure(MangaProgressSaveFailure failure) {
    final stage = failure.stage == MangaProgressSaveStage.primary
        ? 'repository'
        : 'preferences';
    final operation = OperationFailure(
      OperationAttempt('persistProgress'),
      stage,
      failure.cause,
      failure.stackTrace ?? StackTrace.current,
      reason: failure.reason,
    );
    AppLog.warning(
      'Manga reading progress could not be saved.',
      event: 'manga.progress.persist.failed',
      source: 'manga_reader_progress',
      data: {...operation.fields, 'mangaId': widget.mangaId},
      error: failure.cause,
      stackTrace: failure.stackTrace,
    );
    if (!mounted || _disposed) return;
    _showProgressSaveFailure();
  }

  void _showProgressSaveFailure() {
    if (_saveFailureVisible) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    _saveFailureVisible = true;
    final controller = messenger.showSnackBar(
      SnackBar(
        content: Text(context.l10n.mangaProgressSaveFailed),
        action: SnackBarAction(
          label: context.l10n.commonRetry,
          onPressed: () {
            unawaited(_saver?.retry() ?? Future<void>.value());
          },
        ),
      ),
    );
    unawaited(
      controller.closed.then((_) {
        _saveFailureVisible = false;
      }),
    );
  }

  void _chapterLoadFailed(
    Object error,
    String root,
    Future<void> Function() retry,
  ) {
    if (mangaPageFailureReason(error) != 'accessDenied') {
      _showRetryMessage(context.l10n.mangaReaderImageError, retry);
      return;
    }
    _showRetryMessage(context.l10n.scanAccessDenied, () async {
      if (await _reconnect(root) && mounted && !_disposed) await retry();
    }, actionLabel: context.l10n.folderReconnect);
  }

  void _showRetryMessage(
    String message,
    Future<void> Function() retry, {
    String? actionLabel,
  }) {
    if (!mounted || _disposed) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: actionLabel ?? context.l10n.commonRetry,
          onPressed: () {
            unawaited(retry());
          },
        ),
      ),
    );
  }

  void _logReaderFailure({
    required String operation,
    required String stage,
    required String event,
    required Object cause,
    required StackTrace stack,
    FailureReason? reason,
  }) {
    final failure = OperationFailure(
      OperationAttempt(operation),
      stage,
      cause,
      stack,
      reason: reason,
    );
    AppLog.warning(
      'Manga reader operation could not be completed.',
      event: event,
      source: 'manga_reader_host',
      data: {...failure.fields, 'mangaId': widget.mangaId},
      error: cause,
      stackTrace: stack,
    );
  }

  void _logCompletionFailure(
    String stage,
    Object cause,
    StackTrace stack, {
    FailureReason? reason,
  }) {
    final failure = OperationFailure(
      OperationAttempt('completeManga'),
      stage,
      cause,
      stack,
      reason: reason,
    );
    AppLog.warning(
      'Manga completion could not be completed.',
      event: 'manga.progress.complete.failed',
      source: 'manga_reader_host',
      data: {...failure.fields, 'mangaId': widget.mangaId},
      error: cause,
      stackTrace: stack,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_saver?.flush() ?? Future<void>.value());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _loadGeneration++;
    _chapterGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    final pendingMirror = _pendingMirrorProgress;
    if (pendingMirror != null) {
      unawaited(_writeMirrorProgress(pendingMirror));
    }
    unawaited(_saver?.dispose() ?? Future<void>.value());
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
    final target = _ChapterIdentity.of(manga.chapters[index]);
    _switchingChapter = true;
    final generation = ++_chapterGeneration;
    try {
      await _saver?.flush();
      if (!_isChapterLive(generation)) return;
      final currentManga = _manga;
      if (currentManga == null) return;
      final resolved = _findChapterIndex(currentManga, target);
      if (resolved == null) {
        await _reloadManga();
        return;
      }
      final next = currentManga.chapters[resolved];
      if (next.pages.isEmpty) {
        if (!mounted || _disposed) return;
        _showMessage(context.l10n.mangaReaderEmptyChapter);
        return;
      }
      final previous = _previousChapterPages(currentManga);
      try {
        await _loader.prepareChapter(next.pages, next.pages.first);
      } catch (error, stack) {
        if (!_isChapterLive(generation)) return;
        _logReaderFailure(
          operation: 'openChapter',
          stage: 'prepare',
          event: 'manga.reader.chapter.failed',
          cause: error,
          stack: stack,
        );
        if (previous != null) {
          await _loader.beginChapter(previous);
          if (!_isChapterLive(generation)) return;
        }
        if (!mounted || _disposed) return;
        _chapterLoadFailed(
          error,
          currentManga.rootPath,
          () => _openChapter(index),
        );
        return;
      }
      if (!_isChapterLive(generation)) return;
      setState(() {
        _chapterIndex = resolved;
        _page = 0;
        _pageAspects.clear();
        _progressUnavailable = false;
        _progressCorrupt = false;
        _emptyChapter = false;
        _unresolvedKey = '';
        _activeIdentity = _ChapterIdentity.of(next);
      });
      _ensureSaver().schedule(next.stableKey, resolved, 0);
      _schedulePrefetch();
    } finally {
      _switchingChapter = false;
    }
  }

  List<MangaPage>? _previousChapterPages(Manga manga) {
    if (_chapterIndex < 0 || _chapterIndex >= manga.chapters.length) {
      return null;
    }
    return manga.chapters[_chapterIndex].pages;
  }

  Future<void> _openSelectedChapter(_ChapterIdentity target) async {
    final previousManga = _manga;
    final previousPages = previousManga == null
        ? null
        : _previousChapterPages(previousManga);
    _switchingChapter = true;
    final generation = ++_chapterGeneration;
    try {
      await _saver?.flush();
      if (!_isChapterLive(generation)) return;
      final MangaRepository repository = _resolveRepository();
      Manga? updated;
      try {
        updated = await repository.getMangaById(widget.mangaId);
      } catch (error, stack) {
        if (!_isChapterLive(generation)) return;
        _logReaderFailure(
          operation: 'openChapter',
          stage: 'reload',
          event: 'manga.reader.chapter.failed',
          cause: error,
          stack: stack,
        );
        if (!mounted || _disposed) return;
        _showRetryMessage(
          context.l10n.commonOperationFailed,
          () => _openSelectedChapter(target),
        );
        return;
      }
      if (!_isChapterLive(generation)) return;
      if (updated == null || updated.chapters.isEmpty) {
        await _showUnavailableAfterMutation(
          updated,
          generation,
          missing: updated == null,
        );
        return;
      }
      final resolved = _findChapterIndex(updated, target);
      if (resolved == null) {
        await _showUnresolvedAfterMutation(updated, target.key, generation);
        return;
      }
      final next = updated.chapters[resolved];
      if (next.pages.isEmpty) {
        await _showEmptyAfterMutation(updated, resolved, generation);
        return;
      }
      try {
        await _loader.prepareChapter(next.pages, next.pages.first);
      } catch (error, stack) {
        if (!_isChapterLive(generation)) return;
        _logReaderFailure(
          operation: 'openChapter',
          stage: 'prepare',
          event: 'manga.reader.chapter.failed',
          cause: error,
          stack: stack,
        );
        if (previousPages != null) {
          await _loader.beginChapter(previousPages);
          if (!_isChapterLive(generation)) return;
        }
        if (!mounted || _disposed) return;
        _chapterLoadFailed(
          error,
          updated.rootPath,
          () => _openSelectedChapter(target),
        );
        return;
      }
      if (!_isChapterLive(generation)) return;
      setState(() {
        _manga = updated;
        _chapterIndex = resolved;
        _page = 0;
        _pageAspects.clear();
        _progressUnavailable = false;
        _progressCorrupt = false;
        _emptyChapter = false;
        _unresolvedKey = '';
        _loadProblem = null;
        _activeIdentity = _ChapterIdentity.of(next);
      });
      _ensureSaver().schedule(next.stableKey, resolved, 0);
      _schedulePrefetch();
    } finally {
      _switchingChapter = false;
    }
  }

  Future<void> _resetLoaderChapter(int generation) async {
    try {
      await _loader.beginChapter(const []);
    } catch (_) {
      // The pinned chapter is being released; a failed release must not leave
      // the previous chapter visible.
    }
    if (!_isChapterLive(generation)) return;
  }

  Future<void> _showUnavailableAfterMutation(
    Manga? updated,
    int generation, {
    required bool missing,
  }) async {
    if (!_isChapterLive(generation)) return;
    _logReaderFailure(
      operation: 'reloadChapters',
      stage: 'reload',
      event: 'manga.reader.chapter.failed',
      cause: StateError(
        missing ? 'Manga record is missing' : 'Manga has no chapters',
      ),
      stack: StackTrace.current,
      reason: FailureReason.missing,
    );
    _saver?.cancel();
    await _resetLoaderChapter(generation);
    if (!_isChapterLive(generation)) return;
    setState(() {
      _manga = updated;
      _loadProblem = _ReaderLoadProblem.unavailable;
      _progressUnavailable = false;
      _progressCorrupt = false;
      _emptyChapter = false;
      _chapterIndex = 0;
      _page = 0;
      _pageAspects.clear();
      _activeIdentity = null;
    });
  }

  Future<void> _showUnresolvedAfterMutation(
    Manga updated,
    String key,
    int generation,
  ) async {
    if (!_isChapterLive(generation)) return;
    _saver?.cancel();
    await _resetLoaderChapter(generation);
    if (!_isChapterLive(generation)) return;
    setState(() {
      _manga = updated;
      _progressUnavailable = true;
      _progressCorrupt = false;
      _emptyChapter = false;
      _unresolvedKey = key;
      _chapterIndex = 0;
      _page = 0;
      _pageAspects.clear();
      _loadProblem = null;
      _activeIdentity = null;
    });
  }

  Future<void> _showEmptyAfterMutation(
    Manga updated,
    int index,
    int generation,
  ) async {
    if (!_isChapterLive(generation)) return;
    _saver?.cancel();
    await _resetLoaderChapter(generation);
    if (!_isChapterLive(generation)) return;
    setState(() {
      _manga = updated;
      _chapterIndex = index;
      _page = 0;
      _pageAspects.clear();
      _emptyChapter = true;
      _progressUnavailable = false;
      _progressCorrupt = false;
      _loadProblem = null;
      _activeIdentity = _ChapterIdentity.of(updated.chapters[index]);
    });
  }

  Future<void> _finishManga() async {
    final manga = _manga;
    if (manga == null || _finishing || _disposed) return;
    _finishing = true;
    try {
      final MangaRepository repository = _resolveRepository();
      final MangaPreferences preferences = _resolvePreferences();
      final saver = _saver;
      await saver?.flush();
      if (_disposed) return;
      if (saver != null &&
          saver.hasPendingWrite &&
          saver.lastFailureStage != MangaProgressSaveStage.mirror) {
        _showProgressSaveFailure();
        return;
      }
      MangaProgress? progress;
      try {
        progress = await repository.completeManga(manga.id);
      } catch (error, stack) {
        _logCompletionFailure('commit', error, stack);
        if (!_disposed && mounted) {
          _showRetryMessage(context.l10n.mangaCompletionFailed, _finishManga);
        }
        return;
      }
      if (progress == null) {
        _logCompletionFailure(
          'commit',
          StateError('Manga record is missing'),
          StackTrace.current,
          reason: FailureReason.missing,
        );
        if (!_disposed && mounted) {
          _showRetryMessage(context.l10n.mangaCompletionFailed, _finishManga);
        }
        return;
      }
      var mirrorSaved = true;
      try {
        mirrorSaved = await preferences.writeProgress(manga.id, progress);
        if (!mirrorSaved) {
          throw const WriteRejected();
        }
      } catch (error, stack) {
        mirrorSaved = false;
        _pendingMirrorProgress = progress;
        _logCompletionFailure('preferences', error, stack);
        if (!_disposed && mounted) {
          _showRetryMessage(
            context.l10n.mangaCompletionMirrorFailed,
            _retryCompletionMirror,
          );
        } else if (_disposed) {
          unawaited(_retryCompletionMirror());
        }
      }
      Manga? updated;
      var reloadFailed = false;
      try {
        updated = await repository.getMangaById(manga.id);
        if (updated == null) {
          reloadFailed = true;
          _logCompletionFailure(
            'reload',
            StateError('Manga record is missing after completion'),
            StackTrace.current,
            reason: FailureReason.missing,
          );
        }
      } catch (error, stack) {
        reloadFailed = true;
        _logCompletionFailure('reload', error, stack);
      }
      if (_disposed) return;
      setState(() {
        _completed = true;
        if (updated != null) {
          _manga = updated;
        }
        if (mirrorSaved) _pendingMirrorProgress = null;
      });
      if (reloadFailed && mounted) {
        _showRetryMessage(
          context.l10n.mangaCompletionReloadFailed,
          _retryCompletionReload,
        );
      }
    } finally {
      _finishing = false;
    }
  }

  Future<void> _retryCompletionMirror() async {
    final progress = _pendingMirrorProgress;
    if (progress == null) return;
    await _writeMirrorProgress(progress);
  }

  Future<void> _writeMirrorProgress(MangaProgress progress) async {
    final preferences = _preferences;
    if (preferences == null) return;
    try {
      final saved = await preferences.writeProgress(widget.mangaId, progress);
      if (!saved) throw const WriteRejected();
      if (identical(_pendingMirrorProgress, progress)) {
        _pendingMirrorProgress = null;
      }
    } catch (error, stack) {
      _logCompletionFailure('preferences', error, stack);
      if (mounted && !_disposed) {
        _showRetryMessage(
          context.l10n.mangaCompletionMirrorFailed,
          _retryCompletionMirror,
        );
      }
    }
  }

  Future<void> _retryCompletionReload() async {
    final repository = _repository;
    if (repository == null || _disposed) return;
    try {
      final updated = await repository.getMangaById(widget.mangaId);
      if (!mounted || _disposed) return;
      if (updated == null) {
        _logCompletionFailure(
          'reload',
          StateError('Manga record is missing after completion'),
          StackTrace.current,
          reason: FailureReason.missing,
        );
        _showRetryMessage(
          context.l10n.mangaCompletionReloadFailed,
          _retryCompletionReload,
        );
        return;
      }
      setState(() {
        _manga = updated;
        _completed = true;
      });
    } catch (error, stack) {
      if (!_disposed) {
        _logCompletionFailure('reload', error, stack);
        if (mounted && !_disposed) {
          _showRetryMessage(
            context.l10n.mangaCompletionReloadFailed,
            _retryCompletionReload,
          );
        }
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted || _disposed) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showChapterSheet() async {
    final manga = _manga;
    if (manga == null || manga.chapters.isEmpty) return;
    final priorIdentity = _currentChapterIdentity();
    final saver = _saver;
    await saver?.flush();
    if (!mounted || _disposed) return;
    final scan = ref.read(mangaScanProvider.notifier);
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: (_progressUnavailable || _progressCorrupt)
          ? null
          : _chapterIndex,
      artworkSource: _coverPath,
      notice: _progressUnavailable
          ? context.l10n.mangaProgressUnavailableBody
          : _progressCorrupt
          ? context.l10n.mangaProgressCorruptBody
          : null,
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
    if (!mounted || _disposed) return;
    if (selected != null && selected >= 0 && selected < manga.chapters.length) {
      await _openSelectedChapter(_ChapterIdentity.of(manga.chapters[selected]));
    } else {
      await _reloadManga(identity: priorIdentity);
    }
  }

  Future<void> _reloadManga({_ChapterIdentity? identity}) async {
    final manga = _manga;
    if (manga == null || _disposed) return;
    identity ??= _currentChapterIdentity();
    final previousPage = _page;
    final generation = ++_chapterGeneration;
    final MangaRepository repository = _resolveRepository();
    Manga? updated;
    try {
      updated = await repository.getMangaById(widget.mangaId);
    } catch (error, stack) {
      if (!_isChapterLive(generation)) return;
      _logReaderFailure(
        operation: 'reloadChapters',
        stage: 'reload',
        event: 'manga.reader.chapter.failed',
        cause: error,
        stack: stack,
      );
      if (!mounted || _disposed) return;
      _showRetryMessage(context.l10n.commonOperationFailed, _reloadManga);
      return;
    }
    if (!_isChapterLive(generation)) return;
    if (updated == null || updated.chapters.isEmpty) {
      await _showUnavailableAfterMutation(
        updated,
        generation,
        missing: updated == null,
      );
      return;
    }
    final resolved = identity == null
        ? null
        : _findChapterIndex(updated, identity);
    if (resolved == null) {
      if (identity == null) {
        if (!_isChapterLive(generation)) return;
        setState(() {
          _manga = updated;
          _loading = false;
        });
        return;
      }
      await _showUnresolvedAfterMutation(updated, identity.key, generation);
      return;
    }
    final chapter = updated.chapters[resolved];
    if (chapter.pages.isEmpty) {
      await _showEmptyAfterMutation(updated, resolved, generation);
      return;
    }
    try {
      await _loader.beginChapter(chapter.pages);
    } catch (error, stack) {
      if (!_isChapterLive(generation)) return;
      _logReaderFailure(
        operation: 'reloadChapters',
        stage: 'prepare',
        event: 'manga.reader.chapter.failed',
        cause: error,
        stack: stack,
      );
      if (!mounted || _disposed) return;
      _showRetryMessage(context.l10n.commonOperationFailed, _reloadManga);
      return;
    }
    if (!_isChapterLive(generation)) return;
    final sameIdentity =
        identity != null &&
        (identity.key == chapter.stableKey ||
            identity.aliases.contains(chapter.stableKey) ||
            chapter.mergedSourceKeys.any(identity.aliases.contains));
    final nextPage = sameIdentity
        ? previousPage.clamp(0, chapter.pages.length - 1)
        : 0;
    final pageAdjusted =
        nextPage != previousPage ||
        (identity != null && identity.key != chapter.stableKey);
    final chapterIndexChanged = _chapterIndex != resolved;
    setState(() {
      _manga = updated;
      _chapterIndex = resolved;
      _page = nextPage;
      _pageAspects.clear();
      _progressUnavailable = false;
      _progressCorrupt = false;
      _emptyChapter = false;
      _unresolvedKey = '';
      _loadProblem = null;
      _activeIdentity = _ChapterIdentity.of(chapter);
    });
    final saver = _ensureSaver();
    if (pageAdjusted || chapterIndexChanged) {
      saver.schedule(chapter.stableKey, resolved, nextPage);
    }
    _schedulePrefetch();
  }

  bool _isLiveChapter(int chapterIndex, MangaChapter chapter) {
    final manga = _manga;
    if (manga == null ||
        chapterIndex != _chapterIndex ||
        chapterIndex < 0 ||
        chapterIndex >= manga.chapters.length) {
      return false;
    }
    final current = manga.chapters[chapterIndex];
    return current.stableKey == chapter.stableKey &&
        current.source == chapter.source;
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
        pageIndex >= manga.chapters[chapterIndex].pages.length ||
        manga.chapters[chapterIndex].stableKey != chapterKey) {
      return;
    }
    if (!ratio.isFinite || ratio <= 0) return;
    final previous = _pageAspects[pageIndex];
    if (previous != null && (previous - ratio).abs() < .0005) return;
    setState(() {
      _pageAspects[pageIndex] = ratio;
    });
  }

  Widget _readerMessage(
    BuildContext context, {
    required String title,
    String? body,
    bool showChooseChapter = false,
    bool showRetry = false,
  }) {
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
                        title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (body != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          body,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: context.appTheme.textMuted),
                        ),
                      ],
                      if (showChooseChapter || showRetry) ...[
                        const SizedBox(height: AppSpacing.lg),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            if (showChooseChapter)
                              FilledButton(
                                onPressed: () {
                                  unawaited(_showChapterSheet());
                                },
                                child: Text(l10n.mangaChooseChapter),
                              ),
                            if (showRetry)
                              OutlinedButton(
                                onPressed: () {
                                  unawaited(_load());
                                },
                                child: Text(l10n.commonRetry),
                              ),
                          ],
                        ),
                      ],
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
      return _readerMessage(
        context,
        title: context.l10n.mangaProgressCorrupt,
        body: context.l10n.mangaProgressCorruptBody,
        showChooseChapter: (manga?.chapters.isNotEmpty ?? false),
      );
    }
    if (_progressUnavailable) {
      return _readerMessage(
        context,
        title: context.l10n.mangaProgressUnavailable,
        body: context.l10n.mangaProgressUnavailableBody,
        showChooseChapter: (manga?.chapters.isNotEmpty ?? false),
      );
    }
    if (_loadProblem == _ReaderLoadProblem.loadFailed) {
      return _readerMessage(
        context,
        title: context.l10n.mangaReaderLoadFailed,
        body: context.l10n.mangaReaderLoadFailedBody,
        showRetry: true,
      );
    }
    if (_loadProblem == _ReaderLoadProblem.unavailable || manga == null) {
      return _readerMessage(
        context,
        title: context.l10n.mangaReaderUnavailable,
        body: context.l10n.mangaReaderUnavailableBody,
        showRetry: true,
      );
    }
    if (manga.chapters.isEmpty) {
      return _readerMessage(
        context,
        title: context.l10n.mangaReaderUnavailable,
        body: context.l10n.mangaReaderUnavailableBody,
        showRetry: true,
      );
    }
    final chapterIndex = _chapterIndex.clamp(0, manga.chapters.length - 1);
    final chapter = manga.chapters[chapterIndex];
    if (_emptyChapter || chapter.pages.isEmpty) {
      return _readerMessage(
        context,
        title: context.l10n.mangaReaderEmptyChapter,
        showChooseChapter: manga.chapters.length > 1,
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
            retryBytes: () => _loader.retry(chapter.pages[index]),
            reconnect: () => _reconnect(manga.rootPath),
            onDecodeError: (bytes) =>
                _loader.reject(chapter.pages[index], bytes),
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
        key: ValueKey('${manga.id}:$chapterIdentity:${chapter.pages.length}'),
        title: manga.title,
        chapterTitle: chapter.title,
        chapterIndex: chapterIndex,
        chapterCount: manga.chapters.length,
        pages: pages,
        initialPage: initialPage,
        initialMode: _mode,
        onChooseChapter: _showChapterSheet,
        onPageChanged: (page) {
          if (_disposed || !_isLiveChapter(chapterIndex, chapter)) return;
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
