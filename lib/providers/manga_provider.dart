import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logger.dart';
import '../core/operation.dart';
import '../core/persisted_value.dart';
import '../data/repositories/manga_repository.dart';
import '../data/services/direct_storage.dart';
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
import 'maintenance_gate.dart';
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
    final initial = preferences.readFolders();
    initDetached(initial);
    _bind(initial);
  }

  MangaFoldersNotifier.fromProvider();

  late MangaPreferences _preferences;
  late PersistedValue<List<String>> _folders;
  int _generation = 0;

  static bool _sameFolders(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _bind(List<String> initial) {
    if (_generation > 0) _folders.dispose();
    final generation = ++_generation;
    _folders = PersistedValue<List<String>>(
      initial: initial,
      write: _preferences.writeFolders,
      publish: (value) {
        if (mounted && generation == _generation) state = value;
      },
      isAlive: () => mounted && generation == _generation,
      equals: _sameFolders,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'manga_folders',
        stage: 'library',
      ),
    );
  }

  @override
  List<String> build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    final initial = preferences.readFolders();
    _bind(initial);
    return attach(initial);
  }

  Future<bool> addRoot(String root) {
    if (!mounted) return Future.value(false);
    final normalized = MangaRepository.normalizeRoot(root);
    if (state.contains(normalized)) return Future.value(true);
    return _folders.set(List<String>.unmodifiable([...state, normalized]));
  }

  Future<bool> removeRoot(String root) {
    if (!mounted) return Future.value(false);
    final normalized = MangaRepository.normalizeRoot(root);
    if (!state.contains(normalized)) return Future.value(true);
    return _folders.set(
      List<String>.unmodifiable(state.where((item) => item != normalized)),
    );
  }
}

final mangaAutoMergeProvider = NotifierProvider<MangaAutoMergeNotifier, bool>(
  MangaAutoMergeNotifier.fromProvider,
);

class MangaAutoMergeNotifier extends StandaloneNotifier<bool> {
  MangaAutoMergeNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    final initial = preferences.readAutoMerge();
    initDetached(initial);
    _bind(initial);
  }

  MangaAutoMergeNotifier.fromProvider();

  late MangaPreferences _preferences;
  late PersistedValue<bool> _autoMerge;
  int _generation = 0;

  void _bind(bool initial) {
    if (_generation > 0) _autoMerge.dispose();
    final generation = ++_generation;
    _autoMerge = PersistedValue<bool>(
      initial: initial,
      write: _preferences.writeAutoMerge,
      publish: (value) {
        if (mounted && generation == _generation) state = value;
      },
      isAlive: () => mounted && generation == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'manga_auto_merge',
        stage: 'library',
      ),
    );
  }

  @override
  bool build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    final initial = preferences.readAutoMerge();
    _bind(initial);
    return attach(initial);
  }

  Future<bool> setAutoMerge(bool enabled) => _autoMerge.set(enabled);

  Future<bool> toggle() => setAutoMerge(!state);
}

final mangaCollapseDownloadCopiesProvider =
    NotifierProvider<MangaCollapseDownloadCopiesNotifier, bool>(
      MangaCollapseDownloadCopiesNotifier.fromProvider,
    );

class MangaCollapseDownloadCopiesNotifier extends StandaloneNotifier<bool> {
  MangaCollapseDownloadCopiesNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    final initial = preferences.readCollapseDownloadCopies();
    initDetached(initial);
    _bind(initial);
  }

  MangaCollapseDownloadCopiesNotifier.fromProvider();

  late MangaPreferences _preferences;
  late PersistedValue<bool> _collapse;
  int _generation = 0;

  void _bind(bool initial) {
    if (_generation > 0) _collapse.dispose();
    final generation = ++_generation;
    _collapse = PersistedValue<bool>(
      initial: initial,
      write: _preferences.writeCollapseDownloadCopies,
      publish: (value) {
        if (mounted && generation == _generation) state = value;
      },
      isAlive: () => mounted && generation == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'manga_collapse_copies',
        stage: 'library',
      ),
    );
  }

  @override
  bool build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    final initial = preferences.readCollapseDownloadCopies();
    _bind(initial);
    return attach(initial);
  }

  Future<bool> setCollapseDownloadCopies(bool enabled) =>
      _collapse.set(enabled);

  Future<bool> toggle() => setCollapseDownloadCopies(!state);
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

  Future<bool> remove(String key) async {
    final saved = await _preferences.removeIgnoredEntry(key);
    reload();
    return saved;
  }
}

const Object _stateUnset = Object();

class MangaScanState {
  const MangaScanState({
    this.running = false,
    this.error,
    this.failureReasons = const {},
    this.skippedItem,
    this.warnings = const [],
    this.lastScan,
    this.scanningRoot,
    this.failedRoot,
    this.duplicateHintVisible = false,
    this.canCancel = false,
    this.cancelling = false,
    this.cancelled = false,
    this.attempted = 0,
    this.committed = 0,
    this.skipped = 0,
    this.failed = 0,
  });

  final bool running;
  final String? error;
  final Set<FailureReason> failureReasons;
  final String? skippedItem;
  bool get partial => error != null && committed > 0;
  final List<String> warnings;
  final DateTime? lastScan;
  final String? scanningRoot;
  final String? failedRoot;
  final bool duplicateHintVisible;
  final bool canCancel;
  final bool cancelling;
  final bool cancelled;

  /// Root scans started in the reported operation.
  final int attempted;

  /// Root scans whose local index commit completed, even when some locations
  /// were skipped or optional enrichment warned.
  final int committed;

  /// Roots not started because cancellation stopped a multi-root rescan.
  final int skipped;

