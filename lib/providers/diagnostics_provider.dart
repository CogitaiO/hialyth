import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostic_report.dart';
import '../core/logger.dart';
import '../core/operation.dart';
import 'library_provider.dart';
import 'manga_provider.dart';
import 'repositories_provider.dart';
import 'scan_provider.dart';
import 'settings_provider.dart';

const _channel = MethodChannel('hialyth/diagnostics');

/// Startup recovery has no library, preferences or scan providers.
final startupReportProvider = FutureProvider.autoDispose
    .family<DiagnosticReport, bool>(
      (ref, previous) =>
          _snapshot(OperationAttempt('diagnostics'), {}, previous),
    );

/// Take a snapshot only while the user is preparing a report. Never watch
/// live log or library updates: the ZIP must match the reviewed contents.
final diagnosticReportProvider = FutureProvider.autoDispose
    .family<DiagnosticReport, bool>((ref, includePrevious) async {
      final attempt = OperationAttempt('diagnostics');
      Map<String, Object> summary;
      try {
        final settings = ref.read(settingsProvider);
        final animeFolders = ref.read(savedFoldersProvider);
        final mangaFolders = ref.read(mangaFoldersProvider);
        final animeScan = ref.read(scanProvider);
        final mangaScan = ref.read(mangaScanProvider);
        summary = <String, Object>{
          'hardwareAcceleration': settings.hardwareAccelerationEnabled,
          'autoSkip': settings.autoSkipEnabled,
          'reduceMotion': settings.reduceMotion,
          'reduceTransparency': settings.reduceTransparency,
          'animeFolders': animeFolders.length,
          'mangaFolders': mangaFolders.length,
          'documentFolders': [
            ...animeFolders,
            ...mangaFolders,
          ].where((folder) => folder.startsWith('content://')).length,
          'animeScanRunning': animeScan.running,
          'animeScanCompleted': animeScan.completed,
          'animeScanTotal': animeScan.total,
          'animeScanWarnings': animeScan.warnings,
          'animeScanErrors': animeScan.errors.length,
          'mangaScanRunning': mangaScan.running,
          'mangaScanWarnings': mangaScan.warnings.length,
          'mangaScanFailed': mangaScan.error != null,
        };
        final anime = ref.read(animeRepoProvider);
        final manga = ref.read(mangaRepoProvider);
        final loadedAnime = ref.read(libraryProvider.exists)
            ? ref.read(libraryProvider).value
            : null;
        final loadedManga = ref.read(mangaLibraryProvider.exists)
            ? ref.read(mangaLibraryProvider).value
            : null;
        await Future.wait([
          _counts(
            attempt,
            summary,
            'animeTitles',
            'episodes',
            () async => loadedAnime ?? await anime.getAllAnimes(),
            (item) => item.episodePaths.length,
          ),
          _counts(
            attempt,
            summary,
            'mangaTitles',
            'chapters',
            () async => loadedManga ?? await manga.getAllMangas(),
            (item) => item.chapters.length,
          ),
        ]);
      } catch (error, stack) {
        _logFailure(attempt, 'summary', error, stack);
        summary = {};
      }
      return _snapshot(
        attempt,
        summary,
        includePrevious,
        summaryPartial:
            !summary.containsKey('episodes') ||
            !summary.containsKey('chapters'),
      );
    });

void _logFailure(
  OperationAttempt attempt,
  String stage,
  Object error,
  StackTrace stack,
) {
  final failure = OperationFailure(attempt, stage, error, stack);
  AppLog.warning(
    'Diagnostic data unavailable',
    event: 'diagnostics.$stage.failed',
    source: 'diagnostics',
    data: failure.fields,
    error: error,
    stackTrace: stack,
  );
}

Future<DiagnosticReport> _snapshot(
  OperationAttempt attempt,
  Map<String, Object> summary,
  bool previous, {
  bool summaryPartial = false,
}) async {
  Map<Object?, Object?>? environment;
  try {
    environment = await _channel
        .invokeMapMethod<Object?, Object?>('environment')
        .timeout(const Duration(seconds: 3));
    if (environment == null) throw const FormatException('Missing environment');
  } catch (error, stack) {
    _logFailure(attempt, 'environment', error, stack);
  }
  var pending = false;
  try {
    await AppLog.flush().timeout(const Duration(seconds: 2));
  } catch (error, stack) {
    pending = true;
    _logFailure(attempt, 'flush', error, stack);
  }
  try {
    return await DiagnosticReport.create(
      environment: environment ?? const {},
      environmentUnavailable: environment == null,
      summary: summary,
      summaryPartial: summaryPartial,
      current: AppLog.recent.map((record) => record.toJson()).toList(),
      previousPath: previous ? AppLog.previousSessionPath : null,
      previousRequested: previous,
      historyTruncated: AppLog.historyTruncated,
      flushPending: pending,
    );
  } catch (error, stack) {
    AppLog.error(
      'Could not create diagnostic report',
      event: 'diagnostics.create.failed',
      source: 'diagnostics',
      data: OperationFailure(attempt, 'create', error, stack).fields,
      error: error,
      stackTrace: stack,
    );
    rethrow;
  }
}

Future<void> _counts<T>(
  OperationAttempt attempt,
  Map<String, Object> output,
  String titles,
  String entries,
  Future<List<T>> Function() load,
  int Function(T) count,
) async {
  try {
    final items = await load().timeout(const Duration(seconds: 3));
    output[titles] = items.length;
    output[entries] = items.fold<int>(0, (total, item) => total + count(item));
  } catch (error, stack) {
    // Missing counts mean unavailable, not an empty library. A broken storage
    // backend should not prevent the user reporting that failure.
    AppLog.warning(
      'Library counts unavailable',
      event: 'diagnostics.counts.failed',
      source: 'diagnostics',
      data: {
        ...OperationFailure(attempt, 'counts', error, stack).fields,
        'counter': titles,
      },
      error: error,
      stackTrace: stack,
    );
  }
}

/// Completion means Android opened its chooser, not that anyone received it.
Future<void> shareDiagnosticReport(DiagnosticReport report) => _channel
    .invokeMethod<void>('share', {'id': report.id, 'bytes': report.bytes})
    .timeout(const Duration(seconds: 15));
