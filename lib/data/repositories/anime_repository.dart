import 'dart:io';
import 'dart:ui' as ui;

import 'package:collection/collection.dart';
import 'package:isar_community/isar.dart';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../domain/anime.dart';
import '../services/metadata_sanitizer.dart';
import '../services/manga_image_limits.dart';
import '../services/metadata_source.dart';
import 'playback_progress_store.dart';

class DuplicateAnimeTitle implements Exception {
  const DuplicateAnimeTitle(this.title);
  final String title;
  @override
  String toString() => 'A title named "$title" already exists.';
}

class AnimeRepository implements PlaybackProgressStore {
  AnimeRepository(this.db);
  final Isar db;

  Stream<List<Anime>> watchLibrary() => db.animes
      .filter()
      .isHiddenEqualTo(false)
      .sortByTitle()
      .watch(fireImmediately: true);
  Stream<Anime?> watchAnimeById(Id id) =>
      db.animes.watchObject(id, fireImmediately: true);
  Future<Anime?> getAnimeByTitle(String title) =>
      db.animes.filter().titleEqualTo(title).findFirst();
  Future<Anime?> getAnimeById(int id) => db.animes.get(id);
  Future<List<Anime>> getAllAnimes() =>
      db.animes.filter().isHiddenEqualTo(false).sortByTitle().findAll();

  /// Always re-read inside the transaction. Presentation snapshots are never
  /// written back over progress, notes or other concurrently updated fields.
  Future<void> _update(Id id, void Function(Anime anime) change) =>
      db.writeTxn(() async {
        final anime = await db.animes.get(id);
        if (anime == null) return;
        change(anime);
        await db.animes.put(anime);
      });

  Future<OperationOutcome<bool>> _mutate(
    Id id,
    String stage,
    bool Function(Anime anime) change, {
    bool logFailure = true,
    bool allowHidden = false,
  }) async {
    final attempt = OperationAttempt('mutation');
    OperationOutcome<bool> outcome;
    try {
      outcome = await db.writeTxn<OperationOutcome<bool>>(() async {
        final anime = await db.animes.get(id);
        if (anime == null || (anime.isHidden && !allowHidden)) {
          return OperationFailure(
            attempt,
            stage,
            StateError('Anime record is missing'),
            StackTrace.current,
            reason: FailureReason.missing,
          );
        }
        if (!change(anime)) return const Unchanged(false);
        await db.animes.put(anime);
        return const Applied(true);
      });
    } catch (error, stack) {
      outcome = OperationFailure(attempt, stage, error, stack);
    }
    if (logFailure && outcome is OperationFailure) {
      final failure = outcome;
      AppLog.error(
        'Anime change failed.',
        event: 'anime.mutation.failed',
        source: 'anime_repository',
        data: {...failure.fields, 'animeId': id},
        error: failure.cause,
        stackTrace: failure.stack,
      );
    }
    return outcome;
  }

  static void _throwIfFailure(OperationOutcome<bool> outcome) {
    if (outcome is OperationFailure) {
      Error.throwWithStackTrace(outcome.cause, outcome.stack);
    }
  }

  Future<OperationOutcome<bool>> updateStatus(Id id, AnimeStatus status) =>
      _mutate(id, 'updateStatus', (anime) {
        if (anime.status == status) return false;
        anime.status = status;
        return true;
      });

  Future<OperationOutcome<bool>> _markEpisodeAsWatched(
    Id id,
    String path, {
    required bool logFailure,
  }) => _mutate(id, 'markWatched', (anime) {
    if (!anime.episodePaths.contains(path)) return false;
    anime.watchedEpisodes = {...anime.watchedEpisodes, path}.toList();
    anime.lastWatchedAt = DateTime.now();
    _promotePlanned(anime);
    return true;
  }, logFailure: logFailure);

  Future<OperationOutcome<bool>> markEpisodeAsWatchedOutcome(
    Id id,
    String path,
  ) => _markEpisodeAsWatched(id, path, logFailure: true);

  @override
  Future<void> markEpisodeAsWatched(Id id, String path) async {
    _throwIfFailure(await _markEpisodeAsWatched(id, path, logFailure: false));
  }

  Future<OperationOutcome<bool>> markAllEpisodesWatched(Id id) => _mutate(
    id,
    'markAllWatched',
    (anime) {
      if (anime.episodePaths.isEmpty) return false;
      final next = {...anime.watchedEpisodes, ...anime.sortedEpisodes}.toList();
      final changed =
          next.length != anime.watchedEpisodes.length ||
          anime.status == AnimeStatus.planned;
      if (!changed) return false;
      anime.watchedEpisodes = next;
      _promotePlanned(anime);
      return true;
    },
  );

