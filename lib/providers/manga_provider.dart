import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logger.dart';
import '../data/repositories/manga_repository.dart';
import '../data/services/manga_content_hash.dart';
import '../data/services/manga_cover_cache.dart';
import '../data/services/manga_documents.dart';
import '../data/services/manga_duplicates.dart';
import '../data/services/manga_fingerprints.dart';
import '../data/services/manga_index_models.dart';
import '../data/services/manga_preferences.dart';
import '../data/services/manga_scan_metrics.dart';
import '../data/services/manga_scanner.dart';
import '../domain/manga.dart';
import '../presentation/manga_reader/reader_behavior.dart';
import 'library_provider.dart';

final mangaRepoProvider = Provider<MangaRepository>((ref) {
  throw UnimplementedError(
    'mangaRepoProvider was not initialized in main.dart',
  );
});

final mangaCoverDirectoryProvider = Provider<Directory>((ref) {
  throw UnimplementedError(
    'mangaCoverDirectoryProvider was not initialized in main.dart',
  );
});

final mangaScannerProvider = Provider<MangaScanner>((ref) {
  return MangaScanner(
    coverCache: MangaCoverCache(ref.watch(mangaCoverDirectoryProvider)),
  );
});

final mangaPreferencesProvider = Provider<MangaPreferences>((ref) {
  return MangaPreferences(ref.watch(sharedPrefsProvider));
});

final mangaLibraryProvider = StreamProvider<List<Manga>>((ref) {
  return ref.watch(mangaRepoProvider).watchLibrary();
});

final mangaByIdProvider = StreamProvider.family<Manga?, int>((ref, id) {
  return ref.watch(mangaRepoProvider).watchMangaById(id);
});

typedef MangaFolderPicker = Future<String?> Function();

final mangaFolderPickerProvider = Provider<MangaFolderPicker>((ref) {
  return MangaDocuments.pickMangaFolder;
});

final mangaFoldersProvider =
    StateNotifierProvider<MangaFoldersNotifier, List<String>>((ref) {
      return MangaFoldersNotifier(ref.watch(mangaPreferencesProvider));
    });

class MangaFoldersNotifier extends StateNotifier<List<String>> {
  MangaFoldersNotifier(this._preferences) : super(_preferences.readFolders());

  final MangaPreferences _preferences;

  void addRoot(String root) {
    final normalized = MangaRepository.normalizeRoot(root);
    if (state.contains(normalized)) return;
    state = [...state, normalized];
    _preferences.writeFolders(state);
  }

  void removeRoot(String root) {
    final normalized = MangaRepository.normalizeRoot(root);
    if (!state.contains(normalized)) return;
    state = state.where((item) => item != normalized).toList();
    _preferences.writeFolders(state);
  }
}

final mangaAutoMergeProvider =
    StateNotifierProvider<MangaAutoMergeNotifier, bool>((ref) {
      return MangaAutoMergeNotifier(ref.watch(mangaPreferencesProvider));
    });

class MangaAutoMergeNotifier extends StateNotifier<bool> {
  MangaAutoMergeNotifier(this._preferences)
    : super(_preferences.readAutoMerge());

  final MangaPreferences _preferences;

  Future<void> setAutoMerge(bool enabled) async {
    if (state == enabled) return;
    state = enabled;
    await _preferences.writeAutoMerge(enabled);
  }

  Future<void> toggle() => setAutoMerge(!state);
}

final mangaIgnoredEntriesProvider =
    StateNotifierProvider<MangaIgnoredEntriesNotifier, List<MangaIgnoredEntry>>(
      (ref) {
        return MangaIgnoredEntriesNotifier(ref.watch(mangaPreferencesProvider));
      },
    );

class MangaIgnoredEntriesNotifier
    extends StateNotifier<List<MangaIgnoredEntry>> {
  MangaIgnoredEntriesNotifier(this._preferences)
    : super(_preferences.readIgnoredEntries());

  final MangaPreferences _preferences;

  void reload() {
    state = _preferences.readIgnoredEntries();
  }

  Future<void> remove(String key) async {
    await _preferences.removeIgnoredEntry(key);
    reload();
  }
}

final mangaDuplicateHintDismissedProvider =
    StateNotifierProvider<MangaDuplicateHintDismissedNotifier, bool>((ref) {
      return MangaDuplicateHintDismissedNotifier(
        ref.watch(mangaPreferencesProvider),
      );
    });

