import 'dart:async';

import 'logger.dart';
import 'operation.dart';

/// Serializes optimistic preference writes and rolls back only to the last
/// confirmed value when the latest desired value is rejected.
class PersistedValue<T> {
  PersistedValue({
    required T initial,
    required this.write,
    required this.publish,
    required this.isAlive,
    this.onFailure,
    bool Function(T a, T b)? equals,
  }) : _confirmed = initial,
       _desired = initial,
       _equals = equals ?? _defaultEquals;

  static bool _defaultEquals<T>(T a, T b) => a == b;

  T _confirmed;
  T _desired;
  final Future<bool> Function(T value) write;
  final void Function(T value) publish;
  final bool Function() isAlive;
  final void Function(Object error, StackTrace stack)? onFailure;
  final bool Function(T a, T b) _equals;
  Future<void>? _draining;
  bool _disposed = false;
  int _sequence = 0;
  final List<({int sequence, Completer<bool> result})> _waiters = [];

  bool get isPersisted => _equals(_desired, _confirmed);

  Future<bool> set(T value) {
    if (_disposed) return Future.value(false);
    if (_equals(_desired, value)) {
      return Future.value(_equals(_desired, _confirmed));
    }
    _desired = value;
    final sequence = ++_sequence;
    final result = Completer<bool>();
    _waiters.add((sequence: sequence, result: result));
    if (isAlive()) publish(value);
    _draining ??= _drain();
    return result.future;
  }

  void _resolveWaiters(int upTo, bool result) {
    final remaining = <({int sequence, Completer<bool> result})>[];
    for (final waiter in _waiters) {
      if (waiter.sequence <= upTo) {
        if (!waiter.result.isCompleted) waiter.result.complete(result);
      } else {
        remaining.add(waiter);
      }
    }
    _waiters
      ..clear()
      ..addAll(remaining);
  }

  Future<void> _drain() async {
    try {
      while (!_equals(_desired, _confirmed)) {
        if (_disposed || !isAlive()) {
          _desired = _confirmed;
          _resolveWaiters(_sequence, false);
          break;
        }
        final target = _desired;
        final targetSequence = _sequence;
        var saved = false;
        Object? error;
        StackTrace? stack;
        Future<bool>? pending;
        Future<void>? tracked;
        try {
          pending = Future<bool>.sync(() => write(target));
          tracked = pending.then<void>((_) {}, onError: (_) {});
          _pendingPreferenceWrites.add(tracked);
          saved = await pending;
        } catch (caught, caughtStack) {
          error = caught;
          stack = caughtStack;
        } finally {
          if (tracked != null) _pendingPreferenceWrites.remove(tracked);
        }
        if (saved) {
          _confirmed = target;
          _resolveWaiters(targetSequence, true);
          continue;
        }
        error ??= const WriteRejected();
        stack ??= StackTrace.current;
        onFailure?.call(error, stack);
        _resolveWaiters(targetSequence, false);
        if (_equals(_desired, target)) {
          _desired = _confirmed;
          if (isAlive()) publish(_confirmed);
          break;
        }
        // A newer desired value owns the state; persist it next.
      }
    } finally {
      _draining = null;
      final settled = _equals(_desired, _confirmed);
      if (!_disposed && isAlive() && !settled) {
        _draining = _drain();
      } else {
        // Any waiter still queued (for example a revert to the already
        // confirmed value while an earlier write was failing) settles here.
        _resolveWaiters(_sequence, settled && !_disposed);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _resolveWaiters(_sequence, false);
  }
}

final Set<Future<void>> _pendingPreferenceWrites = {};

/// Waits until writes started through [PersistedValue] have settled so a
/// destructive preference reset cannot race an earlier in-flight write.
Future<void> waitForPendingPreferenceWrites() async {
  while (_pendingPreferenceWrites.isNotEmpty) {
    await Future.wait(_pendingPreferenceWrites.toList());
  }
}

/// Safe local diagnostic for rejected settings/preferences writes.
void logPreferenceWriteFailure(
  Object error,
  StackTrace stack, {
  required String source,
  required String stage,
}) {
  final failure = OperationFailure(
    OperationAttempt('settings'),
    stage,
    error,
    stack,
  );
  AppLog.error(
    'Setting could not be saved.',
    event: 'settings.write.failed',
    source: source,
    data: failure.fields,
    error: error,
    stackTrace: stack,
  );
}
