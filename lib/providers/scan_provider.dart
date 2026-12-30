import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'library_provider.dart';
import 'settings_provider.dart';
import '../core/logger.dart';
import '../core/operation.dart';
import '../data/services/file_discovery_service.dart';
import '../data/services/metadata_request.dart';
import 'maintenance_gate.dart';
import 'standalone_notifier.dart';

/// What the user should see for the current manual scan.
enum ScanOutcome {
  idle,
  running,
  stopping,
  cancelled,
  failed,
  warning,
  completed,
}

/// Why a folder is being scanned. Retry keeps the original intent so a new
/// folder that failed before its saved-root write still saves on retry.
enum ScanIntent { refresh, add }

class ScanTarget {
  const ScanTarget(this.folder, {this.intent = ScanIntent.refresh});

  final String folder;
  final ScanIntent intent;
}

class ScanState {
  const ScanState({
    this.running = false,
    this.stopping = false,
    this.completed = 0,
    this.total = 0,
    this.attempted = 0,
    this.committed = 0,
    this.skipped = 0,
    this.failed = 0,
    this.errors = const [],
    this.failureReasons = const {},
    this.warnings = 0,
    this.unclassified = 0,
    this.metadataIssues = const {},
    this.metadataAttempted = 0,
    this.metadataCompleted = 0,
    this.enrichmentCancelled = false,
    this.cancelled = false,
    this.blockedByMaintenance = false,
  });

  final bool running;

  /// True after [ScanController.cancel] while the active folder call has not
  /// returned yet (for example native storage I/O that cannot be interrupted).
  final bool stopping;
  final int completed;
  final int total;

  /// Folder scans started. [completed] mirrors this for existing progress UI.
  final int attempted;

  /// Folder scans whose local transaction committed, even when optional
  /// metadata enrichment was cancelled afterwards.
  final int committed;

  /// Folders never attempted because cancellation stopped the scan first.
  final int skipped;

  /// Folder scans that failed or completed with reported per-location errors.
  final int failed;
  final List<String> errors;
  final Set<FailureReason> failureReasons;
  final int warnings;
  final int unclassified;
  final Map<MetadataReason, int> metadataIssues;

  /// Optional online enrichment reported separately from local commits.
  final int metadataAttempted;
  final int metadataCompleted;
  final bool enrichmentCancelled;
  final bool cancelled;
  final bool blockedByMaintenance;

  ScanOutcome get outcome {
    if (running) {
      return stopping ? ScanOutcome.stopping : ScanOutcome.running;
    }
    if (blockedByMaintenance) return ScanOutcome.failed;
    if (errors.isNotEmpty) return ScanOutcome.failed;
    if (cancelled) return ScanOutcome.cancelled;
    if (warnings > 0 || unclassified > 0) return ScanOutcome.warning;
    if (total > 0) return ScanOutcome.completed;
    return ScanOutcome.idle;
  }

  ScanState copyWith({
    bool? running,
    bool? stopping,
    int? completed,
    int? total,
    int? attempted,
    int? committed,
    int? skipped,
    int? failed,
    List<String>? errors,
    int? warnings,
    int? unclassified,
    Map<MetadataReason, int>? metadataIssues,
    int? metadataAttempted,
    int? metadataCompleted,
    bool? enrichmentCancelled,
    bool? cancelled,
    bool? blockedByMaintenance,
  }) {
    return ScanState(
      running: running ?? this.running,
      stopping: stopping ?? this.stopping,
      completed: completed ?? this.completed,
      total: total ?? this.total,
      attempted: attempted ?? this.attempted,
      committed: committed ?? this.committed,
      skipped: skipped ?? this.skipped,
      failed: failed ?? this.failed,
      errors: errors ?? this.errors,
      failureReasons: failureReasons,
      warnings: warnings ?? this.warnings,
      unclassified: unclassified ?? this.unclassified,
      metadataIssues: metadataIssues ?? this.metadataIssues,
      metadataAttempted: metadataAttempted ?? this.metadataAttempted,
      metadataCompleted: metadataCompleted ?? this.metadataCompleted,
      enrichmentCancelled: enrichmentCancelled ?? this.enrichmentCancelled,
      cancelled: cancelled ?? this.cancelled,
      blockedByMaintenance: blockedByMaintenance ?? this.blockedByMaintenance,
    );
  }
}

