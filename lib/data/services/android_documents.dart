import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../utils/media_label_formatter.dart';
import 'direct_storage.dart';
import 'document_access.dart';

class AndroidDocuments {
  static bool isDocumentUri(String value) =>
      DocumentAccess.isDocumentUri(value);

  static Future<List<Map<String, String>>> scan(
    String uri, {
    Duration timeout = DocumentAccess.scanLimit,
    Future<void>? cancellation,
  }) async {
    final result = await DocumentAccess.scanTree(
      uri,
      videosOnly: true,
      timeout: timeout,
      cancellation: cancellation,
    );
    final files = <Map<String, String>>[];
    for (final item in result['entries'] as List) {
      if (item case {'name': final String name, 'uri': final String location}
          when name.trim().isNotEmpty && isDocumentUri(location)) {
        files.add({'name': name, 'uri': location});
      } else {
        throw PlatformException(code: 'incomplete');
      }
    }
    return files;
  }

  /// Only a verified absence can disable playback as missing. A legacy false
  /// response, null cursor or generic exception does not prove absence.
  static Future<OperationOutcome<void>> probe(
    String path, {
    Duration timeout = DocumentAccess.probeLimit,
    Future<void>? cancellation,
    OperationAttempt? retryOf,
    bool logFailure = true,
    DirectStorage directStorage = const DirectStorage(),
  }) async {
    final attempt = OperationAttempt('probe', retryOf: retryOf);
    OperationFailure? failure;
    try {
      final remote = isDocumentUri(path);
      final result = await Future.any<Object?>([
        if (remote)
          DocumentAccess.probe(
            path,
            timeout: timeout,
            cancellation: cancellation,
          )
        else
          _openLocal(path, directStorage),
        if (cancellation != null)
          cancellation.then((_) => const Cancelled<void>()),
      ]);
      if (result is Cancelled<void>) return result;
      if (result == true || result == 'available') {
        if (retryOf != null) {
          AppLog.info(
            'Document available again',
            event: 'storage.probe.recovered',
            data: attempt.fields,
          );
        }
        return const Applied<void>(null);
      }
      final missing = result == 'missing';
      failure = OperationFailure(
        attempt,
        'probe',
        StateError(missing ? 'Document missing' : 'Document unavailable'),
        StackTrace.current,
        reason: missing ? FailureReason.missing : FailureReason.unavailable,
      );
    } catch (error, stack) {
      if (error is PlatformException && error.code == 'cancelled') {
        return const Cancelled<void>();
      }
      failure = OperationFailure(
        attempt,
        'probe',
        error,
        stack,
        reason: error is PathNotFoundException && !isDocumentUri(path)
            ? FailureReason.missing
            : failureReason(error),
      );
    }
    if (logFailure) {
      AppLog.warning(
        'Document check failed',
        event: 'storage.probe.failed',
        data: failure.fields,
        error: failure.cause,
        stackTrace: failure.stack,
      );
    }
    return failure;
  }

  static Future<bool> _openLocal(String path, DirectStorage storage) async {
    final file = File(path);
    try {
      final handle = await file.open();
      await handle.close();
      return true;
    } on PathNotFoundException {
      if (!storage.isAndroid) rethrow;
      // Android can report ENOENT after a grant is revoked or a removable
      // volume disappears. Only a readable parent can confirm deletion.
      if (await storage.status() != 'granted') {
        throw PlatformException(code: 'access_denied');
      }
      try {
        final present = await file.parent
            .list(followLinks: false)
            .any((entry) => entry.path == path)
            .timeout(DocumentAccess.probeLimit);
        if (present) return false;
      } on FileSystemException {
        return false;
      }
      if (await storage.status() != 'granted') {
        throw PlatformException(code: 'access_denied');
      }
      rethrow;
    }
  }

  static String displayName(String path) =>
      MediaLabelFormatter.displayName(path);
}
