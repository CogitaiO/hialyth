import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'manga_image_limits.dart';
import 'metadata_source.dart';
import 'metadata_request.dart';
import '../../domain/manga.dart';
import 'shikimori_service.dart';

typedef MangaMetadataCandidate = MetadataCandidate;
typedef MangaMetadata = MetadataDetails;
typedef MangaMetadataWrite = ({Manga manga, bool coverFailed});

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
  String preferredSource(String id) => _registry.resolve(id).id;
  MetadataSource _source(String? id) =>
      id == null ? _registry.fallback : _registry.require(id);

  Future<List<MangaMetadataCandidate>> search(
    String query, {
    int limit = 10,
    String? sourceId,
    MetadataRequest? request,
  }) async => (await (request ?? MetadataRequest()).search(
    _source(sourceId),
    MetadataKind.manga,
    query,
  )).take(limit).toList();

  Future<MangaMetadata> fetchDetails(
    String externalId, {
    String? sourceId,
    MetadataRequest? request,
  }) => (request ?? MetadataRequest()).details(
    _source(sourceId),
    MetadataKind.manga,
    externalId,
  );

  Future<MangaMetadata?> fetchBestMatch(String title, {String? sourceId}) =>
      MetadataRequest().match(_source(sourceId), MetadataKind.manga, title);

  Future<Uint8List?> downloadCover(String? url) async {
    if (url == null || url.trim().isEmpty) return null;
    final abort = Completer<void>();
    try {
      return await _download(Uri.parse(url), abort.future).timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      abort.complete();
    }
  }

  static bool _allowedCoverUri(Uri uri) {
    const hosts = {
      'shikimori.one',
      'shikimori.io',
      's4.anilist.co',
      'cdn.myanimelist.net',
      'cdn2.myanimelist.net',
    };
    return uri.scheme == 'https' &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        hosts.contains(uri.host);
  }

  static Future<void> _discard(http.StreamedResponse response) async {
    final subscription = response.stream.listen(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    await subscription.cancel();
  }

  Future<Uint8List?> _download(Uri uri, Future<void> abort) async {
    var current = uri;
    for (var hop = 0; hop <= 2; hop++) {
      if (!_allowedCoverUri(current)) return null;
      final request = http.AbortableRequest('GET', current, abortTrigger: abort)
        ..followRedirects = false;
      final response = await _client.send(request);
      if (response.statusCode >= 300 && response.statusCode < 400) {
        final location = response.headers['location'];
        await _discard(response);
        if (location == null || hop == 2) return null;
        current = current.resolve(location);
        continue;
      }
      final type = response.headers['content-type']?.toLowerCase();
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > maxMangaCoverBytes ||
          (type != null &&
              !type.startsWith('image/') &&
              !type.startsWith('application/octet-stream'))) {
        await _discard(response);
        return null;
      }
      final bytes = await readMangaStream(response.stream, maxMangaCoverBytes);
      checkMangaImage(bytes);
      return bytes;
    }
    return null;
  }
}
