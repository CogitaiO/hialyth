import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../repositories/anime_repository.dart';
import 'anime_filename_parser.dart';
import 'android_documents.dart';
import 'direct_storage.dart';
import 'metadata_request.dart';
import 'metadata_source.dart';
import 'shikimori_service.dart';

class ScanResult {
  const ScanResult({
    this.titles = 0,
    this.files = 0,
    this.unclassified = 0,
    this.metadataIssues = const {},
    this.warnings = const [],
    this.cancelled = false,
    this.committed = false,
    this.metadataAttempted = 0,
    this.metadataCompleted = 0,
  });
  final int titles;
  final int files;
  final int unclassified;
  final Map<MetadataReason, int> metadataIssues;
  final List<String> warnings;

  /// True when cancellation stopped the scan at any phase. Check [committed]
  /// and [enrichmentCancelled] to tell pre-commit from post-commit stopping.
  final bool cancelled;

  /// True once the local library transaction acknowledged the imported rows.
  /// Enrichment may still be cancelled or fail after this point.
  final bool committed;
  final int metadataAttempted;
  final int metadataCompleted;

  /// Cancellation after the local import finished but while optional metadata
  /// enrichment was still running.
  bool get enrichmentCancelled => cancelled && committed;
}

typedef MetadataLookup = Future<MetadataDetails?> Function(
  String title,
  MetadataRequest request,
);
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
    final title = AnimeFilenameParser.legacyScanTitle(file['name']!);
    grouped.putIfAbsent(title, () => []).add(file['uri']!);
  }
  return grouped;
}

class FileDiscoveryService {
  FileDiscoveryService(
    this._repository, {
    MetadataLookup? metadataLookup,
    DirectoryScanWorker? scanWorker,
    AndroidScanGroupWorker? androidScanWorker,
    this.directStorage = const DirectStorage(),
    this.scanTimeout = const Duration(minutes: 2),
  }) : _lookup = metadataLookup ?? _defaultLookup(),
       _scanWorker = scanWorker ?? _runScan,
       _androidScanWorker = androidScanWorker ?? _groupAndroidFilesInIsolate;
  final AnimeRepository _repository;
  final MetadataLookup _lookup;
  final DirectoryScanWorker _scanWorker;
  final AndroidScanGroupWorker _androidScanWorker;
  final DirectStorage directStorage;
  final Duration scanTimeout;

  static MetadataLookup _defaultLookup() {
    final source = PacedMetadataSource(ShikimoriService(), 90);
    return (title, request) => request.match(source, MetadataKind.anime, title);
  }

  Future<ScanResult> scanAndGroupFiles(
    String folderPath, {
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) async {
    final root = AnimeRepository.normalizeRoot(folderPath);
    if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
    final Map<String, List<String>>? grouped;
    if (AndroidDocuments.isDocumentUri(root)) {
      final files = await AndroidDocuments.scan(
        root,
        timeout: scanTimeout,
        cancellation: cancellation,
      );
      if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
      grouped = await _androidScanWorker(files).timeout(scanTimeout);
    } else {
      await directStorage.requireRoot(root);
      if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
      grouped = await _scan(root, cancellation);
      // Android can hide files on permission loss, even without an I/O error.
      if (grouped != null) await directStorage.requireRoot(root);
    }
    if (grouped == null) return const ScanResult(cancelled: true);
    if (isCancelled?.call() == true) return const ScanResult(cancelled: true);
    // Import local media before any network request. Progress and notes are
    // preserved by transactional field updates in the repository.
    final unclassified = grouped[''] ?? const <String>[];
    final titles = {...grouped}..remove('');
    MetadataRequest? active;
    var stopped = false;
    cancellation?.then((_) {
      stopped = true;
      active?.cancel();
    });
    bool cancelled() => stopped || isCancelled?.call() == true;
    final affected = await _repository.reconcileScan(
      root,
      titles,
      unclassified: unclassified.toSet(),
    );
    final warnings = <String>[];
    final issues = <MetadataReason, int>{};
    var metadataAttempted = 0;
    var metadataCompleted = 0;
    for (final anime in affected) {
      if (cancelled()) break;
      if (anime.isHidden ||
          anime.episodePaths.isEmpty ||
          anime.hasMetadata ||
          !titles.containsKey(anime.scanTitle ?? anime.title)) {
        continue;
      }
      metadataAttempted++;
      try {
        final title = anime.scanTitle ?? anime.title;
        if (!RegExp(r'\p{L}', unicode: true).hasMatch(title)) {
          throw const MetadataFailure(MetadataReason.ambiguous);
        }
        final request = active = MetadataRequest(isCancelled: cancelled);
        final metadata = await request.read(() => _lookup(title, request));
        if (cancelled()) break;
        if (metadata == null) {
          throw const MetadataFailure(MetadataReason.empty);
        }
        await saveMetadata(
          metadata.source,
          () => _repository.applyMetadata(
            anime.id,
            metadata,
            expected: anime,
            onlyIfMissing: true,
          ),
        );
        metadataCompleted++;
      } catch (error) {
        final reason = metadataFailure(error).reason;
        if (cancelled() || reason == MetadataReason.cancelled) break;
        issues.update(reason, (n) => n + 1, ifAbsent: () => 1);
        warnings.add(anime.title);
      } finally {
        active = null;
      }
    }
    return ScanResult(
      titles: titles.length,
      files: titles.values.fold(0, (n, paths) => n + paths.length),
      unclassified: unclassified.length,
      metadataIssues: issues,
      warnings: warnings,
      cancelled: cancelled(),
      committed: true,
      metadataAttempted: metadataAttempted,
      metadataCompleted: metadataCompleted,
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
      final title = AnimeFilenameParser.legacyScanTitle(
        entity.uri.pathSegments.last,
      );
      grouped.putIfAbsent(title, () => []).add(entity.path);
    }
    return grouped;
  }
}
