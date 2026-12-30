import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme_extension.dart';
import 'app_sheet.dart';
import 'artwork_theme_scope.dart';

enum MediaMetadataAction { fetch, search }

/// Shared metadata action sheet for Anime and Manga details.
///
/// [idPrefix] keeps the per-surface keys stable so existing integrations and
/// tests can address the options without sharing state between media kinds.
Future<MediaMetadataAction?> showMediaMetadataActions(
  BuildContext context, {
  required String idPrefix,
  required String sourceName,
}) {
  final l10n = context.l10n;
  final textTheme = Theme.of(context).textTheme;
  final tokens = context.appTheme;
  return showAppSheet<MediaMetadataAction>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => inheritAppTheme(
      context,
      SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Text(l10n.detailsMetadata, style: textTheme.titleLarge),
              ),
              ListTile(
                key: ValueKey('$idPrefix-fetch'),
                minTileHeight: 64,
                leading: const Icon(AppIcons.rescan),
                title: Text(l10n.metadataFetchOption),
                subtitle: Text(
                  l10n.metadataFetchOptionHint,
                  style: TextStyle(color: tokens.textMuted),
                ),
                onTap: () =>
                    Navigator.of(sheetContext).pop(MediaMetadataAction.fetch),
              ),
              ListTile(
                key: ValueKey('$idPrefix-search'),
                minTileHeight: 64,
                leading: const Icon(AppIcons.search),
                title: Text(l10n.metadataManualOption),
                subtitle: Text(
                  l10n.metadataSearchOptionHint(sourceName),
                  style: TextStyle(color: tokens.textMuted),
                ),
                onTap: () =>
                    Navigator.of(sheetContext).pop(MediaMetadataAction.search),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
