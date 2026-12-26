import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../providers/player/player_provider.dart';
import '../../../../providers/library_provider.dart';
import '../../../../providers/settings_provider.dart';
import '../../../../widgets/custom_title_bar.dart';
import '../../../core/localization/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/player_tokens.dart';
import '../../../utils/media_label_formatter.dart';
import 'mobile_player_overlay.dart';
import 'player_chrome_metrics.dart';
import 'player_control_fade.dart';
import 'player_controls.dart';
import 'player_dock.dart';
import 'player_identity.dart';
import 'player_progress_bar.dart';

class PlayerOverlay extends ConsumerWidget {
  const PlayerOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isVisible = ref.watch(playerProvider.select((s) => s.isUiVisible));
    final mobile = Platform.isAndroid || Platform.isIOS;
    final activeSkip = ref.watch(playerProvider.select((s) => s.activeSkip));
    final reduceTransparency = ref.watch(
      settingsProvider.select((s) => s.reduceTransparency),
    );
    final sidebarOpen = ref.watch(
      playerProvider.select((s) => s.isSidebarOpen),
    );
    final loading = ref.watch(playerProvider.select((s) => s.isLoading));
    final errorCode = ref.watch(playerProvider.select((s) => s.errorCode));
    if (sidebarOpen || loading || errorCode != null) {
      return const SizedBox.shrink();
    }

    final videoPath =
        ref.watch(playerProvider.select((s) => s.videoPath)) ?? '';
    final animeId = ref.watch(playerProvider.select((s) => s.animeId));
    final playlist = ref.watch(playerProvider.select((s) => s.playlist));

    String? animeTitle;
    String? artwork;
    var episodeIndex = 0;
    if (animeId != null) {
      final animeSync = ref.watch(animeDetailsProvider(animeId));
      final anime = animeSync.value;
      if (anime != null) {
        animeTitle = anime.title;
        artwork = anime.coverUrl;
        final index = playlist.indexOf(videoPath);
        if (index >= 0) episodeIndex = index + 1;
      }
    }
    final fileName = videoPath.isNotEmpty
        ? MediaLabelFormatter.displayName(videoPath)
        : context.l10n.playerLoading;
    final info = PlayerMediaInfo.resolve(
      animeTitle: animeTitle,
      fileName: fileName,
      episodeIndex: episodeIndex,
      artwork: artwork,
      localizeEpisodeNumber: context.l10n.playerEpisodeNumber,
    );

    final fadeDuration = AppMotion.resolveDuration(
      context,
      const Duration(milliseconds: 300),
    );

    if (mobile) {
      return MobilePlayerOverlay(
        title: info.title,
        episodeLabel: info.episodeLabel,
        artwork: info.artwork,
      );
    }

    final tokens = context.appTheme;
    final l10n = context.l10n;
    final notifier = ref.read(playerProvider.notifier);
    final isOp = activeSkip?.type == 'op';
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: PlayerControlFade(
            visible: isVisible,
            duration: fadeDuration,
            child: Container(
              padding: const EdgeInsets.only(
                bottom: PlayerChromeMetrics.desktopGradientTopPadding,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    tokens.scrim(.86),
                    tokens.scrim(.58),
                    tokens.scrim(0),
                  ],
                  stops: const [0, .72, 1],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CustomTitleBar(
                    backgroundColor: tokens.scrim(0),
                    title: const SizedBox.shrink(),
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: AppSpacing.xxs),
                        PlayerControlButton(
                          key: const ValueKey('desktop-player-back'),
                          icon: const Icon(AppIcons.back),
                          tooltip: l10n.playerBack,
                          size: 40,
                          iconSize: 22,
                          onPressed: () => Navigator.pop(context),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      PlayerChromeMetrics.desktopIdentityHorizontalInset,
                      PlayerChromeMetrics.desktopIdentityTopGap,
                      PlayerChromeMetrics.desktopIdentityHorizontalInset,
                      0,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: PlayerChromeMetrics.desktopIdentityMaxWidth,
                        ),
                        child: PlayerIdentity(info: info),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: PlayerControlFade(
            visible: isVisible,
            duration: fadeDuration,
            child: Container(
              padding: const EdgeInsets.only(
                top: PlayerChromeMetrics.desktopGradientBottomPadding,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    tokens.scrim(.92),
                    tokens.scrim(.64),
                    tokens.scrim(0),
                  ],
                  stops: const [0, .55, 1],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                          FadeTransition(opacity: animation, child: child),
                      child: activeSkip == null
                          ? const SizedBox.shrink(
                              key: ValueKey('empty_desktop_skip'),
                            )
                          : Column(
                              key: const ValueKey('desktop-skip-row'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: PlayerChromeMetrics
                                        .desktopDockHorizontalInset,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: PlayerTokens.dockMaxWidth,
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: PlayerSkipButton(
                                          key: const ValueKey(
                                            'desktop-player-skip',
                                          ),
                                          label: isOp
                                              ? l10n.playerSkipOpening
                                              : l10n.playerSkipEnding,
                                          reduceTransparency:
                                              reduceTransparency || sidebarOpen,
                                          onPressed: () => notifier.seek(
                                            Duration(
                                              milliseconds:
                                                  (activeSkip.endTime * 1000)
                                                      .toInt(),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(
                                  height: PlayerChromeMetrics.desktopSkipGap,
                                ),
                              ],
                            ),
                    ),
                    PlayerDock(
                      reduceTransparency: reduceTransparency || sidebarOpen,
                      horizontalInset:
                          PlayerChromeMetrics.desktopDockHorizontalInset,
                      bottomInset: PlayerChromeMetrics.desktopDockBottomInset,
                      child: const PlayerProgressBar(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
