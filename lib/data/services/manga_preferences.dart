import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../repositories/manga_repository.dart';
import 'manga_index_models.dart';
import 'preferences_store.dart';

/// SharedPreferences policy for the manga reader. All keys are manga-specific
/// and independent from `settingsProvider` keys; key names and validation live
/// in [PreferencesStore].
class MangaPreferences {
  MangaPreferences(this.prefs) : _store = PreferencesStore(prefs);

  final SharedPreferences prefs;
  final PreferencesStore _store;

  static const readerModeKey = PreferencesStore.mangaReaderModeKey;
  static const foldersKey = PreferencesStore.mangaFoldersKey;
  static const libraryListKey = PreferencesStore.mangaLibraryListKey;
  static const progressPrefix = PreferencesStore.mangaProgressKeyPrefix;
  static const autoMergeKey = PreferencesStore.mangaAutoMergeKey;
  static const collapseDownloadCopiesKey =
      PreferencesStore.mangaCollapseDownloadCopiesKey;
  static const ignoredEntriesKey = PreferencesStore.mangaIgnoredEntriesKey;
  static const mergeDecisionsKey = PreferencesStore.mangaMergeDecisionsKey;
  static const hashMismatchesKey = PreferencesStore.mangaHashMismatchesKey;
  static const duplicateHintSeenKey =
      PreferencesStore.mangaDuplicateHintSeenKey;

  String progressKey(int mangaId) => '$progressPrefix$mangaId';

  String? readReaderMode() => _store.readMangaReaderMode();

  String? archiveDirection(String key) => _store.readMangaDirection(key);

  Future<bool> setArchiveDirection(String key, String? direction) =>
      _store.writeMangaDirection(key, direction);

  Future<bool> writeReaderMode(String mode) =>
      _store.writeMangaReaderMode(mode);

  List<String> readFolders() => _store.readMangaFolders();

  Future<bool> writeFolders(List<String> folders) =>
      _store.writeMangaFolders(folders);

  bool readLibraryList() => _store.readMangaLibraryList();

  Future<bool> writeLibraryList(bool list) =>
      _store.writeMangaLibraryList(list);

  bool readAutoMerge() => _store.readMangaAutoMerge();

  Future<bool> writeAutoMerge(bool enabled) =>
      _store.writeMangaAutoMerge(enabled);

  bool readCollapseDownloadCopies() => _store.readMangaCollapseDownloadCopies();

  Future<bool> writeCollapseDownloadCopies(bool enabled) =>
      _store.writeMangaCollapseDownloadCopies(enabled);

  bool readDuplicateHintSeen() => _store.readMangaDuplicateHintSeen();

  Future<bool> writeDuplicateHintSeen(bool seen) =>
      _store.writeMangaDuplicateHintSeen(seen);

