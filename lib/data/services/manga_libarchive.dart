import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'manga_archive_types.dart';
import 'manga_image_limits.dart';

/// Native RAR decoder contract. Implementations must be safe for archives they
/// cannot open and report a [MangaArchiveException] instead of crashing.
abstract interface class MangaRarNative {
  List<MangaArchiveEntry> listEntries(String archivePath);

  Uint8List readEntry(String archivePath, String entryName);

  Map<String, String> hashEntries(String archivePath, Set<String> entryNames);
}

/// FFI wrapper around libarchive's RAR4/RAR5 readers (BSD-2-Clause).
///
/// Linux desktop uses the system `libarchive.so.13`; Android ships
/// `libarchive.so` for arm64-v8a in `jniLibs`. If the native library or its
/// RAR support is missing, operations fail with a readable
/// [MangaArchiveException] and the rest of the app keeps working.
class LibArchive implements MangaRarNative {
  LibArchive({DynamicLibrary? library}) : _providedLibrary = library;

  final DynamicLibrary? _providedLibrary;
  _LibArchiveBindings? _bindings;

  static const _archiveOk = 0;
  static const _archiveEof = 1;
  static const _regularFileType = 0x8000; // AE_IFREG
  static const _maxEntryBytes = maxMangaImageBytes;

