import '../../l10n/app_localizations.dart';
import '../operation.dart';

extension ScanMessages on AppLocalizations {
  /// Summarize mixed outcomes without guessing the cause from provider text.
  String scanProblem(Set<FailureReason> reasons, {required bool partial}) {
    final reason = reasons.singleOrNull;
    if (partial) {
      return switch (reason) {
        FailureReason.accessDenied => scanPartialDenied,
        FailureReason.writeRejected => scanPartialWrite,
        _ => scanPartial,
      };
    }
    return switch (reason) {
      FailureReason.accessDenied => scanAccessDenied,
      FailureReason.missing => scanMissing,
      FailureReason.unavailable => scanUnavailable,
      FailureReason.timeout => scanTimedOut,
      FailureReason.writeRejected => scanWriteFailed,
      _ => libraryScanError,
    };
  }
}
