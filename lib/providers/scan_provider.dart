import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'library_provider.dart';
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

class ScanState {
  const ScanState({
    this.running = false,
    this.stopping = false,
    this.completed = 0,
    this.total = 0,
    this.errors = const [],
    this.warnings = 0,
    this.unclassified = 0,
    this.metadataIssues = const {},
    this.cancelled = false,
    this.blockedByMaintenance = false,
  });

  final bool running;

  /// True after [ScanController.cancel] while the active folder call has not
  /// returned yet (for example native storage I/O that cannot be interrupted).
  final bool stopping;
  final int completed;
  final int total;
  final List<String> errors;
  final int warnings;
  final int unclassified;
  final Map<MetadataReason, int> metadataIssues;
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
    List<String>? errors,
    int? warnings,
    bool? cancelled,
    bool? blockedByMaintenance,
  }) {
    return ScanState(
      running: running ?? this.running,
      stopping: stopping ?? this.stopping,
      completed: completed ?? this.completed,
      total: total ?? this.total,
      errors: errors ?? this.errors,
      warnings: warnings ?? this.warnings,
      unclassified: unclassified,
      metadataIssues: metadataIssues,
      cancelled: cancelled ?? this.cancelled,
      blockedByMaintenance: blockedByMaintenance ?? this.blockedByMaintenance,
    );
  }
}

final scanProvider = NotifierProvider<ScanController, ScanState>(
  ScanController.fromProvider,
);

class ScanController extends StandaloneNotifier<ScanState> {
  ScanController(FileDiscoveryService scanner) : _scanner = scanner {
    initDetached(const ScanState());
  }

  ScanController.fromProvider();

  late FileDiscoveryService _scanner;
  bool _cancel = false;
  Completer<void>? _cancellation;
  bool Function()? _maintenanceBlocked;

  @override
  ScanState build() {
    _scanner = ref.watch(scannerProvider);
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
    state = const ScanState();
  }

  Future<ScanState> scan(List<String> folders) async {
    if (state.running) return state;
    if (_maintenanceBlocked?.call() ?? false) {
      return const ScanState(blockedByMaintenance: true);
    }
    _cancel = false;
    final cancellation = Completer<void>();
    _cancellation = cancellation;
    var completed = 0;
    var warnings = 0;
    var unclassified = 0;
    final issues = <MetadataReason, int>{};
    var cancelled = false;
    final errors = <String>[];
    final roots = folders.toSet().toList();
    if (roots.isEmpty) {
      state = const ScanState();
      return state;
    }
    state = ScanState(running: true, total: roots.length);

    for (final folder in roots) {
      if (_cancel || cancelled || !mounted) {
        cancelled = true;
        break;
      }
      try {
        final result = await _scanner.scanAndGroupFiles(
          folder,
          isCancelled: () => _cancel || !mounted,
          cancellation: cancellation.future,
        );
        warnings += result.warnings.length;
        unclassified += result.unclassified;
        result.metadataIssues.forEach((reason, count) {
          issues[reason] = (issues[reason] ?? 0) + count;
        });
        if (result.cancelled) cancelled = true;
      } catch (error, stack) {
        // A cancelled folder may surface an interrupted read; that is not a
        // local failure the user should be asked to retry.
        if (!_cancel && !cancelled) {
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
          errors.add(folder);
        }
      }
      completed++;
      if (!mounted) return const ScanState(cancelled: true);
      if (_cancel) cancelled = true;
      final running = !cancelled && completed < roots.length;
      state = ScanState(
        running: running,
        completed: completed,
        total: roots.length,
        errors: List.unmodifiable(errors),
        warnings: warnings,
        unclassified: unclassified,
        metadataIssues: Map.unmodifiable(issues),
        cancelled: cancelled,
      );
      if (!running) break;
    }

    if (!mounted) return const ScanState(cancelled: true);
    if (_cancel) cancelled = true;
    state = ScanState(
      completed: completed,
      total: roots.length,
      errors: List.unmodifiable(errors),
      warnings: warnings,
      unclassified: unclassified,
      metadataIssues: Map.unmodifiable(issues),
      cancelled: cancelled,
    );
    return state;
  }

  void dispose() {
    _abort();
    markDetachedDisposed();
  }
}
