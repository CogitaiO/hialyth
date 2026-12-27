import '../../data/services/metadata_request.dart';
import '../../l10n/app_localizations.dart';

extension MetadataMessages on AppLocalizations {
  String metadataMessage(MetadataReason reason, {Duration? retryAfter}) =>
      switch (reason) {
        MetadataReason.empty => metadataEmpty,
        MetadataReason.ambiguous => metadataAmbiguous,
        MetadataReason.timeout => metadataTimeout,
        MetadataReason.offline => metadataOffline,
        MetadataReason.rateLimited =>
          retryAfter == null
              ? metadataRateLimited
              : metadataRetryAfter(
                  (retryAfter.inMilliseconds / 1000).ceil().clamp(1, 86400),
                ),
        MetadataReason.remoteFailure => metadataRemoteFailure,
        MetadataReason.invalidResponse => metadataInvalidResponse,
        MetadataReason.writeRejected => metadataWriteRejected,
        MetadataReason.coverUnavailable => metadataCoverUnavailable,
        MetadataReason.unknown => metadataFailed,
        MetadataReason.cancelled => '',
      };
}
