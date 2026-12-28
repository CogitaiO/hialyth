import 'package:material_ui/material_ui.dart';

import '../../../widgets/animated_state_icon.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logger.dart';
import '../../../core/operation.dart';

import 'package:nekaido_pre/providers/repositories_provider.dart';

import '../../../../providers/player/player_provider.dart';
import '../../../../providers/library_provider.dart';
import '../../../../providers/settings_provider.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_typography.dart';
import '../../../core/localization/l10n.dart';
import '../../../utils/media_label_formatter.dart';
import '../../../widgets/current_row_highlight.dart';
import '../../../../widgets/glass_surface.dart';
import 'player_chrome_metrics.dart';

class PlayerSidebar extends ConsumerWidget {
  final FocusNode playerFocusNode;
  const PlayerSidebar({super.key, required this.playerFocusNode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final isOpen = ref.watch(playerProvider.select((s) => s.isSidebarOpen));
    final reduceTransparency = ref.watch(
      settingsProvider.select((s) => s.reduceTransparency),
    );

    return Positioned(
      top: 0,
      bottom: 0,
      right: 0,
      width: PlayerChromeMetrics.sidebarWidthFor(
        MediaQuery.sizeOf(context).width,
      ),
      child: ExcludeFocus(
        excluding: !isOpen,
        child: ExcludeSemantics(
          excluding: !isOpen,
          child: IgnorePointer(
            ignoring: !isOpen,
            child: AnimatedSlide(
              offset: isOpen ? Offset.zero : const Offset(1, 0),
              duration: AppMotion.resolveDuration(
                context,
                const Duration(milliseconds: 200),
              ),
              curve: Curves.easeOutCubic,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: GlassSurface(
                  reduceTransparency: reduceTransparency,
                  borderRadius: BorderRadius.zero,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: tokens.surfaceHover),
                      ),
                    ),
                    child: SafeArea(
                      left: false,
                      child: DefaultTabController(
                        length: 2,
                        child: Column(
                          children: [
                            Padding(
                              key: const ValueKey('player-sidebar-header'),
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.xs,
                                AppSpacing.xxs,
                                AppSpacing.xxs,
                                AppSpacing.xxs,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TabBar(
                                      key: const ValueKey(
                                        'player-sidebar-tabs',
                                      ),
                                      tabAlignment: TabAlignment.fill,
                                      labelColor: tokens.textPrimary,
                                      unselectedLabelColor:
                                          tokens.textSecondary,
                                      indicatorColor: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      dividerColor: tokens.borderSubtle,
                                      tabs: [
                                        Tab(
                                          key: const ValueKey(
                                            'player-sidebar-episodes-tab',
                                          ),
                                          height: 48,
                                          text: context.l10n.playerEpisodes,
                                        ),
                                        Tab(
                                          key: const ValueKey(
                                            'player-sidebar-notes-tab',
                                          ),
                                          height: 48,
                                          text: context.l10n.playerNotes,
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    key: const ValueKey('player-sidebar-close'),
                                    style: IconButton.styleFrom(
                                      minimumSize: const Size.square(48),
                                      padding: EdgeInsets.zero,
                                    ),
                                    tooltip: MaterialLocalizations.of(context)
                                        .closeButtonTooltip,
                                    icon: Icon(
                                      AppIcons.close,
                                      color: tokens.textSecondary,
                                    ),
                                    onPressed: () {
                                      FocusManager.instance.primaryFocus
                                          ?.unfocus();
                                      ref
                                          .read(playerProvider.notifier)
                                          .toggleSideBar();
                                      playerFocusNode.requestFocus();
                                    },
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: TabBarView(
                                children: [
                                  _buildEpisodeList(context, ref),
                                  const _EpisodeNoteTab(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEpisodeList(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final animeId = ref.watch(playerProvider.select((s) => s.animeId));
    final playlist = ref.watch(playerProvider.select((s) => s.playlist));
    final currentVideo = ref.watch(playerProvider.select((s) => s.videoPath));

    if (animeId == null || playlist.isEmpty) {
      return Center(
        child: Text(
          context.l10n.playerPlaylistEmpty,
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }

    final animeAsync = ref.watch(animeDetailsProvider(animeId));

    return animeAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) =>
          Center(child: SingleChildScrollView(child: _TitleReadError(animeId))),
      data: (anime) {
        if (anime == null) {
          return Center(child: Text(context.l10n.detailsTitleNotFound));
        }
        final labels = MediaLabelFormatter.fileLabels(playlist);
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          itemCount: playlist.length,
          itemBuilder: (context, index) {
            final path = playlist[index];
            final isCurrent = path == currentVideo;
            final isWatched = anime.watchedEpisodes.contains(path);
            final fileName = labels[index];
            final tokens = context.appTheme;
            final accent = tokens.accent;
            final accentInk = tokens.accentInk;

            return CurrentRowHighlight(
              selected: isCurrent,
              accentColor: accent,
              borderRadius: const BorderRadius.all(
                Radius.circular(AppRadii.md),
              ),
              child: ListTile(
                key: ValueKey('player-sidebar-episode-$index'),
                dense: true,
                minTileHeight: 48,
                visualDensity: VisualDensity.compact,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                ),
                horizontalTitleGap: AppSpacing.xs,
                leading: AnimatedStateIcon(
                  isCurrent
                      ? AppIcons.playCircle
                      : (isWatched
                            ? AppIcons.checkCircleOutline
                            : AppIcons.circleOutline),
                  color: isCurrent
                      ? accentInk
                      : (isWatched ? tokens.success : tokens.textSecondary),
                ),
                title: Text(
                  context.l10n.playerEpisodeNumber(index + 1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isCurrent ? accentInk : tokens.textPrimary,
                    fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                    fontSize: 14,
                    height: 1.25,
                  ),
                ),
                subtitle: Tooltip(
                  message: MediaLabelFormatter.detailedLocation(path),
                  child: Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      height: 1.2,
                    ),
                  ),
                ),
                onTap: () {
                  final notifier = ref.read(playerProvider.notifier);
                  notifier.toggleSideBar();

                  if (!isCurrent) {
                    notifier.loadVideo(animeId, path);
                  }
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _TitleReadError extends ConsumerWidget {
  const _TitleReadError(this.animeId);

  final int animeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.all(AppSpacing.sm),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.l10n.detailsLoadFailed, textAlign: TextAlign.center),
        TextButton(
          onPressed: () => ref.invalidate(animeDetailsProvider(animeId)),
          child: Text(context.l10n.commonRetry),
        ),
      ],
    ),
  );
}

class _EpisodeNoteTab extends ConsumerStatefulWidget {
  const _EpisodeNoteTab();

  @override
  ConsumerState<_EpisodeNoteTab> createState() => _EpisodeNoteTabState();
}

class _EpisodeNoteTabState extends ConsumerState<_EpisodeNoteTab> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _savingNote = false;
  bool _saveFailed = false;
  ({int animeId, String episodePath, int seconds, String text})? _failedNote;
  final Set<DateTime> _deletingNotes = {};

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (_focusNode.hasFocus) {
        final player = ref.read(playerProvider);
        if (player.isPlaying) {
          ref.read(playerProvider.notifier).togglePlay();
        }
      }
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _formatTime(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _saveNote(
    int animeId,
    String episodePath, {
    ({int animeId, String episodePath, int seconds, String text})? retry,
  }) async {
    if (_savingNote) return;
    final pending =
        retry ??
        (() {
          final text = _textController.text.trim();
          if (text.isEmpty) return null;
          return (
            animeId: animeId,
            episodePath: episodePath,
            seconds: ref.read(playerProvider).position.inSeconds,
            text: text,
          );
        })();
    if (pending == null) return;

    setState(() {
      _savingNote = true;
      _saveFailed = false;
    });
    OperationOutcome<bool> outcome;
    try {
      outcome = await ref
          .read(animeRepoProvider)
          .addNote(
            pending.animeId,
            pending.episodePath,
            pending.seconds,
            pending.text,
          );
    } catch (error, stack) {
      outcome = OperationFailure(
        OperationAttempt('mutation'),
        'saveNote',
        error,
        stack,
      );
    }
    if (!mounted) return;
    final succeeded = outcome.isSuccess;
    // Only clear the exact draft that was saved. Text edited while the write
    // was in flight is newer and must stay in the editor.
    final clearDraft = succeeded && _textController.text.trim() == pending.text;
    setState(() {
      _savingNote = false;
      _saveFailed = !succeeded;
      _failedNote = succeeded ? null : pending;
    });
    if (succeeded) {
      if (clearDraft) {
        _textController.clear();
        _focusNode.unfocus();
      }
      return;
    }
    if (outcome is! OperationFailure) {
      AppLog.error(
        'Note save failed.',
        event: 'anime.mutation.failed',
        source: 'player_sidebar',
        data: {
          ...OperationAttempt('mutation').fields,
          'stage': 'saveNote',
          'reason': FailureReason.unknown.name,
          'animeId': pending.animeId,
        },
      );
    }
  }

  Future<void> _deleteNote(int animeId, DateTime createdAt) async {
    if (_deletingNotes.contains(createdAt)) return;
    setState(() => _deletingNotes.add(createdAt));
    OperationOutcome<bool> outcome;
    try {
      outcome = await ref
          .read(animeRepoProvider)
          .deleteNote(animeId, createdAt);
    } catch (error, stack) {
      outcome = OperationFailure(
        OperationAttempt('mutation'),
        'deleteNote',
        error,
        stack,
      );
    }
    if (!mounted) return;
    setState(() => _deletingNotes.remove(createdAt));
    if (outcome.isSuccess) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(context.l10n.playerNoteDeleteFailed),
        action: SnackBarAction(
          label: context.l10n.commonRetry,
          onPressed: () => _deleteNote(animeId, createdAt),
        ),
      ),
    );
    if (outcome is! OperationFailure) {
      AppLog.error(
        'Note delete failed.',
        event: 'anime.mutation.failed',
        source: 'player_sidebar',
        data: {
          ...OperationAttempt('mutation').fields,
          'stage': 'deleteNote',
          'reason': FailureReason.unknown.name,
          'animeId': animeId,
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final animeId = ref.watch(playerProvider.select((s) => s.animeId));
    final currentPath = ref.watch(playerProvider.select((s) => s.videoPath));
    final positionSeconds = ref.watch(
      playerProvider.select((s) => s.position.inSeconds),
    );

    if (animeId == null || currentPath == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text(
            l10n.playerVideoRequiredForNotes,
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.textSecondary),
          ),
        ),
      );
    }

    final animeAsync = ref.watch(animeDetailsProvider(animeId));
    final accent = theme.colorScheme.primary;
    final time = _formatTime(positionSeconds);
    return CustomScrollView(
      key: const ValueKey('player-notes-scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.editNote, size: 16, color: tokens.textMuted),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        l10n.playerNotesAtTime(time),
                        key: const ValueKey('player-note-timecode'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.monoSmall.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('player-note-field'),
                        controller: _textController,
                        focusNode: _focusNode,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 14,
                        ),
                        decoration: InputDecoration(
                          hintText: l10n.playerAddNoteHint,
                          hintStyle: TextStyle(color: tokens.textSecondary),
                          filled: true,
                          fillColor: tokens.surfaceSubtle,
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadii.lg),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.sm,
                          ),
                        ),
                        onChanged: (_) {
                          if (_saveFailed || _failedNote != null) {
                            setState(() {
                              _saveFailed = false;
                              _failedNote = null;
                            });
                          }
                        },
                        onSubmitted: (_) => _saveNote(animeId, currentPath),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    IconButton(
                      key: const ValueKey('player-note-save'),
                      tooltip: l10n.playerSaveNote,
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(48),
                        padding: EdgeInsets.zero,
                        backgroundColor: accent.withValues(alpha: 0.18),
                      ),
                      icon: Icon(AppIcons.add, color: accent),
                      onPressed: _savingNote
                          ? null
                          : () => _saveNote(animeId, currentPath),
                    ),
                  ],
                ),
                if (_saveFailed && _failedNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.playerNoteSaveFailed,
                            key: const ValueKey('player-note-save-error'),
                            style: TextStyle(
                              color: tokens.warning,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('player-note-save-retry'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: _savingNote
                              ? null
                              : () {
                                  final retry = _failedNote;
                                  if (retry == null) return;
                                  _saveNote(
                                    retry.animeId,
                                    retry.episodePath,
                                    retry: retry,
                                  );
                                },
                          child: Text(l10n.commonRetry),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Divider(color: tokens.borderSubtle, height: 1),
        ),
        ...animeAsync.when(
          loading: () => [
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          ],
          error: (_, _) => [
            SliverToBoxAdapter(child: _TitleReadError(animeId)),
          ],
          data: (anime) {
            if (anime == null) {
              return [
                SliverToBoxAdapter(
                  child: Center(child: Text(l10n.detailsTitleNotFound)),
                ),
              ];
            }
            final episodeNotes =
                anime.notes.where((n) => n.episodePath == currentPath).toList()
                  ..sort(
                    (a, b) => (a.timestampSeconds ?? 0).compareTo(
                      b.timestampSeconds ?? 0,
                    ),
                  );
            if (episodeNotes.isEmpty) {
              return [
                SliverToBoxAdapter(
                  child: Padding(
                    key: const ValueKey('player-notes-empty'),
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.md,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.notes, size: 32, color: tokens.textMuted),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          l10n.playerNoNotes,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          l10n.playerNotesScopeHint,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ];
            }

            return [
              SliverPadding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                sliver: SliverList.builder(
                  itemCount: episodeNotes.length,
                  itemBuilder: (context, index) {
                    final note = episodeNotes[index];
                    final timestamp = note.timestampSeconds ?? 0;

                    return ListTile(
                      key: ValueKey('player-note-$index'),
                      minTileHeight: 48,
                      visualDensity: VisualDensity.compact,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      leading: TextButton(
                        key: ValueKey('player-note-time-$index'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          backgroundColor: accent.withValues(alpha: 0.18),
                          foregroundColor: accent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadii.sm),
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () {
                          ref
                              .read(playerProvider.notifier)
                              .seek(Duration(seconds: timestamp));
                          ref.read(playerProvider.notifier).showUi();
                        },
                        child: Text(
                          _formatTime(timestamp),
                          style: AppTypography.monoSmall.copyWith(
                            color: accent,
                          ),
                        ),
                      ),
                      title: Text(
                        note.text ?? '',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 14,
                        ),
                      ),
                      trailing: IconButton(
                        key: ValueKey('player-note-delete-$index'),
                        tooltip: l10n.playerDeleteNote,
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(48),
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          AppIcons.delete,
                          color: tokens.textSecondary,
                          size: 20,
                        ),
                        onPressed:
                            note.createdAt == null ||
                                _deletingNotes.contains(note.createdAt)
                            ? null
                            : () => _deleteNote(animeId, note.createdAt!),
                      ),
                    );
                  },
                ),
              ),
            ];
          },
        ),
      ],
    );
  }
}
