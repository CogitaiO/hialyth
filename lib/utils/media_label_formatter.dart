import 'dart:convert';

/// Formats stored file and folder locations into readable labels for the UI.
///
/// The formatter is pure and deterministic: it never touches the filesystem,
/// never resolves or rewrites stored paths, and tolerates malformed percent
/// sequences by keeping them verbatim instead of throwing.
abstract final class MediaLabelFormatter {
  /// Last meaningful decoded segment of [location], e.g. the file or folder
  /// name without `content://` / SAF route prefixes or `%XX` escapes.
  static String displayName(String location) => _parse(location).name;

  /// Decoded, readable full location for details and tooltips.
  static String detailedLocation(String location) => _parse(location).detailed;

  /// Short folder label for a single location, keeping trailing segments.
  static String folderLabel(String location) =>
      _labels([location], baseSegments: 2).single;

  /// Whole-second playback position in `m:ss` form, e.g. `2:05` or `0:00`.
  static String playbackTime(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final minutes = safe ~/ 60;
    final remaining = (safe % 60).toString().padLeft(2, '0');
    return '$minutes:$remaining';
  }

  /// Readable file labels for [locations], disambiguating duplicate basenames
  /// with trailing parent segments while preserving input order.
  static List<String> fileLabels(Iterable<String> locations) =>
      _labels(locations, baseSegments: 1);

  /// Readable folder labels for [locations], keeping the last two meaningful
  /// segments by default and expanding collisions with more path context.
  static List<String> folderLabels(Iterable<String> locations) =>
      _labels(locations, baseSegments: 2);

  static List<String> _labels(
    Iterable<String> locations, {
    required int baseSegments,
  }) {
    final sources = locations.toList(growable: false);
    if (sources.isEmpty) return const [];
    final candidates = <List<String>>[
      for (final source in sources)
        _candidateLabels(_parse(source), baseSegments),
    ];
    final levels = List<int>.filled(sources.length, 0);
    while (true) {
      final groups = <String, List<int>>{};
      for (var i = 0; i < sources.length; i++) {
        final label = candidates[i][levels[i]];
        groups.putIfAbsent(label, () => []).add(i);
      }
      var changed = false;
      for (final group in groups.values) {
        if (group.length < 2) continue;
        final distinct = {for (final i in group) sources[i].trim()};
        // Identical inputs cannot be distinguished; leave them alike.
        if (distinct.length < 2) continue;
        for (final i in group) {
          if (levels[i] + 1 < candidates[i].length) {
            levels[i]++;
            changed = true;
          }
        }
      }
      if (!changed) break;
    }
    return [for (var i = 0; i < sources.length; i++) candidates[i][levels[i]]];
  }

