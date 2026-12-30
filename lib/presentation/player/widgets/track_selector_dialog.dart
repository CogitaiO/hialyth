import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/l10n.dart';
import '../../../providers/player/playback_types.dart';
import '../../../providers/player/player_provider.dart';
import '../../../providers/player/player_state.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../widgets/current_row_highlight.dart';
import '../../widgets/parser_feedback_dialog.dart';
import 'track_info_dialog.dart';
import 'track_labels.dart';

class TrackSelectorDialog extends ConsumerWidget {
  const TrackSelectorDialog({super.key, this.initialIndex = 0});
  final int initialIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final state = ref.watch(playerProvider.select((s) => s.tracks));
    final session = ref.watch(
      playerProvider.select((s) => s.playback.sessionId),
    );
    final notifier = ref.read(playerProvider.notifier);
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
        height: 480,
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
                labelPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xxs,
                ),
                tabs: [
                  Tab(
                    key: const ValueKey('track-tab-audio'),
                    height: 48,
                    text: l10n.playerAudioTracks,
                  ),
                  Tab(
                    key: const ValueKey('track-tab-subtitle'),
                    height: 48,
                    text: l10n.playerSubtitleTracks,
                  ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  key: ValueKey(session),
                  children: [
                    _TrackList(
                      key: const ValueKey('track-list-audio'),
                      kind: PlayerTrackKind.audio,
                      tracks: state.audioTracks,
                      options: PlayerTrackMetadata.resolveAudio(
                        state.audioTracks,
                      ),
                      selectedIndex: state.audioTracks.indexWhere(
                        (t) => t == state.currentAudio,
                      ),
                      onSelect: (i) =>
                          notifier.setAudioTrack(state.audioTracks[i]),
                    ),
                    _TrackList(
                      key: const ValueKey('track-list-subtitle'),
                      kind: PlayerTrackKind.subtitle,
                      tracks: state.subtitleTracks,
                      options: PlayerTrackMetadata.resolveSubtitles(
                        state.subtitleTracks,
                        externalSubsMap: state.externalSubsMap,
                      ),
                      selectedIndex: state.subtitleTracks.indexWhere(
                        (t) => t == state.currentSubtitle,
                      ),
                      onSelect: (i) =>
                          notifier.setSubtitleTrack(state.subtitleTracks[i]),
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

class _TrackList extends ConsumerStatefulWidget {
  const _TrackList({
    super.key,
    required this.kind,
    required this.tracks,
    required this.options,
    required this.selectedIndex,
    required this.onSelect,
  });

  final PlayerTrackKind kind;
  final List<PlaybackTrack> tracks;
  final List<PlayerTrackMetadata> options;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  ConsumerState<_TrackList> createState() => _TrackListState();
}

class _TrackListState extends ConsumerState<_TrackList> {
  ScrollController? _controller;
  bool _originalNames = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<TrackPanelAction?> _sessionDialog(Widget panel) =>
      showDialog<TrackPanelAction>(
        context: context,
        builder: (_) => Consumer(
          builder: (context, ref, _) {
            ref.listen(
              playerProvider.select(
                (s) => (
                  s.playback.sessionId,
                  s.videoPath,
                  s.isLoading,
                  s.errorCode,
                ),
              ),
              (_, _) {
                if (ModalRoute.of(context)?.isCurrent == true) {
                  Navigator.pop(context);
                }
              },
            );
            return panel;
          },
        ),
      );

  Future<void> _showPanel(Widget panel, {TrackLabels? labels}) async {
    final session = ref.read(playerProvider).playback;
    final action = await _sessionDialog(panel);
    if (!mounted) return;
    final state = ref.read(playerProvider);
    if (state.playback.sessionId != session.sessionId ||
        state.videoPath != session.videoPath ||
        state.isLoading ||
        state.errorCode != null) {
      return;
    }
    if (action == TrackPanelAction.compare) {
      setState(() => _originalNames = true);
    }
    if (action != TrackPanelAction.feedback) return;
    final notifier = ref.read(playerProvider.notifier);
    final kind = widget.kind;
    await _sessionDialog(
      labels == null
          ? ParserFeedbackDialog.missing(
              kind: kind,
              video: state.videoPath,
              check: (name) => notifier.checkExpectedFile(kind, name),
            )
          : ParserFeedbackDialog.track(
              labels: labels,
              observed: widget.kind == PlayerTrackKind.audio
                  ? state.currentAudio
                  : state.currentSubtitle,
              change: notifier.lastManualTrackChange,
            ),
    );
  }

  void _checkMissing() {
    final check = ref
        .read(playerProvider.notifier)
        .checkMissingTracks(widget.kind);
    _showPanel(MissingTrackDialog(kind: widget.kind, check: check));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final scaler = MediaQuery.textScalerOf(context);
    final extent = math.max(
      56.0,
      (AppSpacing.md + scaler.scale(14) * 1.3 + scaler.scale(12) * 1.25)
          .ceilToDouble(),
    );
    return Column(
      children: [
        Expanded(
          child: widget.tracks.isEmpty
              ? Center(
                  child: Text(
                    l10n.playerNoTracks,
                    style: TextStyle(color: tokens.textMuted),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    // Keep the selected row visible even in a short landscape dialog.
                    final before =
                        math.max(
                          0,
                          (constraints.maxHeight / extent).floor() - 1,
                        ) ~/
                        2;
                    _controller ??= ScrollController(
                      initialScrollOffset:
                          math.max(0, widget.selectedIndex - before) * extent,
                    );
                    return ListView.builder(
                      controller: _controller,
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xxs,
                      ),
                      itemExtent: extent,
                      itemCount: widget.tracks.length,
                      itemBuilder: (context, i) {
                        final labels = TrackLabels(
                          l10n,
                          widget.tracks[i],
                          widget.options[i],
                          i + 1,
                          originalNames: _originalNames,
                        );
                        return _TrackRow(
                          labels: labels,
                          index: i,
                          selected: widget.selectedIndex == i,
                          onDetails: () => _showPanel(
                            TrackInfoDialog(labels: labels),
                            labels: labels,
                          ),
                          onSelect: () {
                            widget.onSelect(i);
                            Navigator.of(context).pop();
                          },
                        );
                      },
                    );
                  },
                ),
        ),
        Divider(height: 1, color: tokens.borderSubtle),
        Row(
          children: [
            Expanded(
              child: TextButton(
                key: ValueKey('track-missing-${widget.kind.name}'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _checkMissing,
                child: Text(
                  l10n.playerTrackMissing,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            if (_originalNames)
              Expanded(
                child: TextButton(
                  onPressed: () => setState(() => _originalNames = false),
                  child: Text(
                    l10n.playerTrackShowParsed,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.labels,
    required this.index,
    required this.selected,
    required this.onSelect,
    required this.onDetails,
  });
  final TrackLabels labels;
  final int index;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final l10n = context.l10n;
    final kind = labels.metadata.kind;
    final kindLabel = kind == PlayerTrackKind.audio
        ? l10n.playerAudioTracks
        : l10n.playerSubtitleTracks;
    final detail = labels.detail;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CurrentRowHighlight(
              selected: selected,
              accentColor: accent,
              borderRadius: BorderRadius.circular(AppRadii.md),
              child: Semantics(
                key: ValueKey('track-option-${kind.name}-$index'),
                button: true,
                selected: selected,
                label: '${labels.title}, ${detail ?? kindLabel}',
                onTap: onSelect,
                excludeSemantics: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: onSelect,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  labels.title,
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
                                if (detail != null)
                                  Text(
                                    detail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: tokens.textSecondary,
                                      fontSize: 12,
                                      height: 1.25,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Icon(
                              AppIcons.check,
                              key: ValueKey('track-selected-$index'),
                              size: 20,
                              color: accent,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!labels.isControl)
            Center(
              child: IconButton(
                key: ValueKey('track-details-${kind.name}-$index'),
                tooltip: l10n.playerTrackDetailsFor(labels.title),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                onPressed: onDetails,
                icon: Icon(
                  AppIcons.info,
                  color: tokens.textSecondary,
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