  /// Roots that failed before commit or completed with reported scan failures.
  final int failed;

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
    int? attempted,
    int? committed,
    int? skipped,
    int? failed,
  }) {
    return MangaScanState(
      running: running ?? this.running,
      error: identical(error, _stateUnset) ? this.error : error as String?,
      failureReasons: failureReasons,
      skippedItem: skippedItem,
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
      attempted: attempted ?? this.attempted,
      committed: committed ?? this.committed,
      skipped: skipped ?? this.skipped,
      failed: failed ?? this.failed,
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

enum MangaScanIntent { add, refresh }

class _RootScanTarget {
  const _RootScanTarget(this.root, this.intent);

  final String root;
  final MangaScanIntent intent;
}

class _ScanOperation {
  bool cancelRequested = false;
  bool committing = false;
  _OperationLease? lease;
  final Completer<void> cancellation = Completer<void>();

  void requestCancel() {
    cancelRequested = true;
    if (!cancellation.isCompleted) cancellation.complete();
  }
}

enum _RootScanStatus { completed, cancelled, failed }

class _RootScanOutcome {
  _RootScanOutcome.completed(this.result, this.mangas)
    : status = _RootScanStatus.completed,
      reason = null,
      error = null;

  _RootScanOutcome.cancelled()
    : status = _RootScanStatus.cancelled,
      reason = null,
      result = null,
      mangas = const [],
      error = null;

  _RootScanOutcome.failed(String message, this.reason)
    : status = _RootScanStatus.failed,
      result = null,
      mangas = const [],
      error = message;

  final _RootScanStatus status;
  final FailureReason? reason;
  final MangaScanResult? result;
  final List<Manga> mangas;
  final String? error;
}

class MangaScanController extends StandaloneNotifier<MangaScanState> {
  MangaScanController({
    required this._repository,
    required this._scanner,
    required this._folders,
    DirectStorage directStorage = const DirectStorage(),
    this._preferences,
    this._coverDirectory,
    this._onPolicyChanged,
  }) {
    _directStorage = directStorage;
    initDetached(const MangaScanState());
  }

  MangaScanController.fromProvider();

  late MangaRepository _repository;
  late MangaScanner _scanner;
  DirectStorage _directStorage = const DirectStorage();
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
    _maintenanceBlocked = () => ref.read(maintenanceGateProvider);
    ref.onDispose(_disposeFromProvider);
    return attach(const MangaScanState());
  }

  static final Expando<_MangaOperationCoordinator> _coordinators =
      Expando<_MangaOperationCoordinator>('mangaScanCoordinator');

  bool _disposed = false;
  _ScanOperation? _activeScan;
  _RootScanTarget? _failedTarget;
  final _failedRescanRoots = <String>[];
  bool Function()? _maintenanceBlocked;

  bool get isBusy => _coordinator.isBusy;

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
      operation.requestCancel();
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
    operation.requestCancel();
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
        final saved = await preferences.setArchiveDirection(key, direction);
        if (!_alive) return;
        if (!saved) {
          throw const MangaScanException(
            'Unable to save manga reading direction',
            reason: FailureReason.writeRejected,
          );
        }
      }
    }
    if (result.hashMismatches.isNotEmpty) {
      await _persistHashMismatches(preferences, result.hashMismatches);
      if (!_alive) return;
    }
    if (result.decisionMigrations.isNotEmpty) {
      final migrated = await preferences.migrateMergeDecisions(
        result.decisionMigrations,
      );
      if (migrated is OperationFailure) {
        throw MangaScanException(
          'Unable to save manga merge decisions',
          reason: migrated.reason,
        );
      }
    }
  }

  Future<List<Manga>> _reconcileMangas(
    String root,
    List<Manga> scanned,
    MangaScanOptions options, {
    Set<String> failedLocations = const {},
  }) async {
    // Snapshot the whole library before reconciliation: stale records removed
    // here and duplicates removed by library-wide auto-merge can come from
    // roots other than [root].
    List<Manga>? beforeLibrary;
    try {
      beforeLibrary = await _repository.getAllMangas();
    } catch (_) {
      // Fall back to the reconciled records if the snapshot is unavailable.
    }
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
        final migrated = await preferences.migrateMergeDecisions(
          decisionMigrations,
        );
        if (migrated is OperationFailure) {
          throw MangaScanException(
            'Unable to save manga merge decisions',
            reason: migrated.reason,
          );
        }
      }
    }
    final resolvedIds = {for (final manga in resolved) manga.id};
    final referencedCoverPaths = _coverPathsOf(resolved);
    final removedCoverPaths = <String?>[
      for (final manga in beforeLibrary ?? reconciled)
        if (!resolvedIds.contains(manga.id)) ...[
          manga.coverCachePath,
          manga.metadataCoverCachePath,
        ],
    ];
    if (removedCoverPaths.isNotEmpty) {
      try {
        await _deleteCachedCoverPaths(
          removedCoverPaths,
          keepPaths: referencedCoverPaths,
        );
      } catch (_) {
        // Cover cache cleanup is best effort and must not fail the scan.
      }
    }
    if (preferences != null) {
      if (!_alive) return resolved;
      bool pruned;
      try {
        pruned = await preferences.pruneProgress(resolvedIds);
      } catch (_) {
        pruned = false;
      }
      if (!pruned) {
        throw const MangaScanException(
          'Unable to clean up stale manga progress',
          reason: FailureReason.writeRejected,
        );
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

  OperationFailure _mutationFailure(
    String stage,
    Object error,
    StackTrace stack, {
    FailureReason? reason,
    OperationAttempt? attempt,
  }) => OperationFailure(
    attempt ?? OperationAttempt('mutation'),
    stage,
    error,
    stack,
    reason: reason,
  );

  void _logMutationFailure(OperationFailure failure) {
    AppLog.error(
      'Manga change failed',
      event: 'manga.mutation.failed',
      source: 'manga_provider',
      data: {...failure.fields, 'stage': 'mutation'},
      error: failure.cause,
      stackTrace: failure.stack,
    );
  }

  Future<OperationOutcome<void>> _enqueueMutation(
    Future<OperationOutcome<void>> Function(_OperationLease lease) body,
  ) {
    if (!_alive) return Future.value(const Cancelled<void>());
    if (_maintenanceBlocked?.call() ?? false) {
      final failure = _mutationFailure(
        'mutation',
        StateError('Storage maintenance is running'),
        StackTrace.current,
        reason: FailureReason.unavailable,
      );
      _logMutationFailure(failure);
      return Future.value(failure);
    }
    return _coordinator.run<OperationOutcome<void>>(
      (lease) async {
        if (!_alive) return const Cancelled<void>();
        try {
          final outcome = await body(lease);
          if (outcome is OperationFailure) _logMutationFailure(outcome);
          return outcome;
        } catch (error, stack) {
          final failure = _mutationFailure('mutation', error, stack);
          _logMutationFailure(failure);
          return failure;
        }
      },
      isActive: () => _alive,
      inactive: () => const Cancelled<void>(),
    );
  }

  Future<bool> addFolder(String path) {
    if (!_alive ||
        _coordinator.isBusy ||
        state.running ||
        (_maintenanceBlocked?.call() ?? false)) {
      return Future<bool>.value(false);
    }
    final root = MangaRepository.normalizeRoot(path);
    return _coordinator.run<bool>(
      (lease) async {
        if (!_alive) return false;
        // The folder is persisted before indexing so a failed folder write can
        // never leave indexed Isar records behind. If indexing or policy
        // persistence fails after the folder was saved, keep the saved folder
        // so Retry can rescan it without a destructive rollback. Retrying
        // reuses add intent, and addRoot is idempotent so it is saved once.
        return measureMangaScan<bool>(
          () =>
              _scanRootLocked(root, lease: lease, intent: MangaScanIntent.add),
          onComplete: _logScanMetrics,
        );
      },
      isActive: () => _alive,
      inactive: () => false,
    );
  }

  Future<void> rescanAll() => _rescan(List.of(_folders.state));

  Future<void> _rescan(List<String> roots) {
    if (!_alive ||
        _coordinator.isBusy ||
        state.running ||
        (_maintenanceBlocked?.call() ?? false)) {
      return Future<void>.value();
    }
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

  Future<void> rescanRoot(String root) => _runRootTarget(
    _RootScanTarget(
      MangaRepository.normalizeRoot(root),
      MangaScanIntent.refresh,
    ),
  );

  /// Retries the target that failed, preserving add intent across failures
  /// before the first saved-root write. A batch retry only scans roots that
  /// failed or returned incomplete results and are still in the library.
  Future<void> retryFailed() {
    if (state.error == null) return Future.value();
    final failed = _failedTarget;
    if (failed != null) return _runRootTarget(failed);
    return _rescan(_failedRescanRoots.where(_folders.state.contains).toList());
  }

  Future<void> _runRootTarget(_RootScanTarget target) {
    if (!_alive ||
        _coordinator.isBusy ||
        state.running ||
        (_maintenanceBlocked?.call() ?? false)) {
      return Future<void>.value();
    }
    return _coordinator.run<void>(
      (lease) async {
        if (!_alive) return;
        await measureMangaScan<bool>(
          () =>
              _scanRootLocked(target.root, lease: lease, intent: target.intent),
          onComplete: _logScanMetrics,
        );
      },
      isActive: () => _alive,
      inactive: () {},
    );
  }

  /// Manga source detachment removes the saved root and indexed manga rows for
  /// that root after earlier queued work finishes. If repository removal fails
  /// the saved root is restored. Files on disk, shared document grants and the
  /// anime folder list are never touched; deletion-policy change is separate.
  Future<OperationOutcome<void>> removeFolder(String root) {
    if (!_alive) return Future.value(const Cancelled<void>());
    final normalized = MangaRepository.normalizeRoot(root);
    return _enqueueMutation((lease) async {
      if (!_alive) return const Cancelled<void>();
      final attempt = OperationAttempt('mutation');
      final removed = await _folders.removeRoot(normalized);
      if (!removed) {
        return _mutationFailure(
          'removeFolder',
          MangaScanException('Unable to save manga folder "$normalized"'),
          StackTrace.current,
          reason: FailureReason.writeRejected,
          attempt: attempt,
        );
      }
      // The durable folder removal and repository deletion are paired even
      // after this controller is disposed.
      try {
        await _repository.removeRoot(normalized);
      } catch (error, stack) {
        final restored = await _folders.addRoot(normalized);
        if (!restored) {
          throw MangaScanException(
            'Unable to save manga folders while rolling back: '
            '${_message(error)}',
          );
        }
        Error.throwWithStackTrace(error, stack);
      }
      if (_alive) {
        if (_failedTarget?.root == normalized) _failedTarget = null;
        state = MangaScanState(
          lastScan: state.lastScan,
          warnings: List<String>.unmodifiable(state.warnings),
        );
      }
      return const Applied(null);
    });
  }

  List<String> _nonFailureWarnings(MangaScanResult result) {
    final failureMessages = {
      for (final failure in result.failures) failure.message,
    };
    return [
      for (final warning in result.warnings)
        if (!failureMessages.contains(warning)) warning,
    ];
  }

  Future<_RootScanOutcome> _scanAndCommitRoot(
    String root, {
    required _ScanOperation operation,
    required MangaScanIntent intent,
  }) async {
    try {
      _throwIfCancelled(operation);
      await _preferences?.quarantineCorruptData();
      _throwIfCancelled(operation);
      var options = _scanOptions();
      final cachedLibrary = await _loadCachedLibrary();
      _throwIfCancelled(operation);
      await _directStorage.requireRoot(root);
      _throwIfCancelled(operation);
      final result = await _scanner.scan(
        root,
        options: options,
        cachedLibrary: cachedLibrary,
        isCancelled: () => !_alive || operation.cancelRequested,
        cancellation: operation.cancellation.future,
      );
      await _directStorage.requireRoot(root);
      _throwIfCancelled(operation);
      if (!_alive) return _RootScanOutcome.cancelled();
      // Safe non-cancellable commit boundary: once entered, a scan result is
      // applied consistently (folder persistence, policy and index) instead of
      // leaving partial writes when cancellation arrives mid-commit.
      operation.committing = true;
      _updateState(
        state.copyWith(canCancel: false, cancelling: false, cancelled: false),
      );
      if (intent == MangaScanIntent.add) {
        final saved = await _folders.addRoot(root);
        if (!_alive) return _RootScanOutcome.cancelled();
        if (!saved) {
          throw MangaScanException(
            'Unable to save manga folder "$root"',
            reason: FailureReason.writeRejected,
          );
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
      return _RootScanOutcome.failed(_message(error), failure.reason);
    }
  }

  Future<bool> _scanRootLocked(
    String root, {
    required _OperationLease lease,
    required MangaScanIntent intent,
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
        attempted: 1,
      ),
    );
    try {
      final outcome = await _scanAndCommitRoot(
        root,
        operation: operation,
        intent: intent,
      );
      if (!_alive) return false;
      _activeScan = null;
      switch (outcome.status) {
        case _RootScanStatus.completed:
          final result = outcome.result!;
          final failures = result.failures
              .map((failure) => '${_displayName(root)}: ${failure.message}')
              .join('\n');
          final partial = failures.isNotEmpty;
          _failedTarget = partial ? _RootScanTarget(root, intent) : null;
          state = MangaScanState(
            lastScan: DateTime.now(),
            warnings: List<String>.unmodifiable(_nonFailureWarnings(result)),
            error: partial ? failures : null,
            skippedItem: result.failures.firstOrNull?.relativePath,
            failedRoot: partial ? root : null,
            duplicateHintVisible: _shouldShowHint(outcome.mangas),
            attempted: 1,
            committed: 1,
            failed: partial ? 1 : 0,
          );
          return !partial;
        case _RootScanStatus.cancelled:
          _failedTarget = null;
          state = MangaScanState(
            warnings: List<String>.unmodifiable(state.warnings),
            lastScan: previousLastScan,
            cancelled: true,
            attempted: 1,
          );
          return false;
        case _RootScanStatus.failed:
          _failedTarget = _RootScanTarget(root, intent);
          state = MangaScanState(
            lastScan: DateTime.now(),
            warnings: List<String>.unmodifiable(state.warnings),
            error: outcome.error,
            failureReasons: {outcome.reason!},
            failedRoot: root,
            attempted: 1,
            failed: 1,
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
    _failedTarget = null;
    _failedRescanRoots.clear();
    final warnings = <String>[];
    final errors = <String>[];
    final reasons = <FailureReason>{};
    String? skippedItem;
    var hasDuplicates = false;
    var cancelled = false;
    var completedAny = false;
    var attempted = 0;
    var committed = 0;
    var skipped = 0;
    var failed = 0;
    _updateState(
      const MangaScanState(running: true, canCancel: true, warnings: []),
    );
    try {
      for (var index = 0; index < roots.length; index++) {
        final root = roots[index];
        if (!_alive) return;
        if (operation.cancelRequested) {
          cancelled = true;
          skipped += roots.length - index;
          break;
        }
        operation.committing = false;
        attempted++;
        _updateState(
          MangaScanState(
            running: true,
            scanningRoot: root,
            warnings: List<String>.unmodifiable(warnings),
            canCancel: true,
            attempted: attempted,
            committed: committed,
            skipped: skipped,
            failed: failed,
          ),
        );
        final outcome = await _scanAndCommitRoot(
          root,
          operation: operation,
          intent: MangaScanIntent.refresh,
        );
        if (!_alive) return;
        switch (outcome.status) {
          case _RootScanStatus.completed:
            final result = outcome.result!;
            if (_hasDuplicates(outcome.mangas)) hasDuplicates = true;
            warnings.addAll(_nonFailureWarnings(result));
            skippedItem ??= result.failures.firstOrNull?.relativePath;
            for (final failure in result.failures) {
              errors.add('${_displayName(root)}: ${failure.message}');
            }
            if (result.failures.isNotEmpty) {
              _failedRescanRoots.add(root);
              failed++;
            }
            committed++;
            completedAny = true;
            operation.committing = false;
          case _RootScanStatus.cancelled:
            operation.requestCancel();
            cancelled = true;
            skipped += roots.length - (index + 1);
          case _RootScanStatus.failed:
            operation.committing = false;
            _failedRescanRoots.add(root);
            failed++;
            reasons.add(outcome.reason!);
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
        failureReasons: Set.unmodifiable(reasons),
        skippedItem: skippedItem,
        duplicateHintVisible: showHint,
        cancelled: cancelled,
        attempted: attempted,
        committed: committed,
        skipped: skipped,
        failed: failed,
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
          _logMutationFailure(
            _mutationFailure(
              'mutation',
              const WriteRejected(),
              StackTrace.current,
              reason: FailureReason.writeRejected,
            ),
          );
          return;
        }
      } catch (error, stack) {
        if (!_alive) return;
        _logMutationFailure(_mutationFailure('mutation', error, stack));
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

  Set<String> _coverPathsOf(Iterable<Manga> mangas) {
    final paths = <String>{};
    for (final manga in mangas) {
      for (final path in [manga.coverCachePath, manga.metadataCoverCachePath]) {
        if (path == null || path.trim().isEmpty) continue;
        paths.add(File(path).absolute.path);
      }
    }
    return paths;
  }

  Future<void> _deleteCachedCoverPaths(
    Iterable<String?> paths, {
    Set<String> keepPaths = const {},
  }) async {
    final directory = _coverDirectory;
    if (directory == null) return;
    final cacheRoot = '${directory.absolute.path}${Platform.pathSeparator}';
    final kept = <String>{
      for (final path in keepPaths)
        if (path.trim().isNotEmpty) File(path).absolute.path,
    };
    for (final path in paths) {
      if (path == null || path.trim().isEmpty) continue;
      try {
        final file = File(path).absolute;
        if (!file.path.startsWith(cacheRoot)) continue;
        if (kept.contains(file.path)) continue;
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Cache cleanup is best effort; files outside the app cache are never
        // touched.
      }
    }
  }

  Future<void> _deleteCachedCover(
    Manga manga, {
    Set<String> keepPaths = const {},
  }) => _deleteCachedCoverPaths([
    manga.coverCachePath,
    manga.metadataCoverCachePath,
  ], keepPaths: keepPaths);

  Future<OperationFailure?> _restoreMangaPolicy({
    required MangaPreferences preferences,
    required int mangaId,
    required List<MangaIgnoredEntry> ignoredEntries,
    required MangaProgress? progress,
    required bool restoreProgress,
  }) async {
    OperationFailure? firstFailure;
    try {
      final saved = await preferences.writeIgnoredEntries(ignoredEntries);
      if (!saved) throw const WriteRejected();
    } catch (error, stack) {
      final failure = _mutationFailure(
        'rollbackIgnore',
        error,
        stack,
        attempt: OperationAttempt('mutation'),
      );
      firstFailure ??= failure;
      AppLog.error(
        'Failed to roll back ignored manga entries.',
        event: 'manga.ignore.rollback.failed',
        source: 'manga_provider',
        data: {...failure.fields, 'mangaId': mangaId},
        error: error,
        stackTrace: stack,
      );
    }
    if (restoreProgress) {
      try {
        final saved = progress == null
            ? await preferences.removeProgress(mangaId)
            : await preferences.writeProgress(mangaId, progress);
        if (!saved) throw const WriteRejected();
      } catch (error, stack) {
        final failure = _mutationFailure(
          'rollbackProgress',
          error,
          stack,
          attempt: OperationAttempt('mutation'),
        );
        firstFailure ??= failure;
        AppLog.error(
          'Failed to roll back manga progress.',
          event: 'manga.progress.rollback.failed',
          source: 'manga_provider',
          data: {...failure.fields, 'mangaId': mangaId},
          error: error,
          stackTrace: stack,
        );
      }
    }
    return firstFailure;
  }

  OperationFailure _preferencesUnavailable(String stage) => _mutationFailure(
    stage,
    StateError('Manga preferences are unavailable'),
    StackTrace.current,
    reason: FailureReason.unavailable,
  );

  OperationFailure _missingMangaFailure(String stage, String message) =>
      _mutationFailure(
        stage,
        StateError(message),
        StackTrace.current,
        reason: FailureReason.missing,
      );

  /// Permanently ignores a title/series until restored in Settings. Files on
  /// disk are untouched; the record, cached cover and saved progress are
  /// removed. Policy changes are rolled back if the repository delete fails.
  Future<OperationOutcome<void>> removeMangaFromLibrary(Manga manga) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return _preferencesUnavailable('remove');
      final current = await _repository.getMangaById(manga.id);
      if (!_alive) return const Cancelled<void>();
      if (current == null) {
        return _missingMangaFailure('remove', 'Manga record is missing');
      }
      final policyState = preferences.readIgnoredEntriesState();
      if (policyState.isCorrupt) {
        await preferences.quarantineCorruptData();
        return _mutationFailure(
          'remove',
          const FormatException('Corrupt ignored entries'),
          StackTrace.current,
          reason: FailureReason.invalidResponse,
        );
      }
      final ignoredBefore = policyState.value;
      final progressBefore = preferences.readProgress(manga.id);
      final keys = <String>{manga.sourceKey, ...manga.mergedSourceKeys}
        ..remove('');
      Future<OperationOutcome<void>> rollback() async {
        final failure = await _restoreMangaPolicy(
          preferences: preferences,
          mangaId: manga.id,
          ignoredEntries: ignoredBefore,
          progress: progressBefore,
          restoreProgress: true,
        );
        return failure ?? const Cancelled<void>();
      }

      try {
        for (final sourceKey in keys) {
          if (!_alive) return await rollback();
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
          if (!_alive) return await rollback();
          if (!saved) {
            throw const MangaScanException(
              'Unable to save ignored manga entries',
            );
          }
        }
        if (!_alive) return await rollback();
        final removed = await preferences.removeProgress(manga.id);
        if (!_alive) return await rollback();
        if (!removed) throw const WriteRejected();
        await _repository.deleteManga(manga.id);
      } catch (error, stack) {
        final rollbackFailure = await _restoreMangaPolicy(
          preferences: preferences,
          mangaId: manga.id,
          ignoredEntries: ignoredBefore,
          progress: progressBefore,
          restoreProgress: true,
        );
        if (rollbackFailure != null) return rollbackFailure;
        Error.throwWithStackTrace(error, stack);
      }
      // The database deletion is the commit point; cleanup failures are
      // reported by their own boundaries and never roll back the committed UI.
      Set<String>? keepCoverPaths;
      try {
        keepCoverPaths = _coverPathsOf(await _repository.getAllMangas());
      } catch (_) {
        // Without the surviving library, skip deletion rather than risking a
        // shared cover file.
      }
      if (keepCoverPaths != null) {
        await _deleteCachedCover(manga, keepPaths: keepCoverPaths);
      }
      _onPolicyChanged?.call();
      if (_alive) {
        await _setHintAfterMutation();
        if (_alive) {
          state = state.copyWith(
            warnings: List<String>.unmodifiable(state.warnings),
          );
        }
      }
      return const Applied(null);
    });
  }

  /// Permanently ignores an individual chapter/source/volume until restored.
  Future<OperationOutcome<void>> removeChapterFromLibrary(
    Manga manga,
    MangaChapter chapter,
  ) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return _preferencesUnavailable('remove');
      final current = await _repository.getMangaById(manga.id);
      if (!_alive) return const Cancelled<void>();
      if (current == null ||
          current.chapterIndexByKey(chapter.stableKey) == null) {
        return _missingMangaFailure('remove', 'Manga chapter is missing');
      }
      final policyState = preferences.readIgnoredEntriesState();
      if (policyState.isCorrupt) {
        await preferences.quarantineCorruptData();
        return _mutationFailure(
          'remove',
          const FormatException('Corrupt ignored entries'),
          StackTrace.current,
          reason: FailureReason.invalidResponse,
        );
      }
      final ignoredBefore = policyState.value;
      final chapterKeys = <String>{
        chapter.stableKey,
        ...chapter.mergedSourceKeys,
      }..remove('');
      Future<OperationOutcome<void>> rollback() async {
        final failure = await _restoreMangaPolicy(
          preferences: preferences,
          mangaId: manga.id,
          ignoredEntries: ignoredBefore,
          progress: null,
          restoreProgress: false,
        );
        return failure ?? const Cancelled<void>();
      }

      try {
        for (final chapterKey in chapterKeys) {
          if (!_alive) return await rollback();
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
          if (!_alive) return await rollback();
          if (!saved) {
            throw const MangaScanException(
              'Unable to save ignored manga entries',
            );
          }
        }
        if (!_alive) return await rollback();
        final updated = await _repository.removeChapter(
          manga.id,
          chapter.stableKey,
        );
        if (updated == null) {
          throw StateError('Manga record is missing');
        }
      } catch (error, stack) {
        final rollbackFailure = await _restoreMangaPolicy(
          preferences: preferences,
          mangaId: manga.id,
          ignoredEntries: ignoredBefore,
          progress: null,
          restoreProgress: false,
        );
        if (rollbackFailure != null) return rollbackFailure;
        Error.throwWithStackTrace(error, stack);
      }
      _onPolicyChanged?.call();
      if (_alive) await _setHintAfterMutation();
      return const Applied(null);
    });
  }

  /// Hides an extra duplicate copy (persisted in the ignore list so it stays
  /// hidden after rescans and can be restored from Settings).
  Future<OperationOutcome<void>> hideDuplicateChapter(
    Manga manga,
    MangaChapter chapter,
  ) => removeChapterFromLibrary(manga, chapter);

  Future<OperationOutcome<void>> hideDuplicateTitle(Manga duplicate) =>
      removeMangaFromLibrary(duplicate);

  /// Per-case chapter merge: verifies full content hashes first, then
  /// assembles matching sources now and on rescans.
  MangaMergeDecision? _mergeDecisionFor(
    MangaPreferences preferences,
    String groupKey,
  ) {
    final state = preferences.readMergeDecisionsState();
    if (state.isCorrupt) return null;
    for (final decision in state.value) {
      if (decision.groupKey == groupKey) return decision;
    }
    return null;
  }

  Future<OperationOutcome<void>?> _restoreMergeDecision(
    MangaPreferences preferences,
    String groupKey,
    MangaMergeDecision? previous,
  ) async {
    final saved = previous == null
        ? await preferences.removeMergeDecision(groupKey)
        : await preferences.addMergeDecision(previous);
    if (saved) return null;
    if (previous == null) {
      final state = preferences.readMergeDecisionsState();
      if (!state.isCorrupt &&
          !state.value.any((decision) => decision.groupKey == groupKey)) {
        return null;
      }
    }
    return _mutationFailure(
      'rollbackMergeDecision',
      const WriteRejected(),
      StackTrace.current,
      reason: FailureReason.writeRejected,
    );
  }

  Future<OperationOutcome<void>?> _restoreMergeProgress(
    MangaPreferences preferences,
    int mangaId,
    MangaProgress? previous,
  ) async {
    try {
      final saved = previous == null
          ? await preferences.removeProgress(mangaId)
          : await preferences.writeProgress(mangaId, previous);
      if (!saved) throw const WriteRejected();
      return null;
    } catch (error, stack) {
      final failure = _mutationFailure(
        'rollbackProgress',
        error,
        stack,
        attempt: OperationAttempt('mutation'),
      );
      AppLog.error(
        'Failed to roll back manga progress after title merge.',
        event: 'manga.merge.progress.rollback.failed',
        source: 'manga_provider',
        data: {...failure.fields, 'mangaId': mangaId},
        error: error,
        stackTrace: stack,
      );
      return failure;
    }
  }

  Future<OperationOutcome<void>> mergeDuplicateChapters(
    Manga manga,
    String groupKey, {
    String contentHash = '',
  }) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return _preferencesUnavailable('mergeChapters');
      final duplicateGroup = groupKey.startsWith('chapter:')
          ? groupKey
          : mangaChapterDuplicateGroup(groupKey);
      final current = await _repository.getMangaById(manga.id);
      if (!_alive) return const Cancelled<void>();
      if (current == null) {
        return _missingMangaFailure('mergeChapters', 'Manga record is missing');
      }
      final groupChapters = [
        for (final chapter in current.chapters)
          if (chapter.duplicateGroup == duplicateGroup) chapter,
      ];
      if (groupChapters.length < 2) return const Unchanged(null);
      final hasher = MangaContentHashService();
      final hashes = <MangaChapter, String>{};
      var computedAny = false;
      for (final chapter in groupChapters) {
        final hash = await hasher.hashChapter(chapter);
        if (!_alive) return const Cancelled<void>();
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
        if (!_alive) return const Cancelled<void>();
        await _persistHashMismatches(preferences, mismatches);
        if (!_alive) return const Cancelled<void>();
      }
      if (computedAny) {
        if (!_alive) return const Cancelled<void>();
        await _repository.saveManga(current);
        if (!_alive) return const Cancelled<void>();
      }

      final byHash = <String, List<MangaChapter>>{};
      for (final entry in hashes.entries) {
        byHash.putIfAbsent(entry.value, () => []).add(entry.key);
      }
      final confirmed = byHash.values
          .where((chapters) => chapters.length >= 2)
          .toList();
      if (confirmed.isEmpty) {
        _onPolicyChanged?.call();
        if (_alive) await _setHintAfterMutation();
        return const Unchanged(null);
      }
      if (!_alive) return const Cancelled<void>();
      final previousDecision = _mergeDecisionFor(preferences, duplicateGroup);
      await _persistMergeDecision(
        preferences,
        MangaMergeDecision(
          groupKey: duplicateGroup,
          kind: 'chapter',
          createdAt: DateTime.now(),
        ),
      );
      if (!_alive) {
        return (await _restoreMergeDecision(
              preferences,
              duplicateGroup,
              previousDecision,
            )) ??
            const Cancelled<void>();
      }
      var mergedAny = false;
      try {
        for (final chapters in confirmed) {
          final merged = await _repository.mergeChapters(
            current.id,
            duplicateGroup,
            contentHash: chapters.first.contentHash,
          );
          if (merged == null) {
            throw StateError('Manga record is missing');
          }
          mergedAny = true;
        }
      } catch (error, stack) {
        if (!mergedAny) {
          final rollbackFailure = await _restoreMergeDecision(
            preferences,
            duplicateGroup,
            previousDecision,
          );
          if (rollbackFailure != null) return rollbackFailure;
        }
        Error.throwWithStackTrace(error, stack);
      }
      _onPolicyChanged?.call();
      if (_alive) await _setHintAfterMutation();
      return const Applied(null);
    });
  }

  /// Per-case title merge combining both titles' sources into [primary] after
  /// full content hashes confirm the overlap.
  Future<OperationOutcome<void>> mergeDuplicateTitles(
    Manga primary,
    Manga duplicate,
  ) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return _preferencesUnavailable('mergeTitles');
      final primaryCurrent = await _repository.getMangaById(primary.id);
      if (!_alive) return const Cancelled<void>();
      if (primaryCurrent == null) {
        return _missingMangaFailure('mergeTitles', 'Primary manga is missing');
      }
      final duplicateCurrent = await _repository.getMangaById(duplicate.id);
      if (!_alive) return const Cancelled<void>();
      if (duplicateCurrent == null) {
        return _missingMangaFailure(
          'mergeTitles',
          'Duplicate manga is missing',
        );
      }
      if (primaryCurrent.id == duplicateCurrent.id) {
        return const Unchanged(null);
      }
      final hasher = MangaContentHashService();
      for (final chapter in primaryCurrent.chapters) {
        await hasher.hashChapter(chapter);
        if (!_alive) return const Cancelled<void>();
      }
      for (final chapter in duplicateCurrent.chapters) {
        await hasher.hashChapter(chapter);
        if (!_alive) return const Cancelled<void>();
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
        if (!_alive) return const Cancelled<void>();
        await _persistHashMismatches(preferences, mismatches);
        if (!_alive) return const Cancelled<void>();
      }
      if (!_alive) return const Cancelled<void>();
      await _repository.saveManga(primaryCurrent);
      if (!_alive) return const Cancelled<void>();
      await _repository.saveManga(duplicateCurrent);
      if (!_alive) return const Cancelled<void>();
      final hasHashFailure =
          primaryCurrent.chapters.any((c) => c.contentHash.isEmpty) ||
          duplicateCurrent.chapters.any((c) => c.contentHash.isEmpty);
      if (hasHashFailure ||
          !mangaTitlesContentHashesMatch(primaryCurrent, duplicateCurrent)) {
        _onPolicyChanged?.call();
        if (_alive) await _setHintAfterMutation();
        return const Unchanged(null);
      }
      final groupKey = primaryCurrent.duplicateGroup.isNotEmpty
          ? primaryCurrent.duplicateGroup
          : duplicateCurrent.duplicateGroup;
      final previousDecision = groupKey.isNotEmpty
          ? _mergeDecisionFor(preferences, groupKey)
          : null;
      if (groupKey.isNotEmpty) {
        await _persistMergeDecision(
          preferences,
          MangaMergeDecision(
            groupKey: groupKey,
            kind: 'title',
            createdAt: DateTime.now(),
          ),
        );
        if (!_alive) {
          return (await _restoreMergeDecision(
                preferences,
                groupKey,
                previousDecision,
              )) ??
              const Cancelled<void>();
        }
      }
      final progressBefore = preferences.readProgress(duplicateCurrent.id);
      Future<OperationOutcome<void>?> restoreMergedState({
        required bool restoreProgress,
      }) async {
        OperationOutcome<void>? firstFailure;
        if (restoreProgress) {
          firstFailure = await _restoreMergeProgress(
            preferences,
            duplicateCurrent.id,
            progressBefore,
          );
        }
        if (groupKey.isNotEmpty) {
          final decisionFailure = await _restoreMergeDecision(
            preferences,
            groupKey,
            previousDecision,
          );
          firstFailure ??= decisionFailure;
        }
        return firstFailure;
      }

      if (!_alive) {
        return (await restoreMergedState(restoreProgress: false)) ??
            const Cancelled<void>();
      }
      final bool progressRemoved;
      try {
        progressRemoved = await preferences.removeProgress(duplicateCurrent.id);
      } catch (error, stack) {
        final rollbackFailure = await restoreMergedState(restoreProgress: true);
        if (rollbackFailure != null) return rollbackFailure;
        Error.throwWithStackTrace(error, stack);
      }
      if (!progressRemoved) {
        // SharedPreferences may drop its cached entry before reporting a
        // rejected removal, so restore the previous mirror as well.
        final rollbackFailure = await restoreMergedState(restoreProgress: true);
        if (rollbackFailure != null) return rollbackFailure;
        return _mutationFailure(
          'mergeCleanup',
          const WriteRejected(),
          StackTrace.current,
          reason: FailureReason.writeRejected,
        );
      }
      if (!_alive) {
        return (await restoreMergedState(restoreProgress: true)) ??
            const Cancelled<void>();
      }
      try {
        final merged = await _repository.mergeTitles(
          primaryCurrent.id,
          duplicateCurrent.id,
        );
        if (merged == null) {
          throw StateError('Manga record is missing');
        }
      } catch (error, stack) {
        final rollbackFailure = await restoreMergedState(restoreProgress: true);
        if (rollbackFailure != null) return rollbackFailure;
        Error.throwWithStackTrace(error, stack);
      }
      // The database merge is committed. Finish cleanup even if the controller
      // was disposed while waiting for the transaction.
      Set<String>? referencedCoverPaths;
      try {
        referencedCoverPaths = _coverPathsOf(await _repository.getAllMangas());
      } catch (_) {
        // Without the surviving library, skip deletion rather than risking a
        // shared cover file.
      }
      if (referencedCoverPaths != null) {
        try {
          await _deleteCachedCover(
            duplicateCurrent,
            keepPaths: referencedCoverPaths,
          );
        } catch (_) {
          // Cover cache cleanup is best effort after the merge commits.
        }
      }
      _onPolicyChanged?.call();
      if (_alive) await _setHintAfterMutation();
      return const Applied(null);
    });
  }

  /// Removes an ignore entry and indexes its root again when it is saved.
  Future<OperationOutcome<void>> restoreIgnoredEntry(MangaIgnoredEntry entry) {
    return _enqueueMutation((lease) async {
      final preferences = _preferences;
      if (preferences == null) return _preferencesUnavailable('restore');
      if (!_alive) return const Cancelled<void>();
      final policyState = preferences.readIgnoredEntriesState();
      if (policyState.isCorrupt) {
        await preferences.quarantineCorruptData();
        return _mutationFailure(
          'restore',
          const FormatException('Corrupt ignored entries'),
          StackTrace.current,
          reason: FailureReason.invalidResponse,
        );
      }
      final hadEntry = policyState.value.any((item) => item.key == entry.key);
      final removed = await preferences.removeIgnoredEntry(entry.key);
      if (hadEntry && !removed) {
        return _mutationFailure(
          'restore',
          const WriteRejected(),
          StackTrace.current,
          reason: FailureReason.writeRejected,
        );
      }
      _onPolicyChanged?.call();
      final policyChanged = hadEntry && removed;
      if (!_alive) {
        if (!policyChanged) return const Cancelled<void>();
        final failure = _mutationFailure(
          'rescan',
          const MangaScanCancelled(),
          StackTrace.current,
          reason: FailureReason.unavailable,
        );
        return Partial<void>(null, failure);
      }
      final root = entry.rootPath.isEmpty
          ? ''
          : MangaRepository.normalizeRoot(entry.rootPath);
      var scanned = true;
      if (root.isNotEmpty && _folders.state.contains(root) && !state.running) {
        scanned = await measureMangaScan<bool>(
          () => _scanRootLocked(
            root,
            lease: lease,
            intent: MangaScanIntent.refresh,
          ),
          onComplete: _logScanMetrics,
        );
      }
      if (scanned) return const Applied(null);
      if (!_alive || state.cancelled) {
        if (!policyChanged) return const Cancelled<void>();
        final failure = _mutationFailure(
          'rescan',
          const MangaScanCancelled(),
          StackTrace.current,
          reason: FailureReason.unavailable,
        );
        return Partial<void>(null, failure);
      }
      final failure = _mutationFailure(
        'rescan',
        MangaScanException(state.error ?? 'Unable to rescan the folder'),
        StackTrace.current,
        reason: FailureReason.unavailable,
      );
      if (policyChanged) return Partial<void>(null, failure);
      return failure;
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
    _bind(initial);
  }

  MangaReaderModeNotifier.fromProvider();

  late MangaPreferences _preferences;
  late PersistedValue<ReadingMode> _mode;
  int _generation = 0;

  static ReadingMode _initialFrom(MangaPreferences preferences) {
    final stored = preferences.readReaderMode();
    return ReadingMode.values
            .where((mode) => mode.name == stored)
            .firstOrNull ??
        ReadingMode.pagedRtl;
  }

  void _bind(ReadingMode initial) {
    if (_generation > 0) _mode.dispose();
    final generation = ++_generation;
    _mode = PersistedValue<ReadingMode>(
      initial: initial,
      write: (mode) => _preferences.writeReaderMode(mode.name),
      publish: (mode) {
        if (mounted && generation == _generation) state = mode;
      },
      isAlive: () => mounted && generation == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'manga_reader_mode',
        stage: 'reader',
      ),
    );
  }

  @override
  ReadingMode build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    final initial = _initialFrom(preferences);
    _bind(initial);
    return attach(initial);
  }

  Future<bool> setMode(ReadingMode mode) => _mode.set(mode);
}

