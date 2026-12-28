import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/operation.dart';
import '../repositories/manga_repository.dart';
import 'manga_index_models.dart';
import 'preferences_store.dart';

enum PreferenceReadStatus { absent, ok, legacy, corrupt }

class PreferenceRead<T> {
  const PreferenceRead(this.value, this.status, {this.raw});

  final T value;
  final PreferenceReadStatus status;
  final Object? raw;

  bool get isCorrupt => status == PreferenceReadStatus.corrupt;
}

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
  static const quarantinePrefix = PreferencesStore.mangaQuarantineKeyPrefix;
  static const _unreadable = Object();

  String progressKey(int mangaId) => '$progressPrefix$mangaId';
  String quarantineKey(String key) => '$quarantinePrefix$key';

  Object? _raw(String key) {
    try {
      return prefs.get(key);
    } catch (_) {
      return _unreadable;
    }
  }

  Future<bool> _quarantineRaw(String key, Object? raw) async {
    if (raw == null || identical(raw, _unreadable)) return false;
    final target = quarantineKey(key);
    final text = raw is String ? raw : raw.toString();
    try {
      if (prefs.containsKey(target)) {
        if (prefs.get(target) == text) return true;
        // A later corruption must not replace the earlier quarantined copy.
        for (var slot = 2; slot <= 9; slot++) {
          final alternate = '$target.$slot';
          if (!prefs.containsKey(alternate)) {
            return await prefs.setString(alternate, text);
          }
          if (prefs.get(alternate) == text) return true;
        }
      }
      return await prefs.setString(target, text);
    } catch (_) {
      return false;
    }
  }

  Future<void> _quarantineIfCorrupt(String key, PreferenceRead<Object?> state) {
    if (!state.isCorrupt) return Future.value();
    return _quarantineRaw(key, state.raw).then((_) {});
  }

  /// Copies every unreadable policy/progress value into a quarantine key so a
  /// later explicit change cannot silently destroy the only copy.
  Future<void> quarantineCorruptData() async {
    for (final key in [
      ignoredEntriesKey,
      mergeDecisionsKey,
      hashMismatchesKey,
    ]) {
      final raw = _raw(key);
      final corrupt = switch (key) {
        ignoredEntriesKey => _parseJsonList(raw, _parseIgnoredEntry).isCorrupt,
        mergeDecisionsKey => _parseJsonList(raw, _parseMergeDecision).isCorrupt,
        _ => _parseHashMismatches(raw).isCorrupt,
      };
      if (corrupt) await _quarantineRaw(key, raw);
    }
    final keys = <String>[];
    try {
      for (final key in prefs.getKeys()) {
        if (key.startsWith(progressPrefix)) keys.add(key);
      }
    } catch (_) {
      // A broken preference store is handled at the call boundary.
    }
    for (final key in keys) {
      final id = int.tryParse(key.substring(progressPrefix.length));
      if (id == null) continue;
      final state = readProgressState(id);
      if (state.isCorrupt) await _quarantineRaw(key, state.raw);
    }
  }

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

  static MangaIgnoredEntry? _parseIgnoredEntry(Object? raw) {
    if (raw is! Map) return null;
    final keyRaw = raw['key'];
    if (keyRaw is! String || keyRaw.trim().isEmpty) return null;
    final kindRaw = raw['kind'];
    if (kindRaw != null &&
        (kindRaw is! String ||
            (kindRaw != MangaIgnoreKind.title.name &&
                kindRaw != MangaIgnoreKind.chapter.name))) {
      return null;
    }
    String? optionalString(String name) {
      final value = raw[name];
      if (value == null) return '';
      return value is String ? value : null;
    }

    final rootPath = optionalString('rootPath');
    final sourceKey = optionalString('mangaSourceKey');
    final chapterKey = optionalString('chapterKey');
    final title = optionalString('title');
    final sourceLabel = optionalString('sourceLabel');
    if (rootPath == null ||
        sourceKey == null ||
        chapterKey == null ||
        title == null ||
        sourceLabel == null) {
      return null;
    }
    final ignoredAtRaw = raw['ignoredAt'];
    if (ignoredAtRaw != null && ignoredAtRaw is! String) return null;
    final ignoredAt = ignoredAtRaw == null
        ? null
        : DateTime.tryParse(ignoredAtRaw as String);
    if (ignoredAtRaw != null && ignoredAt == null) return null;
    return MangaIgnoredEntry(
      key: keyRaw.trim(),
      kind: kindRaw == MangaIgnoreKind.chapter.name
          ? MangaIgnoreKind.chapter
          : MangaIgnoreKind.title,
      rootPath: rootPath,
      mangaSourceKey: sourceKey,
      chapterKey: chapterKey,
      title: title,
      sourceLabel: sourceLabel,
      ignoredAt: ignoredAt,
    );
  }

  static MangaMergeDecision? _parseMergeDecision(Object? raw) {
    if (raw is! Map) return null;
    final keyRaw = raw['groupKey'];
    if (keyRaw is! String || keyRaw.trim().isEmpty) return null;
    final kindRaw = raw['kind'];
    if (kindRaw != null && kindRaw is! String) return null;
    final createdRaw = raw['createdAt'];
    if (createdRaw != null && createdRaw is! String) return null;
    final createdAt = createdRaw == null
        ? null
        : DateTime.tryParse(createdRaw as String);
    if (createdRaw != null && createdAt == null) return null;
    return MangaMergeDecision(
      groupKey: keyRaw.trim(),
      kind: kindRaw as String? ?? 'chapter',
      createdAt: createdAt,
    );
  }

  static PreferenceRead<List<T>> _parseJsonList<T>(
    Object? raw,
    T? Function(Object?) parse,
  ) {
    if (raw == null) {
      return PreferenceRead<List<T>>(const [], PreferenceReadStatus.absent);
    }
    if (raw is! String) {
      return PreferenceRead<List<T>>(
        const [],
        PreferenceReadStatus.corrupt,
        raw: raw,
      );
    }
    if (raw.isEmpty) {
      return PreferenceRead<List<T>>(
        const [],
        PreferenceReadStatus.absent,
        raw: raw,
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return PreferenceRead<List<T>>(
          const [],
          PreferenceReadStatus.corrupt,
          raw: raw,
        );
      }
      final values = <T>[];
      var corrupt = false;
      for (final item in decoded) {
        final parsed = parse(item);
        if (parsed == null) {
          corrupt = true;
        } else {
          values.add(parsed);
        }
      }
      return PreferenceRead<List<T>>(
        List.unmodifiable(values),
        corrupt ? PreferenceReadStatus.corrupt : PreferenceReadStatus.ok,
        raw: raw,
      );
    } catch (_) {
      return PreferenceRead<List<T>>(
        const [],
        PreferenceReadStatus.corrupt,
        raw: raw,
      );
    }
  }

  PreferenceRead<List<MangaIgnoredEntry>> readIgnoredEntriesState() {
    final state = _parseJsonList(_raw(ignoredEntriesKey), _parseIgnoredEntry);
    if (state.isCorrupt) {
      unawaited(_quarantineRaw(ignoredEntriesKey, state.raw));
    }
    return state;
  }

  List<MangaIgnoredEntry> readIgnoredEntries() =>
      readIgnoredEntriesState().value;

  Future<bool> writeIgnoredEntries(List<MangaIgnoredEntry> entries) async {
    await _quarantineIfCorrupt(ignoredEntriesKey, readIgnoredEntriesState());
    return prefs.setString(
      ignoredEntriesKey,
      jsonEncode([for (final entry in entries) entry.toJson()]),
    );
  }

  Future<bool> addIgnoredEntry(MangaIgnoredEntry entry) async {
    final state = readIgnoredEntriesState();
    if (state.isCorrupt) {
      await _quarantineRaw(ignoredEntriesKey, state.raw);
      return false;
    }
    final entries = [
      for (final item in state.value)
        if (item.key != entry.key) item,
      entry,
    ];
    return writeIgnoredEntries(entries);
  }

  Future<bool> removeIgnoredEntry(String key) async {
    final state = readIgnoredEntriesState();
    if (state.isCorrupt) {
      await _quarantineRaw(ignoredEntriesKey, state.raw);
      return false;
    }
    final entries = state.value;
    final next = [
      for (final item in entries)
        if (item.key != key) item,
    ];
    if (next.length == entries.length) return false;
    return writeIgnoredEntries(next);
  }

  PreferenceRead<List<MangaMergeDecision>> readMergeDecisionsState() {
    final state = _parseJsonList(_raw(mergeDecisionsKey), _parseMergeDecision);
    if (state.isCorrupt) {
      unawaited(_quarantineRaw(mergeDecisionsKey, state.raw));
    }
    return state;
  }

  List<MangaMergeDecision> readMergeDecisions() =>
      readMergeDecisionsState().value;

  Future<bool> writeMergeDecisions(List<MangaMergeDecision> decisions) async {
    await _quarantineIfCorrupt(mergeDecisionsKey, readMergeDecisionsState());
    return prefs.setString(
      mergeDecisionsKey,
      jsonEncode([for (final decision in decisions) decision.toJson()]),
    );
  }

  Future<bool> addMergeDecision(MangaMergeDecision decision) async {
    final state = readMergeDecisionsState();
    if (state.isCorrupt) {
      await _quarantineRaw(mergeDecisionsKey, state.raw);
      return false;
    }
    final decisions = [
      for (final item in state.value)
        if (item.groupKey != decision.groupKey) item,
      decision,
    ];
    return writeMergeDecisions(decisions);
  }

  Future<bool> removeMergeDecision(String groupKey) async {
    final state = readMergeDecisionsState();
    if (state.isCorrupt) {
      await _quarantineRaw(mergeDecisionsKey, state.raw);
      return false;
    }
    final decisions = state.value;
    final next = [
      for (final item in decisions)
        if (item.groupKey != groupKey) item,
    ];
    if (next.length == decisions.length) return false;
    return writeMergeDecisions(next);
  }

  Set<String> mergedGroupKeys() => {
    for (final decision in readMergeDecisions()) decision.groupKey,
  };

  PreferenceRead<Set<String>> _parseHashMismatches(Object? raw) {
    if (raw == null) {
      return const PreferenceRead({}, PreferenceReadStatus.absent);
    }
    if (raw is! List) {
      return PreferenceRead(
        const <String>{},
        PreferenceReadStatus.corrupt,
        raw: raw,
      );
    }
    final values = <String>{};
    var corrupt = false;
    for (final item in raw) {
      if (item is String && item.isNotEmpty) {
        values.add(item);
      } else {
        corrupt = true;
      }
    }
    return PreferenceRead(
      Set.unmodifiable(values),
      corrupt ? PreferenceReadStatus.corrupt : PreferenceReadStatus.ok,
      raw: raw,
    );
  }

  PreferenceRead<Set<String>> readHashMismatchesState() {
    final state = _parseHashMismatches(_raw(hashMismatchesKey));
    if (state.isCorrupt) {
      unawaited(_quarantineRaw(hashMismatchesKey, state.raw));
    }
    return state;
  }

  Set<String> readHashMismatches() => readHashMismatchesState().value;

  Future<bool> addHashMismatches(Iterable<String> keys) async {
    final state = readHashMismatchesState();
    if (state.isCorrupt) {
      await _quarantineRaw(hashMismatchesKey, state.raw);
      return false;
    }
    final incoming = keys.where((key) => key.isNotEmpty).toSet();
    if (incoming.isEmpty) return false;
    final next = {...state.value, ...incoming}.toList()..sort();
    return prefs.setStringList(hashMismatchesKey, next);
  }

  /// Rewrites legacy contentHash-keyed merge decisions to fingerprint keys.
  Future<OperationOutcome<void>> migrateMergeDecisions(
    Map<String, String> migrations,
  ) async {
    if (migrations.isEmpty) return const Unchanged(null);
    final state = readMergeDecisionsState();
    final attempt = OperationAttempt('mutation');
    if (state.isCorrupt) {
      await _quarantineRaw(mergeDecisionsKey, state.raw);
      return OperationFailure(
        attempt,
        'migrateMerge',
        const FormatException('Corrupt merge decisions'),
        StackTrace.current,
        reason: FailureReason.invalidResponse,
      );
    }
    final decisions = state.value;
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
    if (!changed) return const Unchanged(null);
    final saved = await writeMergeDecisions(mapped.values.toList());
    if (!saved) {
      return OperationFailure(
        attempt,
        'migrateMerge',
        const WriteRejected(),
        StackTrace.current,
        reason: FailureReason.writeRejected,
      );
    }
    return const Applied(null);
  }

  Future<bool> removeProgress(int mangaId) async {
    final key = progressKey(mangaId);
    final state = readProgressState(mangaId);
    if (state.isCorrupt) await _quarantineRaw(key, state.raw);
    return prefs.remove(key);
  }

  /// Removes progress mirrors whose manga id is not in [liveIds]. Corrupt
  /// stale values are quarantined first, matching [removeProgress]. Only keys
  /// under [progressPrefix] are touched. Returns false when the preference
  /// store reports that a removal was rejected.
  Future<bool> pruneProgress(Set<int> liveIds) async {
    final List<String> keys;
    try {
      keys = [
        for (final key in prefs.getKeys())
          if (key.startsWith(progressPrefix)) key,
      ];
    } catch (_) {
      return false;
    }
    for (final key in keys) {
      final suffix = key.substring(progressPrefix.length);
      final id = int.tryParse(suffix);
      if (id != null && liveIds.contains(id)) continue;
      try {
        final bool removed;
        if (id != null && key == progressKey(id)) {
          removed = await removeProgress(id);
        } else {
          if (id != null) {
            final state = _parseProgress(_raw(key));
            if (state.isCorrupt) await _quarantineRaw(key, state.raw);
          }
          removed = await prefs.remove(key);
        }
        if (!removed) return false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  PreferenceRead<MangaProgress?> _parseProgress(Object? raw) {
    if (raw == null) {
      return const PreferenceRead(null, PreferenceReadStatus.absent);
    }
    if (raw is! String) {
      return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
    }
    if (raw.startsWith('{')) {
      try {
        final data = jsonDecode(raw);
        if (data is! Map) {
          return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
        }
        final pageRaw = data['page'];
        final chapterRaw = data['chapter'];
        final chapterKeyRaw = data['chapterKey'];
        final completedRaw = data['completed'];
        final unresolvedRaw = data['unresolved'];
        if (pageRaw is! num ||
            (chapterRaw != null && chapterRaw is! num) ||
            (chapterKeyRaw != null && chapterKeyRaw is! String) ||
            (completedRaw != null && completedRaw is! bool) ||
            (unresolvedRaw != null && unresolvedRaw is! bool)) {
          return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
        }
        final page = pageRaw.toInt();
        if (page < 0) {
          return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
        }
        final chapter = (chapterRaw as num?)?.toInt() ?? 0;
        return PreferenceRead(
          MangaProgress(
            chapterKey: chapterKeyRaw as String? ?? '',
            chapter: chapter < 0 ? 0 : chapter,
            page: page,
            completed: completedRaw == true,
            unresolved: unresolvedRaw == true,
          ),
          PreferenceReadStatus.ok,
          raw: raw,
        );
      } catch (_) {
        return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
      }
    }
    // Legacy format: "<chapterIndex>:<page>".
    final parts = raw.split(':');
    if (parts.length != 2) {
      return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
    }
    final chapter = int.tryParse(parts[0]);
    final page = int.tryParse(parts[1]);
    if (chapter == null || page == null || chapter < 0 || page < 0) {
      return PreferenceRead(null, PreferenceReadStatus.corrupt, raw: raw);
    }
    return PreferenceRead(
      MangaProgress(chapter: chapter, page: page),
      PreferenceReadStatus.legacy,
      raw: raw,
    );
  }

  PreferenceRead<MangaProgress?> readProgressState(int mangaId) {
    final key = progressKey(mangaId);
    final state = _parseProgress(_raw(key));
    if (state.isCorrupt) unawaited(_quarantineRaw(key, state.raw));
    return state;
  }

  MangaProgress? readProgress(int mangaId) => readProgressState(mangaId).value;

  Future<bool> quarantineCorruptProgress(int mangaId) async {
    final key = progressKey(mangaId);
    final state = readProgressState(mangaId);
    if (!state.isCorrupt) return true;
    return _quarantineRaw(key, state.raw);
  }

  Future<bool> writeProgress(int mangaId, MangaProgress progress) async {
    final key = progressKey(mangaId);
    final state = readProgressState(mangaId);
    if (state.isCorrupt) await _quarantineRaw(key, state.raw);
    if (progress.chapterKey.isEmpty &&
        !progress.completed &&
        !progress.unresolved) {
      return prefs.setString(key, '${progress.chapter}:${progress.page}');
    }
    return prefs.setString(
      key,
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
