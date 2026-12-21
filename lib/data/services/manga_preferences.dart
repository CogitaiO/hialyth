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

  Future<bool> writeMediaMode(String mode) => prefs.setString(mediaModeKey, mode);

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
    final parts = raw.split(':');
    if (parts.length != 2) return null;
    final chapter = int.tryParse(parts[0]);
    final page = int.tryParse(parts[1]);
    if (chapter == null || page == null || chapter < 0 || page < 0) {
      return null;
    }
    return MangaProgress(chapter: chapter, page: page);
  }

  Future<bool> writeProgress(int mangaId, int chapter, int page) => prefs
      .setString(progressKey(mangaId), '$chapter:$page');
}
