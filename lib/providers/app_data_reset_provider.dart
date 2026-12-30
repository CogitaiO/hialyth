import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/operation.dart';
import '../core/persisted_value.dart';
import '../data/services/app_data_reset_service.dart';
import '../data/services/preferences_store.dart';
import 'library_provider.dart';
import 'maintenance_gate.dart';
import 'manga_provider.dart';
import 'media_library_mode.dart';
import 'repositories_provider.dart';
import 'scan_provider.dart';
import 'settings_provider.dart';

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => PreferencesStore(ref.watch(sharedPrefsProvider)),
);

final appDataResetServiceProvider = Provider<AppDataResetService>((ref) {
  return AppDataResetService(
    animeRepository: ref.watch(animeRepoProvider),
    mangaRepository: ref.watch(mangaRepoProvider),
    preferences: ref.watch(preferencesStoreProvider),
    mangaCoverDirectory: ref.watch(mangaCoverDirectoryProvider),
  );
});

void _invalidateAfterReset(Ref ref) {
  ref.invalidate(settingsProvider);
  ref.invalidate(savedFoldersProvider);
  ref.invalidate(libraryViewProvider);
  ref.invalidate(libraryProvider);
  ref.invalidate(mediaLibraryModeProvider);
  ref.invalidate(mangaFoldersProvider);
  ref.invalidate(mangaAutoMergeProvider);
  ref.invalidate(mangaCollapseDownloadCopiesProvider);
  ref.invalidate(mangaIgnoredEntriesProvider);
  ref.invalidate(mangaReaderModeProvider);
  ref.invalidate(mangaLibraryListProvider);
  ref.invalidate(mangaLibraryProvider);
}

/// Rebuilds preference-backed providers after a scoped reset/removal so the
/// running UI reflects the cleared/new defaults without an app restart.
void refreshProvidersAfterDataReset(WidgetRef ref) {
  ref.invalidate(settingsProvider);
  ref.invalidate(savedFoldersProvider);
  ref.invalidate(libraryViewProvider);
  ref.invalidate(libraryProvider);
  ref.invalidate(mediaLibraryModeProvider);
  ref.invalidate(mangaFoldersProvider);
  ref.invalidate(mangaAutoMergeProvider);
  ref.invalidate(mangaCollapseDownloadCopiesProvider);
  ref.invalidate(mangaIgnoredEntriesProvider);
  ref.invalidate(mangaReaderModeProvider);
  ref.invalidate(mangaLibraryListProvider);
  ref.invalidate(mangaLibraryProvider);
}

final appDataResetControllerProvider =
    NotifierProvider<AppDataResetController, bool>(AppDataResetController.new);

class AppDataResetController extends Notifier<bool> {
  @override
  bool build() => false;

  bool _hasConflictingJob() {
    if (ref.read(scanProvider).running) return true;
    if (ref.read(mangaScanProvider).running) return true;
    return ref.read(mangaScanProvider.notifier).isBusy;
  }

  OperationFailure _busyFailure(String stage, String message) =>
      OperationFailure(
        OperationAttempt('reset'),
        stage,
        StateError(message),
        StackTrace.current,
        reason: FailureReason.unavailable,
      );

  Future<OperationOutcome<ResetProgress>> _run(
    Future<OperationOutcome<ResetProgress>> Function(
      AppDataResetService service,
    )
    action,
  ) async {
    if (state) return _busyFailure('busy', 'A reset is already running');
    if (_hasConflictingJob()) {
      return _busyFailure(
        'busy',
        'Wait for the current scan or change to finish',
      );
    }
    final gate = ref.read(maintenanceGateProvider.notifier);
    if (!gate.tryEnter()) {
      return _busyFailure('busy', 'Storage maintenance is already running');
    }
    state = true;
    try {
      // Let optimistic preference writes issued before the reset settle first,
      // otherwise one can land after the reset and resurrect an old key.
      await waitForPendingPreferenceWrites();
      final outcome = await action(ref.read(appDataResetServiceProvider));
      final applied = switch (outcome) {
        Applied<ResetProgress>(:final value) => value.applied,
        Partial<ResetProgress>(:final committed) => committed.applied,
        _ => const <ResetStep>{},
      };
      if (applied.isNotEmpty) _invalidateAfterReset(ref);
      return outcome;
    } finally {
      gate.leave();
      if (ref.mounted) state = false;
    }
  }

  Future<OperationOutcome<ResetProgress>> clearCache({Set<ResetStep>? steps}) =>
      _run((service) => service.clearCache(steps: steps));

  Future<OperationOutcome<ResetProgress>> removeAnimeLibrary({
    Set<ResetStep>? steps,
  }) => _run((service) => service.removeAnimeLibrary(steps: steps));

  Future<OperationOutcome<ResetProgress>> removeMangaLibrary({
    Set<ResetStep>? steps,
  }) => _run((service) => service.removeMangaLibrary(steps: steps));

  Future<OperationOutcome<ResetProgress>> resetSettings(
    PreferenceCategory category,
  ) => _run((service) => service.resetSettings(category));

  Future<OperationOutcome<ResetProgress>> resetAllSettings() =>
      _run((service) => service.resetAllSettings());

  Future<OperationOutcome<ResetProgress>> resetApplicationData({
    Set<ResetStep>? steps,
  }) => _run((service) => service.resetApplicationData(steps: steps));
}