class MangaDuplicateHintDismissedNotifier extends StateNotifier<bool> {
  MangaDuplicateHintDismissedNotifier(this._preferences)
    : super(_preferences.readDuplicateHintSeen());

  final MangaPreferences _preferences;

  Future<void> dismiss() async {
    if (state) return;
    state = true;
    await _preferences.writeDuplicateHintSeen(true);
  }
}

class MangaScanState {
  const MangaScanState({
    this.running = false,
    this.error,
    this.warnings = const [],
    this.lastScan,
    this.scanningRoot,
    this.duplicateHintVisible = false,
  });

  final bool running;
  final String? error;
  final List<String> warnings;
  final DateTime? lastScan;
  final String? scanningRoot;
  final bool duplicateHintVisible;
}

final mangaScanProvider =
    StateNotifierProvider<MangaScanController, MangaScanState>((ref) {
      final preferences = ref.watch(mangaPreferencesProvider);
      final ignoredNotifier = ref.read(mangaIgnoredEntriesProvider.notifier);
      return MangaScanController(
        repository: ref.watch(mangaRepoProvider),
        scanner: ref.watch(mangaScannerProvider),
        folders: ref.read(mangaFoldersProvider.notifier),
        preferences: preferences,
        coverDirectory: ref.watch(mangaCoverDirectoryProvider),
        onPolicyChanged: ignoredNotifier.reload,
      );
    });

class MangaScanController extends StateNotifier<MangaScanState> {
  MangaScanController({
    required MangaRepository repository,
    required MangaScanner scanner,
    required MangaFoldersNotifier folders,
    MangaPreferences? preferences,
    Directory? coverDirectory,
    void Function()? onPolicyChanged,
  }) : _repository = repository,
       _scanner = scanner,
       _folders = folders,
       _preferences = preferences,
       _coverDirectory = coverDirectory,
       _onPolicyChanged = onPolicyChanged,
       super(const MangaScanState());

  final MangaRepository _repository;
  final MangaScanner _scanner;
  final MangaFoldersNotifier _folders;
  final MangaPreferences? _preferences;
  final Directory? _coverDirectory;
  final void Function()? _onPolicyChanged;

  String _message(Object error) {
    if (error is MangaScanException) return error.message;
    return error.toString();
  }

  MangaScanOptions _scanOptions() {
    final preferences = _preferences;
    if (preferences == null) return const MangaScanOptions();
    final entries = preferences.readIgnoredEntries();
    return MangaScanOptions(
      autoMerge: preferences.readAutoMerge(),
      ignoredTitleKeys: {
        for (final entry in entries)
          if (entry.isTitle) entry.key,
      },
      ignoredChapterKeys: {
        for (final entry in entries)
          if (!entry.isTitle) entry.key,
      },
      mergedGroups: preferences.mergedGroupKeys(),
      hashMismatches: preferences.readHashMismatches(),
    );
  }

  bool _hasDuplicates(Iterable<Manga> mangas) => mangas.any(
    (manga) =>
        manga.isDuplicate ||
        manga.chapters.any((chapter) => chapter.isDuplicate),
  );

  bool _shouldShowHint(Iterable<Manga> mangas) {
    final preferences = _preferences;
    if (preferences == null) return false;
    return _hasDuplicates(mangas) && !preferences.readDuplicateHintSeen();
  }

  Future<List<Manga>> _loadCachedLibrary() async {
    try {
      return await _repository.getAllMangas();
    } on UnimplementedError {
      return const <Manga>[];
    } on NoSuchMethodError {
      return const <Manga>[];
    }
  }

  Future<void> _persistScanResultPolicy(MangaScanResult result) async {
    final preferences = _preferences;
    if (preferences == null) return;
    if (result.hashMismatches.isNotEmpty) {
      await preferences.addHashMismatches(result.hashMismatches);
    }
    if (result.decisionMigrations.isNotEmpty) {
      await preferences.migrateMergeDecisions(result.decisionMigrations);
    }
  }