final scanProvider = NotifierProvider<ScanController, ScanState>(
  ScanController.fromProvider,
);

class ScanController extends StandaloneNotifier<ScanState> {
  ScanController(FileDiscoveryService scanner, {this.persistAddedFolder})
    : _scanner = scanner {
    initDetached(const ScanState());
  }

  ScanController.fromProvider();

  late FileDiscoveryService _scanner;
  Future<bool> Function(String path)? persistAddedFolder;
  bool _cancel = false;
  Completer<void>? _cancellation;
  bool Function()? _maintenanceBlocked;
  List<ScanTarget> _retryTargets = const [];

  @override
  ScanState build() {
    _scanner = ref.watch(scannerProvider);
    persistAddedFolder = (path) =>
        ref.read(savedFoldersProvider.notifier).addFolder(path);
    _maintenanceBlocked = () => ref.read(maintenanceGateProvider);
    ref.onDispose(_abort);
    return attach(const ScanState());
  }

  void _abort() {
    _cancel = true;
    final cancellation = _cancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
  }

  void cancel() {
    _cancel = true;
    if (_cancellation != null && !_cancellation!.isCompleted) {
      _cancellation!.complete();
    }
    if (mounted && state.running && !state.stopping) {
      state = state.copyWith(stopping: true);
    }
  }

  /// Hides a finished scan result without disturbing the library.
  void dismissResult() {
    if (state.running) return;
    _retryTargets = const [];
    state = const ScanState();
  }

  Future<ScanState> scan(List<String> folders) =>
      scanTargets([for (final folder in folders) ScanTarget(folder)]);

  /// Adds and scans a new folder. The saved-root write is owned by the scan
  /// transaction so retry preserves add intent without a duplicate save.
  Future<ScanState> addFolder(String path) =>
      scanTargets([ScanTarget(path, intent: ScanIntent.add)]);

  /// Retries only folders that failed, reusing each folder's original intent.
  Future<ScanState> retryFailed() {
    final targets = _retryTargets;
    if (targets.isEmpty) return Future.value(state);
    return scanTargets(targets);
  }

