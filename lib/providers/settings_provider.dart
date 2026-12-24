import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_palette.dart';
import 'library_provider.dart';

final savedFoldersProvider =
    StateNotifierProvider<SavedFoldersNotifier, List<String>>((ref) {
      final prefs = ref.watch(sharedPrefsProvider);
      return SavedFoldersNotifier(prefs);
    });

class SavedFoldersNotifier extends StateNotifier<List<String>> {
  final SharedPreferences _prefs;
  static const _key = 'library_folders';
  SavedFoldersNotifier(this._prefs) : super(_prefs.getStringList(_key) ?? []);

  void addFolder(String path) {
    if (!state.contains(path)) {
      state = [...state, path];
      _prefs.setStringList(_key, state);
    }
  }

  void removeFolder(String path) {
    state = state.where((p) => p != path).toList();
    _prefs.setStringList(_key, state);
  }
}

class AppSettings {
  static const defaultAudioLanguage = 'jpn,jp,eng,en,rus,ru';
  static const defaultSubtitleLanguage = 'eng,en,rus,ru';
  static String decoderForPlatform(String? mode) {
    if (!{'auto', 'auto-safe', 'no', 'd3d11va'}.contains(mode)) {
      return 'auto-safe';
    }
    if (mode == 'd3d11va' && !Platform.isWindows) return 'auto-safe';
    return mode!;
  }

  final String audioLanguage;
  final String subLanguage;
  final String hwdec;
  final bool discordRpcEnabled;
  final bool autoSkipEnabled;
  final bool reduceTransparency;
  final bool reduceMotion;
  final int accentColorValue;

  AppSettings({
    required this.audioLanguage,
    required this.subLanguage,
    required this.hwdec,
    required this.discordRpcEnabled,
    required this.autoSkipEnabled,
    required this.reduceTransparency,
    this.reduceMotion = false,
    required this.accentColorValue,
  });

  AppSettings copyWith({
    String? audioLanguage,
    String? subLanguage,
    String? hwdec,
    bool? discordRpcEnabled,
    bool? autoSkipEnabled,
    bool? reduceTransparency,
    bool? reduceMotion,
    int? accentColorValue,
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
    );
  }
}

final settingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>((ref) {
      final prefs = ref.watch(sharedPrefsProvider);
      return AppSettingsNotifier(prefs);
    });

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  final SharedPreferences _prefs;

  AppSettingsNotifier(this._prefs)
    : super(
        AppSettings(
          audioLanguage:
              _prefs.getString('pref_alang') ??
              AppSettings.defaultAudioLanguage,
          subLanguage:
              _prefs.getString('pref_slang') ??
              AppSettings.defaultSubtitleLanguage,
          hwdec: AppSettings.decoderForPlatform(_prefs.getString('pref_hwdec')),
          discordRpcEnabled: _prefs.getBool('pref_discord') ?? true,
          autoSkipEnabled: _prefs.getBool('pref_autoskip') ?? false,
          reduceMotion: _prefs.getBool('pref_reduce_motion') ?? false,
          reduceTransparency:
              _prefs.getBool('pref_reduce_transparency') ?? false,
          accentColorValue:
              _prefs.getInt('pref_color') ??
              AppPalette.fallbackAccent.toARGB32(),
        ),
      );

  void updateAudioLang(String langCode) {
    state = state.copyWith(audioLanguage: langCode);
    _prefs.setString('pref_alang', langCode);
  }

  void updateSubLang(String subLang) {
    state = state.copyWith(subLanguage: subLang);
    _prefs.setString('pref_slang', subLang);
  }

  void updateHwdec(String mode) {
    state = state.copyWith(hwdec: mode);
    _prefs.setString('pref_hwdec', mode);
  }

  void toggleDiscordRpc(bool value) {
    state = state.copyWith(discordRpcEnabled: value);
    _prefs.setBool('pref_discord', value);
  }

  void toggleAutoSkip(bool value) {
    state = state.copyWith(autoSkipEnabled: value);
    _prefs.setBool('pref_autoskip', value);
  }

  void toggleReduceTransparency(bool value) {
    state = state.copyWith(reduceTransparency: value);
    _prefs.setBool('pref_reduce_transparency', value);
  }

  void toggleReduceMotion(bool value) {
    state = state.copyWith(reduceMotion: value);
    _prefs.setBool('pref_reduce_motion', value);
  }

  void updateAccentColor(Color color) {
    state = state.copyWith(accentColorValue: color.toARGB32());
    _prefs.setInt('pref_color', color.toARGB32());
  }
}
