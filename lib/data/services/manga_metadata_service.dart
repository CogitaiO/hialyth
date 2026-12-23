import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class MangaMetadataException implements Exception {
  const MangaMetadataException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MangaMetadataCandidate {
  const MangaMetadataCandidate({
    required this.source,
    required this.externalId,
    required this.title,
    this.alternativeTitles = const [],
    this.coverUrl,
    this.kind,
    this.status,
    this.year,
    this.score,
  });

  final String source;
  final String externalId;
  final String title;
  final List<String> alternativeTitles;
  final String? coverUrl;
  final String? kind;
  final String? status;
  final int? year;
  final double? score;

  String get displayTitle {
    for (final alternative in alternativeTitles) {
      if (alternative.trim().isNotEmpty && alternative != title) {
        return '$title · $alternative';
      }
    }
    return title;
  }
}

class MangaMetadata {
  const MangaMetadata({
    required this.source,
    required this.externalId,
    required this.title,
    required this.alternativeTitles,
    required this.description,
    required this.genres,
    required this.author,
    required this.status,
    required this.year,
    this.kind,
    this.coverUrl,
    this.score,
  });

  final String source;
  final String externalId;
  final String title;
  final List<String> alternativeTitles;
  final String description;
  final List<String> genres;
  final String author;
  final String status;
  final int? year;
  final String? kind;
  final String? coverUrl;
  final double? score;
}

/// Shikimori metadata client for local manga titles. All methods are pure
/// lookups: callers cache the result locally and keep working offline.
class MangaMetadataService {
  MangaMetadataService({
    http.Client? client,
    this.baseUrl = 'https://shikimori.one',
    this.timeout = const Duration(seconds: 8),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  static const sourceName = 'shikimori';

  final http.Client _client;
  final bool _ownsClient;
  final String baseUrl;
  final Duration timeout;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<List<MangaMetadataCandidate>> search(
    String query, {
    int limit = 10,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final uri = Uri.parse(
      '$baseUrl/api/mangas?search=${Uri.encodeComponent(trimmed)}&limit=$limit',
    );
    final response = await _get(uri);
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) return const [];
    final results = <MangaMetadataCandidate>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final id = map['id']?.toString() ?? '';
      final name = (map['name'] as String? ?? '').trim();
      if (id.isEmpty || name.isEmpty) continue;
      final russian = (map['russian'] as String? ?? '').trim();
      results.add(
        MangaMetadataCandidate(
          source: sourceName,
          externalId: id,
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

  Future<MangaMetadata?> fetchDetails(String externalId) async {
    if (externalId.trim().isEmpty) return null;
    final uri = Uri.parse(
      '$baseUrl/api/mangas/${Uri.encodeComponent(externalId.trim())}',
    );
    final response = await _get(uri);
    final raw = jsonDecode(utf8.decode(response.bodyBytes));
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final name = (map['name'] as String? ?? '').trim();
    final russian = (map['russian'] as String? ?? '').trim();
    final title = russian.isNotEmpty ? russian : name;
    if (title.isEmpty) return null;
    final description = _cleanBbCode(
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
    return MangaMetadata(
      source: sourceName,
      externalId: externalId.trim(),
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

  /// Auto-match a local title. Exact normalized title matches win over the
  /// first search hit; ambiguity still returns the best candidate for review in
  /// the UI.
  Future<MangaMetadata?> fetchBestMatch(String title) async {
    try {
      final candidates = await search(title, limit: 5);
      if (candidates.isEmpty) return null;
      final normalized = _normalize(title);
      MangaMetadataCandidate? best;
      for (final candidate in candidates) {
        final names = {
          candidate.title,
          ...candidate.alternativeTitles,
        }.map(_normalize);
        if (names.contains(normalized)) {
          best = candidate;
          break;
        }
      }
      best ??= candidates.first;
      return await fetchDetails(best.externalId);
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

  Future<http.Response> _get(Uri uri) async {
    try {
      final response = await _client.get(uri).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MangaMetadataException(
          'Shikimori returned ${response.statusCode}',
        );
      }
      return response;
    } on MangaMetadataException {
      rethrow;
    } catch (error) {
      throw MangaMetadataException('Unable to reach Shikimori: $error');
    }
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

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9а-яё]+', caseSensitive: false), ' ')
      .trim();

  String _cleanBbCode(String text) {
    var cleaned = text
        .replaceAll(RegExp(r'\[url=[^\]]*\](.*?)\[/url\]'), r'$1')
        .replaceAll(RegExp(r'\[/?[a-zA-Z][^\]]*\]'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
    cleaned = cleaned.replaceAll(RegExp(r'[ \t]+\n'), '\n').trim();
    return cleaned;
  }
}
