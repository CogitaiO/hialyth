import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/player_tokens.dart';
import 'animated_play_pause_icon.dart';

/// Solid ivory transport disc with independent press and playback timelines.
/// The fixed hit target doesn't shrink with the painted disc or press scale.
class PlayPauseButton extends StatefulWidget {
  const PlayPauseButton({
    super.key,
    required this.playing,
    required this.tooltip,
    required this.onPressed,
    this.size = 80,
    this.iconSize = 52,
  });

  final bool playing;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;

  @override
  State<PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<PlayPauseButton>
    with SingleTickerProviderStateMixin {
  final _states = WidgetStatesController();
  late final AnimationController _feedback;
  late final Listenable _repaint;
  Timer? _release;
  int? _pointer;
  bool _held = false;
  bool _reduceMotion = false;

  bool get _highlighted =>
      _states.value.contains(WidgetState.focused) ||
      _states.value.contains(WidgetState.hovered);

  @override
  void initState() {
    super.initState();
    _feedback = AnimationController(vsync: this);
    _repaint = Listenable.merge([_feedback, _states]);
    _states.addListener(_updateFeedback);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AppMotion.isReduced(context);
    if (reduced != _reduceMotion) {
      _reduceMotion = reduced;
      _release?.cancel();
      _feedback.value = _held ? 1 : (_highlighted ? .35 : 0);
    }
  }

  void _animateTo(double target) {
    if (_reduceMotion) {
      _feedback.value = target;
    } else {
      _feedback.animateTo(
        target,
        duration: target > _feedback.value
            ? AppMotion.pressIn
            : AppMotion.pressOut,
        curve: AppMotion.enter,
      );
    }
  }

  void _updateFeedback() {
    final held =
        _pointer != null || _states.value.contains(WidgetState.pressed);
    final wasHeld = _held;
    _held = held;
    if (held) {
      _release?.cancel();
      if (!wasHeld) _animateTo(1);
    } else if (wasHeld && !_reduceMotion) {
      // A quick tap still reaches its highlighted frame. The command itself
      // is never delayed: this timer only controls the visual release.
      _release?.cancel();
      _release = Timer(AppMotion.pressHold, () {
        _release = null;
        _animateTo(_highlighted ? .35 : 0);
      });
    } else if (_release == null || !_release!.isActive) {
      _animateTo(_highlighted ? .35 : 0);
    }
  }

  void _endPointer(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _updateFeedback();
  }

  @override
  void dispose() {
    _release?.cancel();
    _states.removeListener(_updateFeedback);
    _states.dispose();
    _feedback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return SizedBox.square(
      dimension: widget.size,
      child: Listener(
        onPointerDown: (event) {
          if (_pointer != null || event.buttons != kPrimaryButton) return;
          _pointer = event.pointer;
          _updateFeedback();
        },
        onPointerUp: _endPointer,
        onPointerCancel: _endPointer,
        child: AnimatedBuilder(
          animation: _repaint,
          builder: (context, child) {
            final value = _feedback.value;
            final focused = _states.value.contains(WidgetState.focused);
            final disc = Color.lerp(PlayerTokens.ivory, accent, .28 * value)!;
            return Transform.scale(
              scale: _reduceMotion ? 1 : 1 - .05 * value,
              transformHitTests: false,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (focused)
                    Positioned.fill(
                      child: CustomPaint(
                        key: const ValueKey('play-pause-focus-ring'),
                        painter: _FocusRingPainter(
                          accent: accent,
                          ink: PlayerTokens.ink,
                        ),
                      ),
                    ),
                  Positioned.fill(
                    left: 4,
                    top: 4,
                    right: 4,
                    bottom: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: disc,
                      ),
                    ),
                  ),
                  child!,
                ],
              ),
            );
          },
          child: IconButton(
            statesController: _states,
            tooltip: widget.tooltip,
            onPressed: widget.onPressed,
            iconSize: widget.iconSize,
            style: IconButton.styleFrom(
              fixedSize: Size.square(widget.size),
              foregroundColor: PlayerTokens.ink,
              backgroundColor: Colors.transparent,
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              highlightColor: Colors.transparent,
              side: BorderSide.none,
              shape: const CircleBorder(),
            ),
            icon: AnimatedPlayPauseIcon(
              playing: widget.playing,
              color: PlayerTokens.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _FocusRingPainter extends CustomPainter {
  const _FocusRingPainter({required this.accent, required this.ink});

  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outerRadius = size.shortestSide / 2;
    final accentPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = PlayerTokens.focusRingWidth
      ..color = accent;
    final inkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = PlayerTokens.focusRingWidth
      ..color = ink;
    canvas.drawCircle(
      center,
      outerRadius - PlayerTokens.focusRingWidth / 2,
      accentPaint,
    );
    canvas.drawCircle(
      center,
      outerRadius - PlayerTokens.focusRingWidth - 1,
      inkPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _FocusRingPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.ink != ink;
}
