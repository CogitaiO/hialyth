import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/bulk_metadata_refresh_service.dart';
import '../data/services/metadata_request.dart';
import 'manga_metadata_provider.dart';
import 'manga_provider.dart';
import 'metadata_provider.dart';
import 'repositories_provider.dart';
import 'settings_provider.dart';

final bulkRefreshServiceProvider = Provider<BulkMetadataRefreshService>((ref) {
  final animeRepository = ref.watch(animeRepoProvider);
  final mangaRepository = ref.watch(mangaRepoProvider);
  final registry = ref.watch(metadataRegistryProvider);
  final mangaController = ref.watch(mangaMetadataProvider);
  return BulkMetadataRefreshService(
    animeRepository: animeRepository,
    mangaRepository: mangaRepository,
    registry: registry,
    applyAnime: (anime, details, {required replaceCover}) =>
        animeRepository.applyMetadata(
          anime.id,
          details,
          expected: anime,
          replaceCover: replaceCover,
        ),
    applyManga: mangaController.applyMetadata,
  );
});

enum BulkRefreshFailureStage { initialRead, refresh }

class BulkRefreshState {
  const BulkRefreshState({
    this.running = false,
    this.cancelling = false,
    this.scope,
    this.mode,
    this.sourceId,
    this.processed = 0,
    this.total = 0,
    this.currentTitle,
    this.report,
    this.error,
    this.errorStage,
  });

  final bool running;
  final bool cancelling;
  final BulkRefreshScope? scope;
  final BulkRefreshMode? mode;
  final String? sourceId;
  final int processed;
  final int total;
  final String? currentTitle;
  final BulkRefreshReport? report;
  final MetadataReason? error;
  final BulkRefreshFailureStage? errorStage;

  bool get hasFinished => !running && report != null;
  bool get canRetry =>
      !running &&
      (error != null ||
          (report?.failed ?? 0) > 0 ||
          (report?.cancelled == true && processed < total));
}

final bulkRefreshProvider =
    NotifierProvider<BulkRefreshController, BulkRefreshState>(
      BulkRefreshController.new,
    );

class BulkRefreshController extends Notifier<BulkRefreshState> {
  BulkRefreshCheckpoint? _checkpoint;
  MetadataRequest? _active;

  @override
  BulkRefreshState build() {
    ref.onDispose(() => _active?.cancel());
    ref.listen(settingsProvider, (previous, next) {
      if (previous == null || !state.running) return;
      final changed = switch (state.scope) {
        BulkRefreshScope.anime =>
          previous.animeMetadataSource != next.animeMetadataSource,
        BulkRefreshScope.manga =>
          previous.mangaMetadataSource != next.mangaMetadataSource,
        null => false,
      };
      if (changed) cancel();
    });
    return const BulkRefreshState();
  }

  Future<void> start({
    required BulkRefreshScope scope,
    required BulkRefreshMode mode,
  }) async {
    if (state.running) return;
    final settings = ref.read(settingsProvider);
    final sourceId = switch (scope) {
      BulkRefreshScope.anime => settings.animeMetadataSource,
      BulkRefreshScope.manga => settings.mangaMetadataSource,
    };
    _checkpoint = BulkRefreshCheckpoint();
    await _run(scope, mode, sourceId);
  }

  Future<void> retry() async {
    if (!state.canRetry) return;
    await _run(
      state.scope!,
      state.mode!,
      state.sourceId!,
      processed: state.processed,
      total: state.total,
    );
  }

  Future<void> _run(
    BulkRefreshScope scope,
    BulkRefreshMode mode,
    String sourceId, {
    int processed = 0,
    int total = 0,
  }) async {
    var stage = BulkRefreshFailureStage.initialRead;
    state = BulkRefreshState(
      running: true,
      scope: scope,
      mode: mode,
      sourceId: sourceId,
      processed: processed,
      total: total,
    );
    try {
      final report = await ref
          .read(bulkRefreshServiceProvider)
          .refresh(
            scope: scope,
            mode: mode,
            sourceId: sourceId,
            checkpoint: _checkpoint,
            isCancelled: () => !ref.mounted || state.cancelling,
            onRequest: (request) => _active = request,
            onProgress: (progress) {
              if (!ref.mounted) return;
              stage = BulkRefreshFailureStage.refresh;
              state = BulkRefreshState(
                running: true,
                cancelling: state.cancelling,
                scope: scope,
                mode: mode,
                sourceId: sourceId,
                processed: progress.processed,
                total: progress.total,
                currentTitle: progress.currentTitle,
              );
            },
          );
      if (!ref.mounted) return;
      state = BulkRefreshState(
        scope: scope,
        mode: mode,
        sourceId: sourceId,
        processed: report.processed,
        total: report.total,
        report: report,
      );
      if (!state.canRetry) _checkpoint = null;
    } catch (error) {
      if (!ref.mounted) return;
      final reason = metadataFailure(error).reason;
      reportMetadataIssue(sourceId, 'library', reason);
      state = BulkRefreshState(
        scope: scope,
        mode: mode,
        sourceId: sourceId,
        processed: state.processed,
        total: state.total,
        error: reason,
        errorStage: stage,
      );
    } finally {
      _active = null;
    }
  }

  void cancel() {
    if (!state.running) return;
    _active?.cancel();
    state = BulkRefreshState(
      running: true,
      cancelling: true,
      scope: state.scope,
      mode: state.mode,
      sourceId: state.sourceId,
      processed: state.processed,
      total: state.total,
      currentTitle: state.currentTitle,
    );
  }

  void reset() {
    if (state.running) return;
    _checkpoint = null;
    state = const BulkRefreshState();
  }
}