  _LibArchiveBindings _open() {
    final existing = _bindings;
    if (existing != null) return existing;
    try {
      final library = _providedLibrary ?? _openNativeLibrary();
      final bindings = _LibArchiveBindings(library);
      _bindings = bindings;
      return bindings;
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'RAR decoding is unavailable: libarchive is missing or incomplete '
        '($error).',
      );
    }
  }

  static DynamicLibrary _openNativeLibrary() {
    final candidates = <String>[
      if (Platform.isAndroid) 'libarchive.so',
      if (Platform.isLinux) ...[
        'libarchive.so.13',
        'libarchive.so',
        '/usr/lib64/libarchive.so.13',
        '/usr/lib/x86_64-linux-gnu/libarchive.so.13',
        '/usr/lib/aarch64-linux-gnu/libarchive.so.13',
      ],
      if (Platform.isMacOS) ...[
        'libarchive.dylib',
        '/usr/lib/libarchive.dylib',
      ],
      if (Platform.isWindows) ...['archive.dll', 'libarchive.dll'],
    ];
    Object? lastError;
    for (final candidate in candidates) {
      try {
        return DynamicLibrary.open(candidate);
      } catch (error) {
        lastError = error;
      }
    }
    throw MangaArchiveException(
      'RAR decoding is unavailable: libarchive could not be loaded '
      '(${lastError ?? 'no candidate library found'}).',
    );
  }

  String _nativeError(
    _LibArchiveBindings bindings,
    Pointer<Void> archive,
    int code,
  ) {
    String? message;
    final pointer = bindings.errorString(archive);
    if (pointer != nullptr) {
      try {
        message = pointer.toDartString();
      } catch (_) {
        message = null;
      }
    }
    if (message == null || message.isEmpty) {
      return 'libarchive error $code';
    }
    return message;
  }

  Pointer<Void> _openArchive(_LibArchiveBindings bindings, String archivePath) {
    final archive = bindings.readNew();
    if (archive == nullptr) {
      throw const MangaArchiveException(
        'RAR decoding is unavailable: libarchive could not allocate a reader.',
      );
    }
    try {
      bindings.supportFilterNone(archive);
      bindings.supportFormatRar(archive);
      final supportRar5 = bindings.supportFormatRar5;
      if (supportRar5 != null) supportRar5(archive);
      final pathPointer = archivePath.toNativeUtf8();
      try {
        final result = bindings.openFilename(archive, pathPointer, 10240);
        if (result != _archiveOk) {
          throw MangaArchiveException(
            'Unable to open RAR archive "$archivePath": '
            '${_nativeError(bindings, archive, result)}',
          );
        }
      } finally {
        malloc.free(pathPointer);
      }
      return archive;
    } catch (_) {
      bindings.readFree(archive);
      rethrow;
    }
  }

  String? _entryName(_LibArchiveBindings bindings, Pointer<Void> entry) {
    Pointer<Utf8> pointer = nullptr;
    final utf8Lookup = bindings.pathnameUtf8;
    if (utf8Lookup != null) pointer = utf8Lookup(entry);
    if (pointer == nullptr) pointer = bindings.pathname(entry);
    if (pointer == nullptr) return null;
    try {
      return pointer.toDartString();
    } catch (_) {
      return null;
    }
  }

  @override
  List<MangaArchiveEntry> listEntries(String archivePath) {
    final bindings = _open();
    final archive = _openArchive(bindings, archivePath);
    final entryPointer = calloc<Pointer<Void>>();
    try {
      final entries = <MangaArchiveEntry>[];
      while (true) {
        final result = bindings.nextHeader(archive, entryPointer);
        if (result == _archiveEof) break;
        if (result != _archiveOk) {
          throw MangaArchiveException(
            'Unable to read RAR archive "$archivePath": '
            '${_nativeError(bindings, archive, result)}',
          );
        }
        final entry = entryPointer.value;
        if (entry == nullptr) continue;
        if (bindings.entryFiletype(entry) != _regularFileType) continue;
        final rawName = _entryName(bindings, entry);
        if (rawName == null || rawName.isEmpty) continue;
        entries.add(
          MangaArchiveEntry(
            name: normalizeArchivePath(rawName),
            size: bindings.entrySize(entry),
          ),
        );
      }
      return entries;
    } finally {
      calloc.free(entryPointer);
      bindings.readFree(archive);
    }
  }

  @override
  Map<String, String> hashEntries(String archivePath, Set<String> entryNames) {
    final targets = {for (final name in entryNames) normalizeArchivePath(name)};
    final result = <String, String>{};
    if (targets.isEmpty) return result;
    final bindings = _open();
    final archive = _openArchive(bindings, archivePath);
    final entryPointer = calloc<Pointer<Void>>();
    const chunkSize = 64 * 1024;
    final buffer = calloc<Uint8>(chunkSize);
    try {
      while (result.length < targets.length) {
        final next = bindings.nextHeader(archive, entryPointer);
        if (next == _archiveEof) break;
        if (next != _archiveOk) {
          throw MangaArchiveException(
            'Unable to read RAR archive "$archivePath": '
            '${_nativeError(bindings, archive, next)}',
          );
        }
        final entry = entryPointer.value;
        if (entry == nullptr) continue;
        if (bindings.entryFiletype(entry) != _regularFileType) continue;
        final rawName = _entryName(bindings, entry);
        if (rawName == null) continue;
        final name = normalizeArchivePath(rawName);
        if (!targets.contains(name)) continue;
        final hasher = MangaContentHasher();
        var total = 0;
        while (true) {
          final read = bindings.readData(archive, buffer, chunkSize);
          if (read == 0) break;
          if (read < 0) {
            throw MangaArchiveException(
              'Unable to extract "$name" from "$archivePath": '
              '${_nativeError(bindings, archive, read)}',
            );
          }
          total += read;
          if (total > _maxEntryBytes) {
            throw MangaArchiveException(
              'Archive entry "$name" is too large to open.',
            );
          }
          hasher.add(buffer.asTypedList(read));
        }
        result[name] = hasher.hash;
      }
      return result;
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read RAR archive "$archivePath": $error',
      );
    } finally {
      calloc.free(buffer);
      calloc.free(entryPointer);
      bindings.readFree(archive);
    }
  }

  @override
  Uint8List readEntry(String archivePath, String entryName) {
    final bindings = _open();
    final archive = _openArchive(bindings, archivePath);
    final entryPointer = calloc<Pointer<Void>>();
    const chunkSize = 64 * 1024;
    final buffer = calloc<Uint8>(chunkSize);
    try {
      final target = normalizeArchivePath(entryName);
      while (true) {
        final result = bindings.nextHeader(archive, entryPointer);
        if (result == _archiveEof) break;
        if (result != _archiveOk) {
          throw MangaArchiveException(
            'Unable to read RAR archive "$archivePath": '
            '${_nativeError(bindings, archive, result)}',
          );
        }
        final entry = entryPointer.value;
        if (entry == nullptr) continue;
        if (bindings.entryFiletype(entry) != _regularFileType) continue;
        final rawName = _entryName(bindings, entry);
        if (rawName == null || normalizeArchivePath(rawName) != target) {
          continue;
        }
        if (bindings.entrySize(entry) > _maxEntryBytes) {
          throw const MangaEntryTooLarge();
        }
        final builder = BytesBuilder(copy: true);
        var total = 0;
        while (true) {
          final read = bindings.readData(archive, buffer, chunkSize);
          if (read == 0) break;
          if (read < 0) {
            throw MangaArchiveException(
              'Unable to extract "$entryName" from "$archivePath": '
              '${_nativeError(bindings, archive, read)}',
            );
          }
          total += read;
          if (total > _maxEntryBytes) {
            throw const MangaEntryTooLarge();
          }
          builder.add(buffer.asTypedList(read));
        }
        return builder.takeBytes();
      }
      throw MangaArchiveException(
        'Entry "$entryName" was not found in RAR archive "$archivePath".',
      );
    } on MangaArchiveException {
      rethrow;
    } catch (error) {
      throw MangaArchiveException(
        'Unable to read RAR archive "$archivePath": $error',
      );
    } finally {
      calloc.free(buffer);
      calloc.free(entryPointer);
      bindings.readFree(archive);
    }
  }
}

