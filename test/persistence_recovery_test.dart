import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/media_library_mode.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_behavior.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _ControlledPrefs extends Fake implements SharedPreferences {
  final Map<String, Object> values = {};
  bool rejectWrites = false;
  bool throwWrites = false;
  final Map<String, List<Completer<bool>>> gates = {};

  Future<bool> _write(String key, Object? value) async {
    final queue = gates[key];
    if (queue != null && queue.isNotEmpty) {
      final gate = queue.removeAt(0);
      final accepted = await gate.future;
      if (!accepted) return false;
    }
    if (throwWrites) throw StateError('preference write threw');
    if (rejectWrites) return false;
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
    return true;
  }

  @override
  Object? get(String key) => values[key];

  @override
  bool containsKey(String key) => values.containsKey(key);

  @override
  Set<String> getKeys() => values.keys.toSet();

  @override
  bool? getBool(String key) => values[key] is bool ? values[key] as bool : null;

  @override
  String? getString(String key) =>
      values[key] is String ? values[key] as String : null;

  @override
  int? getInt(String key) => values[key] is int ? values[key] as int : null;

  @override
  double? getDouble(String key) =>
      values[key] is num ? (values[key] as num).toDouble() : null;

  @override
  List<String>? getStringList(String key) {
    final value = values[key];
    return value is List ? List<String>.from(value.whereType<String>()) : null;
  }

  @override
  Future<bool> setBool(String key, bool value) => _write(key, value);

  @override
  Future<bool> setString(String key, String value) => _write(key, value);

  @override
  Future<bool> setInt(String key, int value) => _write(key, value);

  @override
  Future<bool> setDouble(String key, double value) => _write(key, value);

  @override
  Future<bool> setStringList(String key, List<String> value) =>
      _write(key, List<String>.from(value));

  @override
  Future<bool> remove(String key) => _write(key, null);

  @override
  Future<bool> clear() async {
    if (throwWrites) throw StateError('preference clear threw');
    if (rejectWrites) return false;
    values.clear();
    return true;
  }

  @override
  Future<void> reload() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'settings writes reject without false durable state and fresh readback',
    () async {
      final prefs = _ControlledPrefs();
      final notifier = AppSettingsNotifier(prefs);
      expect(await notifier.updateAudioLang('eng'), isTrue);
      expect(PreferencesStore(prefs).readAudioLanguage(), 'eng');

      prefs.rejectWrites = true;
      expect(await notifier.updateAudioLang('rus'), isFalse);
      expect(notifier.state.audioLanguage, 'eng');
      expect(PreferencesStore(prefs).readAudioLanguage(), 'eng');

      prefs.rejectWrites = false;
      prefs.throwWrites = true;
      expect(await notifier.toggleDiscordRpc(false), isFalse);
      expect(notifier.state.discordRpcEnabled, isTrue);
      expect(PreferencesStore(prefs).readDiscordRpcEnabled(), isTrue);
    },
  );

  test('overlapping settings writes cannot roll back newer edits', () async {
    final prefs = _ControlledPrefs()
      ..values[PreferencesStore.audioLanguageKey] = 'eng';
    final first = Completer<bool>();
    final second = Completer<bool>();
    prefs.gates[PreferencesStore.audioLanguageKey] = [first, second];
    final notifier = AppSettingsNotifier(prefs);

    final writeRus = notifier.updateAudioLang('rus');
    final writeJpn = notifier.updateAudioLang('jpn');
    expect(notifier.state.audioLanguage, 'jpn');

    first.complete(false);
    expect(await writeRus, isFalse);
    expect(notifier.state.audioLanguage, 'jpn');

    second.complete(true);
    expect(await writeJpn, isTrue);
    expect(notifier.state.audioLanguage, 'jpn');
    expect(PreferencesStore(prefs).readAudioLanguage(), 'jpn');
  });

  test(
    'latest failed settings write rolls back to the last confirmed value',
    () async {
      final prefs = _ControlledPrefs()
        ..values[PreferencesStore.audioLanguageKey] = 'eng';
      final first = Completer<bool>();
      final second = Completer<bool>();
      prefs.gates[PreferencesStore.audioLanguageKey] = [first, second];
      final notifier = AppSettingsNotifier(prefs);

      final writeRus = notifier.updateAudioLang('rus');
      final writeJpn = notifier.updateAudioLang('jpn');
      first.complete(true);
      expect(await writeRus, isTrue);
      expect(notifier.state.audioLanguage, 'jpn');
      second.complete(false);
      expect(await writeJpn, isFalse);
      expect(notifier.state.audioLanguage, 'rus');
      expect(PreferencesStore(prefs).readAudioLanguage(), 'rus');
    },
  );

  test(
    'revert to confirmed value settles after an earlier rejected write',
    () async {
      final prefs = _ControlledPrefs()
        ..values[PreferencesStore.audioLanguageKey] = 'eng';
      final gate = Completer<bool>();
      prefs.gates[PreferencesStore.audioLanguageKey] = [gate];
      final notifier = AppSettingsNotifier(prefs);

      final writeRus = notifier.updateAudioLang('rus');
      final revert = notifier.updateAudioLang('eng');
      expect(notifier.state.audioLanguage, 'eng');
      gate.complete(false);

      expect(await writeRus, isFalse);
      expect(await revert.timeout(const Duration(seconds: 1)), isTrue);
      expect(notifier.state.audioLanguage, 'eng');
      expect(PreferencesStore(prefs).readAudioLanguage(), 'eng');
    },
  );

  test(
    'preference-backed controllers roll back rejected and thrown writes',
    () async {
      final prefs = _ControlledPrefs()
        ..values[PreferencesStore.libraryFoldersKey] = ['/one']
        ..values[PreferencesStore.mangaFoldersKey] = ['/manga']
        ..values[PreferencesStore.libraryMediaModeKey] = 'anime'
        ..values[PreferencesStore.librarySortKey] = 'title'
        ..values[PreferencesStore.mangaAutoMergeKey] = false
        ..values[PreferencesStore.mangaCollapseDownloadCopiesKey] = true
        ..values[PreferencesStore.mangaReaderModeKey] = 'pagedRtl'
        ..values[PreferencesStore.mangaLibraryListKey] = false;

      prefs.rejectWrites = true;
      final folders = SavedFoldersNotifier(prefs);
      expect(await folders.addFolder('/two'), isFalse);
      expect(folders.state, ['/one']);
      expect(PreferencesStore(prefs).readLibraryFolders(), ['/one']);

      prefs.rejectWrites = false;
      prefs.throwWrites = true;
      expect(await folders.removeFolder('/one'), isFalse);
      expect(folders.state, ['/one']);
      expect(PreferencesStore(prefs).readLibraryFolders(), ['/one']);

      prefs.throwWrites = false;
      prefs.rejectWrites = true;
      final sort = LibraryViewController(prefs);
      expect(await sort.sortBy(LibrarySort.progress), isFalse);
      expect(sort.state.sort, LibrarySort.title);
      expect(PreferencesStore(prefs).readLibrarySort(), 'title');

      final mode = MediaLibraryModeNotifier(prefs);
      expect(await mode.setMode(MediaLibraryMode.manga), isFalse);
      expect(mode.state, MediaLibraryMode.anime);
      expect(PreferencesStore(prefs).readMediaLibraryMode(), 'anime');

      final mangaPrefs = MangaPreferences(prefs);
      final mangaFolders = MangaFoldersNotifier(mangaPrefs);
      expect(await mangaFolders.addRoot('/manga2'), isFalse);
      expect(mangaFolders.state, ['/manga']);
      expect(mangaPrefs.readFolders(), ['/manga']);

      final autoMerge = MangaAutoMergeNotifier(mangaPrefs);
      expect(await autoMerge.setAutoMerge(true), isFalse);
      expect(autoMerge.state, isFalse);
      expect(mangaPrefs.readAutoMerge(), isFalse);

      final collapse = MangaCollapseDownloadCopiesNotifier(mangaPrefs);
      expect(await collapse.setCollapseDownloadCopies(false), isFalse);
      expect(collapse.state, isTrue);
      expect(mangaPrefs.readCollapseDownloadCopies(), isTrue);

      final readerMode = MangaReaderModeNotifier(
        mangaPrefs,
        ReadingMode.pagedRtl,
      );
      expect(await readerMode.setMode(ReadingMode.longStrip), isFalse);
      expect(readerMode.state, ReadingMode.pagedRtl);
      expect(mangaPrefs.readReaderMode(), 'pagedRtl');

      final list = MangaLibraryListNotifier(mangaPrefs);
      expect(await list.setList(true), isFalse);
      expect(list.state, isFalse);
      expect(mangaPrefs.readLibraryList(), isFalse);
    },
  );

  test(
    'scoped resets and full clear report rejected and thrown writes',
    () async {
      final prefs = _ControlledPrefs()
        ..values[PreferencesStore.accentColorKey] = 0xFF112233
        ..values[PreferencesStore.audioLanguageKey] = 'rus';
      final store = PreferencesStore(prefs);

      prefs.rejectWrites = true;
      await expectLater(
        store.resetCategory(PreferenceCategory.appearance),
        throwsA(isA<WriteRejected>()),
      );
      expect(prefs.values[PreferencesStore.accentColorKey], 0xFF112233);
      await expectLater(
        store.resetAllSettings(),
        throwsA(isA<WriteRejected>()),
      );
      await expectLater(store.clearAll(), throwsA(isA<WriteRejected>()));
      expect(prefs.values[PreferencesStore.audioLanguageKey], 'rus');

      prefs.rejectWrites = false;
      prefs.throwWrites = true;
      await expectLater(
        store.resetCategory(PreferenceCategory.appearance),
        throwsA(isA<StateError>()),
      );
      await expectLater(store.clearAll(), throwsA(isA<StateError>()));
      expect(prefs.values[PreferencesStore.accentColorKey], 0xFF112233);
    },
  );

  test(
    'corrupt manga policy and rejected migration preserve stored data',
    () async {
      final raw = jsonEncode([
        const MangaMergeDecision(
          groupKey: 'chapter:legacy',
          kind: 'chapter',
        ).toJson(),
      ]);
      final prefs = _ControlledPrefs()
        ..values[MangaPreferences.mergeDecisionsKey] = raw
        ..rejectWrites = true;
      final store = MangaPreferences(prefs);
      final outcome = await store.migrateMergeDecisions({
        'chapter:legacy': 'chapter:fp:new',
      });
      expect(outcome, isA<OperationFailure>());
      expect((outcome as OperationFailure).reason, FailureReason.writeRejected);
      expect(prefs.values[MangaPreferences.mergeDecisionsKey], raw);

      prefs.rejectWrites = false;
      prefs.values[MangaPreferences.ignoredEntriesKey] = '{broken';
      expect(
        await store.addIgnoredEntry(
          const MangaIgnoredEntry(
            key: 'title:/library::Series',
            kind: MangaIgnoreKind.title,
            rootPath: '/library',
            mangaSourceKey: '/library::Series',
            title: 'Series',
          ),
        ),
        isFalse,
      );
      expect(prefs.values[MangaPreferences.ignoredEntriesKey], '{broken');
      expect(
        prefs.values[store.quarantineKey(MangaPreferences.ignoredEntriesKey)],
        '{broken',
      );
    },
  );

  test('player volume false write is logged as writeRejected', () async {
    await AppLog.resetForTests();
    addTearDown(AppLog.resetForTests);
    await initLogger(fileLogging: false);
    final prefs = _ControlledPrefs()..rejectWrites = true;
    final backend = player_fakes.Backend();
    final presence = player_fakes.Presence();
    final repo = player_fakes.Repository();
    repo.records[1] = Anime()
      ..id = 1
      ..title = 'Show'
      ..episodePaths = ['/episode.mkv'];
    final player = PlayerNotifier(
      repo,
      prefs,
      engine: backend,
      discordService: presence,
    );
    addTearDown(() {
      if (player.mounted) player.dispose();
    });

    player.setVolume(40);
    await Future<void>.delayed(const Duration(milliseconds: 650));
    await AppLog.flush();
    final failure = AppLog.recent.lastWhere(
      (record) => record.event == 'player.volume.save.failed',
    );
    expect(failure.data?['reason'], FailureReason.writeRejected.name);
    expect(failure.data?['stage'], 'volume');
  });
}