  List<MangaIgnoredEntry> readIgnoredEntries() {
    final raw = prefs.getString(ignoredEntriesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return const [];
      return data
          .map(MangaIgnoredEntry.fromJson)
          .whereType<MangaIgnoredEntry>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<bool> writeIgnoredEntries(List<MangaIgnoredEntry> entries) {
    return prefs.setString(
      ignoredEntriesKey,
      jsonEncode([for (final entry in entries) entry.toJson()]),
    );
  }

  Future<bool> addIgnoredEntry(MangaIgnoredEntry entry) {
    final entries = [
      for (final item in readIgnoredEntries())
        if (item.key != entry.key) item,
      entry,
    ];
    return writeIgnoredEntries(entries);
  }

  Future<bool> removeIgnoredEntry(String key) {
    final entries = readIgnoredEntries();
    final next = [
      for (final item in entries)
        if (item.key != key) item,
    ];
    if (next.length == entries.length) return Future.value(false);
    return writeIgnoredEntries(next);
  }

  List<MangaMergeDecision> readMergeDecisions() {
    final raw = prefs.getString(mergeDecisionsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return const [];
      return data
          .map(MangaMergeDecision.fromJson)
          .whereType<MangaMergeDecision>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<bool> writeMergeDecisions(List<MangaMergeDecision> decisions) {
    return prefs.setString(
      mergeDecisionsKey,
      jsonEncode([for (final decision in decisions) decision.toJson()]),
    );
  }

  Future<bool> addMergeDecision(MangaMergeDecision decision) {
    final decisions = [
      for (final item in readMergeDecisions())
        if (item.groupKey != decision.groupKey) item,
      decision,
    ];
    return writeMergeDecisions(decisions);
  }

  Future<bool> removeMergeDecision(String groupKey) {
    final decisions = readMergeDecisions();
    final next = [
      for (final item in decisions)
        if (item.groupKey != groupKey) item,
    ];
    if (next.length == decisions.length) return Future.value(false);
    return writeMergeDecisions(next);
  }

  Set<String> mergedGroupKeys() => {
    for (final decision in readMergeDecisions()) decision.groupKey,
  };

  Set<String> readHashMismatches() => {
    ...?prefs.getStringList(hashMismatchesKey),
  };

  Future<bool> addHashMismatches(Iterable<String> keys) {
    final incoming = keys.where((key) => key.isNotEmpty).toSet();
    if (incoming.isEmpty) return Future.value(false);
    final next = {...readHashMismatches(), ...incoming}.toList()..sort();
    return prefs.setStringList(hashMismatchesKey, next);
  }

  /// Rewrites legacy contentHash-keyed merge decisions to fingerprint keys.
  Future<bool> migrateMergeDecisions(Map<String, String> migrations) {
    if (migrations.isEmpty) return Future.value(false);
    final decisions = readMergeDecisions();
    final mapped = <String, MangaMergeDecision>{};
    var changed = false;
    for (final decision in decisions) {
      var key = decision.groupKey;
      var hops = 0;
      while (migrations.containsKey(key) && hops < 16) {
        final next = migrations[key]!;
        if (next == key) break;
        key = next;
        hops++;
        changed = true;
      }
      final migrated = MangaMergeDecision(
        groupKey: key,
        kind: decision.kind,
        createdAt: decision.createdAt,
      );
      final existing = mapped[key];
      if (existing == null ||
          (migrated.createdAt != null &&
              (existing.createdAt == null ||
                  migrated.createdAt!.isAfter(existing.createdAt!)))) {
        mapped[key] = migrated;
      }
    }
    if (!changed) return Future.value(false);
    return writeMergeDecisions(mapped.values.toList());
  }

  Future<bool> removeProgress(int mangaId) =>
      prefs.remove(progressKey(mangaId));

  MangaProgress? readProgress(int mangaId) {
    final raw = prefs.getString(progressKey(mangaId));
    if (raw == null) return null;
    if (raw.startsWith('{')) {
      try {
        final data = jsonDecode(raw);
        if (data is! Map) return null;
        final page = (data['page'] as num?)?.toInt();
        final chapter = (data['chapter'] as num?)?.toInt() ?? 0;
        if (page == null || page < 0) return null;
        return MangaProgress(
          chapterKey: (data['chapterKey'] as String?) ?? '',
          chapter: chapter < 0 ? 0 : chapter,
          page: page,
          completed: data['completed'] == true,
          unresolved: data['unresolved'] == true,
        );
      } catch (_) {
        return null;
      }
    }
    // Legacy format: "<chapterIndex>:<page>".
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final chapter = int.tryParse(parts[0]);
    final page = int.tryParse(parts[1]);
    if (chapter == null || page == null || chapter < 0 || page < 0) {
      return null;
    }
    return MangaProgress(chapter: chapter, page: page);
  }

  Future<bool> writeProgress(int mangaId, MangaProgress progress) {
    if (progress.chapterKey.isEmpty &&
        !progress.completed &&
        !progress.unresolved) {
      return prefs.setString(
        progressKey(mangaId),
        '${progress.chapter}:${progress.page}',
      );
    }
    return prefs.setString(
      progressKey(mangaId),
      jsonEncode({
        'chapterKey': progress.chapterKey,
        'chapter': progress.chapter,
        'page': progress.page,
        'completed': progress.completed,
        'unresolved': progress.unresolved,
      }),
    );
  }
}
