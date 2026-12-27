import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/logger.dart';

/// Platform boundary for desktop-only window behaviour (fullscreen and PiP).
///
/// Playback and overlay code depend on this interface instead of importing
/// `window_manager` directly, which keeps mobile sessions free of desktop
/// window calls and lets tests inject deterministic behaviour.
abstract interface class DesktopWindowController {
  /// Whether desktop window operations are available on this platform.
  bool get isDesktop;

  /// Toggles native fullscreen, if supported.
  Future<void> toggleFullscreen();

  /// Exits fullscreen if active and reports whether it did.
  Future<bool> exitFullScreenIfActive();

  /// Enters picture-in-picture mode, calling [onPiPChanged] before resizing so
  /// the UI can rebuild for the smaller layout.
  Future<void> enterPiP({required void Function() onPiPChanged});

  /// Restores the window geometry saved by [enterPiP].
  Future<void> exitPiP();

  /// Restores safe window bounds after player teardown while still in PiP.
  Future<void> restoreAfterPiP();
}

/// Real desktop implementation backed by `window_manager`.
class WindowManagerDesktopWindowController implements DesktopWindowController {
  WindowManagerDesktopWindowController({bool? isDesktop})
    : isDesktop = isDesktop ?? _isDesktopPlatform();

  @override
  final bool isDesktop;

  bool _wasFullScreen = false;
  bool _wasMaximized = false;
  Size _previousSize = const Size(1280, 720);
  Offset _previousPosition = Offset.zero;

  static bool _isDesktopPlatform() =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  Future<void> toggleFullscreen() async {
    if (!isDesktop) return;
    try {
      final isFull = await windowManager.isFullScreen();
      await windowManager.setFullScreen(!isFull);
    } catch (error, stack) {
      AppLog.error(
        'Failed to toggle fullscreen.',
        event: 'desktop.fullscreen.toggle.failed',
        source: 'desktop_window_controller',
        error: error,
        stackTrace: stack,
      );
    }
  }

  @override
  Future<bool> exitFullScreenIfActive() async {
    if (!isDesktop) return false;
    try {
      if (!await windowManager.isFullScreen()) return false;
      await windowManager.setFullScreen(false);
      return true;
    } catch (error, stack) {
      AppLog.error(
        'Failed to exit fullscreen.',
        event: 'desktop.fullscreen.exit.failed',
        source: 'desktop_window_controller',
        error: error,
        stackTrace: stack,
      );
      return false;
    }
  }

  @override
  Future<void> enterPiP({required void Function() onPiPChanged}) async {
    if (!isDesktop) return;
    _wasFullScreen = await windowManager.isFullScreen();
    _wasMaximized = await windowManager.isMaximized();
    _previousSize = await windowManager.getSize();
    _previousPosition = await windowManager.getPosition();

    if (_wasFullScreen) {
      await windowManager.setFullScreen(false);
    }

    // Update the UI before resizing to avoid RenderFlex errors.
    onPiPChanged();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await windowManager.setAlwaysOnTop(true);
    // Allow resizing the PiP window down to 320x180.
    await windowManager.setMinimumSize(const Size(320, 180));
    await windowManager.setSize(const Size(400, 225));
    await windowManager.setAlignment(Alignment.bottomRight);
  }

  @override
  Future<void> exitPiP() async {
    if (!isDesktop) return;
    await windowManager.setAlwaysOnTop(false);
    // Restore the default minimum window size.
    await windowManager.setMinimumSize(const Size(840, 560));

    if (_wasFullScreen) {
      await windowManager.setFullScreen(true);
    } else if (_wasMaximized) {
      await windowManager.maximize();
    } else {
      await windowManager.setSize(_previousSize);
      await windowManager.setPosition(_previousPosition);
    }
  }

  @override
  Future<void> restoreAfterPiP() async {
    if (!isDesktop) return;
    try {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setMinimumSize(const Size(840, 560));
      await windowManager.setSize(_previousSize);
      await windowManager.setPosition(_previousPosition);
    } catch (error, stack) {
      AppLog.error(
        'Failed to restore window after picture-in-picture.',
        event: 'desktop.window.restore.failed',
        source: 'desktop_window_controller',
        error: error,
        stackTrace: stack,
      );
    }
  }
}
