import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_features.dart';
import '../../providers/library_provider.dart';
import '../../providers/color_provider.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/escapable.dart';
import '../../widgets/custom_title_bar.dart';
import '../../widgets/anime_artwork.dart';
import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_theme_extension.dart';
import '../../core/localization/l10n.dart';
import 'widgets/ambient_background.dart';
import 'widgets/left_control_panel.dart';
import 'widgets/right_info_panel.dart';
import 'widgets/sticker_poster.dart';

class AnimeDetailsScreen extends ConsumerWidget {
  const AnimeDetailsScreen({
    super.key,
    required this.animeId,
    required this.heroTag,
  });
  final int animeId;
  final String heroTag;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animeSync = ref.watch(animeDetailsProvider(animeId));
    return Escapable(
      child: Scaffold(
        // Text entry lives in dialog routes; keep the details behind them
        // stable while the keyboard animates.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          maintainBottomViewPadding: true,
          child: Column(
            children: [
              const CustomTitleBar(),
              Expanded(
                child: animeSync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(context.l10n.detailsTitleNotFound),
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(animeDetailsProvider(animeId)),
                          child: Text(context.l10n.commonRetry),
                        ),
                      ],
                    ),
                  ),
                  data: (anime) {
                    if (anime == null) {
                      return Center(
                        child: Text(context.l10n.detailsTitleNotFound),
                      );
                    }
                    final cachedAmbient = anime.ambientColorValue;
                    final Color? ambient;
                    if (!AppFeatures.designV2) {
                      ambient = null;
                    } else if (cachedAmbient != null) {
                      ambient = cachedAmbient == 0
                          ? null
                          : Color(cachedAmbient);
                    } else {
                      ambient = ref.watch(
                        animeColorProvider(animeColorTarget(anime))
                            .select((color) => color.value),
                      );
                    }
                    final accent = ambient ?? AppPalette.neutralAccent;
                    final artworkTheme = AppTheme.forArtworkContext(
                      context,
                      ambient,
                    );
                    return Theme(
                      data: artworkTheme,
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
                              constraints: const BoxConstraints(maxWidth: 1200),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  8,
                                  24,
                                  24,
                                ),
                                child: Column(
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: AppBackButton(
                                        key: const ValueKey('details-back'),
                                        onPressed: () => Navigator.pop(context),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Expanded(
                                      child: LayoutBuilder(
                                        builder: (context, constraints) {
                                          if (MediaQuery.sizeOf(context).width <
                                              1000) {
                                            final ultraCompact =
                                                constraints.maxWidth < 300;
                                            final posterWidth = ultraCompact
                                                ? 120.0
                                                : 160.0;
                                            final posterHeight = ultraCompact
                                                ? 180.0
                                                : 240.0;
                                            final posterGap = ultraCompact
                                                ? 16.0
                                                : 24.0;
                                            return RightInfoPanel(
                                              anime: anime,
                                              accentColor: accent,
                                              showTitle: false,
                                              header: Padding(
                                                padding: EdgeInsets.only(
                                                  // Leave room for the lifted
                                                  // corners inside the viewport.
                                                  top:
                                                      StickerPoster.supportsPlatform(
                                                        context,
                                                      )
                                                      ? AppSpacing.lg
                                                      : 0,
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
                                                          height: posterHeight,
                                                          child: Hero(
                                                            tag: heroTag,
                                                            flightShuttleBuilder:
                                                                AnimePosterFlightShuttle.builder(
                                                                  cover: anime
                                                                      .coverUrl,
                                                                  title: anime
                                                                      .title,
                                                                ),
                                                            child: StickerPoster(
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
                                                    const SizedBox(height: 16),
                                                    LeftControlPanel(
                                                      anime: anime,
                                                      accentColor: accent,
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
                                                    anime: anime,
                                                    accentColor: accent,
                                                    heroTag: heroTag,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 32),
                                              Expanded(
                                                child: RightInfoPanel(
                                                  anime: anime,
                                                  accentColor: accent,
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
                    );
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
