import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'manga_archive_types.dart';
import 'manga_comic_info.dart';

class MangaZipException implements Exception {
  const MangaZipException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MangaZipEntry {
  const MangaZipEntry({
    required this.name,
    required this.flags,
    required this.method,
    required this.crc32,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
  });

  final String name;
  final int flags;
  final int method;
  final int crc32;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
}

/// File-backed ZIP index. Only the end-of-central-directory record, central
/// directory and the requested entry are read; the archive itself is never
/// loaded into memory as a whole.
class MangaZipArchive {
  MangaZipArchive._(this._random, this.entries);

  final _ZipRandomAccess _random;
  final Map<String, MangaZipEntry> entries;

  static const int maxEntryBytes = 256 * 1024 * 1024;

  static Future<MangaZipArchive> openFile(String path) async {
    final file = await File(path).open();
    final random = _FileZipRandomAccess(file);
    try {
      return await _open(random);
    } catch (_) {
      await random.close();
      rethrow;
    }
  }

  static Future<MangaZipArchive> openBytes(Uint8List bytes) async =>
      _open(_BytesZipRandomAccess(bytes));

  static Future<MangaZipArchive> _open(_ZipRandomAccess random) async {
    final length = await random.length();
    if (length < 22) {
      throw const MangaZipException('not a ZIP archive.');
    }
    final tailLength = length < 65557 ? length : 65557;
    final tailOffset = length - tailLength;
    final tail = await random.read(tailOffset, tailLength);
    var eocdInTail = -1;
    for (var i = tail.length - 22; i >= 0; i--) {
      if (_readU32(tail, i) != 0x06054b50) continue;
      final commentLength = _readU16(tail, i + 20);
      if (i + 22 + commentLength <= tail.length) {
        eocdInTail = i;
        break;
      }
    }
    if (eocdInTail < 0) {
      throw const MangaZipException('not a ZIP archive.');
    }
    final eocdOffset = tailOffset + eocdInTail;
    var totalEntries = _readU16(tail, eocdInTail + 10);
    var centralSize = _readU32(tail, eocdInTail + 12);
    var centralOffset = _readU32(tail, eocdInTail + 16);

    if (totalEntries == 0xFFFF ||
        centralSize == 0xFFFFFFFF ||
        centralOffset == 0xFFFFFFFF) {
      final zip64 = await _readZip64(random, eocdOffset);
      if (zip64 != null) {
        totalEntries = zip64.$1;
        centralSize = zip64.$2;
        centralOffset = zip64.$3;
      }
    }
    if (centralOffset < 0 ||
        centralSize < 0 ||
        centralOffset + centralSize > length ||
        centralSize > 64 * 1024 * 1024) {
      throw const MangaZipException('corrupt ZIP central directory.');
    }
    final directory = await random.read(centralOffset, centralSize);
    final entries = <String, MangaZipEntry>{};
    var pos = 0;
    var parsed = 0;
    while (pos + 46 <= directory.length &&
        parsed < totalEntries &&
        _readU32(directory, pos) == 0x02014b50) {
      final flags = _readU16(directory, pos + 8);
      final method = _readU16(directory, pos + 10);
      final crc32 = _readU32(directory, pos + 16);
      var compressedSize = _readU32(directory, pos + 20);
      var uncompressedSize = _readU32(directory, pos + 24);
      final nameLength = _readU16(directory, pos + 28);
      final extraLength = _readU16(directory, pos + 30);
      final commentLength = _readU16(directory, pos + 32);
      var localHeaderOffset = _readU32(directory, pos + 42);
      final headerLength = 46 + nameLength + extraLength + commentLength;
      if (pos + headerLength > directory.length) {
        throw const MangaZipException('corrupt ZIP central directory.');
      }
      final name = utf8.decode(
        directory.sublist(pos + 46, pos + 46 + nameLength),
        allowMalformed: true,
      );
      final extraStart = pos + 46 + nameLength;
      final extra = directory.sublist(extraStart, extraStart + extraLength);
      if (uncompressedSize == 0xFFFFFFFF ||
          compressedSize == 0xFFFFFFFF ||
          localHeaderOffset == 0xFFFFFFFF) {
        var extraPos = 0;
        while (extraPos + 4 <= extra.length) {
          final id = _readU16(extra, extraPos);
          final size = _readU16(extra, extraPos + 2);
          final dataStart = extraPos + 4;
          if (dataStart + size > extra.length) break;
          if (id == 0x0001) {
            var p = dataStart;
            if (uncompressedSize == 0xFFFFFFFF && p + 8 <= dataStart + size) {
              uncompressedSize = _readU64(extra, p);
              p += 8;
            }
            if (compressedSize == 0xFFFFFFFF && p + 8 <= dataStart + size) {
              compressedSize = _readU64(extra, p);
              p += 8;
            }
            if (localHeaderOffset == 0xFFFFFFFF && p + 8 <= dataStart + size) {
              localHeaderOffset = _readU64(extra, p);
            }
          }
          extraPos = dataStart + size;
        }
      }
      final normalized = normalizeArchivePath(name);
      if (normalized.isNotEmpty && !entries.containsKey(normalized)) {
        entries[normalized] = MangaZipEntry(
          name: normalized,
          flags: flags,
          method: method,
          crc32: crc32,
          compressedSize: compressedSize,
          uncompressedSize: uncompressedSize,
          localHeaderOffset: localHeaderOffset,
        );
      }
      pos += headerLength;
      parsed++;
    }
    if (entries.isEmpty && totalEntries > 0) {
      throw const MangaZipException('corrupt ZIP central directory.');
    }
    return MangaZipArchive._(random, entries);
  }

