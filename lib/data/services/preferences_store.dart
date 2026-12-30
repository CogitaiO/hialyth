import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/operation.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_theme_preset.dart';

/// Logical groups used by scoped settings reset.
enum PreferenceCategory { appearance, playback, library, reader, integrations }

/// Typed boundary over all Hialyth [SharedPreferences] keys.
///
/// Legacy key names, defaults and fallback behaviour are preserved exactly.
/// Reads validate stored types/ranges and fall back to safe defaults instead of
/// propagating corrupted values into providers or the UI. All key names and
/// category membership live here so new preferences have one registry.
class PreferencesStore {
  const PreferencesStore(this.prefs);

  final SharedPreferences prefs;

  // Appearance
  static const accentColorKey = 'pref_color';
  static const reduceTransparencyKey = 'pref_reduce_transparency';
  static const reduceMotionKey = 'pref_reduce_motion';
  static const themePresetKey = 'pref_theme';

  // Playback
  static const autoSkipKey = 'pref_autoskip';
  static const audioLanguageKey = 'pref_alang';
  static const subtitleLanguageKey = 'pref_slang';
  static const hardwareDecoderKey = 'pref_hwdec';
  static const playerVolumeKey = 'player_volume';
  static const animeTrackKeyPrefix = 'anime_';

  // Library
  static const libraryFoldersKey = 'library_folders';
  static const librarySortKey = 'library_sort';
  static const libraryListKey = 'library_list';
  static const libraryMediaModeKey = 'library_media_mode';
  static const mangaFoldersKey = 'manga_folders';
  static const mangaLibraryListKey = 'manga_library_list';
  static const mangaAutoMergeKey = 'manga_auto_merge';
  static const mangaCollapseDownloadCopiesKey =
      'manga_collapse_download_copies';
  static const mangaDuplicateHintSeenKey = 'manga_duplicate_hint_seen';
  static const seenVpnWarningKey = 'has_seen_vpn_warning';

  // Reader
  static const mangaReaderModeKey = 'manga_reader_mode';
  static const mangaDirectionKeyPrefix = 'manga_direction_';

  // Integrations
  static const discordRpcKey = 'pref_discord';
  static const metadataAnimeSourceKey = 'metadata_source_anime';
  static const metadataMangaSourceKey = 'metadata_source_manga';
  static const metadataDefaultSourceKey = 'metadata_default_source';
  static const newInstallDefaultMetadataSource = 'anilist';
  static const legacyDefaultMetadataSource = 'shikimori';
  static const allowedMetadataSources = {'anilist', 'shikimori', 'jikan'};

  // Per-library data (not user settings, removed with the corresponding
  // library or the complete application data reset).
  static const mangaProgressKeyPrefix = 'manga_progress_';
  static const mangaIgnoredEntriesKey = 'manga_ignored_entries';
  static const mangaMergeDecisionsKey = 'manga_merge_decisions';
  static const mangaHashMismatchesKey = 'manga_hash_mismatches';
  static const mangaQuarantineKeyPrefix = 'manga_quarantine_';

  // Internal one-time migration marker. It is intentionally outside every
  // settings category so ordinary settings resets cannot re-run the repair.
  static const progressStatusMigrationKey =
      'migration_progress_status_watching_v1';

  static const defaultAudioLanguage = 'jpn,jp,eng,en,rus,ru';
  static const defaultSubtitleLanguage = 'eng,en,rus,ru';
  static const allowedHardwareDecoders = {'auto', 'auto-safe', 'no', 'd3d11va'};
  static const allowedReaderModes = {
    'pagedRtl',
    'pagedLtr',
    'pagedVertical',
    'longStrip',
    'longStripGaps',
  };
  static const allowedDirections = {'ltr', 'rtl'};
  static const allowedLibrarySorts = {
    'title',
    'dateAdded',
    'lastWatched',
    'progress',
  };

  static const Set<String> appearanceKeys = {
    accentColorKey,
    reduceTransparencyKey,
    reduceMotionKey,
    themePresetKey,
  };
  static const Set<String> playbackKeys = {
    autoSkipKey,
    audioLanguageKey,
    subtitleLanguageKey,
    hardwareDecoderKey,
    playerVolumeKey,
  };
  static const Set<String> libraryKeys = {
    libraryFoldersKey,
    librarySortKey,
    libraryListKey,
    libraryMediaModeKey,
    mangaFoldersKey,
    mangaLibraryListKey,
    mangaAutoMergeKey,
    mangaCollapseDownloadCopiesKey,
    mangaDuplicateHintSeenKey,
    seenVpnWarningKey,
  };
  static const Set<String> readerKeys = {mangaReaderModeKey};
  static const Set<String> integrationKeys = {
    discordRpcKey,
    metadataAnimeSourceKey,
    metadataMangaSourceKey,
  };

