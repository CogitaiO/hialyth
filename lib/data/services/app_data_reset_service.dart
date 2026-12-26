import 'dart:io';

import 'package:flutter/painting.dart';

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
  Future<void> clear() async {
    try {
      await const MangaDocuments().clearCache();
    } catch (_) {
      // Cache cleanup is best-effort and must not delete user media or block
      // other scoped reset operations when the platform channel is absent.
    }
  }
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

/// Performs explicitly scoped storage/library/settings cleanup.
///
/// No method here deletes user-owned media files or folders on disk; only app
/// databases, generated cover/archive caches and preference entries are
/// touched.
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

  /// Removes generated manga/metadata covers, image memory cache and
  /// materialized archive/page copies. Library records, settings and media
  /// files on disk are preserved.
  Future<void> clearCache() async {
    await _coverCache.clear();
    await _archiveCacheCleaner.clear();
    await _clearImageCache();
  }

  /// Removes the anime database records (including embedded progress, notes
  /// and collections) and per-title anime track preferences. Video files and
  /// saved library folders/settings stay intact.
  Future<void> removeAnimeLibrary() async {
    await animeRepository.clearAll();
    await preferences.clearAnimeTrackPreferences();
  }

  /// Removes the manga database records plus manga progress, merge/ignore/hash
  /// metadata and per-title reading directions. Manga files and library
  /// folders/settings stay intact.
  Future<void> removeMangaLibrary() async {
    await mangaRepository.clearAll();
    await preferences.clearMangaLibraryMetadata();
  }

  Future<void> resetSettings(PreferenceCategory category) =>
      preferences.resetCategory(category);

  Future<void> resetAllSettings() => preferences.resetAllSettings();

  /// Removes both libraries, every shared preference, and all app caches.
  /// User-owned media files remain untouched.
  Future<void> resetApplicationData() async {
    await animeRepository.clearAll();
    await mangaRepository.clearAll();
    await preferences.clearAll();
    await clearCache();
  }
}
