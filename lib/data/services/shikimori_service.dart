import 'dart:convert';

import 'package:http/http.dart' as http;

import 'metadata_sanitizer.dart';
import 'metadata_source.dart';

class ShikimoriService implements MetadataSource {
  ShikimoriService({
    this.client,
    this.baseUrl = 'https://shikimori.one',
    this.timeout = const Duration(seconds: 8),
  });

  @override
  String get id => 'shikimori';
  @override
  String get displayName => 'Shikimori';
  final http.Client? client;
  final String baseUrl;
  final Duration timeout;

  Future<MetadataDetails?> fetchAnimeDetails(String title) async {
    try {
      final matches = await search(MetadataKind.anime, title, limit: 1);
      if (matches.isEmpty) return null;
      return await fetchDetails(MetadataKind.anime, matches.first.externalId);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query, {
    int limit = 10,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final uri = Uri.parse(
      '$baseUrl/api/${kind.name}s?search=${Uri.encodeComponent(trimmed)}&limit=$limit',
    );
    final response = await _get(uri);
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) return const [];
    final results = <MetadataCandidate>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final malId = int.tryParse('${map['id']}');
      final name = (map['name'] as String? ?? '').trim();
      if (malId == null || malId <= 0 || name.isEmpty) continue;
      final russian = (map['russian'] as String? ?? '').trim();
      results.add(
        MetadataCandidate(
          source: id,
          externalId: '$malId',
          malId: malId,
          title: russian.isNotEmpty ? russian : name,
          alternativeTitles: _alternativeTitles(
            map,
            primary: russian.isNotEmpty ? russian : name,
          ),
          coverUrl: _imageUrl(map),
          kind: _stringOrNull(map['kind']),
          status: _stringOrNull(map['status']),
          year: _yearFrom(map),
          score: _doubleOrNull(map['score']),
        ),
      );
    }
    return results;
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    final malId = int.tryParse(externalId.trim());
    if (malId == null || malId <= 0) return null;
    final uri = Uri.parse('$baseUrl/api/${kind.name}s/$malId');
    final response = await _get(uri);
    final raw = jsonDecode(utf8.decode(response.bodyBytes));
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    if ('${map['id']}' != '$malId') return null;
    final name = (map['name'] as String? ?? '').trim();
    final russian = (map['russian'] as String? ?? '').trim();
    final title = russian.isNotEmpty ? russian : name;
    if (title.isEmpty) return null;
    final description = MetadataSanitizer.cleanDescription(
      (map['description'] as String? ?? '').trim(),
    );
    final genres = <String>[];
    final rawGenres = map['genres'];
    if (rawGenres is List) {
      for (final item in rawGenres) {
        if (item is Map) {
          final genre = (item['russian'] as String? ?? '').trim().isNotEmpty
              ? (item['russian'] as String).trim()
              : (item['name'] as String? ?? '').trim();
          if (genre.isNotEmpty && !genres.contains(genre)) genres.add(genre);
        } else if (item is String && item.trim().isNotEmpty) {
          genres.add(item.trim());
        }
      }
    }
    final authors = <String>[];
    for (final key in ['authors', 'people', 'author']) {
      final value = map[key];
      if (value is List) {
        for (final item in value) {
          if (item is Map) {
            final russianAuthor = (item['russian'] as String? ?? '').trim();
            final author = russianAuthor.isNotEmpty
                ? russianAuthor
                : (item['name'] as String? ?? '').trim();
            if (author.isNotEmpty && !authors.contains(author)) {
              authors.add(author);
            }
          } else if (item is String && item.trim().isNotEmpty) {
            authors.add(item.trim());
          }
        }
      } else if (value is String && value.trim().isNotEmpty) {
        authors.add(value.trim());
      }
    }
    return MetadataDetails(
      source: id,
      externalId: '$malId',
      malId: malId,
      title: title,
      alternativeTitles: _alternativeTitles(map, primary: title),
      description: description,
      genres: genres,
      author: authors.join(', '),
      status: (_stringOrNull(map['status']) ?? '').trim(),
      year: _yearFrom(map),
      kind: _stringOrNull(map['kind']),
      coverUrl: _imageUrl(map),
      score: _doubleOrNull(map['score']),
    );
  }

  Future<http.Response> _get(Uri uri) async {
    const headers = {'User-Agent': 'Hialyth'};
    final response =
        await (client?.get(uri, headers: headers) ??
                http.get(uri, headers: headers))
            .timeout(timeout);
    checkMetadataResponse(response);
    return response;
  }

  String? _imageUrl(Map<String, dynamic> map) {
    final image = map['image'];
    String? raw;
    if (image is Map) {
      for (final key in ['original', 'preview', 'x190', 'x96', 'x48']) {
        final value = image[key];
        if (value is String && value.trim().isNotEmpty) {
          raw = value.trim();
          break;
        }
      }
    } else if (image is String && image.trim().isNotEmpty) {
      raw = image.trim();
    }
    if (raw == null) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    return raw.startsWith('/') ? '$baseUrl$raw' : '$baseUrl/$raw';
  }

  List<String> _alternativeTitles(
    Map<String, dynamic> map, {
    required String primary,
  }) {
    final titles = <String>[];
    void addOne(Object? value) {
      if (value is! String) return;
      final text = value.trim();
      if (text.isEmpty || text == primary) return;
      if (!titles.contains(text)) titles.add(text);
    }

    void add(Object? value) {
      if (value is List) {
        for (final item in value) {
          addOne(item);
        }
      } else {
        addOne(value);
      }
    }

    add(map['name']);
    add(map['russian']);
    add(map['english']);
    add(map['japanese']);
    add(map['synonyms']);
    return titles;
  }

  int? _yearFrom(Map<String, dynamic> map) {
    for (final key in ['aired_on', 'published_on', 'released_on', 'year']) {
      final value = map[key];
      if (value is int) return value;
      if (value is String) {
        final match = RegExp(r'(19|20)\d{2}').firstMatch(value);
        if (match != null) return int.tryParse(match.group(0)!);
      }
    }
    return null;
  }

  double? _doubleOrNull(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  String? _stringOrNull(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }
}