final mangaLibraryListProvider =
    NotifierProvider<MangaLibraryListNotifier, bool>(
      MangaLibraryListNotifier.fromProvider,
    );

class MangaLibraryListNotifier extends StandaloneNotifier<bool> {
  MangaLibraryListNotifier(MangaPreferences preferences)
    : _preferences = preferences {
    final initial = preferences.readLibraryList();
    initDetached(initial);
    _bind(initial);
  }

  MangaLibraryListNotifier.fromProvider();

  late MangaPreferences _preferences;
  late PersistedValue<bool> _list;
  int _generation = 0;

  void _bind(bool initial) {
    if (_generation > 0) _list.dispose();
    final generation = ++_generation;
    _list = PersistedValue<bool>(
      initial: initial,
      write: _preferences.writeLibraryList,
      publish: (value) {
        if (mounted && generation == _generation) state = value;
      },
      isAlive: () => mounted && generation == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'manga_library_view',
        stage: 'library',
      ),
    );
  }

  @override
  bool build() {
    final preferences = ref.watch(mangaPreferencesProvider);
    _preferences = preferences;
    final initial = preferences.readLibraryList();
    _bind(initial);
    return attach(initial);
  }

  Future<bool> setList(bool list) => _list.set(list);

  Future<bool> toggle() => setList(!state);
}