  static Future<(int, int, int)?> _readZip64(
    _ZipRandomAccess random,
    int eocdOffset,
  ) async {
    if (eocdOffset < 20) return null;
    final locator = await random.read(eocdOffset - 20, 20);
    if (_readU32(locator, 0) != 0x07064b50) return null;
    final zip64Offset = _readU64(locator, 8);
    final length = await random.length();
    if (zip64Offset < 0 || zip64Offset + 56 > length) return null;
    final record = await random.read(zip64Offset, 56);
    if (_readU32(record, 0) != 0x06064b50) return null;
    return (_readU64(record, 32), _readU64(record, 40), _readU64(record, 48));
  }

  List<String> listImagePages() => sortedMangaImagePages(entries.keys);

  String? get comicInfoEntryName => findComicInfoEntryName(entries.keys);

  bool get hasComicInfo => comicInfoEntryName != null;

  List<MangaArchiveEntry> listImageEntries() {
    final result = <MangaArchiveEntry>[];
    final hasComicInfo = this.hasComicInfo;
    for (final name in sortedMangaImagePages(entries.keys)) {
      final entry = entries[name];
      if (entry == null) continue;
      result.add(
        MangaArchiveEntry(
          name: name,
          size: entry.uncompressedSize,
          crc32: entry.crc32,
          hasComicInfo: hasComicInfo,
        ),
      );
    }
    return result;
  }

  /// Reads and parses `ComicInfo.xml` if present and within the size cap.
  /// Oversized, encrypted, missing, corrupt, or malformed metadata yields
  /// `null` (fail closed).
  Future<MangaComicInfo?> readComicInfo() async {
    final name = comicInfoEntryName;
    if (name == null) return null;
    final entry = entries[name];
    if (entry == null) return null;
    if ((entry.flags & 0x1) != 0 || (entry.flags & 0x40) != 0) return null;
    if (entry.uncompressedSize > maxMangaComicInfoBytes ||
        entry.compressedSize > maxMangaComicInfoBytes) {
      return null;
    }
    final Uint8List bytes;
    try {
      bytes = await readEntry(name, maxBytes: maxMangaComicInfoBytes);
    } on MangaZipException {
      return null;
    }
    if (bytes.length > maxMangaComicInfoBytes) return null;
    return parseMangaComicInfoBytes(bytes);
  }