  Future<List<Manga>> _reconcileMangas(
    String root,
    List<Manga> scanned,
    MangaScanOptions options, {
    Set<String> failedLocations = const {},
  }) async {
    await measureMangaScanStage(
      MangaScanStage.reconcile,
      () => _repository.reconcileScan(
        root,
        scanned,
        failedLocations: failedLocations,
      ),
    );
    final knownMismatches =
        _preferences?.readHashMismatches() ?? options.hashMismatches;
    final discoveredMismatches = <String>{};
    final decisionMigrations = <String, String>{};
    try {
      final resolved = await measureMangaScanStage(
        MangaScanStage.resolveDuplicates,
        () => _repository.resolveLibraryDuplicates(
          options,
          knownMismatches: knownMismatches,
          discoveredMismatches: discoveredMismatches,
          decisionMigrations: decisionMigrations,
        ),
      );
      final preferences = _preferences;
      if (preferences != null) {
        if (discoveredMismatches.isNotEmpty) {
          await preferences.addHashMismatches(discoveredMismatches);
        }
        if (decisionMigrations.isNotEmpty) {
          await preferences.migrateMergeDecisions(decisionMigrations);
        }
      }
      return resolved;
    } on UnimplementedError {
      return _repository.getAllMangas();
    } on NoSuchMethodError {
      return _repository.getAllMangas();
    }
  }

  void _logScanMetrics(MangaScanMetrics metrics) {
    talker.info(metrics.formatSummary());
  }

  Future<bool> addFolder(String path) async {
    if (state.running) return false;
    final root = MangaRepository.normalizeRoot(path);
    final alreadySaved = _folders.state.contains(root);
    final ok = await _scanRoot(root);
    if (ok && !alreadySaved) _folders.addRoot(root);
    return ok;
  }

  Future<void> rescanAll() async {
    if (state.running) return;
    final roots = List<String>.from(_folders.state);
    if (roots.isEmpty) return;
    await measureMangaScan(() async {
      state = const MangaScanState(running: true);
      final warnings = <String>[];
      final errors = <String>[];
      var hasDuplicates = false;
      for (final root in roots) {
        if (!mounted) return;
        state = MangaScanState(
          running: true,
          scanningRoot: root,
          warnings: warnings,
        );
        try {
          var options = _scanOptions();
          final cachedLibrary = await _loadCachedLibrary();
          final result = await _scanner.scan(
            root,
            options: options,
            cachedLibrary: cachedLibrary,
          );
          await _persistScanResultPolicy(result);
          options = _scanOptions();
          final mangas = await _reconcileMangas(
            root,
            result.mangas,
            options,
            failedLocations: result.failedLocations,
          );
          if (_hasDuplicates(mangas)) hasDuplicates = true;
          warnings.addAll(result.warnings);
          for (final failure in result.failures) {
            errors.add('${_displayName(root)}: ${failure.message}');
          }
        } catch (error) {
          errors.add('${_displayName(root)}: ${_message(error)}');
        }
      }
      if (!mounted) return;
      final showHint =
          hasDuplicates && !(_preferences?.readDuplicateHintSeen() ?? true);
      state = MangaScanState(
        lastScan: DateTime.now(),
        warnings: warnings,
        error: errors.isEmpty ? null : errors.join('\n'),
        duplicateHintVisible: showHint,
      );
    }, onComplete: _logScanMetrics);
  }

  Future<void> rescanRoot(String root) async {
    if (state.running) return;
    await _scanRoot(MangaRepository.normalizeRoot(root));
  }

  Future<void> removeFolder(String root) async {
    if (state.running) return;
    final normalized = MangaRepository.normalizeRoot(root);
    await _repository.removeRoot(normalized);
    _folders.removeRoot(normalized);
    if (mounted) {
      state = MangaScanState(
        lastScan: state.lastScan,
        warnings: state.warnings,
      );
    }
  }

  Future<bool> _scanRoot(String root) => measureMangaScan<bool>(() async {
    state = MangaScanState(running: true, scanningRoot: root);
    try {
      var options = _scanOptions();
      final cachedLibrary = await _loadCachedLibrary();
      final result = await _scanner.scan(
        root,
        options: options,
        cachedLibrary: cachedLibrary,
      );
      await _persistScanResultPolicy(result);
      options = _scanOptions();
      final mangas = await _reconcileMangas(
        root,
        result.mangas,
        options,
        failedLocations: result.failedLocations,
      );
      if (!mounted) return false;
      final failures = result.failures
          .map((failure) => '${_displayName(root)}: ${failure.message}')
          .join('\n');
      state = MangaScanState(
        lastScan: DateTime.now(),
        warnings: result.warnings,
        error: failures.isEmpty ? null : failures,
        duplicateHintVisible: _shouldShowHint(mangas),
      );
      return true;
    } catch (error) {
      if (!mounted) return false;
      state = MangaScanState(lastScan: DateTime.now(), error: _message(error));
      return false;
    }
  }, onComplete: _logScanMetrics);

