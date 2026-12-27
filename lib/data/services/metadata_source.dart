import 'package:http/http.dart' as http;

enum MetadataKind { anime, manga }

String normalizeMetadataTitle(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

class MetadataRateLimit implements Exception {
  const MetadataRateLimit(this.delay);
  final Duration delay;
}

void checkMetadataResponse(http.Response response) {
  if (response.statusCode == 429) {
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    throw MetadataRateLimit(
      Duration(seconds: seconds != null && seconds > 0 ? seconds : 60),
    );
  }
  if (response.statusCode != 200) {
    throw http.ClientException(
      'Metadata request failed: ${response.statusCode}',
    );
  }
}

class MetadataCandidate {
  const MetadataCandidate({
    required this.source,
    required this.externalId,
    required this.title,
    this.alternativeTitles = const [],
    this.coverUrl,
    this.kind,
    this.status,
    this.year,
    this.score,
    this.malId,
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
  final int? malId;

  String get displayTitle {
    for (final alternative in alternativeTitles) {
      if (alternative.trim().isNotEmpty && alternative != title) {
        return '$title · $alternative';
      }
    }
    return title;
  }
}

class MetadataDetails extends MetadataCandidate {
  const MetadataDetails({
    required super.source,
    required super.externalId,
    required super.title,
    super.alternativeTitles,
    super.coverUrl,
    super.kind,
    super.year,
    super.score,
    super.malId,
    this.description = '',
    this.genres = const [],
    this.author = '',
    String status = '',
  }) : super(status: status);

  final String description;
  final List<String> genres;
  final String author;

  @override
  String get status => super.status ?? '';
}

abstract interface class MetadataSource {
  String get id;
  String get displayName;
  Future<List<MetadataCandidate>> search(MetadataKind kind, String query);
  Future<MetadataDetails?> fetchDetails(MetadataKind kind, String externalId);
}

class MetadataRegistry {
  MetadataRegistry(this.fallback, Iterable<MetadataSource> others) {
    for (final source in [fallback, ...others]) {
      if (source.id.trim().isEmpty || _sources.containsKey(source.id)) {
        throw ArgumentError.value(source.id, 'source.id');
      }
      _sources[source.id] = source;
    }
  }

  final MetadataSource fallback;
  final _sources = <String, MetadataSource>{};
  Iterable<MetadataSource> get sources => _sources.values;

  /// For preferences only. Never reinterpret a saved ID on another site.
  MetadataSource resolve(String? id) => _sources[id] ?? fallback;
  MetadataSource? byId(String id) => _sources[id];
}
