import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'manga_image_limits.dart';

/// Search previews and persisted posters use the same host, byte and pixel
/// limits, including after redirects. A failed poster never blocks selection.
Future<Uint8List?> downloadMetadataCover(
  http.Client client,
  String? url, {
  Duration timeout = const Duration(seconds: 8),
  Future<void>? cancelled,
}) async {
  if (url == null || url.trim().isEmpty) return null;
  final abort = Completer<void>();
  try {
    final trigger = cancelled == null
        ? abort.future
        : Future.any([abort.future, cancelled]);
    return await _download(client, Uri.parse(url), trigger).timeout(timeout);
  } catch (_) {
    return null;
  } finally {
    abort.complete();
  }
}

bool _allowedCoverUri(Uri uri) {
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

Future<void> _discard(http.StreamedResponse response) async {
  final subscription = response.stream.listen(
    (_) {},
    onError: (Object _, StackTrace _) {},
  );
  await subscription.cancel();
}

Future<Uint8List?> _download(
  http.Client client,
  Uri uri,
  Future<void> abort,
) async {
  var current = uri;
  for (var hop = 0; hop <= 2; hop++) {
    if (!_allowedCoverUri(current)) return null;
    final request = http.AbortableRequest('GET', current, abortTrigger: abort)
      ..followRedirects = false;
    final response = await client.send(request);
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
