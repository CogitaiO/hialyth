/// Result of conservatively parsing a manga filename such as an archive name.
class MangaFilename {
  const MangaFilename({
    required this.rawTitle,
    required this.seriesTitle,
    required this.volumeNumber,
    required this.chapterNumber,
    required this.isDuplicateCopy,
    required this.displayTitle,
    required this.copyBase,
    required this.confident,
  });

  /// Original filename stem, before removing a browser duplicate suffix.
  final String rawTitle;

  /// Cleaned series name, or `null` when no reliable series pattern was found.
  final String? seriesTitle;

  final int? volumeNumber;

  final int? chapterNumber;

  /// Whether [rawTitle] ended with a browser duplicate suffix like ` (1)`.
  final bool isDuplicateCopy;

  /// Volume/chapter label such as `Vol. 1`, `Ch. 5` or `Vol. 2 · Ch. 3`,
  /// falling back to [rawTitle].
  final String displayTitle;

  /// [rawTitle] with only the browser duplicate suffix removed.
  final String copyBase;

  /// Whether a structured series/volume/chapter parse was found.
  final bool confident;
}

const _archiveExtensions = {'cbz', 'cbr', 'cb7', 'zip', 'rar', '7z'};

final _browserSuffixRegex = RegExp(r'\s*\((\d{1,2})\)\s*$');
final _copySuffixRegex = RegExp(
  r'\s+-\s+copy(?:\s*\((\d{1,2})\))?\s*$',
  caseSensitive: false,
);

final _bracketIdRegex = RegExp(r'\[(\d{4,10})\]|\((\d{4,10})\)');
final _trailingDottedIdRegex = RegExp(r'\.(\d{4,10})$');

final _volumeMarkerRegex = RegExp(
  r'(^|[^0-9A-Za-zА-Яа-яЁё])((?:volume|vol|tome|tom|book|книга|том)\.?)'
  r'[\s_\-–—.:#]*(\d{1,4})(?![0-9A-Za-zА-Яа-яЁё])',
  caseSensitive: false,
  unicode: true,
);

final _chapterMarkerRegex = RegExp(
  r'(^|[^0-9A-Za-zА-Яа-яЁё])((?:chapter|chap|ch|глава|гл)\.?)'
  r'[\s_\-–—.:#]*(\d{1,4})(?![0-9A-Za-zА-Яа-яЁё])',
  caseSensitive: false,
  unicode: true,
);

final _rangeOrDecimalSuffixRegex = RegExp(r'^\s*[-–—,./]\s*\d');
final _tokenSeparatorRegex = RegExp(r'[\s_\-–—.,;:()\[\]{}]+');
final _letterRegex = RegExp(r'[A-Za-zА-Яа-яЁё]');
final _digitsRegex = RegExp(r'^\d+$');

