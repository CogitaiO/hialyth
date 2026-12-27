import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    initDetached(_store.readLibraryFolders());
  }

  SavedFoldersNotifier.fromProvider();

  late PreferencesStore _store;

  @override
  List<String> build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    return attach(_store.readLibraryFolders());
  }

  void addFolder(String path) {
    if (!state.contains(path)) {
      state = [...state, path];
      _store.writeLibraryFolders(state);
    }
  }

  void removeFolder(String path) {
    state = state.where((p) => p != path).toList();
    _store.writeLibraryFolders(state);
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
    initDetached(_read(_store));
  }

  AppSettingsNotifier.fromProvider();

  late PreferencesStore _store;

  static AppSettings _read(PreferencesStore store) =>
      AppSettings.fromPreferences(store);

  @override
  AppSettings build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    return attach(_read(_store));
  }

  void updateAudioLang(String langCode) {
    final normalized = PreferencesStore.normalizeLanguageList(
      langCode,
      AppSettings.defaultAudioLanguage,
    );
    state = state.copyWith(audioLanguage: normalized);
    _store.writeAudioLanguage(normalized);
  }

  void updateSubLang(String subLang) {
    final normalized = PreferencesStore.normalizeLanguageList(
      subLang,
      AppSettings.defaultSubtitleLanguage,
    );
    state = state.copyWith(subLanguage: normalized);
    _store.writeSubtitleLanguage(normalized);
  }

  void updateHwdec(String mode) {
    final normalized = PreferencesStore.normalizeHardwareDecoder(mode);
    state = state.copyWith(hwdec: normalized);
    _store.writeHardwareDecoder(normalized);
  }

  void toggleDiscordRpc(bool value) {
    state = state.copyWith(discordRpcEnabled: value);
    _store.writeDiscordRpcEnabled(value);
  }

  void toggleAutoSkip(bool value) {
    state = state.copyWith(autoSkipEnabled: value);
    _store.writeAutoSkip(value);
  }

  void toggleReduceTransparency(bool value) {
    state = state.copyWith(reduceTransparency: value);
    _store.writeReduceTransparency(value);
  }

  void toggleReduceMotion(bool value) {
    state = state.copyWith(reduceMotion: value);
    _store.writeReduceMotion(value);
  }

  void updateAccentColor(Color color) {
    final value = PreferencesStore.normalizeAccentColorValue(color.toARGB32());
    state = state.copyWith(accentColorValue: value);
    _store.writeAccentColorValue(value);
  }

  void updateThemePreset(String presetId) {
    final normalized = PreferencesStore.normalizeThemePresetId(presetId);
    state = state.copyWith(themePresetId: normalized);
    _store.writeThemePresetId(normalized);
  }

  void updateAnimeMetadataSource(String id) {
    final normalized = PreferencesStore.normalizeMetadataSourceId(id);
    state = state.copyWith(animeMetadataSource: normalized);
    _store.writeAnimeMetadataSource(normalized);
  }

  void updateMangaMetadataSource(String id) {
    final normalized = PreferencesStore.normalizeMetadataSourceId(id);
    state = state.copyWith(mangaMetadataSource: normalized);
    _store.writeMangaMetadataSource(normalized);
  }
}