  static const Map<PreferenceCategory, Set<String>> categoryKeys = {
    PreferenceCategory.appearance: appearanceKeys,
    PreferenceCategory.playback: playbackKeys,
    PreferenceCategory.library: libraryKeys,
    PreferenceCategory.reader: readerKeys,
    PreferenceCategory.integrations: integrationKeys,
  };

  static const Map<PreferenceCategory, List<String>> categoryPrefixes = {
    PreferenceCategory.appearance: [],
    PreferenceCategory.playback: [animeTrackKeyPrefix],
    PreferenceCategory.library: [],
    PreferenceCategory.reader: [mangaDirectionKeyPrefix],
    PreferenceCategory.integrations: [],
  };

  static int get defaultAccentColorValue =>
      AppPalette.fallbackAccent.toARGB32();

  static String get defaultThemePresetId => AppThemePresets.defaultPreset.id;

  Object? _raw(String key) {
    try {
      return prefs.get(key);
    } catch (_) {
      return null;
    }
  }

  bool readBool(String key, {required bool fallback}) {
    final value = _raw(key);
    return value is bool ? value : fallback;
  }

  int? readInt(String key) {
    final value = _raw(key);
    return value is int ? value : null;
  }

  double? readDouble(String key) {
    final value = _raw(key);
    return value is num ? value.toDouble() : null;
  }

  String? readString(String key) {
    final value = _raw(key);
    return value is String ? value : null;
  }

  List<String> readStringList(String key) {
    final value = _raw(key);
    if (value is! List) return const [];
    return [
      for (final item in value)
        if (item is String && item.isNotEmpty) item,
    ];
  }

  // --- Appearance ---------------------------------------------------------

  int readAccentColorValue() {
    final value = readInt(accentColorKey);
    return normalizeAccentColorValue(value);
  }

  static int normalizeAccentColorValue(int? value) {
    if (value == null) return defaultAccentColorValue;
    if (value < 0 || value > 0xFFFFFFFF) return defaultAccentColorValue;
    if ((value & 0xFF000000) != 0xFF000000) return defaultAccentColorValue;
    return value;
  }

  Future<bool> writeAccentColorValue(int value) =>
      prefs.setInt(accentColorKey, normalizeAccentColorValue(value));

  String readThemePresetId() {
    final raw = readString(themePresetKey);
    return AppThemePresets.normalizeId(raw);
  }

  static String normalizeThemePresetId(String? id) =>
      AppThemePresets.normalizeId(id);

  Future<bool> writeThemePresetId(String id) =>
      prefs.setString(themePresetKey, normalizeThemePresetId(id));

  bool readReduceTransparency() =>
      readBool(reduceTransparencyKey, fallback: false);

  Future<bool> writeReduceTransparency(bool value) =>
      prefs.setBool(reduceTransparencyKey, value);

  bool readReduceMotion() => readBool(reduceMotionKey, fallback: false);

  Future<bool> writeReduceMotion(bool value) =>
      prefs.setBool(reduceMotionKey, value);

  // --- Playback -----------------------------------------------------------

  bool readAutoSkip() => readBool(autoSkipKey, fallback: false);

  Future<bool> writeAutoSkip(bool value) => prefs.setBool(autoSkipKey, value);

  String readAudioLanguage() =>
      normalizeLanguageList(readString(audioLanguageKey), defaultAudioLanguage);

  String readSubtitleLanguage() => normalizeLanguageList(
    readString(subtitleLanguageKey),
    defaultSubtitleLanguage,
  );

  static String normalizeLanguageList(String? raw, String fallback) {
    final value = raw?.trim();
    if (value == null || value.isEmpty) return fallback;
    if (!RegExp(r'^[A-Za-z]{2,5}(?:,[A-Za-z]{2,5})*$').hasMatch(value)) {
      return fallback;
    }
    return value;
  }

  Future<bool> writeAudioLanguage(String value) => prefs.setString(
    audioLanguageKey,
    normalizeLanguageList(value, defaultAudioLanguage),
  );

  Future<bool> writeSubtitleLanguage(String value) => prefs.setString(
    subtitleLanguageKey,
    normalizeLanguageList(value, defaultSubtitleLanguage),
  );

  String readHardwareDecoder() =>
      normalizeHardwareDecoder(readString(hardwareDecoderKey));

