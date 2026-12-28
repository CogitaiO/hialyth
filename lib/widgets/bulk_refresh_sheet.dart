import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/localization/l10n.dart';
import '../core/localization/metadata_messages.dart';
import '../l10n/app_localizations.dart';
import '../data/services/bulk_metadata_refresh_service.dart';
import '../providers/bulk_refresh_provider.dart';
import '../providers/metadata_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme_extension.dart';
import 'app_sheet.dart';

Future<void> showBulkRefreshSheet(
  BuildContext context, {
  required BulkRefreshScope scope,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(bulkRefreshProvider).running) {
    container.read(bulkRefreshProvider.notifier).reset();
  }
  return showAppSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => BulkRefreshSheet(scope: scope),
  );
}

/// Explicit bulk metadata refresh chooser, progress and result report.
class BulkRefreshSheet extends ConsumerStatefulWidget {
  const BulkRefreshSheet({super.key, required this.scope});

  final BulkRefreshScope scope;

  @override
  ConsumerState<BulkRefreshSheet> createState() => _BulkRefreshSheetState();
}

class _BulkRefreshSheetState extends ConsumerState<BulkRefreshSheet> {
  BulkRefreshMode _mode = BulkRefreshMode.missingMetadata;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final state = ref.watch(bulkRefreshProvider);
    final settings = ref.watch(settingsProvider);
    final registry = ref.watch(metadataRegistryProvider);
    final scope = state.scope ?? widget.scope;
    final sourceId =
        state.sourceId ??
        (scope == BulkRefreshScope.anime
            ? settings.animeMetadataSource
            : settings.mangaMetadataSource);
    final sourceName = registry.resolve(sourceId).displayName;
    final title = scope == BulkRefreshScope.anime
        ? l10n.bulkRefreshAnimeTitle
        : l10n.bulkRefreshMangaTitle;
    return PopScope(
      canPop: !state.running,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.lg,
          ),
          child: Column(
            key: const ValueKey('bulk-refresh-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: tokens.textPrimary),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('bulk-refresh-close-top'),
                    tooltip: l10n.dialogClose,
                    icon: const Icon(AppIcons.close),
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: state.running
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (state.running)
                _buildRunning(l10n, tokens, state)
              else if (state.error != null)
                _buildError(context, l10n, tokens, state)
              else if (state.hasFinished)
                _buildReport(context, l10n, tokens, state)
              else
                _buildChooser(context, l10n, tokens, sourceName, scope),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChooser(
    BuildContext context,
    AppLocalizations l10n,
    AppThemeExtension tokens,
    String sourceName,
    BulkRefreshScope scope,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.bulkRefreshUsesSource(sourceName),
          key: const ValueKey('bulk-refresh-source'),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: tokens.textSecondary),
        ),
        const SizedBox(height: AppSpacing.sm),
        _BulkModeTile(
          key: const ValueKey('bulk-refresh-mode-missing-metadata'),
          title: l10n.bulkRefreshModeMissingMetadata,
          description: l10n.bulkRefreshModeMissingMetadataDescription,
          selected: _mode == BulkRefreshMode.missingMetadata,
          onTap: () => setState(() => _mode = BulkRefreshMode.missingMetadata),
        ),
        const SizedBox(height: AppSpacing.xs),
        _BulkModeTile(
          key: const ValueKey('bulk-refresh-mode-missing-genres'),
          title: l10n.bulkRefreshModeMissingGenres,
          description: l10n.bulkRefreshModeMissingGenresDescription,
          selected: _mode == BulkRefreshMode.missingGenres,
          onTap: () => setState(() => _mode = BulkRefreshMode.missingGenres),
        ),
        const SizedBox(height: AppSpacing.xs),
        _BulkModeTile(
          key: const ValueKey('bulk-refresh-mode-all'),
          title: l10n.bulkRefreshModeAll,
          description: l10n.bulkRefreshModeAllDescription(sourceName),
          selected: _mode == BulkRefreshMode.all,
          onTap: () => setState(() => _mode = BulkRefreshMode.all),
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: AppSpacing.xs,
          children: [
            TextButton(
              key: const ValueKey('bulk-refresh-dialog-cancel'),
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.dialogCancel),
            ),
            FilledButton(
              key: const ValueKey('bulk-refresh-start'),
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => ref
                  .read(bulkRefreshProvider.notifier)
                  .start(scope: scope, mode: _mode),
              child: Text(l10n.bulkRefreshStart),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRunning(
    AppLocalizations l10n,
    AppThemeExtension tokens,
    BulkRefreshState state,
  ) {
    final progress = state.total > 0
        ? (state.processed / state.total).clamp(0.0, 1.0)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          key: const ValueKey('bulk-refresh-progress'),
          value: progress,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          state.total == 0
              ? l10n.libraryLoading
              : l10n.bulkRefreshRunning(state.processed, state.total),
          key: const ValueKey('bulk-refresh-progress-label'),
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: tokens.textPrimary),
        ),
        if (state.currentTitle != null && state.currentTitle!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            state.currentTitle!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: tokens.textMuted),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton(
          key: const ValueKey('bulk-refresh-cancel'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: state.cancelling
              ? null
              : () => ref.read(bulkRefreshProvider.notifier).cancel(),
          child: Text(l10n.bulkRefreshCancel),
        ),
      ],
    );
  }

