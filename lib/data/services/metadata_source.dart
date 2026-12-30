import 'dart:io';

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

class MetadataHttpFailure implements Exception {
  const MetadataHttpFailure(this.status);
  final int status;
}

void checkMetadataResponse(http.Response response) {
  if (response.statusCode == 429) {
    final value = response.headers['retry-after']?.trim() ?? '';
    var seconds = int.tryParse(value);
    if (seconds == null && value.isNotEmpty) {
      try {
        seconds =
            (HttpDate.parse(value).difference(DateTime.now()).inMilliseconds /
                    1000)
                .ceil();
      } on HttpException {
        // Use the default cooldown when the server omits a usable delay.
      }
    }
    throw MetadataRateLimit(
      Duration(
        seconds: seconds != null && seconds > 0 ? seconds.clamp(1, 86400) : 60,
      ),
    );
  }
  if (response.statusCode != 200) {
    throw MetadataHttpFailure(response.statusCode);
  }
}

List<MetadataCandidate> exactMetadataMatches(
  Iterable<MetadataCandidate> candidates,
  Iterable<String> titles,
) {
  final names = titles
      .map(normalizeMetadataTitle)
      .where((s) => s.isNotEmpty)
      .toSet();
  return [
    for (final candidate in candidates)
      if ([
        candidate.title,
        ...candidate.alternativeTitles,
      ].map(normalizeMetadataTitle).any(names.contains))
        candidate,
  ];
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
  MetadataSource require(String id) =>
      byId(id) ?? (throw const FormatException('Unknown metadata source'));
}
