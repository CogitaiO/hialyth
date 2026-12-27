import 'dart:convert';

import 'package:http/http.dart' as http;

import 'metadata_sanitizer.dart';
import 'metadata_source.dart';
import 'shikimori_service.dart';

/// The caller owns [client]. Keep one registry per application so scans and
/// manual lookups share each site's request budget.
MetadataRegistry builtInMetadataSources(http.Client client) =>
    MetadataRegistry(_PacedSource(ShikimoriService(client: client), 90), [
      _PacedSource(AniListSource(client), 30),
      _PacedSource(JikanSource(client), 60),
    ]);

class _PacedSource implements MetadataSource {
  _PacedSource(this.source, int perMinute)
    : interval = Duration(milliseconds: (60000 / perMinute).ceil());

  final MetadataSource source;
  final Duration interval;
  Future<void> _ready = Future.value();

  @override
  String get id => source.id;
  @override
  String get displayName => source.displayName;

  Future<T> _run<T>(Future<T> Function() request) {
    final result = _ready.then((_) => request());
    _ready = result.then<void>(
      (_) => Future<void>.delayed(interval),
      onError: (Object error) => Future<void>.delayed(
        error is MetadataRateLimit ? error.delay : interval,
      ),
    );
    return result;
  }

  @override
  Future<List<MetadataCandidate>> search(MetadataKind kind, String query) =>
      _run(() => source.search(kind, query));

  @override
  Future<MetadataDetails?> fetchDetails(MetadataKind kind, String externalId) =>
      _run(() => source.fetchDetails(kind, externalId));
}

typedef _Json = Map<String, dynamic>;

_Json _decode(http.Response response) {
  checkMetadataResponse(response);
  final envelope = jsonDecode(utf8.decode(response.bodyBytes));
  if (envelope is! _Json || envelope['errors'] != null) {
    throw const FormatException('Invalid metadata response');
  }
  return envelope;
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

List<String> _names(Iterable<Object?> values, {String? except}) => values
    .map(_text)
    .whereType<String>()
    .where((s) => s != except)
    .toSet()
    .toList();

int? _id(Object? value) => value is int && value > 0 ? value : null;

class AniListSource implements MetadataSource {
  AniListSource(this._client);
  final http.Client _client;
  @override
  String get id => 'anilist';
  @override
  String get displayName => 'AniList';

  static const _fields = '''
    id idMal title { romaji english native } synonyms coverImage { large }
    format status startDate { year } averageScore
  ''';

  Future<_Json> _query(String query, _Json variables) async {
    final response = await _client
        .post(
          Uri.https('graphql.anilist.co', '/'),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({'query': query, 'variables': variables}),
        )
        .timeout(const Duration(seconds: 8));
    final data = _decode(response)['data'];
    if (data is! _Json) throw const FormatException('Missing AniList data');
    return data;
  }

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    if (query.trim().isEmpty) return [];
    final data = await _query(
      '''
      query(\$type: MediaType!, \$search: String!) {
        Page(page: 1, perPage: 10) {
          media(type: \$type, search: \$search) { $_fields }
        }
      }
    ''',
      {'type': kind.name.toUpperCase(), 'search': query.trim()},
    );
    final rows = data['Page']?['media'];
    if (rows is! List) throw const FormatException('Missing AniList results');
    return rows
        .whereType<_Json>()
        .map(_parse)
        .whereType<MetadataCandidate>()
        .toList();
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    final number = _id(int.tryParse(externalId));
    if (number == null) return null;
    final data = await _query(
      '''
      query(\$type: MediaType!, \$id: Int!) {
        Media(type: \$type, id: \$id) {
          $_fields description(asHtml: false) genres
          staff(perPage: 10) { edges { role node { name { full } } } }
        }
      }
    ''',
      {'type': kind.name.toUpperCase(), 'id': number},
    );
    final row = data['Media'];
    if (row is! _Json || row['id'] != number || row['genres'] is! List) {
      return null;
    }
    return _parse(row);
  }

  MetadataDetails? _parse(_Json row) {
    final number = _id(row['id']);
    final titles = row['title'];
    if (number == null || titles is! _Json) return null;
    final names = _names([
      titles['romaji'],
      titles['english'],
      titles['native'],
      ...?row['synonyms'] as List?,
    ]);
    if (names.isEmpty) return null;
    final authors = _names([
      for (final edge
          in (row['staff']?['edges'] as List? ?? const []).whereType<_Json>())
        if (const [
          'Story',
          'Art',
          'Story & Art',
          'Original Creator',
        ].contains(edge['role']))
          edge['node']?['name']?['full'],
    ]);
    return MetadataDetails(
      source: id,
      externalId: '$number',
      malId: _id(row['idMal']),
      title: names.first,
      alternativeTitles: names.skip(1).toList(),
      description: MetadataSanitizer.cleanDescription(
        _text(row['description']) ?? '',
      ),
      genres: _names(row['genres'] as List? ?? const []),
      author: authors.join(', '),
      coverUrl: _text(row['coverImage']?['large']),
      kind: _text(row['format']),
      status: _text(row['status']) ?? '',
      year: row['startDate']?['year'] as int?,
      score: row['averageScore'] == null
          ? null
          : (row['averageScore'] as num) / 10,
    );
  }
}

class JikanSource implements MetadataSource {
  JikanSource(this._client);
  final http.Client _client;
  @override
  String get id => 'jikan';
  @override
  String get displayName => 'Jikan';

  Future<Object?> _get(String path, [Map<String, String>? query]) async {
    final response = await _client
        .get(Uri.https('api.jikan.moe', '/v4/$path', query))
        .timeout(const Duration(seconds: 8));
    return _decode(response)['data'];
  }

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    if (query.trim().isEmpty) return [];
    final rows = await _get(kind.name, {'q': query.trim(), 'limit': '10'});
    if (rows is! List) throw const FormatException('Missing Jikan results');
    return rows
        .whereType<_Json>()
        .map(_parse)
        .whereType<MetadataCandidate>()
        .toList();
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    final number = _id(int.tryParse(externalId));
    if (number == null) return null;
    final row = await _get('${kind.name}/$number');
    if (row is! _Json || row['mal_id'] != number || row['genres'] is! List) {
      return null;
    }
    return _parse(row);
  }

  MetadataDetails? _parse(_Json row) {
    final number = _id(row['mal_id']);
    final title = _text(row['title']);
    if (number == null || title == null) return null;
    List<String> names(String field) => _names([
      for (final item in (row[field] as List? ?? const []).whereType<_Json>())
        item['name'],
    ]);
    final images = row['images']?['jpg'];
    return MetadataDetails(
      source: id,
      externalId: '$number',
      malId: number,
      title: title,
      alternativeTitles: _names([
        row['title_english'],
        row['title_japanese'],
        ...?row['title_synonyms'] as List?,
      ], except: title),
      description: MetadataSanitizer.cleanDescription(
        _text(row['synopsis']) ?? '',
      ),
      genres: names('genres'),
      author: names('authors').join(', '),
      coverUrl:
          _text(images?['large_image_url']) ?? _text(images?['image_url']),
      kind: _text(row['type']),
      status: _text(row['status']) ?? '',
      year:
          (row['year'] ??
                  row['published']?['prop']?['from']?['year'] ??
                  row['aired']?['prop']?['from']?['year'])
              as int?,
      score: (row['score'] as num?)?.toDouble(),
    );
  }
}
