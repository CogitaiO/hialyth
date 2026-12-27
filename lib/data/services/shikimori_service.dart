import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/logger.dart';
import 'metadata_sanitizer.dart';
import 'metadata_source.dart';

class ShikimoriService {
  static const _baseUrl = 'https://shikimori.one';
  ShikimoriService({this.client});

  final http.Client? client;

  Future<http.Response> _get(Uri uri) {
    final client = this.client;
    return client != null ? client.get(uri) : http.get(uri);
  }

  Future<MetadataDetails?> fetchAnimeDetails(String title) async {
    try {
      final searchUrl = Uri.parse(
        '$_baseUrl/api/animes?search=${Uri.encodeComponent(title)}&limit=1',
      );

      final searchRes = await _get(searchUrl)
          .timeout(const Duration(seconds: 8));
      if (searchRes.statusCode != 200) return null;

      final searchData = jsonDecode(utf8.decode(searchRes.bodyBytes)) as List;
      if (searchData.isEmpty) return null;

      final animeId = int.tryParse('${searchData[0]['id']}');
      if (animeId == null || animeId <= 0) return null;

      final detailsUrl = Uri.parse('$_baseUrl/api/animes/$animeId');
      final detailsRes = await _get(detailsUrl)
          .timeout(const Duration(seconds: 8));
      if (detailsRes.statusCode != 200) return null;

      final detailsData = jsonDecode(utf8.decode(detailsRes.bodyBytes));

      final poster = detailsData['image']?['original'] as String?;
      final posterUrl = poster == null || poster.isEmpty
          ? null
          : Uri.parse(_baseUrl).resolve(poster).toString();

      final rawDescription =
          detailsData['description'] ?? detailsData['russian'] ?? '';
      final description = MetadataSanitizer.cleanDescription('$rawDescription');

      return MetadataDetails(
        source: 'shikimori',
        externalId: '$animeId',
        malId: animeId,
        title: detailsData['name'] as String? ?? title,
        coverUrl: posterUrl,
        description: description,
        genres: [
          for (final genre in detailsData['genres'] as List? ?? const [])
            if (genre is Map && (genre['russian'] ?? genre['name']) is String)
              (genre['russian'] ?? genre['name']) as String,
        ],
      );
    } catch (e, st) {
      talker.handle(e, st, 'Failed to parse Shikimori data for: $title');
      return null;
    }
  }
}
