import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/media_library_mode.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _InitRecordingBackend extends player_fakes.Backend {
  double? volume;
  String? audio;
  String? subtitle;

  @override
  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  }) {
    this.volume = volume;
    audio = audioLanguages;
    subtitle = subtitleLanguages;
    super.initialize(
      volume: volume,
      audioLanguages: audioLanguages,
      subtitleLanguages: subtitleLanguages,
    );
  }
}

const _allCategoryValues = <String, Object>{
  PreferencesStore.accentColorKey: 0xFF123456,
  PreferencesStore.themePresetKey: 'classicDark',
  PreferencesStore.reduceTransparencyKey: true,
  PreferencesStore.reduceMotionKey: true,
  PreferencesStore.autoSkipKey: true,
  PreferencesStore.audioLanguageKey: 'eng,jpn',
  PreferencesStore.subtitleLanguageKey: 'rus,eng',
  PreferencesStore.hardwareDecoderKey: 'no',
  PreferencesStore.playerVolumeKey: 42.5,
  'anime_7_audio': '{"id":"2","title":"Dub","language":"rus","index":1}',
  PreferencesStore.libraryFoldersKey: ['/videos'],
  PreferencesStore.librarySortKey: 'lastWatched',
  PreferencesStore.libraryListKey: true,
  PreferencesStore.libraryMediaModeKey: 'manga',
  PreferencesStore.mangaFoldersKey: ['/manga'],
  PreferencesStore.mangaLibraryListKey: true,
  PreferencesStore.mangaAutoMergeKey: true,
  PreferencesStore.mangaCollapseDownloadCopiesKey: false,
  PreferencesStore.mangaDuplicateHintSeenKey: true,
  PreferencesStore.seenVpnWarningKey: true,
  PreferencesStore.mangaReaderModeKey: 'longStrip',
  '${PreferencesStore.mangaDirectionKeyPrefix}/manga::Series': 'rtl',
  PreferencesStore.discordRpcKey: false,
};

const _mangaDataValues = <String, Object>{
  '${PreferencesStore.mangaProgressKeyPrefix}1':
      '{"chapterKey":"folder:Series/Ch 1","chapter":0,"page":2}',
  PreferencesStore.mangaIgnoredEntriesKey: '[]',
  PreferencesStore.mangaMergeDecisionsKey: '[]',
  PreferencesStore.mangaHashMismatchesKey: ['pair-a'],
};

Set<String> _removedFor(PreferenceCategory category) {
  final prefixes = PreferencesStore.categoryPrefixes[category] ?? const [];
  return {
    ...?PreferencesStore.categoryKeys[category],
    for (final key in _allCategoryValues.keys)
      if (prefixes.any(key.startsWith)) key,
  };
}

