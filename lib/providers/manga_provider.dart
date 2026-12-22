import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/manga_repository.dart';
import '../data/services/manga_cover_cache.dart';
import '../data/services/manga_documents.dart';
import '../data/services/manga_preferences.dart';
import '../data/services/manga_scanner.dart';
import '../domain/manga.dart';
import '../presentation/manga_reader/reader_behavior.dart';
import 'library_provider.dart';

final mangaRepoProvider = Provider<MangaRepository>((ref) {
  throw UnimplementedError(
    'mangaRepoProvider was not initialized in main.dart',
  );
});

final mangaCoverDirectoryProvider = Provider<Directory>((ref) {
  throw UnimplementedError(
    'mangaCoverDirectoryProvider was not initialized in main.dart',
  );
});

final mangaScannerProvider = Provider<MangaScanner>((ref) {
  return MangaScanner(
    coverCache: MangaCoverCache(ref.watch(mangaCoverDirectoryProvider)),
  );
});

final mangaPreferencesProvider = Provider<MangaPreferences>((ref) {
  return MangaPreferences(ref.watch(sharedPrefsProvider));
});

final mangaLibraryProvider = StreamProvider<List<Manga>>((ref) {
  return ref.watch(mangaRepoProvider).watchLibrary();
});

typedef MangaFolderPicker = Future<String?> Function();

final mangaFolderPickerProvider = Provider<MangaFolderPicker>((ref) {
  return MangaDocuments.pickMangaFolder;
});

final mangaFoldersProvider =
    StateNotifierProvider<MangaFoldersNotifier, List<String>>((ref) {
      return MangaFoldersNotifier(ref.watch(mangaPreferencesProvider));
    });

class MangaFoldersNotifier extends StateNotifier<List<String>> {
  MangaFoldersNotifier(this._preferences) : super(_preferences.readFolders());

  final MangaPreferences _preferences;

  void addRoot(String root) {
    final normalized = MangaRepository.normalizeRoot(root);
    if (state.contains(normalized)) return;
    state = [...state, normalized];
    _preferences.writeFolders(state);
  }

  void removeRoot(String root) {
    final normalized = MangaRepository.normalizeRoot(root);
    if (!state.contains(normalized)) return;
    state = state.where((item) => item != normalized).toList();
    _preferences.writeFolders(state);
  }
}

class MangaScanState {
  const MangaScanState({
    this.running = false,
    this.error,
    this.warnings = const [],
    this.lastScan,
    this.scanningRoot,
  });

  final bool running;
  final String? error;
  final List<String> warnings;
  final DateTime? lastScan;
  final String? scanningRoot;
}

final mangaScanProvider =
    StateNotifierProvider<MangaScanController, MangaScanState>((ref) {
      return MangaScanController(
        repository: ref.watch(mangaRepoProvider),
        scanner: ref.watch(mangaScannerProvider),
        folders: ref.read(mangaFoldersProvider.notifier),
      );
    });

class MangaScanController extends StateNotifier<MangaScanState> {
  MangaScanController({
    required MangaRepository repository,
    required MangaScanner scanner,
    required MangaFoldersNotifier folders,
  }) : _repository = repository,
       _scanner = scanner,
       _folders = folders,
       super(const MangaScanState());

  final MangaRepository _repository;
  final MangaScanner _scanner;
  final MangaFoldersNotifier _folders;

  String _message(Object error) {
    if (error is MangaScanException) return error.message;
    return error.toString();
  }

  Future<bool> addFolder(String path) async {
    if (state.running) return false;
    final root = MangaRepository.normalizeRoot(path);
    final alreadySaved = _folders.state.contains(root);
    final ok = await _scanRoot(root);
    if (ok && !alreadySaved) _folders.addRoot(root);
    return ok;
  }

  Future<void> rescanAll() async {
    if (state.running) return;
    final roots = List<String>.from(_folders.state);
    if (roots.isEmpty) return;
    state = const MangaScanState(running: true);
    final warnings = <String>[];
    final errors = <String>[];
    for (final root in roots) {
      if (!mounted) return;
      state = MangaScanState(
        running: true,
        scanningRoot: root,
        warnings: warnings,
      );
      try {
        final result = await _scanner.scan(root);
        await _repository.reconcileScan(
          root,
          result.mangas,
          failedLocations: result.failedLocations,
        );
        warnings.addAll(result.warnings);
        for (final failure in result.failures) {
          errors.add('${_displayName(root)}: ${failure.message}');
        }
      } catch (error) {
        errors.add('${_displayName(root)}: ${_message(error)}');
      }
    }
    if (!mounted) return;
    state = MangaScanState(
      lastScan: DateTime.now(),
      warnings: warnings,
      error: errors.isEmpty ? null : errors.join('\n'),
    );
  }