  Future<OperationOutcome<bool>> markEpisodeUnwatched(Id id, String path) =>
      _mutate(id, 'markUnwatched', (anime) {
        if (!anime.watchedEpisodes.contains(path)) return false;
        anime.watchedEpisodes = anime.watchedEpisodes
            .where((item) => item != path)
            .toList();
        return true;
      });

  @override
  Future<void> savePlaybackPosition(Id id, String path, int seconds) async {
    final outcome = await _mutate(id, 'progress', (anime) {
      anime.playbackPositions = [
        ...anime.playbackPositions.where((entry) => entry.path != path),
        PlaybackEntry()
          ..path = path
          ..position = seconds,
      ];
      if (seconds > 0) {
        anime.lastWatchedAt = DateTime.now();
        _promotePlanned(anime);
      }
      return true;
    }, logFailure: false);
    _throwIfFailure(outcome);
  }

  /// Planned titles start watching as soon as progress is actually saved.
  ///
  /// Manual Completed/Dropped choices are intentional and never overwritten.
  static void _promotePlanned(Anime anime) {
    if (anime.status == AnimeStatus.planned) {
      anime.status = AnimeStatus.watching;
    }
  }

  /// Repairs legacy Planned records that already contain watched episodes or
  /// saved playback progress. Completed and Dropped records are left alone.
  Future<int> normalizeProgressStatuses() => db.writeTxn(() async {
    final planned = await db.animes
        .filter()
        .statusEqualTo(AnimeStatus.planned)
        .findAll();
    var changed = 0;
    for (final anime in planned) {
      if (!anime.hasWatchedOrSavedProgress) continue;
      anime.status = AnimeStatus.watching;
      await db.animes.put(anime);
      changed++;
    }
    return changed;
  });

