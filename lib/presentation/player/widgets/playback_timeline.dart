import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../../domain/anime.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/player_tokens.dart';
import 'skip_interval_track_shape.dart';

/// Smooths small playback samples locally; seeks and backward jumps stay instant.
/// Animation ticks rebuild only the slider, never the video or transport row.
class PlaybackTimeline extends StatefulWidget {
  const PlaybackTimeline({
    super.key,
    required this.position,
    required this.duration,
    required this.playing,
    required this.onSeek,
    this.onScrubChanged,
    this.onInteractionStart,
    this.onInteractionEnd,
    this.intervals = const [],
    this.mobileStyle = false,
  });

  final Duration position;
  final Duration duration;
  final bool playing;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Duration?>? onScrubChanged;
  final VoidCallback? onInteractionStart;
  final VoidCallback? onInteractionEnd;
  final List<SkipIntervalDb> intervals;
  final bool mobileStyle;

  @override
  State<PlaybackTimeline> createState() => _PlaybackTimelineState();
}

class _PlaybackTimelineState extends State<PlaybackTimeline> {
  final FocusNode _sliderFocus = FocusNode();
  double? _dragValue;
  double? _pendingSeek;
  Timer? _seekTimeout;
  bool _hovering = false;
  bool _focused = false;
  bool _animate = false;
  Duration? _lastSampleAt;
  int _sampleIntervalMs = 200;
  bool _interactionActive = false;
  bool _dragCancelled = false;

  void _finishInteraction() {
    if (!_interactionActive) return;
    _interactionActive = false;
    widget.onInteractionEnd?.call();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    final focused = _sliderFocus.hasFocus;
    if (focused != _focused) setState(() => _focused = focused);
  }

  @override
  void initState() {
    super.initState();
    _sliderFocus.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(PlaybackTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    final delta = widget.position - oldWidget.position;
    if (delta != Duration.zero) {
      final now = SchedulerBinding.instance.currentFrameTimeStamp;
      if (_lastSampleAt != null) {
        final elapsed = (now - _lastSampleAt!).inMilliseconds;
        if (elapsed > 0) _sampleIntervalMs = elapsed.clamp(16, 250);
      }
      _lastSampleAt = now;
    }
    _animate =
        widget.playing &&
        delta > Duration.zero &&
        delta <= const Duration(seconds: 1) &&
        _pendingSeek == null;
    if (_pendingSeek != null &&
        (widget.position.inMilliseconds - _pendingSeek!).abs() < 250) {
      _pendingSeek = null;
      _seekTimeout?.cancel();
    }
  }

  @override
  void dispose() {
    _sliderFocus.removeListener(_handleFocusChange);
    _sliderFocus.dispose();
    _seekTimeout?.cancel();
    _finishInteraction();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maximum = widget.duration.inMilliseconds.toDouble();
    final position =
        (_dragValue ??
                _pendingSeek ??
                widget.position.inMilliseconds.toDouble())
            .clamp(0.0, maximum > 0 ? maximum : 1.0);
    final accent = Theme.of(context).colorScheme.primary;
    final active = _hovering || _focused || _dragValue != null;
    final thumbRadius = widget.mobileStyle
        ? (_dragValue != null
              ? PlayerTokens.mobileThumbDraggingRadius
              : PlayerTokens.mobileThumbRadius)
        : (active ? 6.0 : 0.0);
    final trackHeight = widget.mobileStyle
        ? PlayerTokens.mobileTrackHeight
        : (active ? 4.0 : 2.0);
    final inactiveColor = widget.mobileStyle
        ? PlayerTokens.mobileTrackInactive
        : PlayerTokens.trackInactive;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      cursor: SystemMouseCursors.click,
      child: SizedBox(
        height: widget.mobileStyle
            ? PlayerTokens.timelineMobileHeight
            : PlayerTokens.timelineDesktopHeight,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            padding: widget.mobileStyle ? EdgeInsets.zero : null,
            trackHeight: trackHeight,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumbRadius),
            overlayShape: RoundSliderOverlayShape(
              overlayRadius: widget.mobileStyle ? 16 : 12,
            ),
            overlayColor: accent.withValues(alpha: .20),
            activeTrackColor: accent,
            inactiveTrackColor: inactiveColor,
            thumbColor: PlayerTokens.ivory,
            trackShape: SkipIntervalTrackShape(
              intervals: widget.intervals,
              durationInSeconds: maximum / 1000,
              skipColor: PlayerTokens.cue,
              activeFallbackColor: accent,
              inactiveFallbackColor: inactiveColor,
              inlineSegments: widget.mobileStyle,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(end: position),
                duration:
                    _animate &&
                        _dragValue == null &&
                        _pendingSeek == null &&
                        !AppMotion.isReduced(context)
                    ? Duration(milliseconds: _sampleIntervalMs)
                    : Duration.zero,
                curve: Curves.linear,
                builder: (context, value, _) => Slider(
                  focusNode: _sliderFocus,
                  value: value.clamp(0, maximum > 0 ? maximum : 1),
                  max: maximum > 0 ? maximum : 1,
                  onChangeStart: maximum <= 0
                      ? null
                      : (value) {
                          _dragCancelled = false;
                          _seekTimeout?.cancel();
                          _interactionActive = true;
                          widget.onInteractionStart?.call();
                          widget.onScrubChanged?.call(
                            Duration(milliseconds: value.round()),
                          );
                          setState(() {
                            _dragValue = value;
                            _pendingSeek = null;
                          });
                        },
                  onChanged: maximum <= 0
                      ? null
                      : (value) {
                          widget.onScrubChanged?.call(
                            Duration(milliseconds: value.round()),
                          );
                          setState(() => _dragValue = value);
                        },
                  onChangeEnd: maximum <= 0
                      ? null
                      : (value) {
                          widget.onScrubChanged?.call(null);
                          if (_dragCancelled) {
                            _dragCancelled = false;
                            setState(() {
                              _dragValue = null;
                              _pendingSeek = null;
                            });
                            _finishInteraction();
                            return;
                          }
                          setState(() {
                            _pendingSeek = value;
                            _dragValue = null;
                          });
                          _seekTimeout = Timer(const Duration(seconds: 2), () {
                            if (mounted) setState(() => _pendingSeek = null);
                          });
                          widget.onSeek(Duration(milliseconds: value.round()));
                          _finishInteraction();
                        },
                ),
              ),
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) => _dragCancelled = false,
                  onPointerCancel: (_) {
                    if (_dragValue != null || _interactionActive) {
                      _dragCancelled = true;
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
