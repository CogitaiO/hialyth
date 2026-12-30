import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/persisted_value.dart';
import '../data/services/preferences_store.dart';
import '../theme/app_theme_preset.dart';
import 'library_provider.dart';
import 'standalone_notifier.dart';

final savedFoldersProvider =
    NotifierProvider<SavedFoldersNotifier, List<String>>(
      SavedFoldersNotifier.fromProvider,
    );

class SavedFoldersNotifier extends StandaloneNotifier<List<String>> {
  SavedFoldersNotifier(SharedPreferences prefs)
    : _store = PreferencesStore(prefs) {
    final initial = _store.readLibraryFolders();
    initDetached(initial);
    _bind(initial);
  }

  SavedFoldersNotifier.fromProvider();

  late PreferencesStore _store;
  late PersistedValue<List<String>> _folders;
  int _generation = 0;

  static bool _sameFolders(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _bind(List<String> initial) {
    if (_generation > 0) _folders.dispose();
    final generation = ++_generation;
    _folders = PersistedValue<List<String>>(
      initial: initial,
      write: _store.writeLibraryFolders,
      publish: (value) {
        if (mounted && generation == _generation) state = value;
      },
      isAlive: () => mounted && generation == _generation,
      equals: _sameFolders,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'saved_folders',
        stage: 'library',
      ),
    );
  }

  @override
  List<String> build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    final initial = _store.readLibraryFolders();
    _bind(initial);
    return attach(initial);
  }

  Future<bool> addFolder(String path) {
    if (state.contains(path)) return Future.value(true);
    return _folders.set([...state, path]);
  }

  /// Stops following an anime source. Imported anime rows, saved progress and
  /// shared storage grants are intentionally preserved; deletion-policy change
  /// is separate. A scan already running may still commit rows.
  Future<bool> removeFolder(String path) {
    if (!state.contains(path)) return Future.value(true);
    return _folders.set([
      for (final folder in state)
        if (folder != path) folder,
    ]);
  }
}

class AppSettings {
  static const defaultAudioLanguage = PreferencesStore.defaultAudioLanguage;
  static const defaultSubtitleLanguage =
      PreferencesStore.defaultSubtitleLanguage;

  static String decoderForPlatform(String? mode) =>
      PreferencesStore.normalizeHardwareDecoder(mode);

  final String audioLanguage;
  final String subLanguage;
  final String hwdec;
  bool get hardwareAccelerationEnabled => hwdec != 'no';

  final bool discordRpcEnabled;
  final bool autoSkipEnabled;
  final bool reduceTransparency;
  final bool reduceMotion;
  final int accentColorValue;
  final String themePresetId;
  final double playerVolume;
  final String animeMetadataSource;
  final String mangaMetadataSource;

  AppThemePreset get themePreset => AppThemePresets.resolve(themePresetId);

  AppSettings({
    required this.audioLanguage,
    required this.subLanguage,
    required this.hwdec,
    required this.discordRpcEnabled,
    required this.autoSkipEnabled,
    required this.reduceTransparency,
    this.reduceMotion = false,
    required this.accentColorValue,
    this.themePresetId = AppThemePreset.classicDarkId,
    this.playerVolume = 100.0,
    this.animeMetadataSource = PreferencesStore.newInstallDefaultMetadataSource,
    this.mangaMetadataSource = PreferencesStore.newInstallDefaultMetadataSource,
  });

  factory AppSettings.fromPreferences(PreferencesStore store) => AppSettings(
    audioLanguage: store.readAudioLanguage(),
    subLanguage: store.readSubtitleLanguage(),
    hwdec: store.readHardwareDecoder(),
    discordRpcEnabled: store.readDiscordRpcEnabled(),
    autoSkipEnabled: store.readAutoSkip(),
    reduceTransparency: store.readReduceTransparency(),
    reduceMotion: store.readReduceMotion(),
    accentColorValue: store.readAccentColorValue(),
    themePresetId: store.readThemePresetId(),
    playerVolume: store.readPlayerVolume(),
    animeMetadataSource: store.readAnimeMetadataSource(),
    mangaMetadataSource: store.readMangaMetadataSource(),
  );

