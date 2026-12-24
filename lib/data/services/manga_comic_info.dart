import 'dart:convert';

import 'package:xml/xml.dart';

/// Maximum uncompressed size of a `ComicInfo.xml` entry that will be read or
/// parsed. Larger metadata files are ignored instead of being extracted.
const int maxMangaComicInfoBytes = 1024 * 1024;

/// Metadata parsed from a CBZ archive's `ComicInfo.xml`.
class MangaComicInfo {
  const MangaComicInfo({
    this.series,
    this.title,
    this.writer,
    this.summary,
    this.readingDirection,
    this.genres = const [],
    this.volume,
    this.number,
    this.frontCoverIndex,
  });

  final String? series;
  final String? title;
  final String? writer;
  final String? summary;
  final String? readingDirection;
  final List<String> genres;
  final int? volume;
  final int? number;

  /// Zero-based `Image` attribute of the `Page` whose `Type` is `FrontCover`.
  final int? frontCoverIndex;
}

/// Finds the `ComicInfo.xml` entry in an archive entry listing. A root entry
/// takes precedence; nested and case-insensitive matches are accepted.
String? findComicInfoEntryName(Iterable<String> entryNames) {
  String? fallback;
  for (final rawName in entryNames) {
    final normalized = rawName
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+'), '');
    if (normalized.isEmpty) continue;
    final segments = normalized.split('/');
    if (segments.any(
      (segment) =>
          segment.startsWith('.') || segment.toLowerCase() == '__macosx',
    )) {
      continue;
    }
    if (segments.last.toLowerCase() != 'comicinfo.xml') continue;
    if (segments.length == 1) return normalized;
    fallback ??= normalized;
  }
  return fallback;
}

/// Safely parses ComicInfo.xml bytes. Returns `null` for oversized, invalid,
/// or DOCTYPE-bearing documents instead of throwing.
MangaComicInfo? parseMangaComicInfoBytes(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > maxMangaComicInfoBytes) return null;
  try {
    var source = utf8.decode(bytes, allowMalformed: true);
    if (source.startsWith('\uFEFF')) source = source.substring(1);
    return parseMangaComicInfoXml(source);
  } catch (_) {
    return null;
  }
}

/// Safely parses ComicInfo.xml text. Malformed optional values are ignored.
MangaComicInfo? parseMangaComicInfoXml(String source) {
  // Reject any DOCTYPE declaration before handing the document to the XML
  // parser. DOCTYPE can declare entities and is never needed by ComicInfo.
  if (RegExp(r'<!\s*doctype\b', caseSensitive: false).hasMatch(source)) {
    return null;
  }
  try {
    final document = XmlDocument.parse(source);
    final root = document.rootElement;
    if (root.name.local != 'ComicInfo') return null;

    String? text(String name) {
      for (final element in root.childElements) {
        if (element.name.local != name) continue;
        final value = element.innerText.trim();
        return value.isEmpty ? null : value;
      }
      return null;
    }

    int? integer(String name) {
      final value = text(name);
      return value == null ? null : int.tryParse(value);
    }

    final genres = <String>[];
    for (final element in root.childElements) {
      if (element.name.local != 'Genre') continue;
      for (final rawGenre in element.innerText.split(',')) {
        final genre = rawGenre.trim();
        if (genre.isNotEmpty && !genres.contains(genre)) {
          genres.add(genre);
        }
      }
    }

    int? frontCoverIndex;
    for (final element in root.descendants.whereType<XmlElement>()) {
      if (element.name.local != 'Page') continue;
      final type = element.getAttribute('Type')?.trim().toLowerCase();
      if (type != 'frontcover') continue;
      final image = element.getAttribute('Image')?.trim();
      if (image == null) continue;
      final index = int.tryParse(image);
      if (index == null || index < 0) continue;
      frontCoverIndex = index;
      break;
    }

    String? readingDirection() {
      final explicit = text('ReadingDirection');
      if (explicit != null) return explicit;
      final manga = text(
        'Manga',
      )?.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      if (manga == 'yesandrighttoleft' || manga == 'righttoleft') {
        return 'rtl';
      }
      if (manga == 'yesandlefttoright' || manga == 'lefttoright') {
        return 'ltr';
      }
      return null;
    }

    return MangaComicInfo(
      series: text('Series'),
      title: text('Title'),
      writer: text('Writer'),
      summary: text('Summary'),
      readingDirection: readingDirection(),
      genres: List.unmodifiable(genres),
      volume: integer('Volume'),
      number: integer('Number'),
      frontCoverIndex: frontCoverIndex,
    );
  } catch (_) {
    return null;
  }
}