  static String normalizeHardwareDecoder(String? mode) {
    if (mode == null || !allowedHardwareDecoders.contains(mode)) {
      return 'auto-safe';
    }
    if (mode == 'd3d11va' && !Platform.isWindows) return 'auto-safe';
    return mode;
  }

  Future<bool> writeHardwareDecoder(String mode) =>
      prefs.setString(hardwareDecoderKey, normalizeHardwareDecoder(mode));

  double readPlayerVolume() {
    final value = readDouble(playerVolumeKey);
    if (value == null || value.isNaN || value.isInfinite) return 100.0;
    return value.clamp(0.0, 100.0).toDouble();
  }

  static double normalizePlayerVolume(double value) {
    if (value.isNaN || value.isInfinite) return 100.0;
    return value.clamp(0.0, 100.0).toDouble();
  }

  Future<bool> writePlayerVolume(double value) =>
      prefs.setDouble(playerVolumeKey, normalizePlayerVolume(value));

  // --- Library ------------------------------------------------------------

  List<String> readLibraryFolders() => readStringList(libraryFoldersKey);

  Future<bool> writeLibraryFolders(List<String> value) =>
      prefs.setStringList(libraryFoldersKey, value);

  String? readLibrarySort() {
    final value = readString(librarySortKey);
    return allowedLibrarySorts.contains(value) ? value : null;
  }

  Future<bool> writeLibrarySort(String value) =>
      prefs.setString(librarySortKey, value);

  bool readLibraryList() => readBool(libraryListKey, fallback: false);

  Future<bool> writeLibraryList(bool value) =>
      prefs.setBool(libraryListKey, value);

  String readMediaLibraryMode() =>
      readString(libraryMediaModeKey) == 'manga' ? 'manga' : 'anime';

  Future<bool> writeMediaLibraryMode(String value) => prefs.setString(
    libraryMediaModeKey,
    value == 'manga' ? 'manga' : 'anime',
  );

  List<String> readMangaFolders() => readStringList(mangaFoldersKey);

  Future<bool> writeMangaFolders(List<String> value) =>
      prefs.setStringList(mangaFoldersKey, value);

  bool readMangaLibraryList() => readBool(mangaLibraryListKey, fallback: false);

  Future<bool> writeMangaLibraryList(bool value) =>
      prefs.setBool(mangaLibraryListKey, value);

  bool readMangaAutoMerge() => readBool(mangaAutoMergeKey, fallback: false);

  Future<bool> writeMangaAutoMerge(bool value) =>
      prefs.setBool(mangaAutoMergeKey, value);

  bool readMangaCollapseDownloadCopies() =>
      readBool(mangaCollapseDownloadCopiesKey, fallback: true);

  Future<bool> writeMangaCollapseDownloadCopies(bool value) =>
      prefs.setBool(mangaCollapseDownloadCopiesKey, value);

  bool readMangaDuplicateHintSeen() =>
      readBool(mangaDuplicateHintSeenKey, fallback: false);

  Future<bool> writeMangaDuplicateHintSeen(bool value) =>
      prefs.setBool(mangaDuplicateHintSeenKey, value);

  bool readSeenVpnWarning() => readBool(seenVpnWarningKey, fallback: false);

  Future<bool> writeSeenVpnWarning(bool value) =>
      prefs.setBool(seenVpnWarningKey, value);

  // --- Reader -------------------------------------------------------------

  String? readMangaReaderMode() {
    final value = readString(mangaReaderModeKey);
    return allowedReaderModes.contains(value) ? value : null;
  }

  Future<bool> writeMangaReaderMode(String mode) =>
      prefs.setString(mangaReaderModeKey, mode);

  String? readMangaDirection(String sourceKey) {
    final value = readString('$mangaDirectionKeyPrefix$sourceKey');
    return allowedDirections.contains(value) ? value : null;
  }

  Future<bool> writeMangaDirection(String sourceKey, String? direction) {
    final key = '$mangaDirectionKeyPrefix$sourceKey';
    if (direction == null || !allowedDirections.contains(direction)) {
      return prefs.remove(key);
    }
    return prefs.setString(key, direction);
  }

  // --- Integrations -------------------------------------------------------

  bool readDiscordRpcEnabled() => readBool(discordRpcKey, fallback: true);

  Future<bool> writeDiscordRpcEnabled(bool value) =>
      prefs.setBool(discordRpcKey, value);

  static String normalizeMetadataSourceId(
    String? id, {
    String fallback = newInstallDefaultMetadataSource,
  }) {
    final value = id?.trim();
    return allowedMetadataSources.contains(value) ? value! : fallback;
  }