  Future<void> dismissDuplicateHint() async {
    await _preferences?.writeDuplicateHintSeen(true);
    if (!mounted || !state.duplicateHintVisible) return;
    state = MangaScanState(
      running: state.running,
      error: state.error,
      warnings: state.warnings,
      lastScan: state.lastScan,
      scanningRoot: state.scanningRoot,
      duplicateHintVisible: false,
    );
  }

  Future<void> _setHintAfterMutation() async {
    if (!mounted) return;
    final library = await _repository.getAllMangas();
    final show =
        _hasDuplicates(library) &&
        !(_preferences?.readDuplicateHintSeen() ?? true);
    if (state.duplicateHintVisible == show) return;
    state = MangaScanState(
      running: state.running,
      error: state.error,
      warnings: state.warnings,
      lastScan: state.lastScan,
      scanningRoot: state.scanningRoot,
      duplicateHintVisible: show,
    );
  }

  Future<void> _deleteCachedCover(Manga manga) async {
    final directory = _coverDirectory;
    if (directory == null) return;
    final cacheRoot = '${directory.absolute.path}${Platform.pathSeparator}';
    for (final path in [manga.coverCachePath, manga.metadataCoverCachePath]) {
      if (path == null || path.isEmpty) continue;
      try {
        final file = File(path).absolute;
        if (!file.path.startsWith(cacheRoot)) continue;
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Cache cleanup is best effort; files outside the app cache are never
        // touched.
      }
    }
  }

  /// Permanently ignores a title/series until restored in Settings. Files on
  /// disk are untouched; the record, cached cover and saved progress are
  /// removed.
  Future<void> removeMangaFromLibrary(Manga manga) async {
    final preferences = _preferences;
    if (preferences == null) return;
    final keys = <String>{manga.sourceKey, ...manga.mergedSourceKeys}
      ..remove('');
    for (final sourceKey in keys) {
      await preferences.addIgnoredEntry(
        MangaIgnoredEntry(
          key: mangaTitleIgnoreKey(sourceKey),
          kind: MangaIgnoreKind.title,
          rootPath: manga.rootPath,
          mangaSourceKey: sourceKey,
          title: manga.title,
          sourceLabel: manga.relativePath,
          ignoredAt: DateTime.now(),
        ),
      );
    }
    await preferences.removeProgress(manga.id);
    await _deleteCachedCover(manga);
    await _repository.deleteManga(manga.id);
    _onPolicyChanged?.call();
    await _setHintAfterMutation();
    if (mounted) {
      state = MangaScanState(
        running: state.running,
        error: state.error,
        warnings: state.warnings,
        lastScan: state.lastScan,
        scanningRoot: state.scanningRoot,
        duplicateHintVisible: state.duplicateHintVisible,
      );
    }
  }

  /// Permanently ignores an individual chapter/source/volume until restored.
  Future<void> removeChapterFromLibrary(
    Manga manga,
    MangaChapter chapter,
  ) async {
    final preferences = _preferences;
    if (preferences == null) return;
    final chapterKeys = <String>{chapter.stableKey, ...chapter.mergedSourceKeys}
      ..remove('');
    for (final chapterKey in chapterKeys) {
      await preferences.addIgnoredEntry(
        MangaIgnoredEntry(
          key: mangaChapterIgnoreKey(manga.sourceKey, chapterKey),
          kind: MangaIgnoreKind.chapter,
          rootPath: manga.rootPath,
          mangaSourceKey: manga.sourceKey,
          chapterKey: chapterKey,
          title: manga.title,
          sourceLabel: chapter.title,
          ignoredAt: DateTime.now(),
        ),
      );
    }
    await _repository.removeChapter(manga.id, chapter.stableKey);
    _onPolicyChanged?.call();
    await _setHintAfterMutation();
  }

  /// Hides an extra duplicate copy (persisted in the ignore list so it stays
  /// hidden after rescans and can be restored from Settings).
  Future<void> hideDuplicateChapter(Manga manga, MangaChapter chapter) =>
      removeChapterFromLibrary(manga, chapter);

