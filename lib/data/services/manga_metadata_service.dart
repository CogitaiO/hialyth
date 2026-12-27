import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'metadata_source.dart';
import 'shikimori_service.dart';

typedef MangaMetadataCandidate = MetadataCandidate;
typedef MangaMetadata = MetadataDetails;

/// Cleans a local folder-derived title for metadata search and exact matching:
/// drops bracketed release/noise tags, normalizes separators, and collapses
/// whitespace. Legitimate punctuation inside the series name is preserved.
String cleanMangaTitle(String value) {
  final cleaned = value
      .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'[_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return cleaned.isEmpty ? value.trim() : cleaned;
}

class MangaMetadataService {
  MangaMetadataService({
    MetadataSource? source,
    MetadataRegistry? registry,
    http.Client? client,
    String baseUrl = 'https://shikimori.one',
    this.timeout = const Duration(seconds: 8),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null {
    if (registry != null) {
      _registry = registry;
    } else if (source != null) {
      _registry = MetadataRegistry(source, const []);
    } else {
      _registry = MetadataRegistry(
        ShikimoriService(client: _client, baseUrl: baseUrl, timeout: timeout),
        const [],
      );
    }
  }

  late final MetadataRegistry _registry;
  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  List<MetadataSource> get sources => _registry.sources.toList(growable: false);

  Future<List<MangaMetadataCandidate>> search(
    String query, {
    int limit = 10,
    String? sourceId,
  }) async =>
      (await _registry.resolve(sourceId).search(MetadataKind.manga, query))
          .take(limit)
          .toList();

  Future<MangaMetadata?> fetchDetails(String externalId, {String? sourceId}) =>
      _registry.resolve(sourceId).fetchDetails(MetadataKind.manga, externalId);

  Future<MangaMetadata?> fetchBestMatch(
    String title, {
    String? sourceId,
  }) async {
    try {
      final candidates = await search(title, limit: 5, sourceId: sourceId);
      if (candidates.isEmpty) return null;
      final normalized = normalizeMetadataTitle(title);
      final best = candidates.firstWhere(
        (item) => [
          item.title,
          ...item.alternativeTitles,
        ].any((name) => normalizeMetadataTitle(name) == normalized),
        orElse: () => candidates.first,
      );
      return await fetchDetails(best.externalId, sourceId: sourceId);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> downloadCover(String? url) async {
    if (url == null || url.trim().isEmpty) return null;
    try {
      final uri = Uri.parse(url);
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}
