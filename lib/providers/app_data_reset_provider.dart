import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/app_data_reset_service.dart';
import '../data/services/preferences_store.dart';
import 'library_provider.dart';
import 'manga_provider.dart';
import 'media_library_mode.dart';
import 'repositories_provider.dart';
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