  AppSettings copyWith({
    String? audioLanguage,
    String? subLanguage,
    String? hwdec,
    bool? discordRpcEnabled,
    bool? autoSkipEnabled,
    bool? reduceTransparency,
    bool? reduceMotion,
    int? accentColorValue,
    String? themePresetId,
    double? playerVolume,
    String? animeMetadataSource,
    String? mangaMetadataSource,
  }) {
    return AppSettings(
      audioLanguage: audioLanguage ?? this.audioLanguage,
      subLanguage: subLanguage ?? this.subLanguage,
      hwdec: hwdec ?? this.hwdec,
      discordRpcEnabled: discordRpcEnabled ?? this.discordRpcEnabled,
      autoSkipEnabled: autoSkipEnabled ?? this.autoSkipEnabled,
      reduceTransparency: reduceTransparency ?? this.reduceTransparency,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      themePresetId: themePresetId ?? this.themePresetId,
      playerVolume: playerVolume ?? this.playerVolume,
      animeMetadataSource: animeMetadataSource ?? this.animeMetadataSource,
      mangaMetadataSource: mangaMetadataSource ?? this.mangaMetadataSource,
    );
  }
}

final settingsProvider = NotifierProvider<AppSettingsNotifier, AppSettings>(
  AppSettingsNotifier.fromProvider,
);

class AppSettingsNotifier extends StandaloneNotifier<AppSettings> {
  AppSettingsNotifier(SharedPreferences prefs)
    : _store = PreferencesStore(prefs) {
    final initial = _read(_store);
    initDetached(initial);
    _bind(initial);
  }

  AppSettingsNotifier.fromProvider();

  late PreferencesStore _store;
  int _generation = 0;
  late PersistedValue<String> _audioLanguage;
  late PersistedValue<String> _subLanguage;
  late PersistedValue<String> _hwdec;
  late PersistedValue<bool> _discordRpc;
  late PersistedValue<bool> _autoSkip;
  late PersistedValue<bool> _reduceTransparency;
  late PersistedValue<bool> _reduceMotion;
  late PersistedValue<int> _accentColor;
  late PersistedValue<String> _themePreset;
  late PersistedValue<String> _animeMetadataSource;
  late PersistedValue<String> _mangaMetadataSource;

  static AppSettings _read(PreferencesStore store) =>
      AppSettings.fromPreferences(store);

