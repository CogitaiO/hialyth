import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logger.dart';
import '../core/operation.dart';
import '../data/repositories/manga_repository.dart';
import '../data/services/manga_content_hash.dart';
import '../data/services/manga_cover_cache.dart';
import '../data/services/manga_duplicates.dart';
import '../data/services/library_folder_picker.dart';
import '../data/services/manga_fingerprints.dart';
import '../data/services/manga_index_models.dart';
import '../data/services/manga_preferences.dart';
import '../data/services/manga_scan_metrics.dart';
import '../data/services/manga_scanner.dart';
import '../domain/manga.dart';
import '../presentation/manga_reader/reader_behavior.dart';
import '../utils/media_label_formatter.dart';
import 'library_provider.dart';
import 'standalone_notifier.dart';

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

final mangaLibraryProvider = StreamProvider.autoDispose<List<Manga>>((ref) {
  return ref.watch(mangaRepoProvider).watchLibrary();
});

final mangaByIdProvider = StreamProvider.family<Manga?, int>((ref, id) {
  return ref.watch(mangaRepoProvider).watchMangaById(id);
});

typedef MangaFolderPicker = Future<String?> Function();

final mangaFolderPickerProvider = Provider<MangaFolderPicker>((ref) {
  return pickLibraryFolder;
});

final mangaFoldersProvider =
    NotifierProvider<MangaFoldersNotifier, List<String>>(
      MangaFoldersNotifier.fromProvider,
    );

class MangaFoldersNotifier extends StandaloneNotifier<List<String>> {
  MangaFoldersNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    initDetached(preferences.readFolders());
  }

  MangaFoldersNotifier.fromProvider();

  late MangaPreferences _preferences;

  @override
  List<String> build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    return attach(preferences.readFolders());
  }

  Future<bool> addRoot(String root) async {
    if (!mounted) return false;
    final normalized = MangaRepository.normalizeRoot(root);
    if (state.contains(normalized)) return true;
    final next = List<String>.unmodifiable([...state, normalized]);
    if (!await _writeFolders(next)) return false;
    if (!mounted) return false;
    state = next;
    return true;
  }

  Future<bool> removeRoot(String root) async {
    if (!mounted) return false;
    final normalized = MangaRepository.normalizeRoot(root);
    if (!state.contains(normalized)) return true;
    final next = List<String>.unmodifiable(
      state.where((item) => item != normalized),
    );
    if (!await _writeFolders(next)) return false;
    if (!mounted) return false;
    state = next;
    return true;
  }

  Future<bool> _writeFolders(List<String> folders) async {
    try {
      return await _preferences.writeFolders(folders);
    } catch (_) {
      return false;
    }
  }
}

final mangaAutoMergeProvider = NotifierProvider<MangaAutoMergeNotifier, bool>(
  MangaAutoMergeNotifier.fromProvider,
);

class MangaAutoMergeNotifier extends StandaloneNotifier<bool> {
  MangaAutoMergeNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    initDetached(preferences.readAutoMerge());
  }

  MangaAutoMergeNotifier.fromProvider();

  late MangaPreferences _preferences;

  @override
  bool build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    return attach(preferences.readAutoMerge());
  }

  Future<void> setAutoMerge(bool enabled) async {
    if (state == enabled) return;
    state = enabled;
    await _preferences.writeAutoMerge(enabled);
  }

  Future<void> toggle() => setAutoMerge(!state);
}

final mangaCollapseDownloadCopiesProvider =
    NotifierProvider<MangaCollapseDownloadCopiesNotifier, bool>(
      MangaCollapseDownloadCopiesNotifier.fromProvider,
    );

class MangaCollapseDownloadCopiesNotifier extends StandaloneNotifier<bool> {
  MangaCollapseDownloadCopiesNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    initDetached(preferences.readCollapseDownloadCopies());
  }

  MangaCollapseDownloadCopiesNotifier.fromProvider();

  late MangaPreferences _preferences;

  @override
  bool build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    return attach(preferences.readCollapseDownloadCopies());
  }

  Future<void> setCollapseDownloadCopies(bool enabled) async {
    if (state == enabled) return;
    state = enabled;
    await _preferences.writeCollapseDownloadCopies(enabled);
  }

  Future<void> toggle() => setCollapseDownloadCopies(!state);
}

final mangaIgnoredEntriesProvider =
    NotifierProvider<MangaIgnoredEntriesNotifier, List<MangaIgnoredEntry>>(
      MangaIgnoredEntriesNotifier.fromProvider,
    );

class MangaIgnoredEntriesNotifier
    extends StandaloneNotifier<List<MangaIgnoredEntry>> {
  MangaIgnoredEntriesNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    initDetached(preferences.readIgnoredEntries());
  }

  MangaIgnoredEntriesNotifier.fromProvider();

  late MangaPreferences _preferences;

  @override
  List<MangaIgnoredEntry> build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    return attach(preferences.readIgnoredEntries());
  }

  void reload() {
    if (!mounted) return;
    state = _preferences.readIgnoredEntries();
  }

  Future<void> remove(String key) async {
    await _preferences.removeIgnoredEntry(key);
    reload();
  }
}

