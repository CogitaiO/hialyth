import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/diagnostics/diagnostic_report.dart';
import '../../core/localization/l10n.dart';
import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../providers/diagnostics_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/app_back_button.dart';

class DiagnosticReportScreen extends ConsumerStatefulWidget {
  const DiagnosticReportScreen({super.key, this.startup = false});
  final bool startup;

  @override
  ConsumerState<DiagnosticReportScreen> createState() =>
      _DiagnosticReportScreenState();
}

class _DiagnosticReportScreenState
    extends ConsumerState<DiagnosticReportScreen> {
  bool _includePrevious = false;
  bool _sharing = false;

  Future<void> _share(DiagnosticReport report) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await shareDiagnosticReport(report);
    } catch (error, stack) {
      final failure = OperationFailure(
        OperationAttempt('diagnostics'),
        'share',
        error,
        stack,
      );
      AppLog.error(
        'Could not open report sharing',
        event: 'diagnostics.share.failed',
        source: 'diagnostics',
        data: failure.fields,
        error: error,
        stackTrace: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              failure.reason == FailureReason.timeout
                  ? context.l10n.diagnosticShareTimeout
                  : context.l10n.diagnosticShareFailed,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final provider = widget.startup
        ? startupReportProvider(_includePrevious)
        : diagnosticReportProvider(_includePrevious);
    final result = ref.watch(provider);
    return Scaffold(
      backgroundColor: tokens.pageSurface,
      appBar: AppBar(
        leading: const AppBackButton(),
        backgroundColor: tokens.titleBarSurface,
        title: Text(l10n.diagnosticTitle),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text(
              widget.startup ? l10n.diagnosticStartup : l10n.diagnosticPrivacy,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l10n.diagnosticScope,
              style: TextStyle(color: tokens.textMuted),
            ),
            if (AppLog.previousSessionPath != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.diagnosticPrevious),
                value: _includePrevious,
                onChanged: _sharing
                    ? null
                    : (value) => setState(() => _includePrevious = value),
              ),
            const SizedBox(height: AppSpacing.md),
            if (result.isLoading)
              const Center(child: CircularProgressIndicator())
            else if (result.hasError) ...[
              Text(l10n.diagnosticCreateFailed),
              TextButton(
                onPressed: () => ref.invalidate(provider),
                child: Text(l10n.dialogRetry),
              ),
            ] else if (result.value case final report?) ...[
              if (report.incomplete)
                Text(
                  l10n.diagnosticPartial,
                  style: TextStyle(color: tokens.warning),
                ),
              if (_includePrevious && !report.previousIncluded)
                Text(
                  l10n.diagnosticUnavailable,
                  style: TextStyle(color: tokens.warning),
                ),
              Text(
                l10n.diagnosticPreview,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                l10n.diagnosticSummary(
                  report.eventCount,
                  (report.bytes.length / 1024).ceil(),
                ),
                style: TextStyle(color: tokens.textMuted),
              ),
              const SizedBox(height: AppSpacing.sm),
              Material(
                color: tokens.cardSurface,
                borderRadius: BorderRadius.circular(AppRadii.card),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final entry in report.files.entries)
                      ListTile(
                        title: Text(entry.key),
                        trailing: const Icon(AppIcons.chevronRight),
                        onTap: () => Navigator.push(
                          context,
                          AppMotion.pageRoute(
                            context,
                            builder: (_) => _Preview(file: entry),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.diagnosticAdvice,
                style: TextStyle(color: tokens.textMuted),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(AppSpacing.s48),
                ),
                onPressed: _sharing ? null : () => _share(report),
                child: Text(l10n.diagnosticShare),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.file});
  final MapEntry<String, String> file;

  @override
  Widget build(BuildContext context) {
    final lines = file.value.trimRight().split('\n');
    final tokens = context.appTheme;
    return Scaffold(
      backgroundColor: tokens.pageSurface,
      appBar: AppBar(
        leading: const AppBackButton(),
        backgroundColor: tokens.titleBarSurface,
        title: Text(file.key),
      ),
      body: SafeArea(
        child: file.value.isEmpty
            ? Center(child: Text(context.l10n.diagnosticEmpty))
            : ListView.builder(
                padding: const EdgeInsets.all(AppSpacing.md),
                itemCount: lines.length,
                itemBuilder: (_, i) => Text(
                  lines[i],
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
      ),
    );
  }
}
