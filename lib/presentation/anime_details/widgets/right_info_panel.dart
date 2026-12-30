import '../../../../core/operation.dart';
import '../../../../data/services/android_documents.dart';
import '../../../../data/services/metadata_sanitizer.dart';

import 'package:material_ui/material_ui.dart';

import '../../../widgets/animated_state_icon.dart';
import '../../../widgets/current_row_highlight.dart';
import '../../../widgets/expandable_description.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/anime.dart';
import '../../../../providers/library_provider.dart';
import '../../../../providers/metadata_provider.dart';
import '../../../../providers/repositories_provider.dart';
import '../../../../utils/os_utils.dart';
import '../../../../utils/media_label_formatter.dart';
import '../../../widgets/metadata_tags.dart';
import '../../widgets/parser_feedback_dialog.dart';
import '../../player/player_screen.dart';
import '../../library/direct_storage_actions.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../core/localization/l10n.dart';

class RightInfoPanel extends ConsumerStatefulWidget {
  const RightInfoPanel({
    super.key,
    required this.anime,
    this.header,
    this.episodesKey,
    this.showTitle = true,
  });
  final Anime anime;
  final Widget? header;
  final Key? episodesKey;
  final bool showTitle;
  @override
  ConsumerState<RightInfoPanel> createState() => _RightInfoPanelState();
}