const Object _stateUnset = Object();

class MangaScanState {
  const MangaScanState({
    this.running = false,
    this.error,
    this.warnings = const [],
    this.lastScan,
    this.scanningRoot,
    this.failedRoot,
    this.duplicateHintVisible = false,
    this.canCancel = false,
    this.cancelling = false,
    this.cancelled = false,
  });

  final bool running;
  final String? error;
  final List<String> warnings;
  final DateTime? lastScan;
  final String? scanningRoot;
  final String? failedRoot;
  final bool duplicateHintVisible;
  final bool canCancel;
  final bool cancelling;
  final bool cancelled;

  MangaScanState copyWith({
    bool? running,
    Object? error = _stateUnset,
    List<String>? warnings,
    Object? lastScan = _stateUnset,
    Object? scanningRoot = _stateUnset,
    Object? failedRoot = _stateUnset,
    bool? duplicateHintVisible,
    bool? canCancel,
    bool? cancelling,
    bool? cancelled,
  }) {
    return MangaScanState(
      running: running ?? this.running,
      error: identical(error, _stateUnset) ? this.error : error as String?,
      warnings: List<String>.unmodifiable(warnings ?? this.warnings),
      lastScan: identical(lastScan, _stateUnset)
          ? this.lastScan
          : lastScan as DateTime?,
      scanningRoot: identical(scanningRoot, _stateUnset)
          ? this.scanningRoot
          : scanningRoot as String?,
      failedRoot: identical(failedRoot, _stateUnset)
          ? this.failedRoot
          : failedRoot as String?,
      duplicateHintVisible: duplicateHintVisible ?? this.duplicateHintVisible,
      canCancel: canCancel ?? this.canCancel,
      cancelling: cancelling ?? this.cancelling,
      cancelled: cancelled ?? this.cancelled,
    );
  }
}

final mangaScanProvider = NotifierProvider<MangaScanController, MangaScanState>(
  MangaScanController.fromProvider,
);

class _OperationLease {
  _OperationLease(this._onAbandon);

  final void Function() _onAbandon;
  bool _abandoned = false;

  void abandon() {
    if (_abandoned) return;
    _abandoned = true;
    _onAbandon();
  }
}

class _QueuedOperation {
  _QueuedOperation({
    required this.run,
    required this.isActive,
    required this.skip,
  });

  final Future<void> Function() run;
  final bool Function()? isActive;
  final void Function() skip;
}

/// Serializes index mutations and scans per repository, including replacement
/// controller instances sharing the same repository.
class _MangaOperationCoordinator {
  final List<_QueuedOperation> _queue = [];
  bool _active = false;
  _QueuedOperation? _activeOperation;

  bool get isBusy => _active || _queue.isNotEmpty;

  Future<T> run<T>(
    Future<T> Function(_OperationLease lease) action, {
    bool Function()? isActive,
    required T Function() inactive,
  }) {
    final completer = Completer<T>();
    late final _QueuedOperation operation;
    final lease = _OperationLease(() {
      if (!identical(_activeOperation, operation)) return;
      _active = false;
      _activeOperation = null;
      _pump();
    });
    operation = _QueuedOperation(
      isActive: isActive,
      skip: () {
        if (completer.isCompleted) return;
        try {
          completer.complete(inactive());
        } catch (error, stackTrace) {
          completer.completeError(error, stackTrace);
        }
      },
      run: () async {
        try {
          final result = await action(lease);
          if (!completer.isCompleted) completer.complete(result);
        } catch (error, stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        }
      },
    );
    _queue.add(operation);
    _pump();
    return completer.future;
  }

  void _pump() {
    if (_active) return;
    while (_queue.isNotEmpty) {
      final operation = _queue.removeAt(0);
      final isActive = operation.isActive;
      if (isActive != null && !isActive()) {
        operation.skip();
        continue;
      }
      _active = true;
      _activeOperation = operation;
      Future<void> future;
      try {
        future = operation.run();
      } catch (error, stackTrace) {
        future = Future<void>.error(error, stackTrace);
      }
      future.whenComplete(() {
        if (!identical(_activeOperation, operation)) return;
        _active = false;
        _activeOperation = null;
        _pump();
      });
      return;
    }
  }
}

class _ScanOperation {
  bool cancelRequested = false;
  bool committing = false;
  _OperationLease? lease;
}

enum _RootScanStatus { completed, cancelled, failed }

class _RootScanOutcome {
  _RootScanOutcome.completed(this.result, this.mangas)
    : status = _RootScanStatus.completed,
      error = null;

  _RootScanOutcome.cancelled()
    : status = _RootScanStatus.cancelled,
      result = null,
      mangas = const [],
      error = null;

