import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

enum FailureReason {
  accessDenied,
  unavailable,
  unsupported,
  timeout,
  invalidResponse,
  writeRejected,
  unknown,
}

/// Never derive an absence or a permission decision from exception text.
/// Only an authoritative probe can confirm a missing document.
FailureReason failureReason(Object error) => switch (error) {
  PathAccessException() => FailureReason.accessDenied,
  TimeoutException() => FailureReason.timeout,
  FormatException() => FailureReason.invalidResponse,
  MissingPluginException() || UnsupportedError() => FailureReason.unsupported,
  PlatformException(code: 'unavailable') => FailureReason.unavailable,
  PlatformException(code: 'timeout') => FailureReason.timeout,
  PlatformException(code: 'storage_failed') => FailureReason.writeRejected,
  WriteRejected() => FailureReason.writeRejected,
  _ => FailureReason.unknown,
};

class WriteRejected implements Exception {
  const WriteRejected();
}

/// IDs stay local. Reports replace both ends of a retry link with aliases.
final class OperationAttempt {
  OperationAttempt(this.operation, {OperationAttempt? retryOf})
    : parentId = retryOf?.id;

  static int _sequence = 0;
  final String id = '${DateTime.now().microsecondsSinceEpoch}-${++_sequence}';
  final String? parentId;
  final String operation;

  Map<String, Object> get fields => {
    'operationId': id,
    'parentOperationId': ?parentId,
    'operation': operation,
  };
}

sealed class OperationOutcome<T> {
  const OperationOutcome();
}

final class Applied<T> extends OperationOutcome<T> {
  const Applied(this.value);
  final T value;
}

final class Cancelled<T> extends OperationOutcome<T> {
  const Cancelled();
}

/// A partial result carries only acknowledged work. Consumers must decide
/// which remaining steps can safely be retried.
final class Partial<T> extends OperationOutcome<T> {
  const Partial(this.committed, this.failure);
  final T committed;
  final OperationFailure failure;
}

final class OperationFailure extends OperationOutcome<Never> {
  OperationFailure(
    this.attempt,
    this.stage,
    this.cause,
    this.stack, {
    FailureReason? reason,
  }) : reason = reason ?? failureReason(cause);

  final OperationAttempt attempt;
  final String stage;
  final FailureReason reason;
  final Object cause;
  final StackTrace stack;

  Map<String, Object> get fields => {
    ...attempt.fields,
    'stage': stage,
    'reason': reason.name,
  };
}
