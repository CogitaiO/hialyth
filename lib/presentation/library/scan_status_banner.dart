import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/localization/metadata_messages.dart';
import '../../core/localization/scan_messages.dart';
import '../../core/operation.dart';
import 'library_folder_actions.dart';
import '../../providers/scan_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';

String scanOutcomeMessage(BuildContext context, ScanState scan) {
  return switch (scan.outcome) {
    ScanOutcome.running => context.l10n.libraryScanningFolder,
    ScanOutcome.stopping => context.l10n.libraryScanStopping,
    ScanOutcome.cancelled => context.l10n.libraryScanCancelled,
    ScanOutcome.failed => context.l10n.scanProblem(
      scan.failureReasons,
      partial: scan.committed > 0,
    ),
    ScanOutcome.warning when scan.unclassified > 0 =>
      context.l10n.libraryUnclassified(scan.unclassified),
    ScanOutcome.warning when scan.metadataIssues.length == 1 =>
      context.l10n.metadataMessage(scan.metadataIssues.keys.single),
    ScanOutcome.warning => context.l10n.libraryMetadataWarning,
    ScanOutcome.completed => context.l10n.settingsScanCompleted,
    ScanOutcome.idle => '',
  };
}

/// Height needed by a pinned [ScanStatusBanner], including its bottom margin.
///
/// The widest action ("Try again") is reserved when measuring the text so
/// failure copy wraps instead of clipping at 320 dp with 1.3 text scale.
double scanStatusBannerExtent(BuildContext context, ScanState scan) {
  final outcome = scan.outcome;
  if (outcome == ScanOutcome.idle) return 0;
  final style = Theme.of(context).textTheme.bodySmall!.copyWith(height: 1.3);
  final width = MediaQuery.sizeOf(context).width;
  final textWidth = math.max(80.0, width - 32 - 18 - 16 - 8 - 110);
  final painter = TextPainter(
    text: TextSpan(text: scanOutcomeMessage(context, scan), style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 3,
  )..layout(maxWidth: textWidth);
  final rowHeight = math.max(48.0, painter.height);
  final busy =
      outcome == ScanOutcome.running || outcome == ScanOutcome.stopping;
  return rowHeight + 12 + (busy ? 2 : 0) + 8;
}

/// Shared in-context feedback for a manual scan.
///
/// It distinguishes running, stopping, local failure with failed-folder Retry,
/// cancellation, metadata-only warnings, and completion. The same widget is
/// used by the phone header, drawer, Settings and wide library top bars.
class ScanStatusBanner extends ConsumerWidget {
  const ScanStatusBanner({super.key, this.margin = EdgeInsets.zero});

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = ref.watch(scanProvider);
    final outcome = scan.outcome;
    if (outcome == ScanOutcome.idle) return const SizedBox.shrink();

    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    final message = scanOutcomeMessage(context, scan);
    final (Color accent, Widget leading) = switch (outcome) {
      ScanOutcome.running || ScanOutcome.stopping => (
        scheme.primary,
        SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: scheme.primary,
          ),
        ),
      ),
      ScanOutcome.failed => (
        scan.committed > 0 ? tokens.warning : tokens.danger,
        Icon(
          Icons.error_outline_rounded,
          size: 18,
          color: scan.committed > 0 ? tokens.warning : tokens.danger,
        ),
      ),
      ScanOutcome.cancelled => (
        tokens.textMuted,
        Icon(AppIcons.close, size: 18, color: tokens.textMuted),
      ),
      ScanOutcome.warning => (
        tokens.warning,
        Icon(Icons.warning_amber_rounded, size: 18, color: tokens.warning),
      ),
      ScanOutcome.completed => (
        tokens.success,
        Icon(AppIcons.checkCircle, size: 18, color: tokens.success),
      ),
      ScanOutcome.idle => (tokens.textMuted, const SizedBox.shrink()),
    };
    final actionStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(48, 48),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      foregroundColor: tokens.textPrimary,
    );
    final denied = scan.failureReasons.contains(FailureReason.accessDenied);
    final Widget? action = switch (outcome) {
      ScanOutcome.running => TextButton(
        key: const ValueKey('scan-cancel'),
        style: actionStyle,
        onPressed: () => ref.read(scanProvider.notifier).cancel(),
        child: Text(context.l10n.dialogCancel),
      ),
      ScanOutcome.failed => TextButton(
        key: const ValueKey('scan-retry'),
        style: actionStyle,
        onPressed: denied
            ? () => addLibraryFolder(context, ref)
            : () => ref.read(scanProvider.notifier).retryFailed(),
        child: Text(
          denied ? context.l10n.folderReconnect : context.l10n.commonRetry,
        ),
      ),
      ScanOutcome.cancelled ||
      ScanOutcome.warning ||
      ScanOutcome.completed => IconButton(
        key: const ValueKey('scan-dismiss'),
        tooltip: context.l10n.dialogClose,
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          foregroundColor: tokens.textMuted,
        ),
        onPressed: () => ref.read(scanProvider.notifier).dismissResult(),
        icon: Icon(AppIcons.close, size: 18),
      ),
      ScanOutcome.stopping || ScanOutcome.idle => null,
    };
    final busy =
        outcome == ScanOutcome.running || outcome == ScanOutcome.stopping;

    return Padding(
      padding: margin,
      child: Semantics(
        liveRegion: true,
        container: true,
        label: message,
        child: Material(
          color: tokens.containerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            side: BorderSide(color: accent.withValues(alpha: .35)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: tokens.textPrimary, height: 1.3),
                      ),
                    ),
                    ?action,
                  ],
                ),
              ),
              if (busy)
                LinearProgressIndicator(
                  minHeight: 2,
                  color: scheme.primary,
                  backgroundColor: tokens.surfaceSubtle,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pins [ScanStatusBanner] under the phone library header while a scan result
/// or active job needs attention.
class ScanBannerHeaderDelegate extends SliverPersistentHeaderDelegate {
  const ScanBannerHeaderDelegate({required this.extent, required this.child});

  final double extent;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: context.appTheme.pageSurface,
      child: Align(alignment: Alignment.topCenter, child: child),
    );
  }

  @override
  bool shouldRebuild(covariant ScanBannerHeaderDelegate oldDelegate) =>
      oldDelegate.extent != extent || oldDelegate.child != child;
}
