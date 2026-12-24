import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/l10n.dart';
import '../../../providers/player/player_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';
import '../../../widgets/play_pause_button.dart';
import 'player_chrome_metrics.dart';
import 'player_control_fade.dart';
import 'player_controls.dart';
import 'player_dock.dart';
import 'player_identity.dart';
import 'player_progress_bar.dart';
import 'track_selector_dialog.dart';

enum _PlayerSetting { audio, speed, episodes }

/// Touch controls: actions at the top, transport in the centre, one dock below.
class MobilePlayerOverlay extends ConsumerWidget {
  const MobilePlayerOverlay({
    super.key,
    required this.title,
    this.episodeLabel,
    this.artwork,
  });

  final String title;
  final String? episodeLabel;
  final String? artwork;

  Future<void> _tracks(BuildContext context, WidgetRef ref, int index) async {
    final notifier = ref.read(playerProvider.notifier);
    notifier.beginUiInteraction();
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => TrackSelectorDialog(initialIndex: index),
      );
    } finally {
      notifier.endUiInteraction();
    }
    if (context.mounted) notifier.showUi();
  }

  Future<void> _settings(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(playerProvider.notifier);
    notifier.beginUiInteraction();
    try {
      final action = await showModalBottomSheet<_PlayerSetting>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) {
          final tokens = sheetContext.appTheme;
          final speed = ref.read(playerProvider).playbackSpeed;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    minTileHeight: 48,
                    leading: const Icon(AppIcons.audio),
                    title: Text(context.l10n.playerAudioTracks),
                    onTap: () =>
                        Navigator.pop(sheetContext, _PlayerSetting.audio),
                  ),
                  ListTile(
                    minTileHeight: 48,
                    leading: const Icon(AppIcons.speed),
                    title: Text(context.l10n.playerSpeed),
                    trailing: Text(
                      formatPlayerSpeed(speed),
                      style: AppTypography.monoSmall.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                    onTap: () =>
                        Navigator.pop(sheetContext, _PlayerSetting.speed),
                  ),
                  ListTile(
                    minTileHeight: 48,
                    leading: const Icon(AppIcons.playlist),
                    title: Text(context.l10n.playerEpisodesNotes),
                    onTap: () =>
                        Navigator.pop(sheetContext, _PlayerSetting.episodes),
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (!context.mounted) return;
      switch (action) {
        case _PlayerSetting.audio:
          await _tracks(context, ref, 0);
        case _PlayerSetting.speed:
          final speed = await showModalBottomSheet<double>(
            context: context,
            useSafeArea: true,
            showDragHandle: true,
            builder: (sheetContext) {
              final current = ref.read(playerProvider).playbackSpeed;
              final accent = Theme.of(sheetContext).colorScheme.primary;
              return SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final speed in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                        ListTile(
                          minTileHeight: 48,
                          title: Text(formatPlayerSpeed(speed)),
                          trailing: speed == current
                              ? Icon(AppIcons.check, color: accent)
                              : null,
                          onTap: () => Navigator.pop(sheetContext, speed),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
          if (!context.mounted) return;
          if (speed != null) notifier.setPlaybackSpeed(speed);
        case _PlayerSetting.episodes:
          notifier.toggleSideBar();
        case null:
          break;
      }
    } finally {
      notifier.endUiInteraction();
      if (context.mounted) notifier.showUi();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(playerProvider.select((s) => s.isUiVisible));
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final ready = ref.watch(
      playerProvider.select((s) => !s.isLoading && s.errorCode == null),
    );
    final skip = ref.watch(playerProvider.select((s) => s.activeSkip));
    final sidebarOpen = ref.watch(
      playerProvider.select((s) => s.isSidebarOpen),
    );
    if (sidebarOpen) return const SizedBox.shrink();
    final episode = ref.watch(
      playerProvider.select((s) {
        final index = s.playlist.indexOf(s.videoPath ?? '');
        return (
          animeId: s.animeId,
          previous: index > 0 ? s.playlist[index - 1] : null,
          hasNext: index >= 0 && index + 1 < s.playlist.length,
        );
      }),
    );
    final reduceTransparency = ref.watch(
      settingsProvider.select((s) => s.reduceTransparency),
    );
    final media = MediaQuery.of(context);
    final width = media.size.width;
    final wide = width >= 600;
    final textScaler = media.textScaler;
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final notifier = ref.read(playerProvider.notifier);
    final info = PlayerMediaInfo(
      title: title,
      episodeLabel: episodeLabel,
      artwork: artwork,
    );
    final horizontalPadding = wide
        ? PlayerChromeMetrics.mobileOuterHorizontalPaddingWide
        : PlayerChromeMetrics.mobileOuterHorizontalPaddingCompact;
    final transportGap = wide
        ? PlayerChromeMetrics.mobileTransportGapWide
        : PlayerChromeMetrics.mobileTransportGapCompact;
    return PlayerControlFade(
      visible: visible,
      duration: AppMotion.resolveDuration(
        context,
        const Duration(milliseconds: 140),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tokens.scrim(.78),
                      tokens.scrim(.14),
                      tokens.scrim(.14),
                      tokens.scrim(.84),
                    ],
                    stops: const [0, .28, .62, 1],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                PlayerChromeMetrics.mobileOuterVerticalPadding,
                horizontalPadding,
                PlayerChromeMetrics.mobileOuterVerticalPadding,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final availableHeight = constraints.maxHeight;
                  final topHeight =
                      PlayerChromeMetrics.mobileTopChromeHeight(context) -
                      PlayerChromeMetrics.mobileOuterVerticalPadding;
                  final bottomHeight =
                      PlayerChromeMetrics.mobileBottomChromeHeight(
                        context,
                        hasSkip: skip != null,
                      ) -
                      PlayerChromeMetrics.mobileOuterVerticalPadding;
                  final safeCenter = availableHeight / 2;
                  final minCenter =
                      topHeight + 8 + PlayerTokens.primaryMobileSize / 2;
                  final maxCenter =
                      availableHeight -
                      bottomHeight -
                      8 -
                      PlayerTokens.primaryMobileSize / 2;
                  var transportCenter = safeCenter;
                  if (transportCenter < minCenter) {
                    transportCenter = minCenter;
                  }
                  if (transportCenter > maxCenter) {
                    transportCenter = maxCenter;
                  }
                  return Stack(
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PlayerControlButton(
                              key: const ValueKey('mobile-player-back'),
                              icon: const Icon(AppIcons.collapse),
                              tooltip: l10n.playerBack,
                              size: PlayerTokens.controlTouchSize,
                              onPressed: () => Navigator.pop(context),
                            ),
                            const SizedBox(
                              width: PlayerChromeMetrics.mobileBackGap,
                            ),
                            Expanded(
                              child: PlayerIdentity(
                                info: info,
                                compact: true,
                                showArtwork:
                                    width >= 360 && textScaler.scale(14) <= 18,
                              ),
                            ),
                            PlayerControlButton(
                              key: const ValueKey('mobile-player-subtitles'),
                              icon: const Icon(AppIcons.subtitles),
                              tooltip: l10n.playerSubtitleTracks,
                              size: PlayerTokens.controlTouchSize,
                              onPressed: () => _tracks(context, ref, 1),
                            ),
                            PlayerControlButton(
                              key: const ValueKey('mobile-player-settings'),
                              icon: const Icon(AppIcons.settings),
                              tooltip: l10n.settingsTitle,
                              size: PlayerTokens.controlTouchSize,
                              onPressed: () => _settings(context, ref),
                            ),
                          ],
                        ),
                      ),
                      if (ready)
                        Positioned(
                          top:
                              transportCenter -
                              PlayerTokens.primaryMobileSize / 2,
                          left: 0,
                          right: 0,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: PlayerChromeMetrics.mobileActionSlotSize,
                                height:
                                    PlayerChromeMetrics.mobileActionSlotSize,
                                child:
                                    episode.animeId != null &&
                                        episode.previous != null
                                    ? PlayerControlButton(
                                        key: const ValueKey(
                                          'mobile-player-previous',
                                        ),
                                        icon: const Icon(AppIcons.previous),
                                        tooltip: l10n.playerPreviousEpisode,
                                        size: PlayerTokens.controlTouchSize,
                                        iconSize: 28,
                                        onPressed: () => notifier.loadVideo(
                                          episode.animeId!,
                                          episode.previous!,
                                        ),
                                      )
                                    : null,
                              ),
                              SizedBox(width: transportGap),
                              PlayPauseButton(
                                key: const ValueKey('mobile-player-play'),
                                tooltip: l10n.playerPlayPause,
                                playing: playing,
                                size: PlayerTokens.primaryMobileSize,
                                iconSize: 38,
                                onPressed: notifier.togglePlay,
                              ),
                              SizedBox(width: transportGap),
                              SizedBox(
                                width: PlayerChromeMetrics.mobileActionSlotSize,
                                height:
                                    PlayerChromeMetrics.mobileActionSlotSize,
                                child:
                                    episode.animeId != null && episode.hasNext
                                    ? PlayerControlButton(
                                        key: const ValueKey(
                                          'mobile-player-next',
                                        ),
                                        icon: const Icon(AppIcons.next),
                                        tooltip: l10n.playerNextEpisode,
                                        size: PlayerTokens.controlTouchSize,
                                        iconSize: 28,
                                        onPressed: notifier.playNext,
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AnimatedSwitcher(
                              duration: AppMotion.resolveDuration(
                                context,
                                const Duration(milliseconds: 300),
                              ),
                              switchInCurve: AppMotion.enter,
                              switchOutCurve: AppMotion.exit,
                              layoutBuilder: (currentChild, previousChildren) =>
                                  currentChild ?? const SizedBox.shrink(),
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                              child: skip == null
                                  ? const SizedBox.shrink(
                                      key: ValueKey('empty_mobile_skip'),
                                    )
                                  : SizedBox(
                                      key: const ValueKey('mobile-skip-row'),
                                      width: double.infinity,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Align(
                                            alignment: Alignment.centerRight,
                                            child: PlayerSkipButton(
                                              key: const ValueKey(
                                                'mobile-player-skip',
                                              ),
                                              label: skip.type == 'op'
                                                  ? l10n.playerSkipOpening
                                                  : l10n.playerSkipEnding,
                                              reduceTransparency:
                                                  reduceTransparency ||
                                                  sidebarOpen,
                                              onPressed: () => notifier.seek(
                                                Duration(
                                                  milliseconds:
                                                      (skip.endTime * 1000)
                                                          .toInt(),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(
                                            height: PlayerChromeMetrics
                                                .mobileSkipGap,
                                          ),
                                        ],
                                      ),
                                    ),
                            ),
                            PlayerDock(
                              reduceTransparency:
                                  reduceTransparency || sidebarOpen,
                              horizontalInset: 0,
                              bottomInset: 0,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  PlayerTimeLabel(
                                    style: AppTypography.monoSmall.copyWith(
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(
                                    height:
                                        PlayerChromeMetrics.mobileTimeLabelGap,
                                  ),
                                  const PlayerProgressBar(
                                    timelineOnly: true,
                                    mobileStyle: true,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
