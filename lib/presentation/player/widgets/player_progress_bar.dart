import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'track_selector_dialog.dart';
import '../../../../providers/player/player_provider.dart';
import '../../../../domain/anime.dart';
import 'playback_timeline.dart';
import '../../../core/localization/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';
import '../../../widgets/play_pause_button.dart';
import 'player_chrome_metrics.dart';
import 'player_controls.dart';

class PlayerProgressBar extends StatelessWidget {
  const PlayerProgressBar({
    super.key,
    this.timelineOnly = false,
    this.mobileStyle = false,
  });
  final bool timelineOnly;
  final bool mobileStyle;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      RepaintBoundary(child: _PlayerTimeline(mobileStyle: mobileStyle)),
      if (!timelineOnly) ...[
        const SizedBox(height: PlayerChromeMetrics.desktopTimelineGap),
        const _TransportControls(),
      ],
    ],
  );
}

class _TransportControls extends ConsumerWidget {
  const _TransportControls();

  Future<void> _openTrackSelector(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(playerProvider.notifier);
    notifier.beginUiInteraction();
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => const TrackSelectorDialog(),
      );
    } finally {
      notifier.endUiInteraction();
      if (context.mounted) notifier.showUi();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(playerProvider.select((s) => s.volume));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final playbackSpeed = ref.watch(
      playerProvider.select((s) => s.playbackSpeed),
    );
    final hasNextEpisode = ref.watch(
      playerProvider.select((s) {
        final index = s.playlist.indexOf(s.videoPath ?? '');
        return index >= 0 && index + 1 < s.playlist.length;
      }),
    );
    final sidebarOpen = ref.watch(
      playerProvider.select((s) => s.isSidebarOpen),
    );
    final notifier = ref.read(playerProvider.notifier);
    final tokens = context.appTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final width = MediaQuery.sizeOf(context).width;
    return SizedBox(
      height: PlayerChromeMetrics.desktopControlRowHeight,
      child: Row(
        children: [
          PlayPauseButton(
            playing: isPlaying,
            tooltip: context.l10n.playerPlayPause,
            size: PlayerTokens.primaryDesktopSize,
            iconSize: 24,
            onPressed: notifier.togglePlay,
          ),
          PlayerControlButton(
            icon: const Icon(AppIcons.next),
            tooltip: context.l10n.playerNextEpisode,
            size: PlayerTokens.controlDesktopSize,
            iconSize: 28,
            onPressed: hasNextEpisode ? notifier.playNext : null,
          ),
          const SizedBox(width: 4),
          PlayerControlButton(
            tooltip: context.l10n.playerMute,
            size: PlayerTokens.controlDesktopSize,
            iconSize: 24,
            icon: AnimatedSwitcher(
              duration: AppMotion.resolveDuration(
                context,
                const Duration(milliseconds: 150),
              ),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: Icon(
                volume == 0
                    ? AppIcons.volumeOff
                    : (volume < 50 ? AppIcons.volumeDown : AppIcons.volumeUp),
                key: ValueKey(volume == 0 ? 0 : (volume < 50 ? 1 : 2)),
              ),
            ),
            onPressed: notifier.toggleMute,
          ),
          if (width >= 900)
            SizedBox(
              width: 92,
              height: PlayerTokens.controlDesktopSize,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.0,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5.0,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: accent,
                  inactiveTrackColor: PlayerTokens.trackInactive,
                  thumbColor: PlayerTokens.ivory,
                ),
                child: Slider(
                  value: volume,
                  min: 0.0,
                  max: 100.0,
                  onChanged: (val) => notifier.setVolume(val),
                ),
              ),
            ),
          const SizedBox(width: AppSpacing.sm),
          const PlayerTimeLabel(),
          const Spacer(),
          PopupMenuButton<double>(
            popUpAnimationStyle: AppMotion.popup(context),
            tooltip: context.l10n.playerSpeed,
            offset: const Offset(0, -250),
            padding: EdgeInsets.zero,
            borderRadius: BorderRadius.circular(AppRadii.md),
            onOpened: notifier.beginUiInteraction,
            onCanceled: notifier.endUiInteraction,
            onSelected: (speed) {
              notifier.setPlaybackSpeed(speed);
              notifier.endUiInteraction();
            },
            itemBuilder: (context) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((
              speed,
            ) {
              final selected = playbackSpeed == speed;
              return PopupMenuItem<double>(
                value: speed,
                child: Row(
                  children: [
                    Icon(
                      selected ? AppIcons.checkCircle : AppIcons.circleOutline,
                      color: selected ? accent : tokens.textSubtle,
                      size: 18,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      formatPlayerSpeed(speed),
                      style: AppTypography.body.copyWith(
                        color: selected ? accent : tokens.textPrimary,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
            child: SizedBox(
              height: PlayerChromeMetrics.desktopControlRowHeight,
              child: Center(
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s10,
                  ),
                  decoration: BoxDecoration(
                    color: playbackSpeed != 1.0
                        ? accent.withValues(alpha: .16)
                        : PlayerTokens.controlFill,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(
                      color: playbackSpeed != 1.0
                          ? accent.withValues(alpha: .60)
                          : PlayerTokens.hairline,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    formatPlayerSpeed(playbackSpeed),
                    style: AppTypography.monoSmall.copyWith(
                      color: playbackSpeed != 1.0 ? accent : tokens.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          PlayerControlButton(
            icon: const Icon(AppIcons.subtitles),
            tooltip: context.l10n.playerDubsSubs,
            size: PlayerTokens.controlDesktopSize,
            iconSize: 24,
            onPressed: () => _openTrackSelector(context, ref),
          ),
          PlayerControlButton(
            icon: const Icon(AppIcons.pip),
            tooltip: context.l10n.playerPictureInPicture,
            size: PlayerTokens.controlDesktopSize,
            iconSize: 24,
            onPressed: notifier.togglePiP,
          ),
          PlayerControlButton(
            icon: const Icon(AppIcons.playlist),
            tooltip: context.l10n.playerEpisodesNotes,
            size: PlayerTokens.controlDesktopSize,
            iconSize: 24,
            selected: sidebarOpen,
            onPressed: notifier.toggleSideBar,
          ),
          PlayerControlButton(
            icon: const Icon(AppIcons.fullscreen),
            tooltip: context.l10n.playerFullscreen,
            size: PlayerTokens.controlDesktopSize,
            iconSize: 24,
            onPressed: notifier.toggleFullscreen,
          ),
        ],
      ),
    );
  }
}

class _PlayerTimeline extends ConsumerWidget {
  const _PlayerTimeline({this.mobileStyle = false});
  final bool mobileStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final identity = ref.watch(
      playerProvider.select(
        (s) => (s.animeId, s.videoPath, s.playback.sessionId),
      ),
    );
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final visible = ref.watch(playerProvider.select((s) => s.isUiVisible));
    final intervals = ref.watch(playerProvider.select((s) => s.skipIntervals));
    final notifier = ref.read(playerProvider.notifier);
    return StreamBuilder<Duration>(
      key: ValueKey(identity),
      stream: visible ? notifier.positionStream : null,
      initialData: ref.read(playerProvider).position,
      builder: (context, snapshot) => PlaybackTimeline(
        mobileStyle: mobileStyle,
        position: snapshot.data ?? Duration.zero,
        duration: duration,
        playing: playing && visible,
        onScrubChanged: notifier.setScrubPosition,
        onInteractionStart: notifier.beginUiInteraction,
        onInteractionEnd: notifier.endUiInteraction,
        intervals: intervals
            .map(
              (s) => SkipIntervalDb()
                ..startTime = s.startTime
                ..endTime = s.endTime,
            )
            .toList(),
        onSeek: notifier.seek,
      ),
    );
  }
}

class PlayerTimeLabel extends ConsumerWidget {
  const PlayerTimeLabel({super.key, this.style});
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seconds = ref.watch(
      playerProvider.select(
        (s) => (s.ui.scrubPosition ?? s.position).inSeconds,
      ),
    );
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    return Text(
      '${_format(Duration(seconds: seconds))} / ${_format(duration)}',
      style:
          style ??
          AppTypography.mono.copyWith(color: context.appTheme.textSecondary),
    );
  }

  String _format(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(d.inMinutes.remainder(60));
    final seconds = twoDigits(d.inSeconds.remainder(60));
    return d.inHours > 0
        ? '${twoDigits(d.inHours)}:$minutes:$seconds'
        : '$minutes:$seconds';
  }
}