  Future<Uint8List> readEntry(String entryName, {int? maxBytes}) async {
    final limit = maxBytes ?? maxEntryBytes;
    final target = normalizeArchivePath(entryName);
    final entry = entries[target];
    if (entry == null) {
      throw MangaZipException(
        'Page "$entryName" was not found in ZIP archive.',
      );
    }
    if ((entry.flags & 0x1) != 0 || (entry.flags & 0x40) != 0) {
      throw MangaZipException(
        'Encrypted ZIP entries are not supported ("$entryName").',
      );
    }
    if (entry.uncompressedSize > limit || entry.compressedSize > limit) {
      throw MangaZipException('Archive entry "$entryName" is too large.');
    }
    final length = await _random.length();
    if (entry.localHeaderOffset < 0 || entry.localHeaderOffset + 30 > length) {
      throw MangaZipException('Corrupt ZIP entry "$entryName".');
    }
    final localHeader = await _random.read(entry.localHeaderOffset, 30);
    if (_readU32(localHeader, 0) != 0x04034b50) {
      throw MangaZipException('Corrupt ZIP entry "$entryName".');
    }
    final nameLength = _readU16(localHeader, 26);
    final extraLength = _readU16(localHeader, 28);
    final dataOffset = entry.localHeaderOffset + 30 + nameLength + extraLength;
    if (dataOffset < 0 ||
        entry.compressedSize < 0 ||
        dataOffset + entry.compressedSize > length) {
      throw MangaZipException('Corrupt ZIP entry "$entryName".');
    }
    final compressed = await _random.read(dataOffset, entry.compressedSize);
    final Uint8List output;
    switch (entry.method) {
      case 0:
        if (entry.compressedSize != entry.uncompressedSize) {
          throw MangaZipException('Corrupt ZIP entry "$entryName".');
        }
        if (compressed.length > limit) {
          throw MangaZipException('Archive entry "$entryName" is too large.');
        }
        output = compressed;
      case 8:
        try {
          output = _inflateRawBounded(compressed, limit, entryName);
        } on MangaZipException {
          rethrow;
        } catch (error) {
          throw MangaZipException(
            'Unable to extract "$entryName" from ZIP archive: $error',
          );
        }
      default:
        throw MangaZipException(
          'Unsupported ZIP compression method ${entry.method} '
          'for "$entryName".',
        );
    }
    if (entry.uncompressedSize > 0 && output.length != entry.uncompressedSize) {
      throw MangaZipException('Corrupt ZIP entry "$entryName".');
    }
    return output;
  }

  Future<void> close() => _random.close();

  static int _readU16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);
  static int _readU32(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
  static int _readU64(Uint8List b, int o) =>
      _readU32(b, o) + (_readU32(b, o + 4) * 0x100000000);
}

Uint8List _inflateRawBounded(
  Uint8List compressed,
  int limit,
  String entryName,
) {
  final builder = BytesBuilder(copy: true);
  var total = 0;
  final sink = _BoundedByteConversionSink((chunk) {
    total += chunk.length;
    if (total > limit) {
      throw MangaZipException('Archive entry "$entryName" is too large.');
    }
    builder.add(chunk);
  });
  final conversion = ZLibDecoder(raw: true).startChunkedConversion(sink);
  const chunkSize = 64 * 1024;
  for (var offset = 0; offset < compressed.length; offset += chunkSize) {
    final end = offset + chunkSize < compressed.length
        ? offset + chunkSize
        : compressed.length;
    conversion.add(Uint8List.sublistView(compressed, offset, end));
  }
  conversion.close();
  return builder.takeBytes();
}

class _BoundedByteConversionSink extends ByteConversionSink {
  _BoundedByteConversionSink(this._onData);

  final void Function(List<int> chunk) _onData;

  @override
  void add(List<int> chunk) {
    if (chunk.isNotEmpty) _onData(chunk);
  }

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) {
    if (end > start) _onData(chunk.sublist(start, end));
    if (isLast) close();
  }

  @override
  void close() {}
}

abstract class _ZipRandomAccess {
  Future<int> length();
  Future<Uint8List> read(int offset, int length);
  Future<void> close();
}

class _FileZipRandomAccess implements _ZipRandomAccess {
  _FileZipRandomAccess(this._file);

  final RandomAccessFile _file;

  @override
  Future<int> length() => _file.length();

  @override
  Future<Uint8List> read(int offset, int length) async {
    if (length <= 0) return Uint8List(0);
    await _file.setPosition(offset);
    return _file.read(length);
  }

  @override
  Future<void> close() => _file.close();
}

class _BytesZipRandomAccess implements _ZipRandomAccess {
  _BytesZipRandomAccess(this._bytes);

  final Uint8List _bytes;

  @override
  Future<int> length() async => _bytes.length;

  @override
  Future<Uint8List> read(int offset, int length) async {
    if (length <= 0) return Uint8List(0);
    if (offset < 0 || offset + length > _bytes.length) {
      throw const MangaZipException('Unexpected end of ZIP archive.');
    }
    return Uint8List.sublistView(_bytes, offset, offset + length);
  }

  @override
  Future<void> close() async {}
}