/// Conservatively parses a manga archive/folder name.
///
/// Recognizes explicit volume/chapter labels, repeated series names separated
/// by a numeric token, and source identifiers. When no reliable pattern is
/// present, returns the original stem as [MangaFilename.displayTitle] and sets
/// [MangaFilename.confident] to `false` instead of guessing.
MangaFilename parseMangaFilename(String name) {
  final rawTitle = _extractStem(name);
  final copyMatch = _findCopySuffix(rawTitle);
  final isDuplicateCopy = copyMatch != null;
  final copyBase = copyMatch == null
      ? rawTitle
      : rawTitle.substring(0, copyMatch.start);
  final work = _stripSourceIds(copyBase.trim());

  final volumes = _parseMarkers(work, _volumeMarkerRegex);
  final chapters = _parseMarkers(work, _chapterMarkerRegex);

  if (_hasConflict(work, volumes) || _hasConflict(work, chapters)) {
    return _fallback(rawTitle, copyBase, isDuplicateCopy);
  }

  if (volumes.isNotEmpty || chapters.isNotEmpty) {
    final volume = volumes.isEmpty ? null : volumes.first.number;
    final chapter = chapters.isEmpty ? null : chapters.first.number;
    final earliestStart = volumes.isNotEmpty && chapters.isNotEmpty
        ? (volumes.first.labelStart < chapters.first.labelStart
              ? volumes.first.labelStart
              : chapters.first.labelStart)
        : volumes.isNotEmpty
        ? volumes.first.labelStart
        : chapters.first.labelStart;
    final prefix = work.substring(0, earliestStart).trim();
    final repeated = _findRepeatedSeries(prefix);
    final cleaned = repeated?.series ?? _cleanSeries(prefix);
    final series = cleaned.isEmpty ? null : cleaned;

    return MangaFilename(
      rawTitle: rawTitle,
      seriesTitle: series,
      volumeNumber: volume,
      chapterNumber: chapter,
      isDuplicateCopy: isDuplicateCopy,
      displayTitle: _displayTitle(volume, chapter, rawTitle),
      copyBase: copyBase,
      confident: true,
    );
  }

  // A repeated-title pattern with a numeric token between the two copies is
  // strong evidence for a chapter pattern when there are no explicit markers.
  final repeated = _findRepeatedSeries(work);
  if (repeated != null &&
      repeated.series.isNotEmpty &&
      repeated.betweenNumber != null) {
    final chapter = repeated.betweenNumber;
    return MangaFilename(
      rawTitle: rawTitle,
      seriesTitle: repeated.series,
      volumeNumber: null,
      chapterNumber: chapter,
      isDuplicateCopy: isDuplicateCopy,
      displayTitle: _displayTitle(null, chapter, rawTitle),
      copyBase: copyBase,
      confident: true,
    );
  }

  return _fallback(rawTitle, copyBase, isDuplicateCopy);
}

MangaFilename _fallback(
  String rawTitle,
  String copyBase,
  bool isDuplicateCopy,
) {
  return MangaFilename(
    rawTitle: rawTitle,
    seriesTitle: null,
    volumeNumber: null,
    chapterNumber: null,
    isDuplicateCopy: isDuplicateCopy,
    displayTitle: rawTitle,
    copyBase: copyBase,
    confident: false,
  );
}

class _MarkerMatch {
  const _MarkerMatch({
    required this.labelStart,
    required this.end,
    required this.number,
  });

  final int labelStart;
  final int end;
  final int number;
}

class _Token {
  const _Token({required this.text, required this.start, required this.end});

  final String text;
  final int start;
  final int end;
}

class _RepeatedSeries {
  const _RepeatedSeries({required this.series, required this.betweenNumber});

  final String series;
  final int? betweenNumber;
}