  /// The picker can return a temporary file. Publish a new, validated copy
  /// only after writing it completely, keeping the previous cover on failure.
  Future<void> saveGalleryCover(
    Anime snapshot,
    String path, {
    String? title,
  }) async {
    final bytes = await readMangaStream(
      File(path).openRead(),
      maxMangaCoverBytes,
    );
    checkMangaImage(bytes);
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 32,
      targetHeight: 32,
    );
    try {
      (await codec.getNextFrame()).image.dispose();
    } finally {
      codec.dispose();
    }
    final directory = Directory('${db.directory!}/anime_covers');
    await directory.create(recursive: true);
    final file = File(
      '${directory.path}/${snapshot.id}-${DateTime.now().microsecondsSinceEpoch}.cover',
    );
    try {
      await file.writeAsBytes(bytes, flush: true);
      if (title != null) {
        await editAnimeDetails(snapshot, title, file.path);
      } else {
        _throwIfFailure(
          await _mutate(snapshot.id, 'setCover', (anime) {
            anime.coverUrl = file.path;
            anime.manualCover = true;
            anime.ambientColorValue = null;
            return true;
          }),
        );
      }
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  Future<void> editAnimeDetails(Anime snapshot, String title, String cover) =>
      db.writeTxn(() async {
        final trimmed = title.trim();
        if (trimmed.isEmpty) throw ArgumentError('Title must not be empty.');
        final existing = await db.animes
            .filter()
            .titleEqualTo(trimmed)
            .findFirst();
        if (existing != null && existing.id != snapshot.id) {
          throw DuplicateAnimeTitle(trimmed);
        }
        final anime = await db.animes.get(snapshot.id);
        if (anime == null) {
          throw StateError('Anime record is missing');
        }
        anime.scanTitle ??= anime.title;
        anime.title = trimmed;
        final nextCover = cover.isEmpty ? null : cover;
        if (anime.coverUrl != nextCover) {
          anime.ambientColorValue = null;
          anime.manualCover = nextCover != null;
        }
        anime.coverUrl = nextCover;
        await db.animes.put(anime);
      });
  Future<void> updateMetadata(
    Id id, {
    String? coverUrl,
    String? description,
    int? shikimoriId,
  }) => _update(id, (anime) {
    if (!anime.manualCover && coverUrl != null && anime.coverUrl != coverUrl) {
      anime.coverUrl = coverUrl;
      anime.ambientColorValue = null;
    }
    if (description != null) anime.descripion = description;
    if (shikimoriId != null) {
      _bind(anime, 'shikimori', '$shikimoriId', shikimoriId);
    }
  });

  /// Only a resolved detail response can replace a binding. A scanner result
  /// arriving after a manual selection must not undo the user's choice.
  Future<bool> applyMetadata(
    Id id,
    MetadataDetails details, {
    Anime? expected,
    bool onlyIfMissing = false,
    bool replaceCover = false,
  }) => db.writeTxn(() async {
    final anime = await db.animes.get(id);
    if (anime == null ||
        anime.isHidden ||
        (expected != null &&
            (anime.boundSource != expected.boundSource ||
                anime.boundExternalId != expected.boundExternalId ||
                anime.title != expected.title)) ||
        (onlyIfMissing && anime.hasMetadata)) {
      return false;
    }
    final source = details.source.trim();
    final externalId = details.externalId.trim();
    if (source.isEmpty || externalId.isEmpty || details.title.trim().isEmpty) {
      return false;
    }
    final bindingChanged =
        anime.boundSource != source || anime.boundExternalId != externalId;
    _bind(anime, source, externalId, details.malId);
    final genres = details.genres
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList();
    // A sparse same-binding response must not erase existing genres. A rebind
    // clears the previous source's genres instead of carrying them over.
    if (genres.isNotEmpty) {
      anime.genres = genres;
    } else if (bindingChanged) {
      anime.genres = [];
    }
    final description = MetadataSanitizer.cleanDescription(details.description);
    if (description.isNotEmpty) anime.descripion = description;
    final cover = details.coverUrl?.trim();
    if (cover != null &&
        cover.isNotEmpty &&
        cover != anime.coverUrl &&
        !anime.manualCover &&
        (expected == null || anime.coverUrl == expected.coverUrl) &&
        (replaceCover || (anime.coverUrl?.isEmpty ?? true))) {
      anime.coverUrl = cover;
      anime.ambientColorValue = null;
    }
    await db.animes.put(anime);
    return true;
  });

  void _bind(Anime anime, String source, String externalId, int? malId) {
    final changed =
        anime.boundSource != source || anime.boundExternalId != externalId;
    if (changed) anime.genres = [];
    if (anime.shikimoriId != malId || (changed && malId == null)) {
      anime.skipData = [];
    }
    anime.metadataSource = source;
    anime.metadataExternalId = externalId;
    anime.shikimoriId = malId;
  }

  Future<void> updateAmbientColor(Id id, String? expectedCover, int color) =>
      _update(id, (anime) {
        if (anime.coverUrl == expectedCover) anime.ambientColorValue = color;
      });
  Future<bool> cacheSkipData(
    Id id,
    EpisodeSkipData data, {
    required int expectedMalId,
    bool Function()? isCurrent,
  }) => db.writeTxn(() async {
    final anime = await db.animes.get(id);
    if (anime == null ||
        anime.shikimoriId != expectedMalId ||
        isCurrent?.call() == false ||
        anime.skipData.any(
          (entry) =>
              entry.episodePath == data.episodePath &&
              entry.intervals.isNotEmpty,
        )) {
      return false;
    }
    anime.skipData = [
      ...anime.skipData.where((entry) => entry.episodePath != data.episodePath),
      data,
    ];
    await db.animes.put(anime);
    return true;
  });
  Future<OperationOutcome<bool>> addToCollection(Id id, String name) => _mutate(
    id,
    'collection',
    (anime) {
      final trimmed = name.trim();
      if (trimmed.isEmpty || anime.customCollections.contains(trimmed)) {
        return false;
      }
      anime.customCollections = {...anime.customCollections, trimmed}.toList();
      return true;
    },
  );
  Future<OperationOutcome<bool>> addNote(
    Id id,
    String path,
    int seconds,
    String text,
  ) => _mutate(id, 'saveNote', (anime) {
    anime.notes = [
      ...anime.notes,
      EpisodeNote()
        ..episodePath = path
        ..timestampSeconds = seconds
        ..text = text
        ..createdAt = DateTime.now(),
    ];
    return true;
  });
  Future<OperationOutcome<bool>> deleteNote(Id id, DateTime createdAt) =>
      _mutate(id, 'deleteNote', (anime) {
        final next = anime.notes
            .where((n) => n.createdAt != createdAt)
            .toList();
        if (next.length == anime.notes.length) return false;
        anime.notes = next;
        return true;
      });
  Future<void> clearAll() => db.writeTxn(() async {
    await db.animes.clear();
  });
  // A hidden record keeps import identity, so an automatic rescan does not undo removal.
  Future<OperationOutcome<bool>> deleteAnime(Id id) =>
      _mutate(id, 'delete', (anime) {
        if (anime.isHidden) return false;
        anime.isHidden = true;
        return true;
      }, allowHidden: true);

  /// Only creates new records. Existing models must use the field-level APIs.
  Future<void> saveAnime(Anime anime) => db.writeTxn(() async {
    if (await db.animes.get(anime.id) != null) {
      throw StateError('Use an atomic field update for an existing anime.');
    }
    await db.animes.put(anime);
  });

  static String normalizeRoot(String path) {
    if (Uri.tryParse(path)?.scheme == 'content') return path;
    final normalized = Directory(path).absolute.uri
        .normalizePath()
        .toFilePath();
    return normalized == Platform.pathSeparator ||
            RegExp(r'^[A-Za-z]:[/\\]$').hasMatch(normalized)
        ? normalized
        : normalized.replaceFirst(RegExp(r'[/\\]+$'), '');
  }

  static bool _under(String file, String root) {
    final rootUri = Uri.tryParse(root);
    final fileUri = Uri.tryParse(file);
    if (rootUri?.scheme == 'content' || fileUri?.scheme == 'content') {
      if (rootUri?.scheme != 'content' ||
          fileUri?.scheme != 'content' ||
          rootUri!.authority != fileUri!.authority) {
        return false;
      }
      final rootParts = rootUri.pathSegments;
      final fileParts = fileUri.pathSegments;
      if (rootParts.length < 2 ||
          rootParts[0] != 'tree' ||
          fileParts.length < 4 ||
          fileParts[0] != 'tree' ||
          fileParts[2] != 'document') {
        return false;
      }
      return fileParts[1] == rootParts[1];
    }
    final path = File(file).absolute.uri.normalizePath().toFilePath();
    final prefix = root.endsWith(Platform.pathSeparator)
        ? root
        : '$root${Platform.pathSeparator}';
    return Platform.isWindows
        ? path.toLowerCase().startsWith(prefix.toLowerCase())
        : path.startsWith(prefix);
  }

  /// Replaces only this source's episode paths, preserving every other source
  /// and all user-owned data. Also reconciles titles removed from this root.
  Future<List<Anime>> reconcileScan(
    String folder,
    Map<String, List<String>> grouped, {
    Set<String> unclassified = const {},
  }) => db.writeTxn(() async {
    final root = normalizeRoot(folder);
    final records = await db.animes.where().findAll();
    final remaining = Map<String, List<String>>.from(grouped);
    final affected = <Anime>[];
    for (final anime in records) {
      final key = anime.scanTitle ?? anime.title;
      final found = remaining[key];
      final belongs =
          anime.sourceFolders.contains(root) ||
          (anime.folderPath != null &&
              normalizeRoot(anime.folderPath!) == root) ||
          anime.episodePaths.any((path) => _under(path, root));
      if (found == null && !belongs) continue;
      remaining.remove(key);
      final scanTitle = anime.scanTitle ?? key;
      final sourceFolders = {
        ...anime.sourceFolders,
        if (anime.folderPath != null) normalizeRoot(anime.folderPath!),
        root,
      }.toList();
      final folderPath = anime.folderPath ?? root;
      final episodePaths = {
        ...anime.episodePaths.where(
          (path) => unclassified.contains(path) || !_under(path, root),
        ),
        ...?found,
      }.toList();
      const listEquality = ListEquality<String>();
      const setEquality = SetEquality<String>();
      final episodesUnchanged =
          anime.episodePaths.length == episodePaths.length &&
          setEquality.equals(anime.episodePaths.toSet(), episodePaths.toSet());
      if (anime.scanTitle != scanTitle ||
          anime.folderPath != folderPath ||
          !listEquality.equals(anime.sourceFolders, sourceFolders) ||
          !episodesUnchanged) {
        anime.scanTitle = scanTitle;
        anime.sourceFolders = sourceFolders;
        anime.folderPath = folderPath;
        if (!episodesUnchanged) anime.episodePaths = episodePaths;
        await db.animes.put(anime);
      }
      affected.add(anime);
    }
    final usedTitles = <String>{for (final anime in records) anime.title};
    for (final entry in remaining.entries) {
      // A manual rename can make an existing display title collide with a
      // newly scanned parsed title while their scan identities are different.
      // Keep both records and give the new one a stable disambiguated title;
      // rescans still match it through scanTitle.
      var title = entry.key;
      if (usedTitles.contains(title)) {
        var suffix = 2;
        do {
          title = '${entry.key} ($suffix)';
          suffix++;
        } while (usedTitles.contains(title));
      }
      usedTitles.add(title);
      final anime = Anime()
        ..title = title
        ..scanTitle = entry.key
        ..folderPath = root
        ..sourceFolders = [root]
        ..episodePaths = entry.value;
      await db.animes.put(anime);
      affected.add(anime);
    }
    return affected;
  });
}
