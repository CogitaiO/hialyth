import 'dart:convert';
import 'dart:io';

import 'log_record.dart';
import 'log_sink.dart';

class JsonlFileSink extends LogSink {
  JsonlFileSink._(this._handle, this.previousSessionPath);

  final RandomAccessFile _handle;
  final String? previousSessionPath;
  static final _owned = RegExp(r'^hialyth-\d{8}-\d{6}(?:-\d+)?\.jsonl$');

  static Future<JsonlFileSink> open(Directory documents, DateTime now) async {
    final separator = Platform.pathSeparator;
    final dir = Directory('${documents.path}${separator}HialythLogs');
    if (await FileSystemEntity.isLink(dir.path)) {
      throw const FileSystemException('Refusing to rotate a linked directory');
    }
    await dir.create(recursive: true);
    final old = <File>[];
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is File && _owned.hasMatch(entry.uri.pathSegments.last)) {
        old.add(entry);
      }
    }
    // Compare stems: the unsuffixed file is the earliest in its second.
    String stem(File f) => f.path.substring(0, f.path.length - '.jsonl'.length);
    old.sort((a, b) => stem(b).compareTo(stem(a)));

    // Keep session order across clock/timezone rollback. Only the filename
    // uses this logical clock; records retain their real offset timestamps.
    String stampOf(DateTime time) => time
        .toIso8601String()
        .substring(0, 19)
        .replaceAll(RegExp('[-:]'), '')
        .replaceFirst('T', '-');
    var stamp = stampOf(now.toLocal());
    if (old.isNotEmpty) {
      final last = old.first.uri.pathSegments.last.substring(8, 23);
      if (stamp.compareTo(last) <= 0) {
        final time = DateTime.tryParse(
          '${last.substring(0, 8)}T${last.substring(9)}Z',
        );
        if (time != null && time.year < 9999) {
          stamp = stampOf(time.add(const Duration(seconds: 1)));
        }
      }
    }
    final prefix = '${dir.path}${separator}hialyth-$stamp';
    late File file;
    // Two launches in the same second must never truncate the first session.
    for (var n = 0; ; n++) {
      final suffix = n == 0 ? '' : '-${n.toString().padLeft(3, '0')}';
      file = File('$prefix$suffix.jsonl');
      try {
        await file.create(exclusive: true);
        break;
      } on PathExistsException {
        if (n >= 999) rethrow;
        continue;
      }
    }
    for (final expired in old.skip(9)) {
      await expired.delete();
    }
    return JsonlFileSink._(
      await file.open(mode: FileMode.append),
      old.firstOrNull?.path,
    );
  }

  @override
  Future<void> write(LogRecord record) async {
    await _handle.writeString('${jsonEncode(record.toJson())}\n');
    if (record.level == LogLevel.error || record.level == LogLevel.warning) {
      await flush();
    }
  }

  @override
  Future<void> flush() async => _handle.flush();

  @override
  Future<void> close() => _handle.close();
}
