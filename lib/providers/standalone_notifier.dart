import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Base for notifiers that can also be constructed directly in unit tests.
///
/// When [build] runs, [attach] connects the instance to Riverpod's element and
/// all state reads/writes go through [Notifier.state]. Instances constructed
/// directly in tests keep the same public [state] and [mounted] behavior
/// without requiring a [ProviderContainer].
abstract class StandaloneNotifier<T> extends Notifier<T> {
  bool _attached = false;
  bool _detachedAlive = false;
  late T _lastState;

  @override
  T get state => _attached ? super.state : _lastState;

  @override
  set state(T value) {
    if (!_attached && !_detachedAlive) {
      throw StateError('Notifier is disposed');
    }
    _lastState = value;
    if (_attached) {
      super.state = value;
    }
  }

  /// Whether this notifier can still read and write state.
  bool get mounted => _attached ? ref.mounted : _detachedAlive;

  /// Last state written through [state], safe to read during provider disposal
  /// when Riverpod no longer allows accessing the element.
  @protected
  T get latestState => _lastState;

  @protected
  void initDetached(T initial) {
    _attached = false;
    _detachedAlive = true;
    _lastState = initial;
  }

  /// Connects this instance to its provider element and returns [Notifier.build]'s
  /// initial state.
  @protected
  T attach(T initial) {
    _lastState = initial;
    _attached = true;
    return initial;
  }

  @protected
  void markDetachedDisposed() {
    _detachedAlive = false;
  }
}
