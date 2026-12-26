import 'dart:async';

import 'player_state.dart';

/// Creates the timer used for the player's auto-hide delay.
///
/// Tests can inject a deterministic timer without waiting on wall-clock time.
typedef OverlayTimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

Timer _defaultOverlayTimer(Duration duration, void Function() callback) =>
    Timer(duration, callback);

/// Owns overlay visibility, the auto-hide timer, continuous-interaction
/// tracking, scrub position and sidebar state for the player UI.
///
/// The controller has no dependency on playback engines, databases, widgets or
/// timers owned by the playback session. [PlayerUiState] stays in the
/// immutable player state so the UI has one source of truth; the controller
/// only applies transitions through [readState] and [writeState]. Call
/// [dispose] when the owning session is torn down.
class PlayerOverlayController {
  PlayerOverlayController({
    required this.readState,
    required this.writeState,
    required this.isPlaying,
    this.hideDelay = const Duration(seconds: 3),
    this.timerFactory = _defaultOverlayTimer,
  });

  final PlayerUiState Function() readState;
  final void Function(PlayerUiState state) writeState;
  final bool Function() isPlaying;
  final Duration hideDelay;
  final OverlayTimerFactory timerFactory;

  Timer? _hideTimer;
  int _activeInteractions = 0;
  bool _disposed = false;

  PlayerUiState get state => readState();
  int get activeInteractions => _activeInteractions;
  bool get isDisposed => _disposed;

  /// Shows controls and restarts the auto-hide delay. An active continuous
  /// interaction (for example an open menu or a dragged timeline) overrides
  /// the delay until [endInteraction] balances it.
  void show() {
    if (_disposed) return;
    final current = state;
    if (!current.isUiVisible) {
      writeState(current.copyWith(isUiVisible: true));
    }
    _scheduleHide();
  }

  /// Toggles control visibility. Hiding cancels the pending auto-hide timer.
  void toggleVisibility() {
    if (_disposed) return;
    final current = state;
    final visible = !current.isUiVisible;
    writeState(current.copyWith(isUiVisible: visible));
    if (visible) {
      _scheduleHide();
    } else {
      _cancelHide();
    }
  }

  /// Marks the start of a continuous interaction such as an open menu or a
  /// timeline drag. Controls stay visible until every interaction ends.
  void beginInteraction() {
    if (_disposed) return;
    _activeInteractions++;
    show();
  }

  /// Balances [beginInteraction] and resumes the hide countdown once no other
  /// interaction remains.
  void endInteraction() {
    if (_disposed || _activeInteractions == 0) return;
    _activeInteractions--;
    if (_activeInteractions == 0) _scheduleHide();
  }

  /// Opens or closes the episode/notes sidebar. Opening reveals controls and
  /// suppresses auto-hide; closing restarts the delay.
  void toggleSidebar() {
    if (_disposed) return;
    final current = state;
    final open = !current.isSidebarOpen;
    var next = current.copyWith(isSidebarOpen: open);
    if (open && !current.isUiVisible) {
      next = next.copyWith(isUiVisible: true);
    }
    writeState(next);
    if (open) {
      _cancelHide();
    } else {
      _scheduleHide();
    }
  }

  void setScrubPosition(Duration? position) {
    if (_disposed) return;
    final current = state;
    if (position == null) {
      if (current.scrubPosition == null) return;
      writeState(current.copyWith(clearScrubPosition: true));
      return;
    }
    writeState(current.copyWith(scrubPosition: position));
  }

  void clearScrubPosition() => setScrubPosition(null);

  /// Keeps the auto-hide timer aligned with playback: paused sessions do not
  /// hide chrome, while resumed playback starts a fresh delay.
  void notifyPlayingChanged(bool playing) {
    if (_disposed) return;
    if (playing) {
      _scheduleHide();
    } else {
      _cancelHide();
    }
  }

  /// Clears transient interaction and timer state before a rebuilt session
  /// reuses the controller's owner.
  void reset() {
    _cancelHide();
    _activeInteractions = 0;
  }

  /// Cancels the pending timer and ignores any later timer callback.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelHide();
    _activeInteractions = 0;
  }

  void _scheduleHide() {
    _cancelHide();
    if (_disposed) return;
    final current = state;
    if (!current.isUiVisible ||
        _activeInteractions > 0 ||
        current.isSidebarOpen ||
        !isPlaying()) {
      return;
    }
    _hideTimer = timerFactory(hideDelay, _onHideTimer);
  }

  void _cancelHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _onHideTimer() {
    _hideTimer = null;
    if (_disposed) return;
    final current = state;
    if (!current.isUiVisible ||
        _activeInteractions > 0 ||
        current.isSidebarOpen ||
        !isPlaying()) {
      return;
    }
    writeState(current.copyWith(isUiVisible: false));
  }
}
