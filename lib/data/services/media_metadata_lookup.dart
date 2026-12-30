import '../../domain/media_details.dart';
import 'metadata_request.dart';
import 'metadata_source.dart';

/// Both detail screens can apply a linked entry or one exact match.
/// A missing provider (including local ComicInfo) needs explicit confirmation
/// before a different source can take ownership of the metadata.
Future<({MetadataCandidate? match, List<MetadataCandidate> choices})>
resolveMediaMetadata({
  required MediaDetails media,
  required String query,
  required Iterable<String> aliases,
  required List<MetadataSource> sources,
  required Future<List<MetadataCandidate>> Function() search,
}) async {
  final source = media.source?.trim() ?? '';
  final id = media.externalId?.trim() ?? '';
  final linked = source.isNotEmpty && id.isNotEmpty;
  if (linked && sources.any((site) => site.id == source)) {
    return (
      match: MetadataCandidate(
        source: source,
        externalId: id,
        title: media.title,
      ),
      choices: const <MetadataCandidate>[],
    );
  }
  if (normalizeMetadataTitle(query).isEmpty) {
    throw const MetadataFailure(MetadataReason.empty);
  }
  final results = await search();
  if (results.isEmpty) throw const MetadataFailure(MetadataReason.empty);
  final exact = exactMetadataMatches(results, [query, ...aliases]);
  return !linked && exact.length == 1
      ? (match: exact.single, choices: const <MetadataCandidate>[])
      : (match: null, choices: results);
}