  _RootScanOutcome.failed(String message)
    : status = _RootScanStatus.failed,
      result = null,
      mangas = const [],
      error = message;

  final _RootScanStatus status;
  final MangaScanResult? result;
  final List<Manga> mangas;
  final String? error;
}

class MangaScanController extends StandaloneNotifier<MangaScanState> {
  MangaScanController({
    required this._repository,
    required this._scanner,
    required this._folders,
    this._preferences,
    this._coverDirectory,
    this._onPolicyChanged,
  }) {
    initDetached(const MangaScanState());
  }

  MangaScanController.fromProvider();

  late MangaRepository _repository;
  late MangaScanner _scanner;
  late MangaFoldersNotifier _folders;
  MangaPreferences? _preferences;
  Directory? _coverDirectory;
  void Function()? _onPolicyChanged;

  @override
  MangaScanState build() {
    // Dependencies are stable overrides. Reading rather than watching keeps
    // the long-lived coordinator instance and its queued operations intact.
    _repository = ref.read(mangaRepoProvider);
    _scanner = ref.read(mangaScannerProvider);
    _folders = ref.read(mangaFoldersProvider.notifier);
    _preferences = ref.read(mangaPreferencesProvider);
    _coverDirectory = ref.read(mangaCoverDirectoryProvider);
    _onPolicyChanged = ref.read(mangaIgnoredEntriesProvider.notifier).reload;
    ref.onDispose(_disposeFromProvider);
    return attach(const MangaScanState());
  }

  static final Expando<_MangaOperationCoordinator> _coordinators =
      Expando<_MangaOperationCoordinator>('mangaScanCoordinator');

  bool _disposed = false;
  _ScanOperation? _activeScan;

  _MangaOperationCoordinator get _coordinator =>
      _coordinators[_repository] ??= _MangaOperationCoordinator();

  bool get _alive => !_disposed && mounted;

  void _throwIfCancelled(_ScanOperation operation) {
    if (!_alive || operation.cancelRequested) {
      throw const MangaScanCancelled();
    }
  }

  bool _updateState(MangaScanState next) {
    if (!_alive) return false;
    state = next;
    return true;
  }

  void dispose() {
    if (_disposed) return;
    _disposeResources();
    markDetachedDisposed();
  }

  void _disposeFromProvider() {
    if (_disposed) return;
    _disposeResources();
  }

  void _disposeResources() {
    _disposed = true;
    final operation = _activeScan;
    if (operation != null) {
      operation.cancelRequested = true;
      if (!operation.committing) operation.lease?.abandon();
    }
    _activeScan = null;
  }

  /// Requests cooperative cancellation of the active scan. A commit already
  /// past the safe apply boundary finishes intact; during a multi-root rescan
  /// it still prevents the next root from starting.
  void cancel() {
    if (!_alive) return;
    final operation = _activeScan;
    if (operation == null || operation.cancelRequested) return;
    operation.cancelRequested = true;
    state = state.copyWith(
      canCancel: false,
      cancelling: true,
      cancelled: false,
    );
  }

  String _message(Object error) {
    if (error is MangaScanException) return error.message;
    return error.toString();
  }

