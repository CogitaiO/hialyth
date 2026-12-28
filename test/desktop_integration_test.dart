import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const windowManager = MethodChannel('window_manager');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late bool failEnsure;
  late bool failWait;
  late bool failShow;
  late bool failFocus;

  setUp(() async {
    await AppLog.resetForTests();
    await initLogger(fileLogging: false);
    calls = [];
    failEnsure = false;
    failWait = false;
    failShow = false;
    failFocus = false;
    messenger.setMockMethodCallHandler(windowManager, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'ensureInitialized':
          if (failEnsure) {
            throw PlatformException(code: 'unavailable');
          }
          return null;
        case 'waitUntilReadyToShow':
          if (failWait) {
            throw PlatformException(code: 'unavailable');
          }
          return null;
        case 'isFullScreen':
        case 'isMaximized':
        case 'isMinimized':
          return false;
        case 'getBounds':
          return {'x': 0.0, 'y': 0.0, 'width': 1280.0, 'height': 720.0};
        case 'show':
          if (failShow) {
            throw PlatformException(code: 'unavailable');
          }
          return null;
        case 'focus':
          if (failFocus) {
            throw PlatformException(code: 'unavailable');
          }
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(windowManager, null);
    await AppLog.resetForTests();
  });

  test(
    'desktop window initialization failure is isolated and logged',
    () async {
      failEnsure = true;
      await initializeDesktopIntegration(showcaseMode: true);

      expect(calls, ['ensureInitialized']);
      await AppLog.flush();
      expect(
        AppLog.recent.map((record) => record.event),
        contains('desktop.window.init.failed'),
      );
    },
  );

  test('desktop window setup rejection is caught and logged', () async {
    failWait = true;
    await initializeDesktopIntegration(showcaseMode: true);

    expect(calls, contains('waitUntilReadyToShow'));
    await pumpEventQueue();
    expect(calls, containsAllInOrder(['show', 'focus']));
    await AppLog.flush();
    expect(
      AppLog.recent.map((record) => record.event),
      contains('desktop.window.setup.failed'),
    );
  });

  test('rejected window show and focus futures stay owned', () async {
    failShow = true;
    await initializeDesktopIntegration(showcaseMode: true);
    await pumpEventQueue();
    await AppLog.flush();
    expect(
      AppLog.recent.map((record) => record.event),
      contains('desktop.window.show.failed'),
    );
    expect(
      AppLog.recent.map((record) => record.event),
      isNot(contains('desktop.window.focus.failed')),
    );

    failShow = false;
    failFocus = true;
    calls.clear();
    await initializeDesktopIntegration(showcaseMode: true);
    await pumpEventQueue();
    await AppLog.flush();
    expect(calls, containsAllInOrder(['show', 'focus']));
    expect(
      AppLog.recent.where(
        (record) => record.event == 'desktop.window.focus.failed',
      ),
      hasLength(1),
    );
  });

  test(
    'failed Discord bridge initialization does not block the window',
    () async {
      await initializeDesktopIntegration(
        initializeDiscord: () async => throw StateError('Discord unavailable'),
      );
      await pumpEventQueue();

      expect(calls, containsAllInOrder(['ensureInitialized', 'show', 'focus']));
      await AppLog.flush();
      final events = AppLog.recent.map((record) => record.event);
      expect(events, contains('discord.init.failed'));
      expect(events, isNot(contains('desktop.window.init.failed')));
    },
  );

  test('showcase mode skips the Discord bridge', () async {
    var discordCalls = 0;
    await initializeDesktopIntegration(
      showcaseMode: true,
      initializeDiscord: () async {
        discordCalls++;
      },
    );
    await pumpEventQueue();

    expect(discordCalls, 0);
    expect(calls, containsAllInOrder(['ensureInitialized', 'show', 'focus']));
  });
}
