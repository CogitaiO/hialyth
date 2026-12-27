import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

enum FailureReason {
  missing,
  incomplete,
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
  PathNotFoundException() => FailureReason.missing,
  PathAccessException() => FailureReason.accessDenied,
  TimeoutException() => FailureReason.timeout,
  FormatException() => FailureReason.invalidResponse,
  MissingPluginException() || UnsupportedError() => FailureReason.unsupported,
  PlatformException(code: 'unavailable') => FailureReason.unavailable,
  PlatformException(code: 'timeout') => FailureReason.timeout,
  PlatformException(code: 'missing') => FailureReason.missing,
  PlatformException(code: 'storage_failed') => FailureReason.writeRejected,
  PlatformException(code: 'write_rejected') => FailureReason.writeRejected,
  PlatformException(code: 'access_denied') => FailureReason.accessDenied,
  PlatformException(code: 'incomplete') => FailureReason.incomplete,
  PlatformException(code: 'invalid_uri') => FailureReason.invalidResponse,
  PlatformException(code: 'document_access') => FailureReason.unavailable,
  ClassifiedFailure(:final reason) => reason,
  WriteRejected() => FailureReason.writeRejected,
  _ => FailureReason.unknown,
};

abstract interface class ClassifiedFailure {
  FailureReason get reason;
}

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

/// The requested state already matched the confirmed state.
final class Unchanged<T> extends OperationOutcome<T> {
  const Unchanged(this.value);
  final T value;
}

final class Cancelled<T> extends OperationOutcome<T> {
  const Cancelled();
}

extension OperationOutcomeStatus<T> on OperationOutcome<T> {
  bool get isSuccess => this is Applied<T> || this is Unchanged<T>;
}

/// A partial result carries only acknowledged work. Consumers must decide
/// which remaining steps can safely be retried.
final class Partial<T> extends OperationOutcome<T> {
  const Partial(this.committed, this.failure);
  final T committed;
  final OperationFailure failure;
}

final class OperationFailure extends OperationOutcome<Never>
    implements ClassifiedFailure {
  OperationFailure(
    this.attempt,
    this.stage,
    this.cause,
    this.stack, {
    FailureReason? reason,
  }) : reason = reason ?? failureReason(cause);

  final OperationAttempt attempt;
  final String stage;
  @override
  final FailureReason reason;
  final Object cause;
  final StackTrace stack;

  Map<String, Object> get fields => {
    ...attempt.fields,
    'stage': stage,
    'reason': reason.name,
  };
}
