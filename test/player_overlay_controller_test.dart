import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/providers/player/player_overlay_controller.dart';
import 'package:nekaido_pre/providers/player/player_state.dart';

class _ManualTimer implements Timer {
  _ManualTimer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) return;
    _active = false;
    callback();
  }
}

class _ManualTimers {
  final timers = <_ManualTimer>[];

  Timer create(Duration duration, void Function() callback) {
    final timer = _ManualTimer(duration, callback);
    timers.add(timer);
    return timer;
  }

  void fireLatest() => timers.last.fire();
}

void main() {
  late PlayerUiState ui;
  late bool playing;
  late _ManualTimers timers;
  late PlayerOverlayController controller;

  setUp(() {
    ui = const PlayerUiState();
    playing = true;
    timers = _ManualTimers();
    controller = PlayerOverlayController(
      readState: () => ui,
      writeState: (value) => ui = value,
      isPlaying: () => playing,
      timerFactory: timers.create,
    );
  });

  tearDown(() => controller.dispose());

  test('controls auto-hide after the delay only while playing', () {
    controller.show();
    expect(ui.isUiVisible, isTrue);
    expect(timers.timers, hasLength(1));
    timers.fireLatest();
    expect(ui.isUiVisible, isFalse);

    controller.show();
    playing = false;
    controller.notifyPlayingChanged(false);
    expect(timers.timers.last.isActive, isFalse);
    playing = true;
    controller.notifyPlayingChanged(true);
    timers.fireLatest();
    expect(ui.isUiVisible, isFalse);
  });

  test('open menus and continuous interactions suppress auto-hide', () {
    controller.show();
    controller.beginInteraction();
    controller.beginInteraction();
    expect(controller.activeInteractions, 2);
    expect(timers.timers.last.isActive, isFalse);

    // Re-showing controls while a menu is open must not arm the timer.
    controller.show();
    expect(timers.timers.last.isActive, isFalse);

    controller.endInteraction();
    expect(controller.activeInteractions, 1);
    expect(timers.timers.last.isActive, isFalse);

    controller.endInteraction();
    expect(controller.activeInteractions, 0);
    expect(timers.timers.last.isActive, isTrue);
    timers.fireLatest();
    expect(ui.isUiVisible, isFalse);
  });

  test('sidebar keeps controls visible while open and hides after closing', () {
    controller.show();
    controller.toggleSidebar();
    expect(ui.isSidebarOpen, isTrue);
    expect(ui.isUiVisible, isTrue);
    expect(timers.timers.last.isActive, isFalse);

    controller.toggleSidebar();
    expect(ui.isSidebarOpen, isFalse);
    expect(timers.timers.last.isActive, isTrue);
    timers.fireLatest();
    expect(ui.isUiVisible, isFalse);
  });

  test('toggle visibility hides immediately and cancels the timer', () {
    controller.show();
    controller.toggleVisibility();
    expect(ui.isUiVisible, isFalse);
    expect(timers.timers.last.isActive, isFalse);

    controller.toggleVisibility();
    expect(ui.isUiVisible, isTrue);
    expect(timers.timers.last.isActive, isTrue);
  });

  test('scrub state is cleared when a seek commits', () {
    controller.setScrubPosition(const Duration(seconds: 12));
    expect(ui.scrubPosition, const Duration(seconds: 12));
    controller.clearScrubPosition();
    expect(ui.scrubPosition, isNull);
  });

  test('dispose cancels timers and ignores later interactions', () {
    controller.show();
    final timer = timers.timers.single;
    controller.dispose();
    expect(timer.isActive, isFalse);
    expect(controller.isDisposed, isTrue);

    controller.show();
    controller.beginInteraction();
    controller.toggleSidebar();
    controller.setScrubPosition(const Duration(seconds: 5));
    expect(ui.isUiVisible, isTrue);
    expect(ui.isSidebarOpen, isFalse);
    expect(ui.scrubPosition, isNull);
    expect(controller.activeInteractions, 0);
  });
}
