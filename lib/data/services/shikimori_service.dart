import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/logger.dart';
import 'metadata_sanitizer.dart';

class ShikimoriService {
  static const _baseUrl = 'https://shikimori.one';
  ShikimoriService({this.client});

  final http.Client? client;

  Future<http.Response> _get(Uri uri) {
    final client = this.client;
    return client != null ? client.get(uri) : http.get(uri);
  }

  Future<Map<String, String>?> fetchAnimeDetails(String title) async {
    try {
      final searchUrl = Uri.parse(
        '$_baseUrl/api/animes?search=${Uri.encodeComponent(title)}&limit=1',
      );

      final searchRes = await _get(searchUrl)
          .timeout(const Duration(seconds: 8));
      if (searchRes.statusCode != 200) return null;

      final searchData = jsonDecode(utf8.decode(searchRes.bodyBytes)) as List;
      if (searchData.isEmpty) return null;

      final animeId = searchData[0]['id'];

      final detailsUrl = Uri.parse('$_baseUrl/api/animes/$animeId');
      final detailsRes = await _get(detailsUrl)
          .timeout(const Duration(seconds: 8));
      if (detailsRes.statusCode != 200) return null;

      final detailsData = jsonDecode(utf8.decode(detailsRes.bodyBytes));

      final posterUrl = '$_baseUrl${detailsData['image']['original']}';

      final rawDescription =
          detailsData['description'] ??
          detailsData['russian'] ??
          'No description';
      final description = MetadataSanitizer.cleanDescription('$rawDescription');

      return {
        'shikimoriId': animeId.toString(),
        'coverUrl': posterUrl,
        'description': description,
      };
    } catch (e, st) {
      talker.handle(e, st, 'Failed to parse Shikimori data for: $title');
      return null;
    }
  }
}
