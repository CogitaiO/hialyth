import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/logging/log_bindings.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(AppLog.resetForTests);

  test(
    'global hooks preserve errors, stacks and the previous handler decision',
    () async {
      final dispatcher = PlatformDispatcher.instance;
      final originalFlutter = FlutterError.onError;
      final originalPlatform = dispatcher.onError;
      final error = StateError('failed');
      final stack = StackTrace.current;
      final details = FlutterErrorDetails(exception: error, stack: stack);
      final seen = <Object>[];
      var handled = false;
      FlutterError.onError = seen.add;
      dispatcher.onError = (error, stack) {
        seen.addAll([error, stack]);
        return handled;
      };
      final hooks = LogBindings();
      try {
        FlutterError.onError!(details);
        expect(dispatcher.onError!(error, stack), isFalse);
        handled = true;
        expect(dispatcher.onError!(error, stack), isTrue);
        expect(seen, [details, error, stack, error, stack]);
        await AppLog.flush();
        expect(AppLog.recent.map((r) => r.event), [
          'app.flutter.error',
          'app.platform.error',
          'app.platform.error',
        ]);
      } finally {
        hooks.dispose();
        FlutterError.onError = originalFlutter;
        dispatcher.onError = originalPlatform;
      }
    },
  );

  test(
    'without an existing platform handler logging leaves fallback enabled',
    () {
      final dispatcher = PlatformDispatcher.instance;
      final original = dispatcher.onError;
      dispatcher.onError = null;
      final hooks = LogBindings();
      try {
        expect(
          dispatcher.onError!(StateError('test'), StackTrace.current),
          isFalse,
        );
      } finally {
        hooks.dispose();
        dispatcher.onError = original;
      }
    },
  );

  test('suspending flushes without closing the active session', () async {
    final adapter = _FlushCounter();
    await initLogger(fileLogging: false, extraSinks: [adapter]);
    final hooks = LogBindings();
    try {
      for (final state in [
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
      await Future<void>.delayed(Duration.zero);
      expect(adapter.count, 2);
      AppLog.info('still live', event: 'test.after.detach');
      await AppLog.flush();
      expect(adapter.records.single.message, 'still live');
    } finally {
      hooks.dispose();
    }
  });
}

class _FlushCounter extends MemoryRingSink {
  int count = 0;
  @override
  void flush() => count++;
}