void main() {
  test('clean install reads documented defaults for every key group', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesStore(await SharedPreferences.getInstance());

    expect(
      store.readAccentColorValue(),
      PreferencesStore.defaultAccentColorValue,
    );
    expect(store.readThemePresetId(), PreferencesStore.defaultThemePresetId);
    expect(store.readReduceTransparency(), isFalse);
    expect(store.readReduceMotion(), isFalse);
    expect(store.readAutoSkip(), isFalse);
    expect(store.readAudioLanguage(), 'jpn,jp,eng,en,rus,ru');
    expect(store.readSubtitleLanguage(), 'eng,en,rus,ru');
    expect(store.readHardwareDecoder(), 'auto-safe');
    expect(store.readPlayerVolume(), 100.0);
    expect(store.readDiscordRpcEnabled(), isTrue);
    expect(store.readLibraryFolders(), isEmpty);
    expect(store.readLibrarySort(), isNull);
    expect(store.readLibraryList(), isFalse);
    expect(store.readMediaLibraryMode(), 'anime');
    expect(store.readMangaFolders(), isEmpty);
    expect(store.readMangaLibraryList(), isFalse);
    expect(store.readMangaAutoMerge(), isFalse);
    expect(store.readMangaCollapseDownloadCopies(), isTrue);
    expect(store.readMangaDuplicateHintSeen(), isFalse);
    expect(store.readSeenVpnWarning(), isFalse);
    expect(store.readMangaReaderMode(), isNull);
    expect(store.readMangaDirection('/manga::Series'), isNull);
    expect(store.readAnimeTrackPreference(7, 'audio'), isNull);
  });

  test(
    'legacy keys keep their exact names, values and defaults on upgrade',
    () async {
      SharedPreferences.setMockInitialValues({
        ..._allCategoryValues,
        ..._mangaDataValues,
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);

      expect(store.readAccentColorValue(), 0xFF123456);
      expect(store.readThemePresetId(), 'classicDark');
      expect(store.readReduceTransparency(), isTrue);
      expect(store.readReduceMotion(), isTrue);
      expect(store.readAutoSkip(), isTrue);
      expect(store.readAudioLanguage(), 'eng,jpn');
      expect(store.readSubtitleLanguage(), 'rus,eng');
      expect(store.readHardwareDecoder(), 'no');
      expect(store.readPlayerVolume(), 42.5);
      expect(store.readDiscordRpcEnabled(), isFalse);
      expect(store.readLibraryFolders(), ['/videos']);
      expect(store.readLibrarySort(), 'lastWatched');
      expect(store.readLibraryList(), isTrue);
      expect(store.readMediaLibraryMode(), 'manga');
      expect(store.readMangaFolders(), ['/manga']);
      expect(store.readMangaLibraryList(), isTrue);
      expect(store.readMangaAutoMerge(), isTrue);
      expect(store.readMangaCollapseDownloadCopies(), isFalse);
      expect(store.readMangaDuplicateHintSeen(), isTrue);
      expect(store.readSeenVpnWarning(), isTrue);
      expect(store.readMangaReaderMode(), 'longStrip');
      expect(store.readMangaDirection('/manga::Series'), 'rtl');
      expect(store.readAnimeTrackPreference(7, 'audio'), isNotNull);
      expect(prefs.getKeys(), containsAll(_allCategoryValues.keys));
    },
  );

  test(
    'missing, wrong-type and out-of-range values fall back safely',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferencesStore.accentColorKey: 'not-an-int',
        PreferencesStore.themePresetKey: 42,
        PreferencesStore.reduceTransparencyKey: 'yes',
        PreferencesStore.reduceMotionKey: 1,
        PreferencesStore.autoSkipKey: 'on',
        PreferencesStore.audioLanguageKey: 'english!!',
        PreferencesStore.subtitleLanguageKey: '',
        PreferencesStore.hardwareDecoderKey: 'bogus',
        PreferencesStore.playerVolumeKey: -10.0,
        PreferencesStore.discordRpcKey: 'off',
        PreferencesStore.libraryFoldersKey: 'not-a-list',
        PreferencesStore.librarySortKey: 'unknown',
        PreferencesStore.libraryListKey: 'list',
        PreferencesStore.libraryMediaModeKey: 'movies',
        PreferencesStore.mangaFoldersKey: [1, 'valid', ''],
        PreferencesStore.mangaLibraryListKey: 2,
        PreferencesStore.mangaAutoMergeKey: 'yes',
        PreferencesStore.mangaCollapseDownloadCopiesKey: 'no',
        PreferencesStore.mangaDuplicateHintSeenKey: 'seen',
        PreferencesStore.mangaReaderModeKey: 'spiral',
        '${PreferencesStore.mangaDirectionKeyPrefix}series': 'sideways',
        PreferencesStore.seenVpnWarningKey: 'seen',
        'anime_7_audio': 'broken',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);

      expect(
        store.readAccentColorValue(),
        PreferencesStore.defaultAccentColorValue,
      );
      expect(store.readThemePresetId(), PreferencesStore.defaultThemePresetId);
      expect(store.readReduceTransparency(), isFalse);
      expect(store.readReduceMotion(), isFalse);
      expect(store.readAutoSkip(), isFalse);
      expect(store.readAudioLanguage(), PreferencesStore.defaultAudioLanguage);
      expect(
        store.readSubtitleLanguage(),
        PreferencesStore.defaultSubtitleLanguage,
      );
      expect(store.readHardwareDecoder(), 'auto-safe');
      expect(store.readPlayerVolume(), 0.0);
      expect(store.readDiscordRpcEnabled(), isTrue);
      expect(store.readLibraryFolders(), isEmpty);
      expect(store.readLibrarySort(), isNull);
      expect(store.readLibraryList(), isFalse);
      expect(store.readMediaLibraryMode(), 'anime');
      expect(store.readMangaFolders(), ['valid']);
      expect(store.readMangaLibraryList(), isFalse);
      expect(store.readMangaAutoMerge(), isFalse);
      expect(store.readMangaCollapseDownloadCopies(), isTrue);
      expect(store.readMangaDuplicateHintSeen(), isFalse);
      expect(store.readMangaReaderMode(), isNull);
      expect(store.readMangaDirection('series'), isNull);
      expect(store.readSeenVpnWarning(), isFalse);
      expect(store.readAnimeTrackPreference(7, 'audio'), 'broken');

      for (final value in [150.0, double.infinity, double.nan]) {
        await prefs.setDouble(PreferencesStore.playerVolumeKey, value);
        expect(PreferencesStore(prefs).readPlayerVolume(), 100.0);
      }
      await prefs.setDouble(PreferencesStore.playerVolumeKey, 25.0);
      expect(PreferencesStore(prefs).readPlayerVolume(), 25.0);
      await prefs.setString(PreferencesStore.playerVolumeKey, 'loud');
      expect(PreferencesStore(prefs).readPlayerVolume(), 100.0);

      await prefs.setInt(PreferencesStore.accentColorKey, -1);
      expect(
        PreferencesStore(prefs).readAccentColorValue(),
        PreferencesStore.defaultAccentColorValue,
      );
      await prefs.setInt(PreferencesStore.accentColorKey, 0x00123456);
      expect(
        PreferencesStore(prefs).readAccentColorValue(),
        PreferencesStore.defaultAccentColorValue,
      );
      await prefs.setInt(PreferencesStore.accentColorKey, 0xFF010203);
      expect(PreferencesStore(prefs).readAccentColorValue(), 0xFF010203);

      await prefs.setString(PreferencesStore.themePresetKey, 'unknown');
      expect(
        PreferencesStore(prefs).readThemePresetId(),
        PreferencesStore.defaultThemePresetId,
      );
      await prefs.setString(PreferencesStore.themePresetKey, 'classicDark');
      expect(PreferencesStore(prefs).readThemePresetId(), 'classicDark');
      await PreferencesStore(prefs).writeThemePresetId('missing');
      expect(prefs.getString(PreferencesStore.themePresetKey), 'classicDark');
    },
  );

  test(
    'writes persist exact legacy keys across a restarted store/container',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);

      await store.writeAccentColorValue(0xFF112233);
      await store.writeReduceMotion(true);
      await store.writeAudioLanguage('rus,eng');
      await store.writeHardwareDecoder('auto');
      await store.writePlayerVolume(55.5);
      await store.writeDiscordRpcEnabled(false);
      await store.writeLibraryFolders(['/video']);
      await store.writeLibrarySort('progress');
      await store.writeLibraryList(true);
      await store.writeMediaLibraryMode('manga');
      await store.writeMangaFolders(['/manga']);
      await store.writeMangaLibraryList(true);
      await store.writeMangaAutoMerge(true);
      await store.writeMangaCollapseDownloadCopies(false);
      await store.writeMangaDuplicateHintSeen(true);
      await store.writeSeenVpnWarning(true);
      await store.writeMangaReaderMode('longStripGaps');
      await store.writeMangaDirection('/manga::Series', 'ltr');
      await store.writeAnimeTrackPreference(9, 'subtitle', '{"id":"no"}');

      expect(prefs.getInt('pref_color'), 0xFF112233);
      expect(prefs.getBool('pref_reduce_motion'), isTrue);
      expect(prefs.getString('pref_alang'), 'rus,eng');
      expect(prefs.getString('pref_hwdec'), 'auto');
      expect(prefs.getDouble('player_volume'), 55.5);
      expect(prefs.getBool('pref_discord'), isFalse);
      expect(prefs.getStringList('library_folders'), ['/video']);
      expect(prefs.getString('library_sort'), 'progress');
      expect(prefs.getBool('library_list'), isTrue);
      expect(prefs.getString('library_media_mode'), 'manga');
      expect(prefs.getStringList('manga_folders'), ['/manga']);
      expect(prefs.getBool('manga_library_list'), isTrue);
      expect(prefs.getBool('manga_auto_merge'), isTrue);
      expect(prefs.getBool('manga_collapse_download_copies'), isFalse);
      expect(prefs.getBool('manga_duplicate_hint_seen'), isTrue);
      expect(prefs.getBool('has_seen_vpn_warning'), isTrue);
      expect(prefs.getString('manga_reader_mode'), 'longStripGaps');
      expect(prefs.getString('manga_direction_/manga::Series'), 'ltr');
      expect(prefs.getString('anime_9_subtitle'), '{"id":"no"}');

      final restarted = PreferencesStore(await SharedPreferences.getInstance());
      expect(restarted.readAccentColorValue(), 0xFF112233);
      expect(restarted.readAudioLanguage(), 'rus,eng');
      expect(restarted.readPlayerVolume(), 55.5);
      expect(restarted.readMangaReaderMode(), 'longStripGaps');
      expect(restarted.readAnimeTrackPreference(9, 'subtitle'), '{"id":"no"}');

      final container = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      expect(container.read(settingsProvider).accentColorValue, 0xFF112233);
      expect(container.read(settingsProvider).playerVolume, 55.5);
      expect(container.read(savedFoldersProvider), ['/video']);
      expect(container.read(mediaLibraryModeProvider), MediaLibraryMode.manga);
    },
  );

  test(
    'category reset removes only that category and preserves library data',
    () async {
      for (final category in PreferenceCategory.values) {
        SharedPreferences.setMockInitialValues({
          ..._allCategoryValues,
          ..._mangaDataValues,
          'unrelated_key': 'keep',
        });
        final prefs = await SharedPreferences.getInstance();
        final store = PreferencesStore(prefs);
        final removed = _removedFor(category);
        expect(removed, isNotEmpty, reason: category.name);

        await store.resetCategory(category);

        for (final key in _allCategoryValues.keys) {
          if (removed.contains(key)) {
            expect(prefs.containsKey(key), isFalse, reason: '$category: $key');
          } else {
            expect(
              prefs.get(key),
              _allCategoryValues[key],
              reason: '$category: $key',
            );
          }
        }
        for (final key in _mangaDataValues.keys) {
          expect(
            prefs.get(key),
            _mangaDataValues[key],
            reason: '$category: $key',
          );
        }
        expect(prefs.getString('unrelated_key'), 'keep');
      }
    },
  );

  test(
    'resetAllSettings restores all categories but keeps progress/merge data',
    () async {
      SharedPreferences.setMockInitialValues({
        ..._allCategoryValues,
        ..._mangaDataValues,
        'unrelated_key': 'keep',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);

      await store.resetAllSettings();

      for (final key in _allCategoryValues.keys) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      for (final key in _mangaDataValues.keys) {
        expect(prefs.get(key), _mangaDataValues[key], reason: key);
      }
      expect(prefs.getString('unrelated_key'), 'keep');
    },
  );

  test(
    'reset appearance refreshes providers without touching other categories',
    () async {
      SharedPreferences.setMockInitialValues(_allCategoryValues);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      expect(container.read(settingsProvider).accentColorValue, 0xFF123456);
      expect(container.read(settingsProvider).audioLanguage, 'eng,jpn');
      expect(container.read(mediaLibraryModeProvider), MediaLibraryMode.manga);

      await PreferencesStore(prefs)
          .resetCategory(PreferenceCategory.appearance);
      container.invalidate(settingsProvider);

      expect(
        container.read(settingsProvider).accentColorValue,
        PreferencesStore.defaultAccentColorValue,
      );
      expect(
        container.read(settingsProvider).themePresetId,
        PreferencesStore.defaultThemePresetId,
      );
      expect(container.read(settingsProvider).audioLanguage, 'eng,jpn');
      expect(container.read(mediaLibraryModeProvider), MediaLibraryMode.manga);
    },
  );

  test(
    'PlayerNotifier consumes validated playback settings from the store',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferencesStore.playerVolumeKey: -25.0,
        PreferencesStore.audioLanguageKey: 'bad!!',
        PreferencesStore.subtitleLanguageKey: 123,
        PreferencesStore.discordRpcKey: false,
      });
      final prefs = await SharedPreferences.getInstance();
      final backend = _InitRecordingBackend();
      final notifier = PlayerNotifier(
        player_fakes.Repository(),
        prefs,
        engine: backend,
        discordService: player_fakes.Presence(),
      );
      addTearDown(() async {
        if (notifier.mounted) notifier.dispose();
        await Future<void>.delayed(Duration.zero);
      });

      expect(notifier.state.volume, 0.0);
      expect(backend.volume, 0.0);
      expect(backend.audio, PreferencesStore.defaultAudioLanguage);
      expect(backend.subtitle, PreferencesStore.defaultSubtitleLanguage);
    },
  );

  test(
    'invalid persisted library sort falls back through the provider',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferencesStore.librarySortKey: 'not-a-sort',
        PreferencesStore.libraryListKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      final view = container.read(libraryViewProvider);
      expect(view.sort, LibrarySort.title);
      expect(view.list, isTrue);
    },
  );

  test(
    'manga metadata cleanup and complete preference clear have distinct scopes',
    () async {
      SharedPreferences.setMockInitialValues({
        ..._allCategoryValues,
        ..._mangaDataValues,
        'unrelated_key': 'keep',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = PreferencesStore(prefs);

      await store.clearMangaLibraryMetadata();
      for (final key in _mangaDataValues.keys) {
        expect(prefs.containsKey(key), isFalse, reason: key);
      }
      expect(
        prefs.containsKey(
          '${PreferencesStore.mangaDirectionKeyPrefix}/manga::Series',
        ),
        isFalse,
      );
      expect(prefs.getBool(PreferencesStore.mangaAutoMergeKey), isTrue);
      expect(prefs.getStringList(PreferencesStore.mangaFoldersKey), ['/manga']);
      expect(prefs.getString(PreferencesStore.audioLanguageKey), 'eng,jpn');
      expect(prefs.containsKey('anime_7_audio'), isTrue);

      await store.clearAll();
      expect(prefs.getKeys(), isEmpty);
    },
  );
}
