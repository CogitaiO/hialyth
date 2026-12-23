import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../repositories/manga_repository.dart';

/// SharedPreferences policy for the manga reader. All keys are manga-specific
/// and independent from `settingsProvider` keys.
class MangaPreferences {
  MangaPreferences(this.prefs);

  final SharedPreferences prefs;

  static const mediaModeKey = 'library_media_mode';
  static const readerModeKey = 'manga_reader_mode';
  static const foldersKey = 'manga_folders';
  static const libraryListKey = 'manga_library_list';
  static const progressPrefix = 'manga_progress_';

  String progressKey(int mangaId) => '$progressPrefix$mangaId';

  String? readMediaMode() => prefs.getString(mediaModeKey);

  Future<bool> writeMediaMode(String mode) =>
      prefs.setString(mediaModeKey, mode);

  String? readReaderMode() => prefs.getString(readerModeKey);

  Future<bool> writeReaderMode(String mode) =>
      prefs.setString(readerModeKey, mode);

  List<String> readFolders() =>
      List<String>.from(prefs.getStringList(foldersKey) ?? const []);

  Future<bool> writeFolders(List<String> folders) =>
      prefs.setStringList(foldersKey, folders);

  bool readLibraryList() => prefs.getBool(libraryListKey) ?? false;

  Future<bool> writeLibraryList(bool list) =>
      prefs.setBool(libraryListKey, list);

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