  MangaScanOptions _scanOptions() {
    final preferences = _preferences;
    if (preferences == null) {
      return const MangaScanOptions(collapseDownloadCopies: true);
    }
    final entries = preferences.readIgnoredEntries();
    return MangaScanOptions(
      autoMerge: preferences.readAutoMerge(),
      collapseDownloadCopies: preferences.readCollapseDownloadCopies(),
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

  Future<List<Manga>> _loadCachedLibrary() => _repository.getAllMangas();

  Future<void> _persistHashMismatches(
    MangaPreferences preferences,
    Iterable<String> mismatches,
  ) async {
    if (!_alive || mismatches.isEmpty) return;
    final saved = await preferences.addHashMismatches(mismatches);
    if (!saved) {
      throw const MangaScanException('Unable to save manga hash mismatches');
    }
  }

  Future<void> _persistMergeDecision(
    MangaPreferences preferences,
    MangaMergeDecision decision,
  ) async {
    if (!_alive) return;
    final saved = await preferences.addMergeDecision(decision);
    if (!saved) {
      throw const MangaScanException('Unable to save manga merge decision');
    }
  }

  Future<void> _persistScanResultPolicy(MangaScanResult result) async {
    final preferences = _preferences;
    if (preferences == null || !_alive) return;
    for (final manga in result.mangas) {
      final key = manga.sourceKey;
      final direction = result.readingDirections[key];
      if (preferences.archiveDirection(key) != direction) {
        await preferences.setArchiveDirection(key, direction);
        if (!_alive) return;
      }
    }
    if (result.hashMismatches.isNotEmpty) {
      await _persistHashMismatches(preferences, result.hashMismatches);
      if (!_alive) return;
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
    final reconciled = await measureMangaScanStage(
      MangaScanStage.reconcile,
      () => _repository.reconcileScan(
        root,
        scanned,
        failedLocations: failedLocations,
      ),
    );
    if (!_alive) return reconciled;
    final knownMismatches =
        _preferences?.readHashMismatches() ?? options.hashMismatches;
    final discoveredMismatches = <String>{};
    final decisionMigrations = <String, String>{};
    final resolved = await measureMangaScanStage(
      MangaScanStage.resolveDuplicates,
      () => _repository.resolveLibraryDuplicates(
        options,
        knownMismatches: knownMismatches,
        discoveredMismatches: discoveredMismatches,
        decisionMigrations: decisionMigrations,
      ),
    );
    if (!_alive) return resolved;
    final preferences = _preferences;
    if (preferences != null) {
      if (discoveredMismatches.isNotEmpty) {
        await _persistHashMismatches(preferences, discoveredMismatches);
        if (!_alive) return resolved;
      }
      if (decisionMigrations.isNotEmpty) {
        await preferences.migrateMergeDecisions(decisionMigrations);
      }
    }
    return resolved;
  }

  void _logScanMetrics(MangaScanMetrics metrics) {
    final stages = <String, Object?>{};
    for (final stage in MangaScanStage.values) {
      stages[stage.label] = {
        'ms': metrics.micros(stage) / 1000,
        'calls': metrics.calls(stage),
      };
    }
    AppLog.info(
      metrics.formatSummary(),
      event: 'manga.scan.timings',
      source: 'manga_provider',
      data: {
        'totalMs': metrics.totalMicros / 1000,
        'remainderMs': metrics.remainderMicros / 1000,
        'stages': stages,
      },
    );
  }

  Future<void> _enqueueMutation(
    Future<void> Function(_OperationLease lease) body,
  ) {
    if (!_alive) return Future<void>.value();
    return _coordinator.run<void>(
      (lease) async {
        if (!_alive) return;
        try {
          await body(lease);
        } catch (error, stack) {
          final failure = OperationFailure(
            OperationAttempt('mutation'),
            'mutation',
            error,
            stack,
          );
          AppLog.error(
            'Manga change failed',
            event: 'manga.mutation.failed',
            source: 'manga_provider',
            data: failure.fields,
            error: error,
            stackTrace: stack,
          );
          if (!_alive) return;
          state = state.copyWith(
            error: _message(error),
            failedRoot: null,
            canCancel: false,
            cancelling: false,
          );
        }
      },
      isActive: () => _alive,
      inactive: () {},
    );
  }

  Future<bool> addFolder(String path) {
    if (!_alive || _coordinator.isBusy || state.running) {
      return Future<bool>.value(false);
    }
    final root = MangaRepository.normalizeRoot(path);
    return _coordinator.run<bool>(
      (lease) async {
        if (!_alive) return false;
        // The folder is persisted before indexing so a failed folder write can
        // never leave indexed Isar records behind. If indexing or policy
        // persistence fails after the folder was saved, keep the saved folder
        // so Retry can rescan it without a destructive rollback.
        return measureMangaScan<bool>(
          () => _scanRootLocked(root, lease: lease, saveFolder: true),
          onComplete: _logScanMetrics,
        );
      },
      isActive: () => _alive,
      inactive: () => false,
    );
  }

  Future<void> rescanAll() {
    if (!_alive || _coordinator.isBusy || state.running) {
      return Future<void>.value();
    }
    final roots = List<String>.from(_folders.state);
    if (roots.isEmpty) return Future<void>.value();
    return _coordinator.run<void>(
      (lease) async {
        if (!_alive) return;
        await measureMangaScan<void>(
          () => _rescanAllLocked(roots, lease: lease),
          onComplete: _logScanMetrics,
        );
      },
      isActive: () => _alive,
      inactive: () {},
    );
  }

  Future<void> rescanRoot(String root) {
    if (!_alive || _coordinator.isBusy || state.running) {
      return Future<void>.value();
    }
    final normalized = MangaRepository.normalizeRoot(root);
    return _coordinator.run<void>(
      (lease) async {
        if (!_alive) return;
        await measureMangaScan<bool>(
          () => _scanRootLocked(normalized, lease: lease),
          onComplete: _logScanMetrics,
        );
      },
      isActive: () => _alive,
      inactive: () {},
    );
  }

  Future<void> removeFolder(String root) {
    if (!_alive) return Future<void>.value();
    final normalized = MangaRepository.normalizeRoot(root);
    return _enqueueMutation((lease) async {
      if (!_alive) return;
      final removed = await _folders.removeRoot(normalized);
      if (!removed) {
        if (_alive) {
          throw MangaScanException('Unable to save manga folder "$normalized"');
        }
        return;
      }
      // The durable folder removal and repository deletion are paired even
      // after this controller is disposed.
      try {
        await _repository.removeRoot(normalized);
      } catch (error) {
        final restored = await _folders.addRoot(normalized);
        if (!_alive) return;
        if (!restored) {
          throw MangaScanException(
            'Unable to save manga folders while rolling back: '
            '${_message(error)}',
          );
        }
        rethrow;
      }
      if (!_alive) return;
      state = MangaScanState(
        lastScan: state.lastScan,
        warnings: List<String>.unmodifiable(state.warnings),
      );
    });
  }

  Future<_RootScanOutcome> _scanAndCommitRoot(
    String root, {
    required _ScanOperation operation,
    bool saveFolder = false,
  }) async {
    try {
      _throwIfCancelled(operation);
      var options = _scanOptions();
      final cachedLibrary = await _loadCachedLibrary();
      _throwIfCancelled(operation);
      final result = await _scanner.scan(
        root,
        options: options,
        cachedLibrary: cachedLibrary,
        isCancelled: () => !_alive || operation.cancelRequested,
      );
      _throwIfCancelled(operation);
      if (!_alive) return _RootScanOutcome.cancelled();
      // Safe non-cancellable commit boundary: once entered, a scan result is
      // applied consistently (folder persistence, policy and index) instead of
      // leaving partial writes when cancellation arrives mid-commit.
      operation.committing = true;
      _updateState(
        state.copyWith(canCancel: false, cancelling: false, cancelled: false),
      );
      if (saveFolder) {
        final saved = await _folders.addRoot(root);
        if (!_alive) return _RootScanOutcome.cancelled();
        if (!saved) {
          throw MangaScanException('Unable to save manga folder "$root"');
        }
      }
      if (!_alive) return _RootScanOutcome.cancelled();
      await _persistScanResultPolicy(result);
      if (!_alive) return _RootScanOutcome.cancelled();
      options = _scanOptions();
      final mangas = await _reconcileMangas(
        root,
        result.mangas,
        options,
        failedLocations: result.failedLocations,
      );
      if (!_alive) return _RootScanOutcome.cancelled();
      return _RootScanOutcome.completed(result, mangas);
    } on MangaScanCancelled {
      return _RootScanOutcome.cancelled();
    } catch (error, stack) {
      final failure = OperationFailure(
        OperationAttempt('scan'),
        operation.committing ? 'commit' : 'discovery',
        error,
        stack,
      );
      AppLog.error(
        'Manga scan failed',
        event: 'manga.scan.failed',
        source: 'manga_provider',
        data: failure.fields,
        error: error,
        stackTrace: stack,
      );
      if (!_alive) return _RootScanOutcome.cancelled();
      return _RootScanOutcome.failed(_message(error));
    }
  }

  Future<bool> _scanRootLocked(
    String root, {
    required _OperationLease lease,
    bool saveFolder = false,
  }) async {
    if (!_alive) return false;
    final previousLastScan = state.lastScan;
    final operation = _ScanOperation()..lease = lease;
    _activeScan = operation;
    _updateState(
      MangaScanState(
        running: true,
        scanningRoot: root,
        canCancel: true,
        warnings: const [],
      ),
    );
    try {
      final outcome = await _scanAndCommitRoot(
        root,
        operation: operation,
        saveFolder: saveFolder,
      );
      if (!_alive) return false;
      _activeScan = null;
      switch (outcome.status) {
        case _RootScanStatus.completed:
          final result = outcome.result!;
          final failures = result.failures
              .map((failure) => '${_displayName(root)}: ${failure.message}')
              .join('\n');
          state = MangaScanState(
            lastScan: DateTime.now(),
            warnings: List<String>.unmodifiable(result.warnings),
            error: failures.isEmpty ? null : failures,
            duplicateHintVisible: _shouldShowHint(outcome.mangas),
          );
          return true;
        case _RootScanStatus.cancelled:
          state = MangaScanState(
            warnings: List<String>.unmodifiable(state.warnings),
            lastScan: previousLastScan,
            cancelled: true,
          );
          return false;
        case _RootScanStatus.failed:
          state = MangaScanState(
            lastScan: DateTime.now(),
            warnings: List<String>.unmodifiable(state.warnings),
            error: outcome.error,
            failedRoot: root,
          );
          return false;
      }
    } finally {
      if (identical(_activeScan, operation)) _activeScan = null;
    }
  }

  Future<void> _rescanAllLocked(
    List<String> roots, {
    required _OperationLease lease,
  }) async {
    if (!_alive) return;
    final previousLastScan = state.lastScan;
    final operation = _ScanOperation()..lease = lease;
    _activeScan = operation;
    final warnings = <String>[];
    final errors = <String>[];
    var hasDuplicates = false;
    var cancelled = false;
    var completedAny = false;
    _updateState(
      const MangaScanState(running: true, canCancel: true, warnings: []),
    );
    try {
      for (final root in roots) {
        if (!_alive) return;
        if (operation.cancelRequested) {
          cancelled = true;
          break;
        }
        operation.committing = false;
        _updateState(
          MangaScanState(
            running: true,
            scanningRoot: root,
            warnings: List<String>.unmodifiable(warnings),
            canCancel: true,
          ),
        );
        final outcome = await _scanAndCommitRoot(root, operation: operation);
        if (!_alive) return;
        switch (outcome.status) {
          case _RootScanStatus.completed:
            final result = outcome.result!;
            if (_hasDuplicates(outcome.mangas)) hasDuplicates = true;
            warnings.addAll(result.warnings);
            for (final failure in result.failures) {
              errors.add('${_displayName(root)}: ${failure.message}');
            }
            completedAny = true;
            operation.committing = false;
          case _RootScanStatus.cancelled:
            operation.cancelRequested = true;
            cancelled = true;
          case _RootScanStatus.failed:
            operation.committing = false;
            errors.add('${_displayName(root)}: ${outcome.error}');
        }
        if (cancelled) break;
      }
      if (!_alive) return;
      final showHint =
          hasDuplicates && !(_preferences?.readDuplicateHintSeen() ?? true);
      _activeScan = null;
      state = MangaScanState(
        lastScan: cancelled && !completedAny
            ? previousLastScan
            : DateTime.now(),
        warnings: List<String>.unmodifiable(warnings),
        error: errors.isEmpty ? null : errors.join('\n'),
        duplicateHintVisible: showHint,
        cancelled: cancelled,
      );
    } finally {
      if (identical(_activeScan, operation)) _activeScan = null;
    }
  }

  Future<void> dismissDuplicateHint() async {
    if (!_alive) return;
    final preferences = _preferences;
    if (preferences != null) {
      try {
        final saved = await preferences.writeDuplicateHintSeen(true);
        if (!_alive) return;
        if (!saved) {
          state = state.copyWith(
            error: 'Unable to save duplicate hint state',
            failedRoot: null,
            canCancel: false,
            cancelling: false,
          );
          return;
        }
      } catch (error) {
        if (!_alive) return;
        state = state.copyWith(
          error: _message(error),
          failedRoot: null,
          canCancel: false,
          cancelling: false,
        );
        return;
      }
    }
    if (!_alive || !state.duplicateHintVisible) return;
    state = state.copyWith(duplicateHintVisible: false);
  }

  Future<void> _setHintAfterMutation() async {
    if (!_alive) return;
    final library = await _repository.getAllMangas();
    if (!_alive) return;
    final show =
        _hasDuplicates(library) &&
        !(_preferences?.readDuplicateHintSeen() ?? true);
    if (!_alive || state.duplicateHintVisible == show) return;
    state = state.copyWith(duplicateHintVisible: show);
  }

  Future<void> _deleteCachedCover(Manga manga) async {
    final directory = _coverDirectory;
    if (directory == null) return;
    final cacheRoot = '${directory.absolute.path}${Platform.pathSeparator}';
    for (final path in [manga.coverCachePath, manga.metadataCoverCachePath]) {
      if (!_alive) return;
      if (path == null || path.isEmpty) continue;
      try {
        final file = File(path).absolute;
        if (!file.path.startsWith(cacheRoot)) continue;
        if (await file.exists()) {
          if (!_alive) return;
          await file.delete();
        }
      } catch (_) {
        // Cache cleanup is best effort; files outside the app cache are never
        // touched.
      }
    }
  }

  Future<void> _restoreMangaPolicy({
    required MangaPreferences preferences,
    required int mangaId,
    required List<MangaIgnoredEntry> ignoredEntries,
    required MangaProgress? progress,
    required bool restoreProgress,
  }) async {
    try {
      await preferences.writeIgnoredEntries(ignoredEntries);
    } catch (error, stack) {
      AppLog.error(
        'Failed to roll back ignored manga entries.',
        event: 'manga.ignore.rollback.failed',
        source: 'manga_provider',
        data: {'mangaId': mangaId},
        error: error,
        stackTrace: stack,
      );
    }
    if (!restoreProgress) return;
    try {
      if (progress == null) {
        await preferences.removeProgress(mangaId);
      } else {
        await preferences.writeProgress(mangaId, progress);
      }
    } catch (error, stack) {
      AppLog.error(
        'Failed to roll back manga progress.',
        event: 'manga.progress.rollback.failed',
        source: 'manga_provider',
        data: {'mangaId': mangaId},
        error: error,
        stackTrace: stack,
      );
    }
  }

  /// Permanently ignores a title/series until restored in Settings. Files on
  /// disk are untouched; the record, cached cover and saved progress are
  /// removed. Policy changes are rolled back if the repository delete fails.
  Future<void> removeMangaFromLibrary(Manga manga) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return;
      final ignoredBefore = preferences.readIgnoredEntries();
      final progressBefore = preferences.readProgress(manga.id);
      final keys = <String>{manga.sourceKey, ...manga.mergedSourceKeys}
        ..remove('');
      try {
        for (final sourceKey in keys) {
          if (!_alive) {
            await _restoreMangaPolicy(
              preferences: preferences,
              mangaId: manga.id,
              ignoredEntries: ignoredBefore,
              progress: progressBefore,
              restoreProgress: true,
            );
            return;
          }
          final saved = await preferences.addIgnoredEntry(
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
          if (!_alive) {
            await _restoreMangaPolicy(
              preferences: preferences,
              mangaId: manga.id,
              ignoredEntries: ignoredBefore,
              progress: progressBefore,
              restoreProgress: true,
            );
            return;
          }
          if (!saved) {
            throw const MangaScanException(
              'Unable to save ignored manga entries',
            );
          }
        }
        if (!_alive) {
          await _restoreMangaPolicy(
            preferences: preferences,
            mangaId: manga.id,
            ignoredEntries: ignoredBefore,
            progress: progressBefore,
            restoreProgress: true,
          );
          return;
        }
        await preferences.removeProgress(manga.id);
        if (!_alive) {
          await _restoreMangaPolicy(
            preferences: preferences,
            mangaId: manga.id,
            ignoredEntries: ignoredBefore,
            progress: progressBefore,
            restoreProgress: true,
          );
          return;
        }
        await _repository.deleteManga(manga.id);
      } catch (error, stack) {
        await _restoreMangaPolicy(
          preferences: preferences,
          mangaId: manga.id,
          ignoredEntries: ignoredBefore,
          progress: progressBefore,
          restoreProgress: true,
        );
        Error.throwWithStackTrace(error, stack);
      }
      if (!_alive) return;
      await _deleteCachedCover(manga);
      if (!_alive) return;
      _onPolicyChanged?.call();
      await _setHintAfterMutation();
      if (!_alive) return;
      state = state.copyWith(
        warnings: List<String>.unmodifiable(state.warnings),
      );
    });
  }

  /// Permanently ignores an individual chapter/source/volume until restored.
  Future<void> removeChapterFromLibrary(Manga manga, MangaChapter chapter) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return;
      final ignoredBefore = preferences.readIgnoredEntries();
      final chapterKeys = <String>{
        chapter.stableKey,
        ...chapter.mergedSourceKeys,
      }..remove('');
      try {
        for (final chapterKey in chapterKeys) {
          if (!_alive) {
            await _restoreMangaPolicy(
              preferences: preferences,
              mangaId: manga.id,
              ignoredEntries: ignoredBefore,
              progress: null,
              restoreProgress: false,
            );
            return;
          }
          final saved = await preferences.addIgnoredEntry(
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
          if (!_alive) {
            await _restoreMangaPolicy(
              preferences: preferences,
              mangaId: manga.id,
              ignoredEntries: ignoredBefore,
              progress: null,
              restoreProgress: false,
            );
            return;
          }
          if (!saved) {
            throw const MangaScanException(
              'Unable to save ignored manga entries',
            );
          }
        }
        if (!_alive) {
          await _restoreMangaPolicy(
            preferences: preferences,
            mangaId: manga.id,
            ignoredEntries: ignoredBefore,
            progress: null,
            restoreProgress: false,
          );
          return;
        }
        await _repository.removeChapter(manga.id, chapter.stableKey);
      } catch (error, stack) {
        await _restoreMangaPolicy(
          preferences: preferences,
          mangaId: manga.id,
          ignoredEntries: ignoredBefore,
          progress: null,
          restoreProgress: false,
        );
        Error.throwWithStackTrace(error, stack);
      }
      if (!_alive) return;
      _onPolicyChanged?.call();
      await _setHintAfterMutation();
    });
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
  }) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return;
      final duplicateGroup = groupKey.startsWith('chapter:')
          ? groupKey
          : mangaChapterDuplicateGroup(groupKey);
      final current = await _repository.getMangaById(manga.id);
      if (!_alive) return;
      if (current == null) return;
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
        if (!_alive) return;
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
      if (mismatches.isNotEmpty) {
        if (!_alive) return;
        await _persistHashMismatches(preferences, mismatches);
        if (!_alive) return;
      }
      if (computedAny) {
        if (!_alive) return;
        await _repository.saveManga(current);
        if (!_alive) return;
      }

      final byHash = <String, List<MangaChapter>>{};
      for (final entry in hashes.entries) {
        byHash.putIfAbsent(entry.value, () => []).add(entry.key);
      }
      final confirmed = byHash.values.where((chapters) => chapters.length >= 2);
      if (confirmed.isEmpty) {
        if (!_alive) return;
        _onPolicyChanged?.call();
        await _setHintAfterMutation();
        return;
      }
      if (!_alive) return;
      await _persistMergeDecision(
        preferences,
        MangaMergeDecision(
          groupKey: duplicateGroup,
          kind: 'chapter',
          createdAt: DateTime.now(),
        ),
      );
      for (final chapters in confirmed) {
        if (!_alive) return;
        await _repository.mergeChapters(
          current.id,
          duplicateGroup,
          contentHash: chapters.first.contentHash,
        );
        if (!_alive) return;
      }
      _onPolicyChanged?.call();
      await _setHintAfterMutation();
    });
  }

  /// Per-case title merge combining both titles' sources into [primary] after
  /// full content hashes confirm the overlap.
  Future<void> mergeDuplicateTitles(Manga primary, Manga duplicate) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return;
      final primaryCurrent = await _repository.getMangaById(primary.id);
      if (!_alive) return;
      if (primaryCurrent == null) return;
      final duplicateCurrent = await _repository.getMangaById(duplicate.id);
      if (!_alive) return;
      if (duplicateCurrent == null) return;
      if (primaryCurrent.id == duplicateCurrent.id) return;
      final hasher = MangaContentHashService();
      for (final chapter in primaryCurrent.chapters) {
        await hasher.hashChapter(chapter);
        if (!_alive) return;
      }
      for (final chapter in duplicateCurrent.chapters) {
        await hasher.hashChapter(chapter);
        if (!_alive) return;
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
      if (mismatches.isNotEmpty) {
        if (!_alive) return;
        await _persistHashMismatches(preferences, mismatches);
        if (!_alive) return;
      }
      if (!_alive) return;
      await _repository.saveManga(primaryCurrent);
      if (!_alive) return;
      await _repository.saveManga(duplicateCurrent);
      if (!_alive) return;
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
        if (!_alive) return;
        await _persistMergeDecision(
          preferences,
          MangaMergeDecision(
            groupKey: groupKey,
            kind: 'title',
            createdAt: DateTime.now(),
          ),
        );
      }
      if (!_alive) return;
      await _repository.mergeTitles(primaryCurrent.id, duplicateCurrent.id);
      if (!_alive) return;
      await preferences.removeProgress(duplicateCurrent.id);
      if (!_alive) return;
      await _deleteCachedCover(duplicateCurrent);
      if (!_alive) return;
      _onPolicyChanged?.call();
      await _setHintAfterMutation();
    });
  }

  /// Removes an ignore entry and indexes its root again when it is saved.
  Future<void> restoreIgnoredEntry(MangaIgnoredEntry entry) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return;
      if (!_alive) return;
      final hadEntry = preferences.readIgnoredEntries().any(
        (item) => item.key == entry.key,
      );
      final removed = await preferences.removeIgnoredEntry(entry.key);
      if (!_alive) return;
      if (hadEntry && !removed) {
        throw const MangaScanException('Unable to save ignored manga entries');
      }
      _onPolicyChanged?.call();
      if (!_alive) return;
      final root = entry.rootPath.isEmpty
          ? ''
          : MangaRepository.normalizeRoot(entry.rootPath);
      if (root.isNotEmpty && _folders.state.contains(root) && !state.running) {
        await measureMangaScan<bool>(
          () => _scanRootLocked(root, lease: lease),
          onComplete: _logScanMetrics,
        );
      }
    });
  }

  static String _displayName(String root) => mangaDisplayName(root);
}

