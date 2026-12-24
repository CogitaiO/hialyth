import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';
import 'player_chrome_metrics.dart';

@immutable
class PlayerSubtitleGeometry {
  const PlayerSubtitleGeometry({
    required this.region,
    required this.textRegion,
    required this.bottomInset,
  });

  /// Full available area between the top actions and bottom chrome.
  final Rect region;

  /// Text-safe portion of [region] after horizontal padding.
  final Rect textRegion;

  /// Distance from the viewport bottom kept free for safe area and chrome.
  final double bottomInset;

  bool get visible => textRegion.width > 0 && textRegion.height > 0;

  static PlayerSubtitleGeometry resolve({
    required Size viewport,
    required EdgeInsets safeArea,
    required bool sidebarOpen,
    required double sidebarWidth,
    required double topChromeHeight,
    required double bottomChromeHeight,
    double horizontalPadding = PlayerChromeMetrics.subtitleHorizontalPadding,
    double topGap = PlayerChromeMetrics.subtitleTopGap,
    double bottomGap = PlayerChromeMetrics.subtitleBottomGap,
  }) {
    final left = safeArea.left;
    final panelWidth = sidebarOpen
        ? sidebarWidth.clamp(0.0, viewport.width)
        : 0.0;
    final right = sidebarOpen
        ? viewport.width - panelWidth
        : viewport.width - safeArea.right;
    final availableWidth = math.max(0.0, right - left);
    final top = safeArea.top + topChromeHeight + topGap;
    final bottomInset = safeArea.bottom + bottomChromeHeight + bottomGap;
    final bottom = math.max(top, viewport.height - bottomInset);
    final textLeft = left + horizontalPadding;
    final textRight = math.max(
      textLeft,
      left + availableWidth - horizontalPadding,
    );
    final region = Rect.fromLTRB(left, top, left + availableWidth, bottom);
    final textRegion = Rect.fromLTRB(textLeft, top, textRight, bottom);
    return PlayerSubtitleGeometry(
      region: region,
      textRegion: textRegion,
      bottomInset: bottomInset,
    );
  }
}

/// Non-interactive subtitle layer above the video and below player chrome.
///
/// Its geometry is resolved from the same chrome metrics as the overlays so
/// subtitles never intersect the dock, timeline, skip rail, or top actions.
/// When the sidebar opens the layer is constrained to the remaining width and
/// renders nothing when the panel covers the full viewport.
class PlayerSubtitleLayer extends StatelessWidget {
  const PlayerSubtitleLayer({
    super.key,
    required this.subtitleStream,
    this.initialSubtitle = const [],
    this.sidebarOpen = false,
    this.hasSkip = false,
    this.visible = true,
    this.mobileStyle,
    this.reduceTransparency = false,
  });

  final Stream<List<String>> subtitleStream;
  final List<String> initialSubtitle;
  final bool sidebarOpen;
  final bool hasSkip;
  final bool visible;
  final bool? mobileStyle;
  final bool reduceTransparency;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: StreamBuilder<List<String>>(
        stream: subtitleStream,
        initialData: initialSubtitle,
        builder: (context, snapshot) {
          final lines = <String>[
            for (final line in snapshot.data ?? const <String>[])
              if (line.trim().isNotEmpty) line.trim(),
          ];
          if (!visible || lines.isEmpty) return const SizedBox.shrink();
          final text = lines.join('\n');
          final mobile = mobileStyle ?? (Platform.isAndroid || Platform.isIOS);
          return LayoutBuilder(
            builder: (context, constraints) {
              final viewport = Size(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              if (viewport.isEmpty) return const SizedBox.shrink();
              final media = MediaQuery.of(context);
              final sidebarWidth = sidebarOpen
                  ? PlayerChromeMetrics.sidebarWidthFor(viewport.width)
                  : 0.0;
              final topChromeHeight = mobile
                  ? PlayerChromeMetrics.mobileTopChromeHeight(context)
                  : PlayerChromeMetrics.desktopTopChromeHeight(context);
              final bottomChromeHeight = mobile
                  ? PlayerChromeMetrics.mobileBottomChromeHeight(
                      context,
                      hasSkip: hasSkip,
                    )
                  : PlayerChromeMetrics.desktopBottomChromeHeight(
                      hasSkip: hasSkip,
                    );
              final geometry = PlayerSubtitleGeometry.resolve(
                viewport: viewport,
                safeArea: media.padding,
                sidebarOpen: sidebarOpen,
                sidebarWidth: sidebarWidth,
                topChromeHeight: topChromeHeight,
                bottomChromeHeight: bottomChromeHeight,
              );
              if (!geometry.visible) return const SizedBox.shrink();
              final style = AppTypography.title.copyWith(
                color: PlayerTokens.ivory,
                backgroundColor: reduceTransparency
                    ? PlayerTokens.ink
                    : PlayerTokens.panel,
                shadows: const [
                  Shadow(
                    color: PlayerTokens.ink,
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              );
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  geometry.textRegion.left,
                  geometry.textRegion.top,
                  viewport.width - geometry.textRegion.right,
                  viewport.height - geometry.textRegion.bottom,
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: geometry.textRegion.width,
                      maxHeight: geometry.textRegion.height,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        width: geometry.textRegion.width,
                        child: Semantics(
                          liveRegion: true,
                          label: text,
                          child: ExcludeSemantics(
                            child: Text(
                              text,
                              key: const ValueKey('player-subtitles'),
                              textAlign: TextAlign.center,
                              style: style,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
