import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../repositories/anime_repository.dart';
import 'anime_filename_parser.dart';
import 'android_documents.dart';
import 'shikimori_service.dart';

class ScanResult {
  const ScanResult({
    this.titles = 0,
    this.files = 0,
    this.warnings = const [],
    this.cancelled = false,
  });
  final int titles;
  final int files;
  final List<String> warnings;
  final bool cancelled;
}

typedef MetadataLookup = Future<Map<String, String>?> Function(String title);
typedef DirectoryScanWorker = void Function((String, SendPort));
typedef AndroidScanGroupWorker = Future<Map<String, List<String>>> Function(
  List<Map<String, String>> files,
);

Future<Map<String, List<String>>> _groupAndroidFilesInIsolate(
  List<Map<String, String>> files,
) => Isolate.run(() => _groupAndroidFiles(files));

Map<String, List<String>> _groupAndroidFiles(List<Map<String, String>> files) {
  final grouped = <String, List<String>>{};
  for (final file in files) {
    final title = AnimeFilenameParser.parseTitle(file['name']!);
    if (title.isNotEmpty) {
      grouped.putIfAbsent(title, () => []).add(file['uri']!);
    }
  }
  return grouped;
}

class FileDiscoveryService {
  FileDiscoveryService(
    this._repository, {
    MetadataLookup? metadataLookup,
    DirectoryScanWorker? scanWorker,
    AndroidScanGroupWorker? androidScanWorker,
    this.scanTimeout = const Duration(minutes: 2),
  }) : _lookup = metadataLookup ?? ShikimoriService().fetchAnimeDetails,
       _scanWorker = scanWorker ?? _runScan,
       _androidScanWorker = androidScanWorker ?? _groupAndroidFilesInIsolate;
  final AnimeRepository _repository;
  final MetadataLookup _lookup;
  final DirectoryScanWorker _scanWorker;
  final AndroidScanGroupWorker _androidScanWorker;
  final Duration scanTimeout;

  Future<ScanResult> scanAndGroupFiles(
    String folderPath, {
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) async {
    final root = AnimeRepository.normalizeRoot(folderPath);
    if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
    if (Platform.isAndroid && !AndroidDocuments.isDocumentUri(root)) {
      throw const FileSystemException(
        'Select this folder again to grant Android document access',
      );
    }
    final Map<String, List<String>>? grouped;
    if (AndroidDocuments.isDocumentUri(root)) {
      final files = await AndroidDocuments.scan(root).timeout(scanTimeout);
      if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
      grouped = await _androidScanWorker(files).timeout(scanTimeout);
    } else {
      grouped = await _scan(root, cancellation);
    }
    if (grouped == null) return const ScanResult(cancelled: true);
    if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
    // Import local media before any network request. Progress and notes are
    // preserved by transactional field updates in the repository.
    final affected = await _repository.reconcileScan(root, grouped);
    final warnings = <String>[];
    for (final anime in affected) {
      if (isCancelled?.call() == true) {
        return ScanResult(
          titles: grouped.length,
          files: grouped.values.fold(0, (n, paths) => n + paths.length),
          warnings: warnings,
          cancelled: true,
        );
      }
      if (anime.isHidden ||
          anime.episodePaths.isEmpty ||
          anime.shikimoriId != null) {
        continue;
      }
      try {
        final metadata = await _lookup(anime.scanTitle ?? anime.title)
            .timeout(const Duration(seconds: 18));
        if (isCancelled?.call() == true) break;
        if (metadata == null) {
          warnings.add(anime.title);
        } else {
          await _repository.updateMetadata(
            anime.id,
            coverUrl: metadata['coverUrl'],
            description: metadata['description'],
            shikimoriId: int.tryParse(metadata['shikimoriId'] ?? ''),
          );
        }
      } catch (_) {
        warnings.add(anime.title);
      }
    }
    return ScanResult(
      titles: grouped.length,
      files: grouped.values.fold(0, (n, paths) => n + paths.length),
      warnings: warnings,
      cancelled: isCancelled?.call() == true,
    );
  }

  Future<Map<String, List<String>>?> _scan(
    String root,
    Future<void>? cancellation,
  ) async {
    final results = ReceivePort();
    final errors = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _scanWorker,
        (root, results.sendPort),
        onError: errors.sendPort,
        errorsAreFatal: true,
      );
      final result = results.first.then<Map<String, List<String>>?>((message) {
        final data = message as List<Object?>;
        if (data[0] == false) {
          Error.throwWithStackTrace(
            data[1] as Object,
            StackTrace.fromString(data[2] as String),
          );
        }
        return (data[1] as Map).cast<String, List<String>>();
      });
      final failed = errors.first.then<Map<String, List<String>>?>((message) {
        final data = message as List;
        Error.throwWithStackTrace(
          RemoteError(data[0].toString(), data[1].toString()),
          StackTrace.fromString(data[1].toString()),
        );
      });
      return await Future.any<Map<String, List<String>>?>([
        result,
        failed,
        if (cancellation != null) cancellation.then((_) => null),
      ]).timeout(scanTimeout);
    } finally {
      isolate?.kill(priority: Isolate.immediate);
      results.close();
      errors.close();
    }
  }

  static void _runScan((String, SendPort) request) {
    try {
      request.$2.send([true, _scanDirectory(request.$1)]);
    } catch (error, stack) {
      request.$2.send([false, error, stack.toString()]);
    }
  }

  static Map<String, List<String>> _scanDirectory(String root) {
    final directory = Directory(root);
    if (!directory.existsSync()) {
      throw FileSystemException('Library folder is unavailable', root);
    }
    final grouped = <String, List<String>>{};
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File ||
          !RegExp(
            r'\.(mkv|mp4|avi)$',
            caseSensitive: false,
          ).hasMatch(entity.path)) {
        continue;
      }
      final title = AnimeFilenameParser.parseTitle(
        entity.uri.pathSegments.last,
      );
      if (title.isNotEmpty) {
        grouped.putIfAbsent(title, () => []).add(entity.path);
      }
    }
    return grouped;
  }
}