class _RightInfoPanelState extends ConsumerState<RightInfoPanel> {
  bool _checkingEpisode = false;
  // A stale selection clears the cue but keeps the in-flight check reserved.
  String? _openingPath;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _openingPath = null;
  }

  @override
  void didUpdateWidget(RightInfoPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.anime.id != oldWidget.anime.id) {
      _openingPath = null;
    }
  }

  Future<void> _openFolder(String? path, TargetPlatform platform) async {
    final opened = await OSUtils.openFolder(path, platform: platform);
    if (opened || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.detailsOpenFolderFailed)),
    );
  }

  Future<OperationOutcome<void>?> _openEpisode(String path) async {
    final route = ModalRoute.of(context);
    if (_checkingEpisode || route == null || !route.isCurrent) return null;

    final animeId = widget.anime.id;
    final details = ref.read(animeDetailsProvider(animeId)).value;
    if (details?.episodePaths.contains(path) != true) return null;

    setState(() {
      _checkingEpisode = true;
      _openingPath = path;
    });
    try {
      final outcome = await AndroidDocuments.probe(path);
      // A popped route can still be mounted during its reverse transition.
      if (!mounted || !route.isCurrent || _openingPath == null) return null;
      if (outcome is Applied<void>) {
        Navigator.of(context).push(
          AppMotion.pageRoute<void>(
            context,
            builder: (_) => PlayerScreen(animeId: animeId, videoPath: path),
          ),
        );
      }
      return outcome;
    } finally {
      if (mounted) {
        setState(() {
          _checkingEpisode = false;
          _openingPath = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final anime = widget.anime;
    ref.listen(animeDetailsProvider(anime.id), (_, next) {
      final path = _openingPath;
      if (path != null && next.value?.episodePaths.contains(path) != true) {
        setState(() {
          _openingPath = null;
        });
      }
    });
    final paths = anime.sortedEpisodes;
    final fileLabels = MediaLabelFormatter.fileLabels(paths);
    final tokens = context.appTheme;
    final text = Theme.of(context).textTheme;
    final platform = Theme.of(context).platform;
    final boundSource = anime.boundSource;
    final metadataSourceName = anime.hasMetadata && boundSource != null
        ? ref.watch(metadataRegistryProvider).byId(boundSource)?.displayName ??
              boundSource
        : null;
    final canOpenFolder = OSUtils.canOpenFolder(
      anime.folderPath,
      platform: platform,
    );
    return CustomScrollView(
      slivers: [
        if (widget.header != null) SliverToBoxAdapter(child: widget.header),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showTitle) ...[
                Text(
                  anime.title,
                  style: Theme.of(context).textTheme.displayLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 16),
              ],
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _DetailFact(
                    icon: AppIcons.videoLibrary,
                    label: Text(context.l10n.detailsEpisodes(paths.length)),
                  ),
                  if (canOpenFolder)
                    ActionChip(
                      avatar: Icon(
                        AppIcons.folder,
                        size: 16,
                        color: tokens.accentInk,
                      ),
                      backgroundColor: tokens.detailsChipSurface,
                      label: Text(context.l10n.detailsOpenFolder),
                      onPressed: () => _openFolder(anime.folderPath, platform),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Divider(color: tokens.borderSubtle, height: AppSpacing.lg),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.detailsDescription,
                      style: text.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    if (anime.descripion != null)
                      ExpandableDescription(
                        text: MetadataSanitizer.cleanDescription(
                          anime.descripion!,
                        ),
                      )
                    else
                      Text(
                        context.l10n.detailsNoDescription,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyLarge?.copyWith(
                          color: tokens.textSecondary,
                          height: 1.55,
                        ),
                      ),
                  ],
                ),
              ),
              if (anime.genres.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                MetadataTagSection(
                  key: const ValueKey('anime-details-genres'),
                  title: context.l10n.detailsGenres,
                  tags: anime.genres,
                ),
              ],
              if (metadataSourceName != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(context.l10n.detailsMetadata, style: text.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context.l10n.detailsMetadataSource(metadataSourceName),
                  key: const ValueKey('anime-metadata-source'),
                  style: text.bodySmall?.copyWith(color: tokens.textSecondary),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Text(
                context.l10n.detailsEpisodesLabel,
                key: widget.episodesKey,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (paths.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(context.l10n.detailsNoEpisodes),
                ),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: paths.length,
          itemBuilder: (context, index) => EpisodeRow(
            key: ValueKey(paths[index]),
            anime: anime,
            path: paths[index],
            fileLabel: fileLabels[index],
            number: index + 1,
            isOpening: _openingPath == paths[index],
            onOpen: _checkingEpisode ? null : _openEpisode,
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _DetailFact extends StatelessWidget {
  const _DetailFact({required this.icon, required this.label});

  final IconData icon;
  final Widget label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: context.appTheme.textMuted),
      const SizedBox(width: AppSpacing.xs),
      Flexible(
        child: DefaultTextStyle(
          style: Theme.of(context).textTheme.labelLarge!
              .copyWith(color: context.appTheme.textSecondary),
          child: label,
        ),
      ),
    ],
  );
}

class EpisodeRow extends ConsumerStatefulWidget {
  const EpisodeRow({
    super.key,
    required this.anime,
    required this.path,
    required this.fileLabel,
    required this.number,
    required this.isOpening,
    required this.onOpen,
  });
  final Anime anime;
  final String path;
  final String fileLabel;
  final int number;
  final bool isOpening;
  final Future<OperationOutcome<void>?> Function(String path)? onOpen;
  @override
  ConsumerState<EpisodeRow> createState() => _EpisodeRowState();
}

class _EpisodeRowState extends ConsumerState<EpisodeRow> {
  late Future<OperationOutcome<void>> _probe;
  bool _updatingWatched = false;

  @override
  void initState() {
    super.initState();
    _startProbe();
  }

  @override
  void didUpdateWidget(EpisodeRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _startProbe();
    }
  }

  void _startProbe({OperationAttempt? retryOf}) {
    _probe = AndroidDocuments.probe(widget.path, retryOf: retryOf);
  }

  void _retry(OperationFailure? failure) {
    setState(() {
      _startProbe(retryOf: failure?.attempt);
    });
  }

  Future<void> _play() async {
    final animeId = widget.anime.id;
    final path = widget.path;
    final outcome = await widget.onOpen?.call(path);
    if (outcome is OperationFailure &&
        mounted &&
        widget.anime.id == animeId &&
        widget.path == path) {
      setState(() {
        _probe = Future.value(outcome);
      });
    }
  }

  Future<void> _openFolder(String path, TargetPlatform platform) async {
    final opened = await OSUtils.openFolder(path, platform: platform);
    if (opened || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.detailsOpenFolderFailed)),
    );
  }

  Future<void> _toggleWatched(bool watched) async {
    if (_updatingWatched) return;
    setState(() => _updatingWatched = true);
    final repo = ref.read(animeRepoProvider);
    OperationOutcome<bool> outcome;
    try {
      outcome = watched
          ? await repo.markEpisodeUnwatched(widget.anime.id, widget.path)
          : await repo.markEpisodeAsWatchedOutcome(
              widget.anime.id,
              widget.path,
            );
    } catch (error, stack) {
      outcome = OperationFailure(
        OperationAttempt('mutation'),
        watched ? 'markUnwatched' : 'markWatched',
        error,
        stack,
      );
    }
    if (!mounted) return;
    setState(() => _updatingWatched = false);
    if (outcome is OperationFailure) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.commonOperationFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<OperationOutcome<void>>(
    future: _probe,
    builder: (context, snapshot) {
      final outcome = snapshot.data;
      final failure = outcome is OperationFailure ? outcome : null;
      final missing = failure?.reason == FailureReason.missing;
      final roots = {
        ...widget.anime.sourceFolders,
        if (widget.anime.folderPath case final String path) path,
      }.where((root) => root.isNotEmpty).toList();
      final reconnect =
          failure?.reason == FailureReason.accessDenied && roots.isNotEmpty;
      final blocked = failure != null || snapshot.hasError;
      final status = !blocked
          ? null
          : failure?.reason == FailureReason.accessDenied
          ? context.l10n.detailsFileAccessDenied
          : missing
          ? context.l10n.detailsMissingFile
          : context.l10n.detailsFileUnavailable;
      final watched = widget.anime.watchedEpisodes.contains(widget.path);
      final tokens = context.appTheme;
      final accentInk = tokens.accentInk;
      final saved = widget.anime.savedSecondsFor(widget.path);
      final time = MediaLabelFormatter.playbackTime(saved);
      final hasResume = saved > 0 && !blocked && !watched;
      final platform = Theme.of(context).platform;
      final locationPath = OSUtils.fileLocationPath(
        widget.path,
        platform: platform,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
        ),
        child: Material(
          color: Colors.transparent,
          child: CurrentRowHighlight(
            selected: hasResume,
            borderRadius: BorderRadius.zero,
            child: ListTile(
              selected: hasResume,
              selectedTileColor: Colors.transparent,
              selectedColor: tokens.textPrimary,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xxs,
              ),
              leading: widget.isOpening
                  ? Semantics(
                      liveRegion: true,
                      label: context.l10n.playerLoading,
                      child: AppMotion.isReduced(context)
                          ? Icon(AppIcons.planned, color: accentInk)
                          : SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: accentInk,
                              ),
                            ),
                    )
                  : AnimatedStateIcon(
                      blocked
                          ? AppIcons.imageBroken
                          : watched
                          ? AppIcons.checkCircle
                          : AppIcons.playCircleOutline,
                      color: blocked ? tokens.warning : accentInk,
                    ),
              title: Text(
                context.l10n.detailsEpisodeNumber(widget.number),
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontWeight: hasResume ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (status != null)
                    Text(
                      status,
                      style: TextStyle(
                        color: context.appTheme.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (status != null && widget.onOpen != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: ValueKey('episode-retry-${widget.path}'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () async {
                          if (reconnect &&
                              !await reconnectMediaFolder(context, roots)) {
                            return;
                          }
                          if (mounted) _retry(failure);
                        },
                        child: Text(
                          reconnect
                              ? context.l10n.folderReconnect
                              : context.l10n.commonRetry,
                        ),
                      ),
                    ),
                  if (saved > 0 && !missing)
                    Text(
                      context.l10n.detailsSavedPosition(time),
                      style: TextStyle(
                        color: accentInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  Tooltip(
                    message: MediaLabelFormatter.detailedLocation(widget.path),
                    child: Text(
                      widget.fileLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: hasResume
                            ? tokens.textSecondary
                            : context.appTheme.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              onTap: blocked || widget.onOpen == null ? null : _play,
              trailing: PopupMenuButton<String>(
                popUpAnimationStyle: AppMotion.popup(context),
                color: tokens.menuSurface,
                icon: const Icon(AppIcons.more),
                tooltip: context.l10n.detailsMoreOptions,
                onSelected: (value) {
                  if (value == 'feedback') {
                    final dialog = ParserFeedbackDialog.episode(
                      video: widget.path,
                      group: widget.anime.title,
                    );
                    showDialog<void>(context: context, builder: (_) => dialog);
                    return;
                  }
                  if (value == 'folder') {
                    if (locationPath != null) {
                      _openFolder(locationPath, platform);
                    }
                    return;
                  }
                  _toggleWatched(watched);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'watched',
                    child: Text(
                      watched
                          ? context.l10n.detailsMarkUnwatched
                          : context.l10n.detailsMarkWatched,
                    ),
                  ),
                  if (locationPath != null)
                    PopupMenuItem(
                      value: 'folder',
                      child: Text(context.l10n.detailsOpenFileLocation),
                    ),
                  PopupMenuItem(
                    value: 'feedback',
                    child: Text(context.l10n.feedbackStart),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