  Future<ScanState> scanTargets(List<ScanTarget> targets) async {
    if (state.running) return state;
    if (_maintenanceBlocked?.call() ?? false) {
      return const ScanState(blockedByMaintenance: true);
    }
    _cancel = false;
    final cancellation = Completer<void>();
    _cancellation = cancellation;
    var warnings = 0;
    var unclassified = 0;
    var metadataAttempted = 0;
    var metadataCompleted = 0;
    final issues = <MetadataReason, int>{};
    var cancelled = false;
    var enrichmentCancelled = false;
    final errors = <String>[];
    final reasons = <FailureReason>{};
    final failedTargets = <ScanTarget>[];
    final unique = <String, ScanTarget>{};
    for (final target in targets) {
      final existing = unique[target.folder];
      if (existing == null ||
          (existing.intent == ScanIntent.refresh &&
              target.intent == ScanIntent.add)) {
        unique[target.folder] = target;
      }
    }
    final roots = unique.values.toList(growable: false);
    if (roots.isEmpty) {
      _retryTargets = const [];
      state = const ScanState();
      return state;
    }
    var attempted = 0;
    var committed = 0;
    state = ScanState(running: true, total: roots.length);

    for (var index = 0; index < roots.length; index++) {
      final target = roots[index];
      if (_cancel || cancelled || !mounted) {
        cancelled = true;
        break;
      }
      attempted++;
      try {
        final result = await _scanner.scanAndGroupFiles(
          target.folder,
          isCancelled: () => _cancel || !mounted,
          cancellation: cancellation.future,
        );
        warnings += result.warnings.length;
        unclassified += result.unclassified;
        metadataAttempted += result.metadataAttempted;
        metadataCompleted += result.metadataCompleted;
        result.metadataIssues.forEach((reason, count) {
          issues[reason] = (issues[reason] ?? 0) + count;
        });
        if (result.committed) {
          committed++;
          if (target.intent == ScanIntent.add) {
            final saved = await _persistAddedFolderSafely(target.folder);
            if (!saved) {
              reasons.add(FailureReason.writeRejected);
              errors.add(target.folder);
              failedTargets.add(target);
            }
          }
        }
        if (result.cancelled) {
          cancelled = true;
          if (result.enrichmentCancelled) enrichmentCancelled = true;
        }
      } catch (error, stack) {
        final cancellationError =
            error is PlatformException && error.code == 'cancelled';
        if (cancellationError) {
          cancelled = true;
        } else {
          // A real per-folder failure is recorded even when cancellation was
          // requested at roughly the same time; cancellation must not hide it.
          final failure = OperationFailure(
            OperationAttempt('scan'),
            'discovery',
            error,
            stack,
          );
          AppLog.error(
            'Anime scan failed',
            event: 'anime.scan.failed',
            source: 'scan_provider',
            data: failure.fields,
            error: error,
            stackTrace: stack,
          );
          reasons.add(failure.reason);
          errors.add(target.folder);
          failedTargets.add(target);
        }
      }
      if (!mounted) return const ScanState(cancelled: true);
      if (_cancel) cancelled = true;
      final remaining = roots.length - attempted;
      final running = !cancelled && remaining > 0;
      state = ScanState(
        running: running,
        completed: attempted,
        total: roots.length,
        attempted: attempted,
        committed: committed,
        skipped: cancelled ? remaining : 0,
        failed: errors.length,
        errors: List.unmodifiable(errors),
        failureReasons: Set.unmodifiable(reasons),
        warnings: warnings,
        unclassified: unclassified,
        metadataIssues: Map.unmodifiable(issues),
        metadataAttempted: metadataAttempted,
        metadataCompleted: metadataCompleted,
        enrichmentCancelled: enrichmentCancelled,
        cancelled: cancelled,
      );
      if (!running) break;
    }

    if (!mounted) return const ScanState(cancelled: true);
    if (_cancel) cancelled = true;
    final remaining = roots.length - attempted;
    state = ScanState(
      completed: attempted,
      total: roots.length,
      attempted: attempted,
      committed: committed,
      skipped: cancelled ? remaining : 0,
      failed: errors.length,
      errors: List.unmodifiable(errors),
      failureReasons: Set.unmodifiable(reasons),
      warnings: warnings,
      unclassified: unclassified,
      metadataIssues: Map.unmodifiable(issues),
      metadataAttempted: metadataAttempted,
      metadataCompleted: metadataCompleted,
      enrichmentCancelled: enrichmentCancelled,
      cancelled: cancelled,
    );
    _retryTargets = List.unmodifiable(failedTargets);
    return state;
  }

  Future<bool> _persistAddedFolderSafely(String path) async {
    final persist = persistAddedFolder;
    if (persist == null) return true;
    try {
      final saved = await persist(path);
      if (!saved) {
        final failure = OperationFailure(
          OperationAttempt('scan'),
          'commit',
          const WriteRejected(),
          StackTrace.current,
          reason: FailureReason.writeRejected,
        );
        AppLog.error(
          'Anime folder save failed',
          event: 'anime.scan.failed',
          source: 'scan_provider',
          data: failure.fields,
          error: failure.cause,
          stackTrace: failure.stack,
        );
      }
      return saved;
    } catch (error, stack) {
      final failure = OperationFailure(
        OperationAttempt('scan'),
        'commit',
        error,
        stack,
      );
      AppLog.error(
        'Anime folder save failed',
        event: 'anime.scan.failed',
        source: 'scan_provider',
        data: failure.fields,
        error: error,
        stackTrace: stack,
      );
      return false;
    }
  }

  void dispose() {
    _abort();
    markDetachedDisposed();
  }
}