  Widget _buildError(
    BuildContext context,
    AppLocalizations l10n,
    AppThemeExtension tokens,
    BulkRefreshState state,
  ) {
    final isReadFailure = state.errorStage != BulkRefreshFailureStage.refresh;
    final reasonMessage = state.error == null || isReadFailure
        ? ''
        : l10n.metadataMessage(state.error!);
    final heading = isReadFailure
        ? l10n.bulkRefreshError
        : l10n.bulkRefreshStoppedTitle;
    final body = isReadFailure
        ? l10n.bulkRefreshReadFailed
        : state.total > 0
        ? l10n.bulkRefreshStoppedAt(state.processed, state.total)
        : l10n.bulkRefreshStoppedBody;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          heading,
          key: const ValueKey('bulk-refresh-error'),
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: tokens.destructive),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          body,
          key: const ValueKey('bulk-refresh-error-body'),
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: tokens.textSecondary),
        ),
        if (reasonMessage.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            reasonMessage,
            key: const ValueKey('bulk-refresh-error-reason'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: tokens.textMuted),
          ),
        ],
        _buildActions(context, l10n, tokens, state),
      ],
    );
  }

  Widget _buildReport(
    BuildContext context,
    AppLocalizations l10n,
    AppThemeExtension tokens,
    BulkRefreshState state,
  ) {
    final report = state.report!;
    final issues = <(String, String)>[];
    for (final entry in report.issues.entries) {
      if (entry.value <= 0) continue;
      final message = l10n.metadataMessage(entry.key);
      if (message.isEmpty) continue;
      issues.add((entry.key.name, '${entry.value} · $message'));
    }
    return Column(
      key: const ValueKey('bulk-refresh-report'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          report.cancelled
              ? l10n.bulkRefreshCancelledTitle
              : report.failed > 0
              ? l10n.bulkRefreshPartialTitle
              : l10n.bulkRefreshCompleteTitle,
          key: const ValueKey('bulk-refresh-report-title'),
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: tokens.textPrimary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(l10n.bulkRefreshReportUpdated(report.updated)),
        const SizedBox(height: AppSpacing.xs),
        Text(l10n.bulkRefreshReportSkipped(report.skipped)),
        const SizedBox(height: AppSpacing.xs),
        Text(l10n.bulkRefreshReportAmbiguous(report.ambiguous)),
        const SizedBox(height: AppSpacing.xs),
        Text(l10n.bulkRefreshReportFailed(report.failed)),
        if (issues.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final (reason, line) in issues)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: Text(
                line,
                key: ValueKey('bulk-refresh-issue-$reason'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.textSecondary),
              ),
            ),
        ],
        _buildActions(context, l10n, tokens, state),
      ],
    );
  }

  Widget _buildActions(
    BuildContext context,
    AppLocalizations l10n,
    AppThemeExtension tokens,
    BulkRefreshState state,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.canRetry) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            l10n.bulkRefreshRetryRemaining,
            key: const ValueKey('bulk-refresh-retry-note'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: tokens.textMuted),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        if (state.canRetry)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.xs,
            children: [
              TextButton(
                key: const ValueKey('bulk-refresh-close'),
                style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.dialogClose),
              ),
              FilledButton(
                key: const ValueKey('bulk-refresh-retry'),
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: () => ref.read(bulkRefreshProvider.notifier).retry(),
                child: Text(l10n.dialogRetry),
              ),
            ],
          )
        else
          FilledButton(
            key: const ValueKey('bulk-refresh-close'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.dialogClose),
          ),
      ],
    );
  }
}

class _BulkModeTile extends StatelessWidget {
  const _BulkModeTile({
    super.key,
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return ListTile(
      selected: selected,
      selectedTileColor: tokens.selectedCardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      minTileHeight: 48,
      leading: Icon(
        selected ? AppIcons.checkCircle : AppIcons.circleOutline,
        color: selected ? tokens.accentInk : tokens.textMuted,
      ),
      title: Text(title, style: TextStyle(color: tokens.textPrimary)),
      subtitle: Text(
        description,
        style: TextStyle(color: tokens.textSecondary),
      ),
      onTap: onTap,
    );
  }
}
