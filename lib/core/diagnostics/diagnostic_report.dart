import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'event_projection.dart';

/// The preview and share action use the same immutable, sanitized snapshot.
/// Only the ZIP crosses the platform channel. No raw log is copied to cache.
final class DiagnosticReport {
  DiagnosticReport._(
    this.id,
    this.files,
    this.bytes,
    this.eventCount,
    this.previousIncluded,
    this.incomplete,
  );

  final String id;
  final Map<String, String> files;
  final Uint8List bytes;
  final int eventCount;
  final bool previousIncluded;
  final bool incomplete;

  static Future<DiagnosticReport> create({
    required Map<Object?, Object?> environment,
    required Map<String, Object> summary,
    required List<Map<String, Object?>> current,
    String? previousPath,
    bool previousRequested = false,
    bool historyTruncated = false,
    bool flushPending = false,
    bool environmentUnavailable = false,
    bool summaryPartial = false,
  }) => Isolate.run(() async {
    final random = Random.secure();
    final id = List.generate(
      6,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final projection = EventProjection();
    final recent = projection.project(
      current.skip(max(0, current.length - 200)),
    );
    final history = previousPath == null
        ? null
        : await _previous(previousPath)
              .timeout(const Duration(seconds: 3), onTimeout: () => null);
    final previous = projection.project(history?.records ?? const []);
    final previousPartial =
        history != null &&
        (history.partial || previous.length < history.records.length);
    final currentPartial = historyTruncated || recent.length < current.length;
    final count = recent.length + previous.length;
    final all = [...previous, ...recent];
    const pretty = JsonEncoder.withIndent('  ');
    String json(Object value) => '${pretty.convert(value)}\n';
    String lines(List<Map> events) =>
        events.map((e) => '${jsonEncode(e)}\n').join();
    final files = <String, String>{
      'report.json': json({
        'schema': 1,
        'reportId': id,
        'events': count,
        'errors': all.where((e) => e['level'] == 'error').length,
        'warnings': all.where((e) => e['level'] == 'warning').length,
        'currentPartial': currentPartial,
        'flushPending': flushPending,
        'environmentUnavailable': environmentUnavailable,
        'summaryPartial': summaryPartial,
        if (previousPartial) 'previousPartial': true,
        'previous': previousPath == null && !previousRequested
            ? 'excluded'
            : previous.isEmpty
            ? 'unavailable'
            : 'included',
      }),
      'environment.json': json(_environment(environment, summary)),
      'library-summary.json': json({
        for (final key in const [
          'animeFolders',
          'mangaFolders',
          'documentFolders',
          'animeTitles',
          'mangaTitles',
          'episodes',
          'chapters',
          'animeScanCompleted',
          'animeScanTotal',
          'animeScanWarnings',
          'animeScanErrors',
          'mangaScanWarnings',
        ])
          if (summary[key] case final int value when value >= 0) key: value,
        for (final key in const [
          'animeScanRunning',
          'mangaScanRunning',
          'mangaScanFailed',
        ])
          if (summary[key] case final bool value) key: value,
      }),
      'performance.json': json({
        for (final event in [
          'app.startup.completed',
          'frame.metrics.sampled',
          'manga.scan.timings',
        ])
          if (recent.where((row) => row['event'] == event).lastOrNull?['data']
              case final Map data)
            event: data,
      }),
      'logs/current.jsonl': lines(recent),
      if (previous.isNotEmpty) 'logs/previous.jsonl': lines(previous),
    };
    final archive = Archive();
    for (final entry in files.entries) {
      archive.addFile(ArchiveFile.bytes(entry.key, utf8.encode(entry.value)));
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
    if (bytes.length > 1024 * 1024) {
      throw StateError('Report size limit exceeded');
    }
    return DiagnosticReport._(
      id,
      Map.unmodifiable(files),
      bytes.asUnmodifiableView(),
      count,
      previous.isNotEmpty,
      currentPartial ||
          previousPartial ||
          flushPending ||
          environmentUnavailable ||
          summaryPartial,
    );
  });
}

Map<String, Object> _environment(
  Map<Object?, Object?> native,
  Map<String, Object> summary,
) {
  final version = native['version'];
  final model = native['model'];
  final abi = native['abi'];
  return {
    'platform': 'android',
    if (version is String &&
        RegExp(r'^\d+\.\d+\.\d+([-+][a-zA-Z0-9.]+)?$').hasMatch(version))
      'version': version,
    if (model is String &&
        RegExp(r'^[A-Za-z0-9 ._()+-]{1,64}$').hasMatch(model))
      'model': model,
    if (abi is String &&
        const {'arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'}.contains(abi))
      'abi': abi,
    for (final key in const ['build', 'sdk'])
      if (native[key] case final int value when value > 0) key: value,
    for (final key in const [
      'hardwareAcceleration',
      'autoSkip',
      'reduceMotion',
      'reduceTransparency',
    ])
      if (summary[key] case final bool value) key: value,
  };
}

/// Never scan the whole log directory or read unbounded files. Ignore a torn
/// final write or a partial first record when taking a suffix.
Future<({List<Map> records, bool partial})?> _previous(String path) async {
  final file = File(path);
  try {
    if (await FileSystemEntity.isLink(file.parent.path) ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      return null;
    }
    final reader = await file.open();
    try {
      const limit = 512 * 1024;
      final length = await reader.length();
      if (length > limit) await reader.setPosition(length - limit);
      final text = utf8.decode(await reader.read(limit), allowMalformed: true);
      final lines = text.split('\n');
      final torn = lines.removeLast().isNotEmpty;
      if (length > limit && lines.isNotEmpty) lines.removeAt(0);
      final records = <Map>[];
      for (final line in lines.reversed.take(200)) {
        try {
          final record = jsonDecode(line);
          if (record is Map && record['schema'] == 1) records.add(record);
        } on FormatException {
          continue;
        }
      }
      return (
        records: records.reversed.toList(),
        partial: torn || length > limit || records.length < lines.length,
      );
    } finally {
      await reader.close();
    }
  } on FileSystemException {
    return null;
  }
}
