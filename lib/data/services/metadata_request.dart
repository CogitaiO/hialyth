import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/logger.dart';
import '../../core/operation.dart';
import 'metadata_source.dart';

enum MetadataReason {
  empty,
  ambiguous,
  cancelled,
  offline,
  timeout,
  rateLimited,
  remoteFailure,
  invalidResponse,
  writeRejected,
  coverUnavailable,
  unknown,
}

class MetadataFailure implements Exception {
  const MetadataFailure(
    this.reason, {
    this.retryAfter,
    this.provider,
    this.stage,
    this.cause,
  });

  final MetadataReason reason;
  final Duration? retryAfter;
  final String? provider;
  final String? stage;
  // Kept at the local boundary, never included in user copy or report data.
  final Object? cause;
}

MetadataFailure metadataFailure(Object error) => switch (error) {
  MetadataFailure() => error,
  MetadataRateLimit(:final delay) => MetadataFailure(
    MetadataReason.rateLimited,
    retryAfter: delay,
  ),
  MetadataHttpFailure() => const MetadataFailure(MetadataReason.remoteFailure),
  TimeoutException() => const MetadataFailure(MetadataReason.timeout),
  SocketException() ||
  http.ClientException() => const MetadataFailure(MetadataReason.offline),
  FormatException() ||
  TypeError() => const MetadataFailure(MetadataReason.invalidResponse),
  WriteRejected() => const MetadataFailure(MetadataReason.writeRejected),
  _ => const MetadataFailure(MetadataReason.unknown),
};

void reportMetadataIssue(String provider, String stage, MetadataReason reason) {
  if (reason == MetadataReason.cancelled) return;
  AppLog.warning(
    'Optional metadata unavailable.',
    event: 'metadata.lookup.issue',
    source: 'metadata',
    data: {'provider': provider, 'stage': stage, 'reason': reason.name},
  );
}

Future<T> saveMetadata<T>(String provider, Future<T> Function() write) async {
  try {
    final result = await write();
    if (result == null || result == false) throw const WriteRejected();
    return result;
  } on MetadataFailure {
    rethrow;
  } catch (error, stack) {
    reportMetadataIssue(provider, 'apply', MetadataReason.writeRejected);
    Error.throwWithStackTrace(
      MetadataFailure(
        MetadataReason.writeRejected,
        provider: provider,
        stage: 'apply',
        cause: error,
      ),
      stack,
    );
  }
}

/// One budget includes time in the provider queue, search and details.
/// Only reads may race cancellation: a started write must be acknowledged.
class MetadataRequest {
  MetadataRequest({
    this.isCancelled,
    this.budget = const Duration(seconds: 18),
  });

  final bool Function()? isCancelled;
  final Duration budget;
  final _elapsed = Stopwatch()..start();
  final _cancelled = Completer<void>();
  bool _expired = false;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  void check() {
    if (_cancelled.isCompleted || isCancelled?.call() == true) {
      cancel();
      throw const MetadataFailure(MetadataReason.cancelled);
    }
    if (_expired || _elapsed.elapsed >= budget) {
      throw const MetadataFailure(MetadataReason.timeout);
    }
  }

  Future<T> read<T>(Future<T> Function() action) async {
    check();
    final result =
        await Future.any<T>([
          Future.sync(action),
          _cancelled.future.then<T>(
            (_) => throw const MetadataFailure(MetadataReason.cancelled),
          ),
        ]).timeout(
          budget - _elapsed.elapsed,
          onTimeout: () {
            _expired = true;
            throw const MetadataFailure(MetadataReason.timeout);
          },
        );
    check();
    return result;
  }

  Future<T> _run<T>(
    MetadataSource source,
    String stage,
    Future<T> Function(MetadataSource) action,
  ) async {
    try {
      return await read(
        () => source is PacedMetadataSource
            ? source.dispatch(this, action)
            : action(source),
      );
    } catch (error, stack) {
      final failure = metadataFailure(error);
      reportMetadataIssue(source.id, stage, failure.reason);
      Error.throwWithStackTrace(
        MetadataFailure(
          failure.reason,
          retryAfter: failure.retryAfter,
          provider: source.id,
          stage: stage,
          cause: error,
        ),
        stack,
      );
    }
  }

  Future<List<MetadataCandidate>> search(
    MetadataSource source,
    MetadataKind kind,
    String query,
  ) => _run(source, 'search', (site) async {
    final results = await site.search(kind, query);
    if (results.any(
      (item) =>
          item.source != site.id ||
          item.externalId.trim().isEmpty ||
          item.title.trim().isEmpty,
    )) {
      throw const FormatException();
    }
    return results;
  });

  Future<MetadataDetails> details(
    MetadataSource source,
    MetadataKind kind,
    String id,
  ) => _run(source, 'details', (site) async {
    final item = await site.fetchDetails(kind, id);
    if (item == null ||
        item.source != site.id ||
        item.externalId != id ||
        item.title.trim().isEmpty) {
      throw const FormatException();
    }
    return item;
  });

  Future<MetadataDetails?> match(
    MetadataSource source,
    MetadataKind kind,
    String title, {
    Iterable<String> aliases = const [],
  }) async {
    if (normalizeMetadataTitle(title).isEmpty) return null;
    final results = await search(source, kind, title);
    if (results.isEmpty) return null;
    final exact = exactMetadataMatches(results, [title, ...aliases]);
    if (exact.length != 1) {
      throw const MetadataFailure(MetadataReason.ambiguous);
    }
    return details(source, kind, exact.single.externalId);
  }
}

/// Serializes actual HTTP requests, even if a caller stops waiting. A quota
/// response rejects queued work immediately without scheduling a retry burst.
class PacedMetadataSource implements MetadataSource {
  PacedMetadataSource(this.source, int perMinute)
    : interval = Duration(milliseconds: (60000 / perMinute).ceil());
  final MetadataSource source;
  final Duration interval;
  Future<void> _tail = Future.value();
  final _clock = Stopwatch()..start();
  Duration _next = Duration.zero;
  Duration _cooldown = Duration.zero;

  @override
  String get id => source.id;
  @override
  String get displayName => source.displayName;

  Future<T> dispatch<T>(
    MetadataRequest request,
    Future<T> Function(MetadataSource) action,
  ) {
    final result = _tail.then((_) async {
      request.check();
      final remaining = _cooldown - _clock.elapsed;
      if (remaining > Duration.zero) throw MetadataRateLimit(remaining);
      final wait = _next - _clock.elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      request.check();
      try {
        return await action(source);
      } on MetadataRateLimit catch (error) {
        _cooldown = _clock.elapsed + error.delay;
        rethrow;
      } finally {
        _next = _clock.elapsed + interval;
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<List<MetadataCandidate>> search(MetadataKind kind, String query) =>
      MetadataRequest().search(this, kind, query);
  @override
  Future<MetadataDetails?> fetchDetails(MetadataKind kind, String externalId) =>
      MetadataRequest().details(this, kind, externalId);
}
