import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import 'app_log.dart';

/// Installed once after binding initialization, including across startup retry.
class LogBindings {
  LogBindings() {
    final previousFlutter = FlutterError.onError;
    final dispatcher = PlatformDispatcher.instance;
    final previousPlatform = dispatcher.onError;
    FlutterError.onError = (details) {
      AppLog.error(
        'Critical UI error',
        event: 'app.flutter.error',
        error: details.exception,
        stackTrace: details.stack,
      );
      (previousFlutter ?? FlutterError.presentError)(details);
    };
    dispatcher.onError = (error, stack) {
      AppLog.error(
        'Unhandled asynchronous error',
        event: 'app.platform.error',
        error: error,
        stackTrace: stack,
      );
      return previousPlatform?.call(error, stack) ?? false;
    };
    final listener = AppLifecycleListener(onPause: _flush, onDetach: _flush);
    dispose = () {
      listener.dispose();
      FlutterError.onError = previousFlutter;
      dispatcher.onError = previousPlatform;
    };
  }

  late final VoidCallback dispose;

  // Detach may be followed by a new view in the same process.
  static void _flush() {
    unawaited(
      AppLog.flush().timeout(const Duration(seconds: 2), onTimeout: () {}),
    );
  }
}
