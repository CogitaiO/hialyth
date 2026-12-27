import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'metadata_source.dart';
import 'shikimori_service.dart';

typedef MangaMetadataCandidate = MetadataCandidate;
typedef MangaMetadata = MetadataDetails;

class MangaMetadataService {
  MangaMetadataService({
    MetadataSource? source,
    http.Client? client,
    String baseUrl = 'https://shikimori.one',
    this.timeout = const Duration(seconds: 8),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null {
    _source =
        source ??
        ShikimoriService(client: _client, baseUrl: baseUrl, timeout: timeout);
  }

  late final MetadataSource _source;
  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<List<MangaMetadataCandidate>> search(
    String query, {
    int limit = 10,
  }) async =>
      (await _source.search(MetadataKind.manga, query)).take(limit).toList();

  Future<MangaMetadata?> fetchDetails(String externalId) =>
      _source.fetchDetails(MetadataKind.manga, externalId);

  Future<MangaMetadata?> fetchBestMatch(String title) async {
    try {
      final candidates = await search(title, limit: 5);
      if (candidates.isEmpty) return null;
      final normalized = _normalize(title);
      final best = candidates.firstWhere(
        (item) => [
          item.title,
          ...item.alternativeTitles,
        ].any((name) => _normalize(name) == normalized),
        orElse: () => candidates.first,
      );
      return await fetchDetails(best.externalId);
    } catch (_) {
      return null;
    }
  }

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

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
