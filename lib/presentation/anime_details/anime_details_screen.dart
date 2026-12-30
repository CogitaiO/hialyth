import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/library_provider.dart';
import '../../providers/color_provider.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/artwork_theme_scope.dart';
import '../../widgets/escapable.dart';
import '../../widgets/custom_title_bar.dart';
import '../../widgets/anime_artwork.dart';
import '../../theme/app_theme_extension.dart';
import '../../theme/app_motion.dart';
import '../library/library_load_state.dart';
import 'widgets/ambient_background.dart';
import 'widgets/left_control_panel.dart';
import 'widgets/right_info_panel.dart';

class AnimeDetailsScreen extends ConsumerStatefulWidget {
  const AnimeDetailsScreen({
    super.key,
    required this.animeId,
    required this.heroTag,
  });
  final int animeId;
  final String heroTag;
  @override
  ConsumerState<AnimeDetailsScreen> createState() => _AnimeDetailsScreenState();
}

class _AnimeDetailsScreenState extends ConsumerState<AnimeDetailsScreen> {
  final _episodesKey = GlobalKey();
  void _showEpisodes() {
    final header = _episodesKey.currentContext;
    if (header != null) {
      Scrollable.ensureVisible(
        header,
        duration: AppMotion.resolveDuration(context, AppMotion.medium),
        curve: AppMotion.enter,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final animeId = widget.animeId;
    final heroTag = widget.heroTag;
    final animeSync = ref.watch(animeDetailsProvider(animeId));
    return Escapable(
      child: Scaffold(
        // Text entry lives in dialog routes; keep the details behind them
        // stable while the keyboard animates.
        resizeToAvoidBottomInset: false,
        body: buildLibraryView(
          context,
          animeSync,
          details: true,
          retry: () => ref.invalidate(animeDetailsProvider(animeId)),
          data: (anime) {
            final cachedAmbient = anime.ambientColorValue;
            final Color? ambient;
            if (cachedAmbient != null) {
              ambient = cachedAmbient == 0 ? null : Color(cachedAmbient);
            } else {
              ambient = ref.watch(
                animeColorProvider(animeColorTarget(anime))
                    .select((color) => color.value),
              );
            }
            final screenWidth = MediaQuery.sizeOf(context).width;
            final horizontalPadding = screenWidth < 1000
                ? AppSpacing.md
                : AppSpacing.lg;
            return ArtworkThemeScope(
              artworkColor: ambient,
              builder: (context) => ColoredBox(
                color: context.appTheme.pageSurface,
                child: SafeArea(
                  maintainBottomViewPadding: true,
                  child: Column(
                    children: [
                      const CustomTitleBar(),
                      Expanded(
                        child: Stack(
                          children: [
                            if (ambient != null)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 440,
                                child: AmbientBackground(color: ambient),
                              ),
                            Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1200,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    horizontalPadding,
                                    AppSpacing.xs,
                                    horizontalPadding,
                                    AppSpacing.lg,
                                  ),
                                  child: Column(
                                    children: [
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: AppBackButton(
                                          key: const ValueKey('details-back'),
                                          onPressed: () =>
                                              Navigator.pop(context),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (context, constraints) {
                                            if (MediaQuery.sizeOf(context)
                                                    .width <
                                                1000) {
                                              final ultraCompact =
                                                  constraints.maxWidth < 300;
                                              final posterWidth = ultraCompact
                                                  ? 112.0
                                                  : constraints.maxWidth < 420
                                                  ? 136.0
                                                  : 160.0;
                                              final posterHeight =
                                                  posterWidth * 3 / 2;
                                              final posterGap = ultraCompact
                                                  ? AppSpacing.sm
                                                  : AppSpacing.md;
                                              return RightInfoPanel(
                                                episodesKey: _episodesKey,
                                                anime: anime,
                                                showTitle: false,
                                                header: Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        bottom: 24,
                                                      ),
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      Row(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          SizedBox(
                                                            width: posterWidth,
                                                            height:
                                                                posterHeight,
                                                            child: Hero(
                                                              tag: heroTag,
                                                              flightShuttleBuilder:
                                                                  AnimePosterFlightShuttle.builder(
                                                                    cover: anime
                                                                        .coverUrl,
                                                                    title: anime
                                                                        .title,
                                                                  ),
                                                              child: AnimeArtwork(
                                                                cover: anime
                                                                    .coverUrl,
                                                                title:
                                                                    anime.title,
                                                                radius:
                                                                    AppRadii.xl,
                                                              ),
                                                            ),
                                                          ),
                                                          SizedBox(
                                                            width: posterGap,
                                                          ),
                                                          Expanded(
                                                            child: Text(
                                                              anime.title,
                                                              style:
                                                                  Theme.of(
                                                                        context,
                                                                      )
                                                                      .textTheme
                                                                      .headlineLarge
                                                                      ?.copyWith(
                                                                        height:
                                                                            1.12,
                                                                        letterSpacing:
                                                                            -.5,
                                                                      ),
                                                              maxLines: 3,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(
                                                        height: 16,
                                                      ),
                                                      LeftControlPanel(
                                                        onEpisodes:
                                                            _showEpisodes,
                                                        anime: anime,
                                                        heroTag: heroTag,
                                                        showPoster: false,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            }
                                            return Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                SizedBox(
                                                  width: 280,
                                                  child: SingleChildScrollView(
                                                    child: LeftControlPanel(
                                                      onEpisodes: _showEpisodes,
                                                      anime: anime,
                                                      heroTag: heroTag,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 32),
                                                Expanded(
                                                  child: RightInfoPanel(
                                                    episodesKey: _episodesKey,
                                                    anime: anime,
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
