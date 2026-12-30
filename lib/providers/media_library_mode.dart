import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/persisted_value.dart';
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
    final initial = _modeFrom(_store);
    initDetached(initial);
    _bind(initial);
  }

  MediaLibraryModeNotifier.fromProvider();

  late PreferencesStore _store;
  late PersistedValue<MediaLibraryMode> _mode;
  int _generation = 0;

  static MediaLibraryMode _modeFrom(PreferencesStore store) =>
      store.readMediaLibraryMode() == MediaLibraryMode.manga.name
      ? MediaLibraryMode.manga
      : MediaLibraryMode.anime;

  void _bind(MediaLibraryMode initial) {
    if (_generation > 0) _mode.dispose();
    final generation = ++_generation;
    _mode = PersistedValue<MediaLibraryMode>(
      initial: initial,
      write: (mode) => _store.writeMediaLibraryMode(mode.name),
      publish: (mode) {
        if (mounted && generation == _generation) state = mode;
      },
      isAlive: () => mounted && generation == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'media_library_mode',
        stage: 'library',
      ),
    );
  }

  @override
  MediaLibraryMode build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    final initial = _modeFrom(_store);
    _bind(initial);
    return attach(initial);
  }

  Future<bool> setMode(MediaLibraryMode mode) => _mode.set(mode);
}
