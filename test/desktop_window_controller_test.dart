import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/providers/player/desktop_window_controller.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as fakes;

class _FakeDesktopWindow implements DesktopWindowController {
  _FakeDesktopWindow({this.isDesktop = true});

  @override
  final bool isDesktop;
  bool fullScreen = false;
  bool exitFullScreenResult = false;
  int fullscreenToggles = 0;
  int fullscreenExits = 0;
  int enterPiPCount = 0;
  int exitPiPCount = 0;
  int restoreCount = 0;
  bool stateUpdatedBeforeResize = false;

  @override
  Future<void> toggleFullscreen() async {
    fullscreenToggles++;
    fullScreen = !fullScreen;
  }

  @override
  Future<bool> exitFullScreenIfActive() async {
    fullscreenExits++;
    return exitFullScreenResult;
  }

  @override
  Future<void> enterPiP({required void Function() onPiPChanged}) async {
    enterPiPCount++;
    onPiPChanged();
  }

  @override
  Future<void> exitPiP() async {
    exitPiPCount++;
  }

  @override
  Future<void> restoreAfterPiP() async {
    restoreCount++;
  }
}

Future<PlayerNotifier> _notifier(
  SharedPreferences prefs,
  DesktopWindowController window,
) async => PlayerNotifier(
  fakes.Repository(),
  prefs,
  engine: fakes.Backend(),
  discordService: fakes.Presence(),
  desktopWindow: window,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({'pref_discord': false}));

  test(
    'PiP and fullscreen are delegated to the desktop window controller',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final window = _FakeDesktopWindow();
      final notifier = await _notifier(prefs, window);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });

      await notifier.togglePiP();
      expect(window.enterPiPCount, 1);
      expect(notifier.state.isPiP, isTrue);
      await notifier.togglePiP();
      expect(window.exitPiPCount, 1);
      expect(notifier.state.isPiP, isFalse);

      await notifier.toggleFullscreen();
      expect(window.fullscreenToggles, 1);
      window.exitFullScreenResult = true;
      expect(await notifier.exitFullScreenIfActive(), isTrue);
      expect(window.fullscreenExits, 1);
    },
  );

  test('dispose restores window bounds when closing while in PiP', () async {
    final prefs = await SharedPreferences.getInstance();
    final window = _FakeDesktopWindow();
    final notifier = await _notifier(prefs, window);
    await notifier.togglePiP();
    expect(notifier.state.isPiP, isTrue);

    notifier.dispose();
    await pumpEventQueue();
    expect(window.restoreCount, 1);
  });

  test('non-desktop sessions never touch desktop window operations', () async {
    final prefs = await SharedPreferences.getInstance();
    final window = _FakeDesktopWindow(isDesktop: false);
    final notifier = await _notifier(prefs, window);
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });

    await notifier.togglePiP();
    await notifier.toggleFullscreen();
    expect(await notifier.exitFullScreenIfActive(), isFalse);
    expect(notifier.state.isPiP, isFalse);
    expect(window.enterPiPCount, 0);
    expect(window.fullscreenToggles, 0);
  });

  test('real controller is inert on non-desktop platforms', () async {
    final calls = <String>[];
    const channel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = WindowManagerDesktopWindowController(isDesktop: false);
    await controller.toggleFullscreen();
    expect(await controller.exitFullScreenIfActive(), isFalse);
    var changed = false;
    await controller.enterPiP(onPiPChanged: () => changed = true);
    await controller.exitPiP();
    await controller.restoreAfterPiP();
    expect(calls, isEmpty);
    expect(changed, isFalse);
  });

  test(
    'real controller routes fullscreen through window_manager on desktop',
    () async {
      final calls = <MethodCall>[];
      var fullScreen = false;
      const channel = MethodChannel('window_manager');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'isFullScreen':
            return fullScreen;
          case 'setFullScreen':
            fullScreen = (call.arguments as Map)['isFullScreen'] as bool;
            return null;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final controller = WindowManagerDesktopWindowController(isDesktop: true);
      await controller.toggleFullscreen();
      expect(fullScreen, isTrue);
      expect(await controller.exitFullScreenIfActive(), isTrue);
      expect(fullScreen, isFalse);
      expect(await controller.exitFullScreenIfActive(), isFalse);
      expect(
        calls.where((call) => call.method == 'setFullScreen'),
        hasLength(2),
      );
    },
  );
}
