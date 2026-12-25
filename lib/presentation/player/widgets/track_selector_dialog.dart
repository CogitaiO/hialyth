import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../providers/player/player_provider.dart';
import '../../../../providers/player/player_state.dart';
import '../../../core/localization/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../widgets/current_row_highlight.dart';

class TrackSelectorDialog extends ConsumerWidget {
  const TrackSelectorDialog({super.key, this.initialIndex = 0});
  final int initialIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final playerState = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final media = MediaQuery.of(context);
    final availableHeight =
        media.size.height -
        media.padding.vertical -
        media.viewInsets.bottom -
        AppSpacing.lg;
    final height = math.max(160.0, math.min(480.0, availableHeight));
    final audio = PlayerTrackMetadata.resolveAudio(playerState.audioTracks);
    final subtitles = PlayerTrackMetadata.resolveSubtitles(
      playerState.subtitleTracks,
      externalSubsMap: playerState.externalSubsMap,
    );
    final selectedAudio = playerState.audioTracks.indexWhere(
      (track) => track == playerState.currentAudio,
    );
    final selectedSubtitle = playerState.subtitleTracks.indexWhere(
      (track) => track == playerState.currentSubtitle,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      backgroundColor: tokens.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.dialog),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 420,
        height: height,
        child: DefaultTabController(
          length: 2,
          initialIndex: initialIndex.clamp(0, 1),
          child: Column(
            children: [
              TabBar(
                tabAlignment: TabAlignment.fill,
                labelColor: tokens.textPrimary,
                unselectedLabelColor: tokens.textSecondary,
                indicatorColor: Theme.of(context).colorScheme.primary,
                dividerColor: tokens.borderSubtle,
                tabs: [
                  Tab(
                    key: const ValueKey('track-tab-audio'),
                    height: 48,
                    text: context.l10n.playerAudioTracks,
                  ),
                  Tab(
                    key: const ValueKey('track-tab-subtitle'),
                    height: 48,
                    text: context.l10n.playerSubtitleTracks,
                  ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _TrackList(
                      key: const ValueKey('track-list-audio'),
                      kind: PlayerTrackKind.audio,
                      kindLabel: context.l10n.playerAudioTracks,
                      options: audio,
                      selectedIndex: selectedAudio,
                      emptyLabel: context.l10n.playerNoTracks,
                      onSelect: (index) {
                        notifier.setAudioTrack(playerState.audioTracks[index]);
                        Navigator.of(context).pop();
                      },
                    ),
                    _TrackList(
                      key: const ValueKey('track-list-subtitle'),
                      kind: PlayerTrackKind.subtitle,
                      kindLabel: context.l10n.playerSubtitleTracks,
                      options: subtitles,
                      selectedIndex: selectedSubtitle,
                      emptyLabel: context.l10n.playerNoTracks,
                      onSelect: (index) {
                        notifier.setSubtitleTrack(
                          playerState.subtitleTracks[index],
                        );
                        Navigator.of(context).pop();
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackList extends StatefulWidget {
  const _TrackList({
    super.key,
    required this.kind,
    required this.kindLabel,
    required this.options,
    required this.selectedIndex,
    required this.emptyLabel,
    required this.onSelect,
  });

  final PlayerTrackKind kind;
  final String kindLabel;
  final List<PlayerTrackMetadata> options;
  final int selectedIndex;
  final String emptyLabel;
  final ValueChanged<int> onSelect;

  @override
  State<_TrackList> createState() => _TrackListState();
}

class _TrackListState extends State<_TrackList> {
  late double _itemExtent;
  ScrollController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final scaler = MediaQuery.textScalerOf(context);
    final titleHeight = scaler.scale(14) * 1.3;
    final detailHeight = scaler.scale(12) * 1.25;
    _itemExtent = math.max(
      48.0,
      (8 + titleHeight + detailHeight).ceilToDouble(),
    );
    final selected = widget.selectedIndex;
    final initialOffset = selected >= 2 ? (selected - 2) * _itemExtent : 0.0;
    _controller = ScrollController(initialScrollOffset: initialOffset);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final l10n = context.l10n;
    if (widget.options.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text(
            widget.emptyLabel,
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textMuted),
          ),
        ),
      );
    }
    final rows = [
      for (var i = 0; i < widget.options.length; i++)
        _TrackRowData.from(
          widget.options[i],
          index: i,
          kindLabel: widget.kindLabel,
          autoLabel: l10n.playerTrackAuto,
          offLabel: l10n.playerTrackOff,
          fallbackLabel: l10n.playerTrackFallback(i + 1),
        ),
    ];
    final controller = _controller!;
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      itemExtent: _itemExtent,
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        final selected = index == widget.selectedIndex;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: CurrentRowHighlight(
            selected: selected,
            accentColor: accent,
            borderRadius: BorderRadius.circular(AppRadii.md),
            child: Semantics(
              key: ValueKey('track-option-${widget.kind.name}-$index'),
              button: true,
              selected: selected,
              label: row.semanticsLabel,
              onTap: () => widget.onSelect(index),
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => widget.onSelect(index),
                  child: SizedBox(
                    height: _itemExtent,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: selected
                                        ? accent
                                        : tokens.textPrimary,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    fontSize: 14,
                                    height: 1.3,
                                  ),
                                ),
                                if (row.detail != null)
                                  Text(
                                    row.detail!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: selected
                                          ? tokens.textSecondary
                                          : tokens.textMuted,
                                      fontSize: 12,
                                      height: 1.25,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          if (selected)
                            Icon(
                              AppIcons.check,
                              key: ValueKey('track-selected-$index'),
                              size: 20,
                              color: accent,
                            )
                          else
                            const SizedBox(width: 20),
                        ],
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
  }
}

class _TrackRowData {
  const _TrackRowData({
    required this.title,
    required this.detail,
    required this.semanticsLabel,
  });

  final String title;
  final String? detail;
  final String semanticsLabel;

  factory _TrackRowData.from(
    PlayerTrackMetadata track, {
    required int index,
    required String kindLabel,
    required String autoLabel,
    required String offLabel,
    required String fallbackLabel,
  }) {
    if (track.isAuto) {
      return _TrackRowData(
        title: autoLabel,
        detail: null,
        semanticsLabel: '$autoLabel, $kindLabel',
      );
    }
    if (track.isOff) {
      return _TrackRowData(
        title: offLabel,
        detail: null,
        semanticsLabel: '$offLabel, $kindLabel',
      );
    }
    final languageLabel = track.languageLabel;
    final rawTitle = track.title;
    final rawLanguage = track.language?.trim();
    String title;
    String? detail;
    if (track.kind == PlayerTrackKind.subtitle && track.release != null) {
      title = track.release!;
      if (languageLabel != null && rawTitle != null) {
        detail = '$languageLabel · $rawTitle';
      } else {
        detail = languageLabel ?? rawTitle;
      }
    } else if (rawTitle != null) {
      final sameAsLanguage =
          (languageLabel != null &&
              rawTitle.toLowerCase() == languageLabel.toLowerCase()) ||
          (rawLanguage != null &&
              rawTitle.toLowerCase() == rawLanguage.toLowerCase());
      if (sameAsLanguage && languageLabel != null) {
        title = languageLabel;
        detail = null;
      } else {
        title = rawTitle;
        detail = languageLabel;
      }
    } else if (languageLabel != null) {
      title = languageLabel;
      detail = null;
    } else {
      title = fallbackLabel;
      detail = null;
    }
    final label = detail == null ? '$title, $kindLabel' : '$title, $detail';
    return _TrackRowData(title: title, detail: detail, semanticsLabel: label);
  }
}