  String _metadataFallbackSource() {
    final marker = readString(metadataDefaultSourceKey);
    if (allowedMetadataSources.contains(marker)) return marker!;
    final hasExistingPreferences = prefs.getKeys().any(
      (key) =>
          key != metadataAnimeSourceKey &&
          key != metadataMangaSourceKey &&
          key != metadataDefaultSourceKey,
    );
    return hasExistingPreferences
        ? legacyDefaultMetadataSource
        : newInstallDefaultMetadataSource;
  }

  String _readMetadataSource(String key) {
    final stored = readString(key);
    if (allowedMetadataSources.contains(stored)) return stored!;
    return _metadataFallbackSource();
  }

  String readAnimeMetadataSource() =>
      _readMetadataSource(metadataAnimeSourceKey);

  String readMangaMetadataSource() =>
      _readMetadataSource(metadataMangaSourceKey);

  Future<bool> writeAnimeMetadataSource(String id) =>
      prefs.setString(metadataAnimeSourceKey, normalizeMetadataSourceId(id));

  Future<bool> writeMangaMetadataSource(String id) =>
      prefs.setString(metadataMangaSourceKey, normalizeMetadataSourceId(id));

  bool readProgressStatusMigrationDone() =>
      readBool(progressStatusMigrationKey, fallback: false);

  Future<bool> writeProgressStatusMigrationDone() =>
      prefs.setBool(progressStatusMigrationKey, true);

  /// Runs once during startup before any preference is written, so new
  /// installs default to AniList while pre-M1 installs keep Shikimori even
  /// after a scoped settings reset.
  Future<void> ensureMetadataSourceDefaults() async {
    Future<void> save(String key, String value) async {
      if (!await prefs.setString(key, value)) throw const WriteRejected();
    }

    final marker = readString(metadataDefaultSourceKey);
    final fallback = allowedMetadataSources.contains(marker)
        ? marker!
        : _metadataFallbackSource();
    if (marker != fallback) {
      await save(metadataDefaultSourceKey, fallback);
    }
    if (!allowedMetadataSources.contains(readString(metadataAnimeSourceKey))) {
      await save(metadataAnimeSourceKey, fallback);
    }
    if (!allowedMetadataSources.contains(readString(metadataMangaSourceKey))) {
      await save(metadataMangaSourceKey, fallback);
    }
  }

  // --- Per-title anime track preferences ---------------------------------

  String animeTrackKey(int animeId, String kind) =>
      '$animeTrackKeyPrefix${animeId}_$kind';

  String? readAnimeTrackPreference(int animeId, String kind) =>
      readString(animeTrackKey(animeId, kind));

  Future<bool> writeAnimeTrackPreference(
    int animeId,
    String kind,
    String value,
  ) => prefs.setString(animeTrackKey(animeId, kind), value);

  // --- Scoped cleanup -----------------------------------------------------

  Future<void> _removeKeys(Iterable<String> keys) async {
    for (final key in keys.toSet()) {
      final removed = await prefs.remove(key);
      if (!removed) throw const WriteRejected();
    }
  }

  Set<String> _keysWithPrefixes(Iterable<String> prefixes) {
    final result = <String>{};
    for (final key in prefs.getKeys()) {
      if (prefixes.any(key.startsWith)) result.add(key);
    }
    return result;
  }

  /// Removes all anime per-title track preferences.
  Future<void> clearAnimeTrackPreferences() =>
      _removeKeys(_keysWithPrefixes([animeTrackKeyPrefix]));

  /// Removes manga progress, merge/ignore/hash metadata and per-title
  /// reading directions. Folders, reader/indexing settings and files on disk
  /// are untouched.
  Future<void> clearMangaLibraryMetadata() => _removeKeys({
    ..._keysWithPrefixes([
      mangaProgressKeyPrefix,
      mangaDirectionKeyPrefix,
      mangaQuarantineKeyPrefix,
    ]),
    mangaIgnoredEntriesKey,
    mangaMergeDecisionsKey,
    mangaHashMismatchesKey,
  });

  /// Restores the legacy defaults of one settings category only.
  Future<void> resetCategory(PreferenceCategory category) {
    final keys = <String>{
      ...?categoryKeys[category],
      ..._keysWithPrefixes(categoryPrefixes[category] ?? const []),
    };
    return _removeKeys(keys);
  }

  /// Restores defaults for every settings category. Per-library progress and
  /// metadata are kept; use [clearAll] for complete application reset.
  Future<void> resetAllSettings() async {
    for (final category in PreferenceCategory.values) {
      await resetCategory(category);
    }
  }

  /// Removes every SharedPreferences entry in the active namespace.
  Future<void> clearAll() async {
    final cleared = await prefs.clear();
    if (!cleared) throw const WriteRejected();
  }
}
