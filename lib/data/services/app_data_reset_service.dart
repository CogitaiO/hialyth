import 'dart:io';

import 'package:flutter/painting.dart';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../repositories/anime_repository.dart';
import '../repositories/manga_repository.dart';
import 'manga_cover_cache.dart';
import 'manga_documents.dart';
import 'preferences_store.dart';

/// Boundary for clearing Android materialized archive/page cache.
abstract interface class ArchiveCacheCleaner {
  Future<void> clear();
}

class SystemArchiveCacheCleaner implements ArchiveCacheCleaner {
  const SystemArchiveCacheCleaner();

  @override
  Future<void> clear() => const MangaDocuments().clearCache();
}

Future<void> defaultClearImageCache() async {
  try {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
  } catch (_) {
    // Widgets/painting may not be bound in headless tests or early startup.
  }
}

/// One independently retryable part of a reset action.
enum ResetStep {
  animeLibrary,
  animeTrackPreferences,
  mangaLibrary,
  mangaLibraryMetadata,
  preferences,
  settings,
  covers,
  archiveCache,
  imageCache,
}

class ResetProgress {
  const ResetProgress({required this.applied, required this.remaining});

  final Set<ResetStep> applied;
  final Set<ResetStep> remaining;

  bool get isComplete => remaining.isEmpty;
}

/// Performs explicitly scoped storage/library/settings cleanup.
///
/// No method here deletes user-owned media files or folders on disk; only app
/// databases, generated cover/archive caches and preference entries are
/// touched. Every action reports acknowledged steps and leaves only failed
/// steps as remaining so a retry never repeats completed work.
class AppDataResetService {
  AppDataResetService({
    required this.animeRepository,
    required this.mangaRepository,
    required this.preferences,
    required Directory mangaCoverDirectory,
    ArchiveCacheCleaner? archiveCacheCleaner,
    Future<void> Function()? clearImageCache,
  }) : _coverCache = MangaCoverCache(mangaCoverDirectory),
       _archiveCacheCleaner =
           archiveCacheCleaner ?? const SystemArchiveCacheCleaner(),
       _clearImageCache = clearImageCache ?? defaultClearImageCache;

  final AnimeRepository animeRepository;
  final MangaRepository mangaRepository;
  final PreferencesStore preferences;
  final MangaCoverCache _coverCache;
  final ArchiveCacheCleaner _archiveCacheCleaner;
  final Future<void> Function() _clearImageCache;
  bool _busy = false;

  static const _cacheSteps = {
    ResetStep.covers,
    ResetStep.archiveCache,
    ResetStep.imageCache,
  };
  static const _animeSteps = {
    ResetStep.animeLibrary,
    ResetStep.animeTrackPreferences,
  };
  static const _mangaSteps = {
    ResetStep.mangaLibrary,
    ResetStep.mangaLibraryMetadata,
  };
  static const _fullResetSteps = {
    ResetStep.animeLibrary,
    ResetStep.mangaLibrary,
    ResetStep.preferences,
    ResetStep.covers,
    ResetStep.archiveCache,
    ResetStep.imageCache,
  };

  Set<ResetStep> _selected(Set<ResetStep>? requested, Set<ResetStep> all) =>
      requested == null ? all : requested.intersection(all);

  Future<OperationOutcome<ResetProgress>> _run(
    Set<ResetStep> requested,
    Future<void> Function(ResetStep step) action,
  ) async {
    if (_busy) {
      return OperationFailure(
        OperationAttempt('reset'),
        'busy',
        StateError('Another reset operation is in progress'),
        StackTrace.current,
        reason: FailureReason.unavailable,
      );
    }
    _busy = true;
    try {
      final applied = <ResetStep>{};
      final remaining = <ResetStep>{};
      OperationFailure? firstFailure;
      for (final step in ResetStep.values) {
        if (!requested.contains(step)) continue;
        try {
          await action(step);
          applied.add(step);
        } catch (error, stack) {
          remaining.add(step);
          firstFailure ??= OperationFailure(
            OperationAttempt('reset'),
            step.name,
            error,
            stack,
          );
        }
      }
      final progress = ResetProgress(
        applied: Set.unmodifiable(applied),
        remaining: Set.unmodifiable(remaining),
      );
      if (firstFailure == null) return Applied(progress);
      AppLog.error(
        'Reset completed partially.',
        event: 'data.reset.failed',
        source: 'app_data_reset',
        data: firstFailure.fields,
        error: firstFailure.cause,
        stackTrace: firstFailure.stack,
      );
      return Partial(progress, firstFailure);
    } finally {
      _busy = false;
    }
  }

  Future<void> _runStep(ResetStep step) async {
    switch (step) {
      case ResetStep.animeLibrary:
        await animeRepository.clearAll();
      case ResetStep.animeTrackPreferences:
        await preferences.clearAnimeTrackPreferences();
      case ResetStep.mangaLibrary:
        await mangaRepository.clearAll();
      case ResetStep.mangaLibraryMetadata:
        await preferences.clearMangaLibraryMetadata();
      case ResetStep.preferences:
        await preferences.clearAll();
      case ResetStep.settings:
        await preferences.resetAllSettings();
      case ResetStep.covers:
        final manualPaths = await mangaRepository.manualCoverPaths();
        await _coverCache.clear(keepPaths: manualPaths);
      case ResetStep.archiveCache:
        await _archiveCacheCleaner.clear();
      case ResetStep.imageCache:
        await _clearImageCache();
    }
  }

  /// Clears generated covers, image memory cache and materialized archive/page
  /// copies while keeping manual covers.
  Future<OperationOutcome<ResetProgress>> clearCache({Set<ResetStep>? steps}) =>
      _run(_selected(steps, _cacheSteps), _runStep);

  /// Removes anime records and their per-title preferences.
  Future<OperationOutcome<ResetProgress>> removeAnimeLibrary({
    Set<ResetStep>? steps,
  }) => _run(_selected(steps, _animeSteps), _runStep);

  /// Removes manga records and their per-title metadata/progress.
  Future<OperationOutcome<ResetProgress>> removeMangaLibrary({
    Set<ResetStep>? steps,
  }) => _run(_selected(steps, _mangaSteps), _runStep);

  Future<OperationOutcome<ResetProgress>> resetSettings(
    PreferenceCategory category,
  ) => _run({ResetStep.settings}, (_) => preferences.resetCategory(category));

  Future<OperationOutcome<ResetProgress>> resetAllSettings() =>
      _run({ResetStep.settings}, (_) => preferences.resetAllSettings());

  /// Removes both libraries, every shared preference and all app caches.
  /// User-owned media files remain untouched.
  Future<OperationOutcome<ResetProgress>> resetApplicationData({
    Set<ResetStep>? steps,
  }) => _run(_selected(steps, _fullResetSteps), _runStep);
}
