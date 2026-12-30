import 'dart:async';

import 'package:flutter/services.dart';

/// SAF wire contract. The picker owns acquisition of persisted tree grants.
/// Tree scans batch children and metadata in one call per library root.
abstract final class DocumentAccess {
  static const _channel = MethodChannel('hialyth/android_documents');

  static bool isDocumentUri(String value) =>
      Uri.tryParse(value)?.scheme == 'content';

  static int _sequence = 0;
  static const scanLimit = Duration(minutes: 2);
  static const probeLimit = Duration(seconds: 5);

  static Future<void> _cancel(int id) async {
    try {
      await _channel
          .invokeMethod<void>('cancel', {'requestId': id})
          .timeout(const Duration(seconds: 1));
    } catch (_) {
      // The native deadline also covers a detached channel.
    }
  }

  /// Cancellation asks the provider to stop. Scans wait for acknowledgement
  /// or expiry; a caller abandoning a read may detach without committing it.
  static Future<T?> _request<T>(
    String method,
    String uri,
    Duration limit, {
    Map<String, Object> arguments = const {},
    int? requestId,
    Future<void>? cancellation,
    bool Function()? isCancelled,
  }) async {
    final id = requestId ?? ++_sequence;
    const stopped = Object();
    final cancelled = Completer<Object>();
    var pending = true;
    Timer? timer;
    void stop() {
      if (!pending) return;
      pending = false;
      unawaited(_cancel(id));
      if (!cancelled.isCompleted) cancelled.complete(stopped);
    }

    if (isCancelled?.call() == true) throw PlatformException(code: 'cancelled');
    if (cancellation != null) {
      unawaited(cancellation.then((_) => stop()));
    }
    if (isCancelled != null) {
      timer = Timer.periodic(const Duration(milliseconds: 150), (t) {
        if (isCancelled()) {
          t.cancel();
          stop();
        }
      });
    }
    try {
      final value =
          await Future.any<Object?>([
            _channel.invokeMethod<T>(method, {
              'uri': uri,
              ...arguments,
              'requestId': id,
              'timeoutMs': limit.inMilliseconds,
            }),
            cancelled.future,
          ]).timeout(
            limit,
            onTimeout: () {
              stop();
              throw TimeoutException(method, limit);
            },
          );
      if (identical(value, stopped)) {
        throw PlatformException(code: 'cancelled');
      }
      return value as T?;
    } finally {
      pending = false;
      timer?.cancel();
    }
  }

  static Future<Map> scanTree(
    String uri, {
    bool videosOnly = false,
    Duration timeout = scanLimit,
    Future<void>? cancellation,
    bool Function()? isCancelled,
  }) async {
    final result = await _request<Object>(
      videosOnly ? 'scan' : 'scanTree',
      uri,
      timeout,
      cancellation: cancellation,
      isCancelled: isCancelled,
    );
    if (result is! Map ||
        result['complete'] != true ||
        result['entries'] is! List) {
      throw PlatformException(code: 'incomplete');
    }
    return result;
  }

  static Future<Object?> probe(
    String uri, {
    Duration timeout = probeLimit,
    Future<void>? cancellation,
  }) => _request<Object>('exists', uri, timeout, cancellation: cancellation);

  static Future<List> scanRelease(
    String video, {
    required Duration timeout,
    Future<void>? cancellation,
  }) async {
    final result = await _request<Map>(
      'scanRelease',
      video,
      timeout,
      cancellation: cancellation,
    );
    if (result case {'complete': true, 'entries': final List entries}) {
      return entries;
    }
    throw PlatformException(code: 'incomplete');
  }

  /// mpv borrows this descriptor until the file stops. Close by request ID,
  /// never by the descriptor number (which Android may already have reused).
  static Future<({int id, int fd})> openTrack(
    String uri, {
    Future<void>? cancellation,
  }) async {
    final id = ++_sequence;
    try {
      final fd = await _request<int>(
        'openTrack',
        uri,
        const Duration(seconds: 2),
        requestId: id,
        cancellation: cancellation,
      );
      if (fd == null || fd < 0) throw PlatformException(code: 'unavailable');
      return (id: id, fd: fd);
    } catch (_) {
      await closeTrack(id);
      rethrow;
    }
  }

  static Future<void> closeTrack(int id) async {
    try {
      await _channel
          .invokeMethod<void>('closeTrack', {'requestId': id})
          .timeout(const Duration(seconds: 1));
    } on Exception {
      // The service closes outstanding descriptors when the channel detaches.
    }
  }

  static Future<bool> checkPermission(String tree) async =>
      await _channel.invokeMethod<bool>('checkPermission', {'uri': tree}) ??
      false;

  /// Explicit only: removing a folder from one library must never revoke
  /// another library's read access to the same tree.
  static Future<void> releasePermission(String tree) =>
      _channel.invokeMethod<void>('releasePermission', {'uri': tree});

  static Future<Uint8List?> readBytes(
    String uri, {
    bool Function()? isCancelled,
  }) => _request<Uint8List>(
    'readBytes',
    uri,
    const Duration(seconds: 30),
    isCancelled: isCancelled,
  );

  static Future<String?> materialize(
    String uri, {
    required String cacheKey,
    required bool overwrite,
    bool Function()? isCancelled,
  }) => _request<String>(
    'materialize',
    uri,
    scanLimit,
    isCancelled: isCancelled,
    arguments: {'cacheKey': cacheKey, 'overwrite': overwrite},
  );

  static Future<void> setCachePins(List<String> keys) =>
      _channel.invokeMethod<void>('setCachePins', {'keys': keys});

  static Future<void> trimCache() => _channel.invokeMethod<void>('trimCache');

  /// Deletes all materialized archive/page copies from the app cache. User
  /// media on the selected storage is never touched.
  static Future<void> clearCache() => _channel.invokeMethod<void>('clearCache');
}