String _extractStem(String name) {
  var value = name.trim();
  final slash = value.lastIndexOf('/');
  final backslash = value.lastIndexOf(r'\');
  final separator = slash > backslash ? slash : backslash;
  if (separator >= 0) value = value.substring(separator + 1);

  final dot = value.lastIndexOf('.');
  if (dot > 0) {
    final extension = value.substring(dot + 1).toLowerCase();
    if (_archiveExtensions.contains(extension)) {
      value = value.substring(0, dot);
    }
  }
  return value;
}

Match? _findCopySuffix(String stem) {
  final browser = _browserSuffixRegex.firstMatch(stem);
  if (browser != null) {
    final number = int.tryParse(browser.group(1)!) ?? 0;
    if (number > 0 && number < 100) return browser;
  }

  final copy = _copySuffixRegex.firstMatch(stem);
  if (copy != null) {
    final rawNumber = copy.group(1);
    if (rawNumber == null) return copy;
    final number = int.tryParse(rawNumber) ?? 0;
    if (number > 0 && number < 100) return copy;
  }
  return null;
}

bool _looksLikeYear(String digits) {
  if (digits.length != 4) return false;
  final value = int.parse(digits);
  return value >= 1900 && value <= 2099;
}

String _stripSourceIds(String input) {
  var value = input.replaceAllMapped(_bracketIdRegex, (match) {
    final digits = match.group(1) ?? match.group(2)!;
    if (_looksLikeYear(digits)) return match.group(0)!;
    return ' ';
  });

  final trailing = _trailingDottedIdRegex.firstMatch(value);
  if (trailing != null) {
    final digits = trailing.group(1)!;
    if (!_looksLikeYear(digits)) {
      value = value.substring(0, trailing.start);
    }
  }
  return value.trim();
}

List<_MarkerMatch> _parseMarkers(String work, RegExp pattern) {
  final matches = <_MarkerMatch>[];
  for (final match in pattern.allMatches(work)) {
    final prefix = match.group(1) ?? '';
    final number = int.tryParse(match.group(3)!);
    if (number == null) continue;
    matches.add(
      _MarkerMatch(
        labelStart: match.start + prefix.length,
        end: match.end,
        number: number,
      ),
    );
  }
  return matches;
}

bool _hasConflict(String work, List<_MarkerMatch> matches) {
  if (matches.length > 1) return true;
  if (matches.length == 1) {
    final suffix = work.substring(matches.single.end);
    if (_rangeOrDecimalSuffixRegex.hasMatch(suffix)) return true;
  }
  return false;
}

/// Collapses only an exact repeated sequence separated from its earlier copy
/// by one numeric token, e.g. `Prefix-Series_1_Series` before a volume marker.
_RepeatedSeries? _findRepeatedSeries(String prefix) {
  var trimmed = prefix.trim();
  trimmed = trimmed.replaceFirst(RegExp(r'[\s_\-–—.,;:]+$'), '');
  if (trimmed.isEmpty) return null;

  final tokens = <_Token>[];
  var cursor = 0;
  for (final match in _tokenSeparatorRegex.allMatches(trimmed)) {
    if (match.start > cursor) {
      tokens.add(
        _Token(
          text: trimmed.substring(cursor, match.start),
          start: cursor,
          end: match.start,
        ),
      );
    }
    cursor = match.end;
  }
  if (cursor < trimmed.length) {
    tokens.add(
      _Token(
        text: trimmed.substring(cursor),
        start: cursor,
        end: trimmed.length,
      ),
    );
  }

  final count = tokens.length;
  final maxLength = (count - 1) ~/ 2;
  for (var length = maxLength; length >= 1; length--) {
    final laterStart = count - length;
    final numberIndex = laterStart - 1;
    final earlierStart = numberIndex - length;
    if (earlierStart < 0) continue;

    final numberToken = tokens[numberIndex].text;
    if (!_digitsRegex.hasMatch(numberToken)) continue;
    final candidate = tokens.sublist(laterStart);
    if (!candidate.any((token) => _letterRegex.hasMatch(token.text))) {
      continue;
    }
    if (!_tokensMatch(tokens, earlierStart, laterStart, length)) continue;

    final rawSeries = trimmed.substring(
      tokens[laterStart].start,
      tokens[count - 1].end,
    );
    final series = _cleanSeries(rawSeries);
    if (series.isEmpty) continue;
    return _RepeatedSeries(
      series: series,
      betweenNumber: int.tryParse(numberToken),
    );
  }
  return null;
}

bool _tokensMatch(
  List<_Token> tokens,
  int earlierStart,
  int laterStart,
  int length,
) {
  for (var offset = 0; offset < length; offset++) {
    final earlier = tokens[earlierStart + offset].text.toLowerCase();
    final later = tokens[laterStart + offset].text.toLowerCase();
    if (earlier != later) return false;
  }
  return true;
}

String _cleanSeries(String raw) {
  var value = raw.replaceAll(RegExp(r'[_.]+'), ' ');
  value = value.replaceAll(RegExp(r'\s+'), ' ');
  value = value.replaceFirst(RegExp(r'^[\s\-–—,;:]+'), '');
  value = value.replaceFirst(RegExp(r'[\s\-–—,;:]+$'), '');
  value = value.replaceFirst(RegExp(r'[\s(\[{]+$'), '');
  return value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _displayTitle(int? volume, int? chapter, String rawTitle) {
  final labels = <String>[
    if (volume != null) 'Vol. $volume',
    if (chapter != null) 'Ch. $chapter',
  ];
  return labels.isEmpty ? rawTitle : labels.join(' · ');
}