  Future<void> rescanRoot(String root) async {
    if (state.running) return;
    await _scanRoot(MangaRepository.normalizeRoot(root));
  }

  Future<void> removeFolder(String root) async {
    if (state.running) return;
    final normalized = MangaRepository.normalizeRoot(root);
    await _repository.removeRoot(normalized);
    _folders.removeRoot(normalized);
    if (mounted) {
      state = MangaScanState(
        lastScan: state.lastScan,
        warnings: state.warnings,
      );
    }
  }

  Future<bool> _scanRoot(String root) async {
    state = MangaScanState(running: true, scanningRoot: root);
    try {
      final result = await _scanner.scan(root);
      await _repository.reconcileScan(
        root,
        result.mangas,
        failedLocations: result.failedLocations,
      );
      if (!mounted) return false;
      final failures = result.failures
          .map((failure) => '${_displayName(root)}: ${failure.message}')
          .join('\n');
      state = MangaScanState(
        lastScan: DateTime.now(),
        warnings: result.warnings,
        error: failures.isEmpty ? null : failures,
      );
      return true;
    } catch (error) {
      if (!mounted) return false;
      state = MangaScanState(lastScan: DateTime.now(), error: _message(error));
      return false;
    }
  }

  static String _displayName(String root) => mangaDisplayName(root);
}

String mangaDisplayName(String location) {
  if (MangaDocuments.isDocumentUri(location)) {
    final uri = Uri.tryParse(location);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final raw = uri.pathSegments.last;
      String decoded;
      try {
        decoded = Uri.decodeComponent(raw);
      } catch (_) {
        decoded = raw;
      }
      final leaf = decoded.split('/').last;
      if (leaf.isNotEmpty) return leaf;
    }
  }
  final normalized = location
      .replaceAll('\\', '/')
      .replaceFirst(RegExp(r'/+$'), '');
  final parts = normalized.split('/');
  return parts.isEmpty || parts.last.isEmpty ? normalized : parts.last;
}

enum MediaLibraryMode { anime, manga }

final mediaLibraryModeProvider =
    StateNotifierProvider<MediaLibraryModeNotifier, MediaLibraryMode>((ref) {
      return MediaLibraryModeNotifier(ref.watch(mangaPreferencesProvider));
    });

class MediaLibraryModeNotifier extends StateNotifier<MediaLibraryMode> {
  MediaLibraryModeNotifier(this._preferences)
    : super(
        _preferences.readMediaMode() == MediaLibraryMode.manga.name
            ? MediaLibraryMode.manga
            : MediaLibraryMode.anime,
      );

  final MangaPreferences _preferences;

  void setMode(MediaLibraryMode mode) {
    if (state == mode) return;
    state = mode;
    _preferences.writeMediaMode(mode.name);
  }
}

final mangaReaderModeProvider =
    StateNotifierProvider<MangaReaderModeNotifier, ReadingMode>((ref) {
      final preferences = ref.watch(mangaPreferencesProvider);
      final stored = preferences.readReaderMode();
      final initial =
          ReadingMode.values.where((mode) => mode.name == stored).firstOrNull ??
          ReadingMode.pagedRtl;
      return MangaReaderModeNotifier(preferences, initial);
    });

class MangaReaderModeNotifier extends StateNotifier<ReadingMode> {
  MangaReaderModeNotifier(this._preferences, super.initial);

  final MangaPreferences _preferences;

  void setMode(ReadingMode mode) {
    if (state == mode) return;
    state = mode;
    _preferences.writeReaderMode(mode.name);
  }
}

final mangaLibraryListProvider =
    StateNotifierProvider<MangaLibraryListNotifier, bool>((ref) {
      return MangaLibraryListNotifier(ref.watch(mangaPreferencesProvider));
    });

class MangaLibraryListNotifier extends StateNotifier<bool> {
  MangaLibraryListNotifier(this._preferences)
    : super(_preferences.readLibraryList());

  final MangaPreferences _preferences;

  void setList(bool list) {
    if (state == list) return;
    state = list;
    _preferences.writeLibraryList(list);
  }

  void toggle() => setList(!state);
}
