import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostic_report.dart';
import '../core/logger.dart';
import 'library_provider.dart';
import 'manga_provider.dart';
import 'repositories_provider.dart';
import 'scan_provider.dart';
import 'settings_provider.dart';

const _channel = MethodChannel('hialyth/diagnostics');

/// Take a snapshot only while the user is preparing a report. Never watch
/// live log or library updates: the ZIP must match the reviewed contents.
final diagnosticReportProvider = FutureProvider.autoDispose
    .family<DiagnosticReport, bool>((ref, includePrevious) async {
      try {
        final settings = ref.read(settingsProvider);
        final animeFolders = ref.read(savedFoldersProvider);
        final mangaFolders = ref.read(mangaFoldersProvider);
        final animeScan = ref.read(scanProvider);
        final mangaScan = ref.read(mangaScanProvider);
        final summary = <String, Object>{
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
            summary,
            'animeTitles',
            'episodes',
            () async => loadedAnime ?? await anime.getAllAnimes(),
            (item) => item.episodePaths.length,
          ),
          _counts(
            summary,
            'mangaTitles',
            'chapters',
            () async => loadedManga ?? await manga.getAllMangas(),
            (item) => item.chapters.length,
          ),
          AppLog.flush().timeout(const Duration(seconds: 2), onTimeout: () {}),
        ]);
        final environment = await _channel
            .invokeMapMethod<Object?, Object?>('environment')
            .timeout(const Duration(seconds: 3));
        return await DiagnosticReport.create(
          environment: environment ?? const {},
          summary: summary,
          current: AppLog.recent.map((record) => record.toJson()).toList(),
          previousPath: includePrevious ? AppLog.previousSessionPath : null,
        );
      } catch (error, stack) {
        AppLog.error(
          'Could not create diagnostic report',
          event: 'diagnostics.create.failed',
          source: 'diagnostics',
          error: error,
          stackTrace: stack,
        );
        rethrow;
      }
    });

Future<void> _counts<T>(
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
      data: {'counter': titles},
      error: error,
      stackTrace: stack,
    );
  }
}

/// Completion means Android opened its chooser, not that anyone received it.
Future<void> shareDiagnosticReport(DiagnosticReport report) => _channel
    .invokeMethod<void>('share', {'id': report.id, 'bytes': report.bytes});
