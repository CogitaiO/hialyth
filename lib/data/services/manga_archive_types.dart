import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';

class MangaArchiveException implements Exception {
  const MangaArchiveException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MangaArchiveEntry {
  const MangaArchiveEntry({
    required this.name,
    required this.size,
    this.crc32,
    this.hasComicInfo = false,
  });

  final String name;
  final int size;
  final int? crc32;

  /// Whether the archive contains a `ComicInfo.xml` metadata entry. Filled
  /// while listing a CBZ so callers can skip reopening archives without it.
  final bool hasComicInfo;
}

/// Common interface for local archive formats. Everything outside this layer
/// talks to archives through [MangaArchiveReader] / [MangaArchiveRegistry].
abstract interface class MangaArchiveReader {
  bool supports(String archiveLocation);

  Future<List<String>> listPages(
    String archiveLocation, {
    required String cacheKey,
  });

  /// Lists image entries with metadata from the archive directory (sizes,
  /// plus CRC32 for CBZ) without extracting page contents.
  Future<List<MangaArchiveEntry>> listEntries(
    String archiveLocation, {
    required String cacheKey,
  });

  Future<Uint8List> readEntry(
    String archiveLocation,
    String entryName, {
    required String cacheKey,
  });

  /// Hashes the requested archive entries in one pass/open when supported.
  Future<Map<String, String>> hashEntries(
    String archiveLocation,
    List<String> entries, {
    required String cacheKey,
  });
}

const mangaImageExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};

const mangaArchiveExtensions = {'cbz', 'cbr', 'rar'};

String normalizeArchivePath(String value) =>
    value.replaceAll('\\', '/').replaceAll(RegExp(r'^/+'), '');

bool isMangaImageName(String name) {
  final normalized = normalizeArchivePath(name);
  if (normalized.isEmpty || normalized.endsWith('/')) return false;
  final leaf = normalized.split('/').last;
  final dot = leaf.lastIndexOf('.');
  if (dot <= 0 || dot == leaf.length - 1) return false;
  return mangaImageExtensions.contains(leaf.substring(dot + 1).toLowerCase());
}

bool isMangaArchiveName(String name) {
  final normalized = normalizeArchivePath(name);
  final leaf = normalized.split('/').last;
  final dot = leaf.lastIndexOf('.');
  if (dot <= 0 || dot == leaf.length - 1) return false;
  return mangaArchiveExtensions.contains(leaf.substring(dot + 1).toLowerCase());
}

/// Hidden metadata folders (macOS resource forks, `.DS_Store`, etc.) and dot
/// files are not manga pages.
bool isIgnoredMangaPath(String name) {
  final normalized = normalizeArchivePath(name);
  if (normalized.isEmpty) return true;
  for (final segment in normalized.split('/')) {
    if (segment.isEmpty) continue;
    if (segment.startsWith('.')) return true;
    if (segment.toLowerCase() == '__macosx') return true;
  }
  return false;
}

String mangaFileExtension(String location) {
  final name = mangaLocationLeafName(location);
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

String mangaLocationLeafName(String location) {
  final uri = Uri.tryParse(location);
  if (uri != null && uri.scheme == 'content') {
    if (uri.pathSegments.isNotEmpty) {
      final raw = uri.pathSegments.last;
      String decoded;
      try {
        decoded = Uri.decodeComponent(raw);
      } catch (_) {
        decoded = raw;
      }
      final parts = decoded.split('/');
      if (parts.isNotEmpty && parts.last.isNotEmpty) return parts.last;
    }
  }
  final normalized = location.replaceAll('\\', '/');
  final parts = normalized.split('/');
  return parts.isEmpty ? normalized : parts.last;
}

/// Stable 64-bit FNV-1a hash used for cache keys and file names. Unlike
/// [String.hashCode], the value is stable across process restarts.
String mangaStableHash(String value) {
  var hash = BigInt.parse('14695981039346656037');
  final prime = BigInt.parse('1099511628211');
  final mask = BigInt.parse('ffffffffffffffff', radix: 16);
  for (final byte in utf8.encode(value)) {
    hash ^= BigInt.from(byte);
    hash = (hash * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

int compareMangaNames(String a, String b) {
  final lower = compareNatural(a.toLowerCase(), b.toLowerCase());
  return lower != 0 ? lower : compareNatural(a, b);
}

List<String> sortedMangaImagePages(Iterable<String> names) {
  final pages = <String>[];
  for (final name in names) {
    if (!isMangaImageName(name) || isIgnoredMangaPath(name)) continue;
    final normalized = normalizeArchivePath(name);
    if (!pages.contains(normalized)) pages.add(normalized);
  }
  pages.sort(compareMangaNames);
  return pages;
}

/// Incremental stable content hash for page/cover bytes (two independent
/// 32-bit lanes plus the byte length). Used to detect duplicate
/// chapters/volumes across folders and archives without touching files.
class MangaContentHasher {
  int _h1 = 0x811c9dc5;
  int _h2 = 0x9e3779b9;
  int _length = 0;

  void add(List<int> bytes) {
    for (final raw in bytes) {
      final byte = raw & 0xff;
      _h1 = ((_h1 ^ byte) * 0x01000193) & 0xffffffff;
      _h2 = ((_h2 ^ byte) * 0x85ebca6b) & 0xffffffff;
    }
    _length += bytes.length;
  }

  String get hash {
    String hex32(int value) => value.toRadixString(16).padLeft(8, '0');
    return '${hex32(_h1)}${hex32(_h2)}-${_length.toRadixString(16)}';
  }
}

String mangaContentHash(List<int> bytes) =>
    (MangaContentHasher()..add(bytes)).hash;