class _LibArchiveBindings {
  _LibArchiveBindings(DynamicLibrary library)
    : readNew = library
          .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
            'archive_read_new',
          ),
      supportFilterNone = library
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('archive_read_support_filter_none'),
      supportFormatRar = library
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('archive_read_support_format_rar'),
      supportFormatRar5 = _lookupRar5(library),
      openFilename = library
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Utf8>, IntPtr),
            int Function(Pointer<Void>, Pointer<Utf8>, int)
          >('archive_read_open_filename'),
      nextHeader = library
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Pointer<Void>>),
            int Function(Pointer<Void>, Pointer<Pointer<Void>>)
          >('archive_read_next_header'),
      entryFiletype = library
          .lookupFunction<
            Uint32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('archive_entry_filetype'),
      entrySize = library
          .lookupFunction<
            Int64 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('archive_entry_size'),
      pathname = library
          .lookupFunction<
            Pointer<Utf8> Function(Pointer<Void>),
            Pointer<Utf8> Function(Pointer<Void>)
          >('archive_entry_pathname'),
      pathnameUtf8 = _lookupPathnameUtf8(library),
      readData = library
          .lookupFunction<
            IntPtr Function(Pointer<Void>, Pointer<Uint8>, IntPtr),
            int Function(Pointer<Void>, Pointer<Uint8>, int)
          >('archive_read_data'),
      errorString = library
          .lookupFunction<
            Pointer<Utf8> Function(Pointer<Void>),
            Pointer<Utf8> Function(Pointer<Void>)
          >('archive_error_string'),
      readFree = library
          .lookupFunction<
            Int32 Function(Pointer<Void>),
            int Function(Pointer<Void>)
          >('archive_read_free');

  final Pointer<Void> Function() readNew;
  final int Function(Pointer<Void>) supportFilterNone;
  final int Function(Pointer<Void>) supportFormatRar;
  final int Function(Pointer<Void>)? supportFormatRar5;
  final int Function(Pointer<Void>, Pointer<Utf8>, int) openFilename;
  final int Function(Pointer<Void>, Pointer<Pointer<Void>>) nextHeader;
  final int Function(Pointer<Void>) entryFiletype;
  final int Function(Pointer<Void>) entrySize;
  final Pointer<Utf8> Function(Pointer<Void>) pathname;
  final Pointer<Utf8> Function(Pointer<Void>)? pathnameUtf8;
  final int Function(Pointer<Void>, Pointer<Uint8>, int) readData;
  final Pointer<Utf8> Function(Pointer<Void>) errorString;
  final int Function(Pointer<Void>) readFree;

  static int Function(Pointer<Void>)? _lookupRar5(DynamicLibrary library) {
    try {
      return library.lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('archive_read_support_format_rar5');
    } catch (_) {
      return null;
    }
  }

  static Pointer<Utf8> Function(Pointer<Void>)? _lookupPathnameUtf8(
    DynamicLibrary library,
  ) {
    try {
      return library.lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>),
        Pointer<Utf8> Function(Pointer<Void>)
      >('archive_entry_pathname_utf8');
    } catch (_) {
      return null;
    }
  }
}