  Future<void> hideDuplicateTitle(Manga duplicate) =>
      removeMangaFromLibrary(duplicate);

  /// Per-case chapter merge: verifies full content hashes first, then
  /// assembles matching sources now and on rescans.
  Future<void> mergeDuplicateChapters(
    Manga manga,
    String groupKey, {
    String contentHash = '',
  }) async {
    final preferences = _preferences;
    if (preferences == null) return;
    final duplicateGroup = groupKey.startsWith('chapter:')
        ? groupKey
        : mangaChapterDuplicateGroup(groupKey);
    final current = await _repository.getMangaById(manga.id) ?? manga;
    final groupChapters = [
      for (final chapter in current.chapters)
        if (chapter.duplicateGroup == duplicateGroup) chapter,
    ];
    if (groupChapters.length < 2) return;
    final hasher = MangaContentHashService();
    final hashes = <MangaChapter, String>{};
    var computedAny = false;
    for (final chapter in groupChapters) {
      final hash = await hasher.hashChapter(chapter);
      if (hash != null && hash.isNotEmpty) hashes[chapter] = hash;
      if (chapter.contentHash.isNotEmpty) computedAny = true;
    }
    final mismatches = <String>{};
    for (var i = 0; i < groupChapters.length; i++) {
      for (var j = i + 1; j < groupChapters.length; j++) {
        final a = groupChapters[i];
        final b = groupChapters[j];
        final hashA = hashes[a];
        final hashB = hashes[b];
        if (hashA == null ||
            hashB == null ||
            hashA == hashB ||
            !mangaChapterFingerprintsMatch(a, b)) {
          continue;
        }
        mismatches.add(mangaChapterMismatchKey(a, b));
      }
    }
    if (mismatches.isNotEmpty) await preferences.addHashMismatches(mismatches);
    if (computedAny) await _repository.saveManga(current);

    final byHash = <String, List<MangaChapter>>{};
    for (final entry in hashes.entries) {
      byHash.putIfAbsent(entry.value, () => []).add(entry.key);
    }
    final confirmed = byHash.values.where((chapters) => chapters.length >= 2);
    if (confirmed.isEmpty) {
      _onPolicyChanged?.call();
      await _setHintAfterMutation();
      return;
    }
    await preferences.addMergeDecision(
      MangaMergeDecision(
        groupKey: duplicateGroup,
        kind: 'chapter',
        createdAt: DateTime.now(),
      ),
    );
    for (final chapters in confirmed) {
      await _repository.mergeChapters(
        current.id,
        duplicateGroup,
        contentHash: chapters.first.contentHash,
      );
    }
    _onPolicyChanged?.call();
    await _setHintAfterMutation();
  }

  /// Per-case title merge combining both titles' sources into [primary] after
  /// full content hashes confirm the overlap.
  Future<void> mergeDuplicateTitles(Manga primary, Manga duplicate) async {
    final preferences = _preferences;
    if (preferences == null) return;
    final primaryCurrent =
        await _repository.getMangaById(primary.id) ?? primary;
    final duplicateCurrent =
        await _repository.getMangaById(duplicate.id) ?? duplicate;
    final hasher = MangaContentHashService();
    for (final chapter in primaryCurrent.chapters) {
      await hasher.hashChapter(chapter);
    }
    for (final chapter in duplicateCurrent.chapters) {
      await hasher.hashChapter(chapter);
    }
    final mismatches = <String>{};
    for (final chapterA in primaryCurrent.chapters) {
      for (final chapterB in duplicateCurrent.chapters) {
        if (!mangaChapterFingerprintsMatch(chapterA, chapterB)) continue;
        if (chapterA.contentHash.isEmpty || chapterB.contentHash.isEmpty) {
          continue;
        }
        if (chapterA.contentHash != chapterB.contentHash) {
          mismatches.add(mangaChapterMismatchKey(chapterA, chapterB));
        }
      }
    }
    if (mismatches.isNotEmpty) await preferences.addHashMismatches(mismatches);
    await _repository.saveManga(primaryCurrent);
    await _repository.saveManga(duplicateCurrent);
    final hasHashFailure =
        primaryCurrent.chapters.any((c) => c.contentHash.isEmpty) ||
        duplicateCurrent.chapters.any((c) => c.contentHash.isEmpty);
    if (hasHashFailure ||
        !mangaTitlesContentHashesMatch(primaryCurrent, duplicateCurrent)) {
      _onPolicyChanged?.call();
      await _setHintAfterMutation();
      return;
    }
    final groupKey = primaryCurrent.duplicateGroup.isNotEmpty
        ? primaryCurrent.duplicateGroup
        : duplicateCurrent.duplicateGroup;
    if (groupKey.isNotEmpty) {
      await preferences.addMergeDecision(
        MangaMergeDecision(
          groupKey: groupKey,
          kind: 'title',
          createdAt: DateTime.now(),
        ),
      );
    }
    await _repository.mergeTitles(primaryCurrent.id, duplicateCurrent.id);
    await preferences.removeProgress(duplicateCurrent.id);
    await _deleteCachedCover(duplicateCurrent);
    _onPolicyChanged?.call();
    await _setHintAfterMutation();
  }