  static List<String> _candidateLabels(
    _ParsedLocation parsed,
    int baseSegments,
  ) {
    final out = <String>[];
    void add(String value) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty && !out.contains(trimmed)) out.add(trimmed);
    }

    final parts = parsed.parts;
    if (parts.isEmpty) {
      final volume = parsed.volume;
      if (volume != null) add(volume);
      final authority = parsed.authority;
      if (authority != null) add(_decodePercent(authority));
      add(parsed.detailed);
      add(parsed.source);
      return out.isEmpty ? const [''] : out;
    }

    final base = baseSegments.clamp(1, parts.length);
    for (var depth = base; depth <= parts.length; depth++) {
      add(parts.sublist(parts.length - depth).join(' / '));
    }
    final volume = parsed.volume;
    if (volume != null) {
      add([volume, ...parts].join(' / '));
    }
    final authority = parsed.authority;
    if (authority != null) {
      add([_decodePercent(authority), ?volume, ...parts].join(' / '));
    }
    // Last resort keeps distinct raw sources distinguishable even when their
    // decoded representation coincides.
    add(parsed.source);
    return out;
  }

  static _ParsedLocation _parse(String location) {
    final trimmed = location.trim();
    if (trimmed.isEmpty) {
      return _ParsedLocation(source: location, parts: const [], isUri: false);
    }

    final schemeSeparator = trimmed.indexOf('://');
    if (schemeSeparator > 0) {
      final scheme = trimmed.substring(0, schemeSeparator).toLowerCase();
      var rest = trimmed.substring(schemeSeparator + 3);
      final queryIndex = rest.indexOf('?');
      if (queryIndex >= 0) rest = rest.substring(0, queryIndex);
      final fragmentIndex = rest.indexOf('#');
      if (fragmentIndex >= 0) rest = rest.substring(0, fragmentIndex);
      final slash = rest.indexOf('/');
      final authority = slash >= 0 ? rest.substring(0, slash) : rest;
      final rawPath = slash >= 0 ? rest.substring(slash + 1) : '';
      final rawSegments = rawPath
          .split('/')
          .where((segment) => segment.isNotEmpty)
          .toList(growable: false);

      if (scheme == 'content') {
        final lastRaw = rawSegments.isEmpty ? '' : rawSegments.last;
        final decoded = _decodePercent(lastRaw);
        if (decoded.isNotEmpty) {
          final doc = _splitDocumentId(decoded);
          return _ParsedLocation(
            source: location,
            parts: doc.parts,
            isUri: true,
            volume: doc.volume,
            authority: authority.isEmpty ? null : authority,
          );
        }
        return _ParsedLocation(
          source: location,
          parts: const [],
          isUri: true,
          authority: authority.isEmpty ? null : authority,
        );
      }

      final parts = [
        for (final segment in rawSegments) _decodePercent(segment),
      ];
      return _ParsedLocation(
        source: location,
        parts: parts,
        isUri: true,
        authority: authority.isEmpty ? null : authority,
        leadingSlash: scheme != 'file' ? true : rawPath.isNotEmpty,
      );
    }

    final normalized = trimmed.replaceAll('\\', '/');
    final leadingSlash = normalized.startsWith('/');
    final parts = normalized
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .map(_decodePercent)
        .toList(growable: false);
    return _ParsedLocation(
      source: location,
      parts: parts,
      isUri: false,
      leadingSlash: leadingSlash,
    );
  }

  static _DocumentId _splitDocumentId(String decoded) {
    final normalized = decoded.replaceAll('\\', '/');
    final parts = normalized
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();
    String? volume;
    if (parts.isNotEmpty) {
      final first = parts.first;
      final colon = first.indexOf(':');
      if (colon > 0) {
        final prefix = first.substring(0, colon);
        final remainder = first.substring(colon + 1);
        if (_volumePattern.hasMatch(prefix) &&
            (remainder.isEmpty || !remainder.startsWith(' '))) {
          volume = prefix;
          parts.removeAt(0);
          if (remainder.isNotEmpty) parts.insert(0, remainder);
        }
      }
    }
    return _DocumentId(volume: volume, parts: List.unmodifiable(parts));
  }

  static final RegExp _volumePattern = RegExp(r'^[A-Za-z0-9_-]+$');

  static String _decodePercent(String value) {
    if (!value.contains('%')) return value;
    final out = StringBuffer();
    var i = 0;
    while (i < value.length) {
      final code = value.codeUnitAt(i);
      if (code == 0x25 && i + 2 < value.length) {
        final high = _hexDigit(value.codeUnitAt(i + 1));
        final low = _hexDigit(value.codeUnitAt(i + 2));
        if (high != null && low != null) {
          final bytes = <int>[];
          final raw = <String>[];
          while (i + 2 < value.length && value.codeUnitAt(i) == 0x25) {
            final a = _hexDigit(value.codeUnitAt(i + 1));
            final b = _hexDigit(value.codeUnitAt(i + 2));
            if (a == null || b == null) break;
            bytes.add(a * 16 + b);
            raw.add(value.substring(i, i + 3));
            i += 3;
          }
          _writePercentBytes(out, bytes, raw);
          continue;
        }
      }
      final start = i;
      i++;
      while (i < value.length && value.codeUnitAt(i) != 0x25) {
        i++;
      }
      out.write(value.substring(start, i));
    }
    return out.toString();
  }

  static void _writePercentBytes(
    StringBuffer out,
    List<int> bytes,
    List<String> raw,
  ) {
    var i = 0;
    while (i < bytes.length) {
      final byte = bytes[i];
      final length = switch (byte) {
        < 0x80 => 1,
        >= 0xC2 && <= 0xDF => 2,
        >= 0xE0 && <= 0xEF => 3,
        >= 0xF0 && <= 0xF4 => 4,
        _ => null,
      };
      if (length != null && i + length <= bytes.length) {
        try {
          out.write(utf8.decode(bytes.sublist(i, i + length)));
          i += length;
          continue;
        } on FormatException {
          // Fall through and preserve the original escape(s).
        }
      }
      out.write(raw[i]);
      i++;
    }
  }

  static int? _hexDigit(int codeUnit) {
    if (codeUnit >= 0x30 && codeUnit <= 0x39) return codeUnit - 0x30;
    if (codeUnit >= 0x41 && codeUnit <= 0x46) return codeUnit - 0x41 + 10;
    if (codeUnit >= 0x61 && codeUnit <= 0x66) return codeUnit - 0x61 + 10;
    return null;
  }
}

class _ParsedLocation {
  const _ParsedLocation({
    required this.source,
    required this.parts,
    required this.isUri,
    this.volume,
    this.authority,
    this.leadingSlash = false,
  });

  final String source;
  final List<String> parts;
  final bool isUri;
  final String? volume;
  final String? authority;
  final bool leadingSlash;

  String get name {
    if (parts.isNotEmpty) return parts.last;
    if (!isUri) {
      final trimmed = source.trim();
      return trimmed.isEmpty ? '' : trimmed;
    }
    final volume = this.volume;
    if (volume != null) return volume;
    final authority = this.authority;
    if (authority != null) return MediaLabelFormatter._decodePercent(authority);
    return source.trim();
  }

  String get detailed {
    if (!isUri) {
      if (parts.isEmpty) return source.trim();
      final joined = parts.join('/');
      return leadingSlash ? '/$joined' : joined;
    }
    final volume = this.volume;
    if (volume != null) {
      final joined = parts.join('/');
      return joined.isEmpty ? '$volume:' : '$volume:$joined';
    }
    if (parts.isNotEmpty) {
      final joined = parts.join('/');
      return leadingSlash ? '/$joined' : joined;
    }
    final authority = this.authority;
    if (authority != null) return MediaLabelFormatter._decodePercent(authority);
    return source.trim();
  }
}

class _DocumentId {
  const _DocumentId({required this.volume, required this.parts});

  final String? volume;
  final List<String> parts;
}
