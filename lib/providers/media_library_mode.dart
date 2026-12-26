import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  static const mediaModeKey = 'library_media_mode';

  MediaLibraryModeNotifier(SharedPreferences prefs) : _prefs = prefs {
    initDetached(_modeFrom(prefs));
  }

  MediaLibraryModeNotifier.fromProvider();

  late SharedPreferences _prefs;

  static MediaLibraryMode _modeFrom(SharedPreferences prefs) =>
      prefs.getString(mediaModeKey) == MediaLibraryMode.manga.name
      ? MediaLibraryMode.manga
      : MediaLibraryMode.anime;

  @override
  MediaLibraryMode build() {
    final prefs = ref.watch(sharedPrefsProvider);
    _prefs = prefs;
    return attach(_modeFrom(prefs));
  }

  void setMode(MediaLibraryMode mode) {
    if (state == mode) return;
    state = mode;
    _prefs.setString(mediaModeKey, mode.name);
  }
}