  /// Removes an ignore entry and indexes its root again when it is saved.
  Future<void> restoreIgnoredEntry(MangaIgnoredEntry entry) async {
    final preferences = _preferences;
    if (preferences == null) return;
    await preferences.removeIgnoredEntry(entry.key);
    _onPolicyChanged?.call();
    final root = entry.rootPath.isEmpty
        ? ''
        : MangaRepository.normalizeRoot(entry.rootPath);
    if (root.isNotEmpty && _folders.state.contains(root) && !state.running) {
      await _scanRoot(root);
    }
  }

  static String _displayName(String root) => mangaDisplayName(root);
}

String mangaDisplayName(String location) {
  if (MangaDocuments.isDocumentUri(location)) {
    final uri = Uri.tryParse(location);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final raw = uri.pathSegments.last;
      String decoded;
      try {
        decoded = Uri.decodeComponent(raw);
      } catch (_) {
        decoded = raw;
      }
      final leaf = decoded.split('/').last;
      if (leaf.isNotEmpty) return leaf;
    }
  }
  final normalized = location
      .replaceAll('\\', '/')
      .replaceFirst(RegExp(r'/+$'), '');
  final parts = normalized.split('/');
  return parts.isEmpty || parts.last.isEmpty ? normalized : parts.last;
}

enum MediaLibraryMode { anime, manga }

final mediaLibraryModeProvider =
    StateNotifierProvider<MediaLibraryModeNotifier, MediaLibraryMode>((ref) {
      return MediaLibraryModeNotifier(ref.watch(mangaPreferencesProvider));
    });

class MediaLibraryModeNotifier extends StateNotifier<MediaLibraryMode> {
  MediaLibraryModeNotifier(this._preferences)
    : super(
        _preferences.readMediaMode() == MediaLibraryMode.manga.name
            ? MediaLibraryMode.manga
            : MediaLibraryMode.anime,
      );

  final MangaPreferences _preferences;

  void setMode(MediaLibraryMode mode) {
    if (state == mode) return;
    state = mode;
    _preferences.writeMediaMode(mode.name);
  }
}

final mangaReaderModeProvider =
    StateNotifierProvider<MangaReaderModeNotifier, ReadingMode>((ref) {
      final preferences = ref.watch(mangaPreferencesProvider);
      final stored = preferences.readReaderMode();
      final initial =
          ReadingMode.values.where((mode) => mode.name == stored).firstOrNull ??
          ReadingMode.pagedRtl;
      return MangaReaderModeNotifier(preferences, initial);
    });

class MangaReaderModeNotifier extends StateNotifier<ReadingMode> {
  MangaReaderModeNotifier(this._preferences, super.initial);

  final MangaPreferences _preferences;

  void setMode(ReadingMode mode) {
    if (state == mode) return;
    state = mode;
    _preferences.writeReaderMode(mode.name);
  }
}

final mangaLibraryListProvider =
    StateNotifierProvider<MangaLibraryListNotifier, bool>((ref) {
      return MangaLibraryListNotifier(ref.watch(mangaPreferencesProvider));
    });

class MangaLibraryListNotifier extends StateNotifier<bool> {
  MangaLibraryListNotifier(this._preferences)
    : super(_preferences.readLibraryList());

  final MangaPreferences _preferences;

  void setList(bool list) {
    if (state == list) return;
    state = list;
    _preferences.writeLibraryList(list);
  }

  void toggle() => setList(!state);
}