String mangaDisplayName(String location) =>
    MediaLabelFormatter.displayName(location);

final mangaReaderModeProvider =
    NotifierProvider<MangaReaderModeNotifier, ReadingMode>(
      MangaReaderModeNotifier.fromProvider,
    );

class MangaReaderModeNotifier extends StandaloneNotifier<ReadingMode> {
  MangaReaderModeNotifier(MangaPreferences preferences, ReadingMode initial)
    : _preferences = preferences {
    initDetached(initial);
  }

  MangaReaderModeNotifier.fromProvider();

  late MangaPreferences _preferences;

  static ReadingMode _initialFrom(MangaPreferences preferences) {
    final stored = preferences.readReaderMode();
    return ReadingMode.values
            .where((mode) => mode.name == stored)
            .firstOrNull ??
        ReadingMode.pagedRtl;
  }

  @override
  ReadingMode build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    return attach(_initialFrom(preferences));
  }

  void setMode(ReadingMode mode) {
    if (state == mode) return;
    state = mode;
    _preferences.writeReaderMode(mode.name);
  }
}

final mangaLibraryListProvider =
    NotifierProvider<MangaLibraryListNotifier, bool>(
      MangaLibraryListNotifier.fromProvider,
    );

class MangaLibraryListNotifier extends StandaloneNotifier<bool> {
  MangaLibraryListNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    initDetached(preferences.readLibraryList());
  }

  MangaLibraryListNotifier.fromProvider();

  late MangaPreferences _preferences;

  @override
  bool build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    return attach(preferences.readLibraryList());
  }

  void setList(bool list) {
    if (state == list) return;
    state = list;
    _preferences.writeLibraryList(list);
  }

  void toggle() => setList(!state);
}
