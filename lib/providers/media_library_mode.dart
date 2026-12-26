import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/services/preferences_store.dart';
import 'library_provider.dart';
import 'standalone_notifier.dart';

/// Active top-level library tab (Anime or Manga).
enum MediaLibraryMode { anime, manga }

final mediaLibraryModeProvider =
    NotifierProvider<MediaLibraryModeNotifier, MediaLibraryMode>(
      MediaLibraryModeNotifier.fromProvider,
    );

/// Persists the shared Anime/Manga tab independently from manga-specific
/// preferences so the library shell does not depend on manga_provider.dart.
class MediaLibraryModeNotifier extends StandaloneNotifier<MediaLibraryMode> {
  static const mediaModeKey = PreferencesStore.libraryMediaModeKey;

  MediaLibraryModeNotifier(SharedPreferences prefs)
    : _store = PreferencesStore(prefs) {
    initDetached(_modeFrom(_store));
  }

  MediaLibraryModeNotifier.fromProvider();

  late PreferencesStore _store;

  static MediaLibraryMode _modeFrom(PreferencesStore store) =>
      store.readMediaLibraryMode() == MediaLibraryMode.manga.name
      ? MediaLibraryMode.manga
      : MediaLibraryMode.anime;

  @override
  MediaLibraryMode build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    return attach(_modeFrom(_store));
  }

  void setMode(MediaLibraryMode mode) {
    if (state == mode) return;
    state = mode;
    _store.writeMediaLibraryMode(mode.name);
  }
}