  PersistedValue<T> _field<T>({
    required T initial,
    required String stage,
    required Future<bool> Function(T value) write,
    required void Function(T value) publish,
    int? generation,
  }) {
    final activeGeneration = generation ?? _generation;
    return PersistedValue<T>(
      initial: initial,
      write: write,
      publish: (value) {
        if (mounted && activeGeneration == _generation) publish(value);
      },
      isAlive: () => mounted && activeGeneration == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'app_settings',
        stage: stage,
      ),
    );
  }

  void _bind(AppSettings initial) {
    if (_generation > 0) {
      _audioLanguage.dispose();
      _subLanguage.dispose();
      _hwdec.dispose();
      _discordRpc.dispose();
      _autoSkip.dispose();
      _reduceTransparency.dispose();
      _reduceMotion.dispose();
      _accentColor.dispose();
      _themePreset.dispose();
      _animeMetadataSource.dispose();
      _mangaMetadataSource.dispose();
    }
    final generation = ++_generation;
    _audioLanguage = _field(
      initial: initial.audioLanguage,
      stage: 'playback',
      write: _store.writeAudioLanguage,
      publish: (value) => state = state.copyWith(audioLanguage: value),
      generation: generation,
    );
    _subLanguage = _field(
      initial: initial.subLanguage,
      stage: 'playback',
      write: _store.writeSubtitleLanguage,
      publish: (value) => state = state.copyWith(subLanguage: value),
      generation: generation,
    );
    _hwdec = _field(
      initial: initial.hwdec,
      stage: 'playback',
      write: _store.writeHardwareDecoder,
      publish: (value) => state = state.copyWith(hwdec: value),
      generation: generation,
    );
    _discordRpc = _field(
      initial: initial.discordRpcEnabled,
      stage: 'integrations',
      write: _store.writeDiscordRpcEnabled,
      publish: (value) => state = state.copyWith(discordRpcEnabled: value),
      generation: generation,
    );
    _autoSkip = _field(
      initial: initial.autoSkipEnabled,
      stage: 'playback',
      write: _store.writeAutoSkip,
      publish: (value) => state = state.copyWith(autoSkipEnabled: value),
      generation: generation,
    );
    _reduceTransparency = _field(
      initial: initial.reduceTransparency,
      stage: 'appearance',
      write: _store.writeReduceTransparency,
      publish: (value) => state = state.copyWith(reduceTransparency: value),
      generation: generation,
    );
    _reduceMotion = _field(
      initial: initial.reduceMotion,
      stage: 'appearance',
      write: _store.writeReduceMotion,
      publish: (value) => state = state.copyWith(reduceMotion: value),
      generation: generation,
    );
    _accentColor = _field(
      initial: initial.accentColorValue,
      stage: 'appearance',
      write: _store.writeAccentColorValue,
      publish: (value) => state = state.copyWith(accentColorValue: value),
      generation: generation,
    );
    _themePreset = _field(
      initial: initial.themePresetId,
      stage: 'appearance',
      write: _store.writeThemePresetId,
      publish: (value) => state = state.copyWith(themePresetId: value),
      generation: generation,
    );
    _animeMetadataSource = _field(
      initial: initial.animeMetadataSource,
      stage: 'integrations',
      write: _store.writeAnimeMetadataSource,
      publish: (value) => state = state.copyWith(animeMetadataSource: value),
      generation: generation,
    );
    _mangaMetadataSource = _field(
      initial: initial.mangaMetadataSource,
      stage: 'integrations',
      write: _store.writeMangaMetadataSource,
      publish: (value) => state = state.copyWith(mangaMetadataSource: value),
      generation: generation,
    );
  }

  @override
  AppSettings build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    final initial = _read(_store);
    _bind(initial);
    return attach(initial);
  }

  Future<bool> updateAudioLang(String langCode) {
    final normalized = PreferencesStore.normalizeLanguageList(
      langCode,
      AppSettings.defaultAudioLanguage,
    );
    return _audioLanguage.set(normalized);
  }

  Future<bool> updateSubLang(String subLang) {
    final normalized = PreferencesStore.normalizeLanguageList(
      subLang,
      AppSettings.defaultSubtitleLanguage,
    );
    return _subLanguage.set(normalized);
  }

  Future<bool> updateHwdec(String mode) {
    final normalized = PreferencesStore.normalizeHardwareDecoder(mode);
    return _hwdec.set(normalized);
  }

  Future<bool> toggleDiscordRpc(bool value) => _discordRpc.set(value);

  Future<bool> toggleAutoSkip(bool value) => _autoSkip.set(value);

  Future<bool> toggleReduceTransparency(bool value) =>
      _reduceTransparency.set(value);

  Future<bool> toggleReduceMotion(bool value) => _reduceMotion.set(value);

  Future<bool> updateAccentColor(Color color) {
    final value = PreferencesStore.normalizeAccentColorValue(color.toARGB32());
    return _accentColor.set(value);
  }

  Future<bool> updateThemePreset(String presetId) {
    final normalized = PreferencesStore.normalizeThemePresetId(presetId);
    return _themePreset.set(normalized);
  }

  Future<bool> updateAnimeMetadataSource(String id) {
    final normalized = PreferencesStore.normalizeMetadataSourceId(id);
    return _animeMetadataSource.set(normalized);
  }

  Future<bool> updateMangaMetadataSource(String id) {
    final normalized = PreferencesStore.normalizeMetadataSourceId(id);
    return _mangaMetadataSource.set(normalized);
  }
}
