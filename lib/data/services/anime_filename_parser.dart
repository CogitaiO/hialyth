import 'media_parser/media_text.dart';
import 'media_parser/parse_field.dart';

enum AnimeSpecial { ova, oad, sp, ncop, nced }

/// One result per file. A range describes a single playable item.
final class AnimeFilename {
  const AnimeFilename._({
    required this.original,
    required this.title,
    required this.season,
    required this.episode,
    required this.episodeEnd,
    required this.episodeMarkerEnd,
    required this.hasMarkerGap,
    required this.special,
    required this.year,
    required this.revision,
    required this.releaseGroup,
    required this.resolution,
  });

  final String original;
  final ParseField<String> title;
  final ParseField<int> season;
  final ParseField<int> episode;
  final ParseField<int> episodeEnd;

  /// Exclusive offset after the episode or range, before any revision or
  /// episode title. Allows matching to check text ignored by title parsing.
  final int? episodeMarkerEnd;

  /// Unclassified words between markers, e.g. "S02 Other E03". They
  /// disappear from the display title but can distinguish two releases.
  final bool hasMarkerGap;
  final ParseField<AnimeSpecial> special;
  final ParseField<int> year;
  final ParseField<int> revision;
  final ParseField<String> releaseGroup;
  final ParseField<String> resolution;
}

class AnimeFilenameParser {
  static final _extensionRegex = RegExp(
    r'\.(mkv|mp4|avi)$',
    caseSensitive: false,
  );
  static final _bracketsRegex = RegExp(r'\[.*?\]|\(.*?\)');
  static final _spacesRegex = RegExp(r'\s+');

  /// Supply only nearby video basenames from the same directory. They are
  /// consulted lazily, solely to corroborate a weak numeric suffix.
  static AnimeFilename parse(
    String fileName, {
    Iterable<String> adjacentFileNames = const [],
  }) => _AnimeName(fileName).parse(adjacentFileNames);

  static String parseTitle(String fileName) {
    return parse(fileName).title.candidate ?? '';
  }

  /// The single-episode lookup cannot represent ranges or special numbering.
  static int? parseEpisodeNumber(String fileName) {
    final result = parse(fileName);
    if (result.episode.value == 0 ||
        result.season.confidence == ParseConfidence.ambiguous ||
        result.special.confidence != ParseConfidence.unknown ||
        result.episodeEnd.confidence != ParseConfidence.unknown) {
      return null;
    }
    return result.episode.value;
  }

  // Existing library keys must remain stable until reconciliation can
  // distinguish display titles from persistent grouping identities.
  static String legacyScanTitle(String fileName) {
    var title = fileName.replaceAll(_extensionRegex, '');
    title = title.replaceAll(
      RegExp(r'\d{3,4}p|x264|x265|h264|h265|hevc|hi10p', caseSensitive: false),
      '',
    );
    title = title.replaceAll(RegExp(r'[_.]'), ' ');
    title = title.replaceAll(_bracketsRegex, '');
    title = title.replaceAll(_spacesRegex, ' ').trim();
    title = title.replaceAll(
      RegExp(
        r'\s+(?:ep|episode|серия)?\s?\d+(?:\s?v\d+)?$',
        caseSensitive: false,
      ),
      '',
    );

    if (title.endsWith(' -')) title = title.substring(0, title.length - 2);

    return title.trim();
  }
}

final class _AnimeName {
  _AnimeName(this.name)
    : text = MediaText.parse(
        name.replaceFirst(AnimeFilenameParser._extensionRegex, ''),
      );

  final String name;
  final MediaText text;
  final words = <MediaToken>[];
  final titleWords = <int>{};
  final seasons = <FieldEvidence<int>>[];
  final episodes = <FieldEvidence<int>>[];
  final specials = <FieldEvidence<AnimeSpecial>>[];
  final years = <FieldEvidence<int>>[];
  final revisions = <FieldEvidence<int>>[];
  final resolutions = <FieldEvidence<String>>[];
  ParseField<String> group = ParseField.unknown();
  late int titleEnd = text.original.length;
  late final String visible = _maskMetadata();
  int? rangeEnd;
  int? episodeMarkerEnd;
  int? nextMarker;
  bool hasMarkerGap = false;
  bool invalidEpisode = false;

  static final _number = RegExp(r'^\d{1,4}$');
  static final _seasonEpisode = RegExp(
    r'^(?:s(\d{1,2})e|(\d{1,2})x)(\d{1,4})$',
  );
  static final _season = RegExp(r'^s(\d{1,2})$');
  static final _episode = RegExp(r'^(?:e|ep|episode|серия)(\d{1,4})?$');
  static final _special = RegExp(r'^(ova|oad|sp|special|ncop|nced)(\d{1,3})?$');
  static final _dash = RegExp(r'^\s*[-–—−－]\s*$');
  static final _decimal = RegExp(r'^[.,]$');
  static final _checksum = RegExp(r'^[a-f0-9]{8}$');
  static final _year = RegExp(r'^(?:19|20)\d{2}$');
  static final _yearSeparator = RegExp(r'[-–—−－._]\s*$');
  static const _episodeLabels = {'e', 'ep', 'episode', 'серия'};
  static const _sizes = {360, 480, 576, 720, 1080, 1440, 2160, 4320};

  AnimeFilename parse(Iterable<String> adjacent) {
    _readTags();
    _readMarkers();
    if (episodes.isEmpty && !invalidEpisode) _readSuffix(adjacent);
    final episode = invalidEpisode
        ? ParseField<int>.ambiguous(ConflictReason.ambiguousEpisode)
        : ParseField.resolve(
            episodes,
            conflict: ConflictReason.ambiguousEpisode,
          );
    final title = _displayTitle();
    return AnimeFilename._(
      original: name,
      title: title.isEmpty
          ? ParseField.unknown()
          : episode.confidence == ParseConfidence.medium
          ? ParseField.medium(title, EvidenceReason.numericSuffix)
          : ParseField.high(title, EvidenceReason.titleText),
      season: ParseField.resolve(
        seasons,
        conflict: ConflictReason.ambiguousSeason,
      ),
      episode: episode,
      episodeMarkerEnd: episode.value == null ? null : episodeMarkerEnd,
      hasMarkerGap: hasMarkerGap,
      episodeEnd: rangeEnd == null
          ? ParseField.unknown()
          : episode.value == null
          ? ParseField.ambiguous(ConflictReason.ambiguousEpisode)
          : ParseField.high(rangeEnd!, EvidenceReason.episodeRange),
      special: ParseField.resolve(
        specials,
        conflict: ConflictReason.ambiguousSpecial,
      ),
      year: ParseField.resolve(years, conflict: ConflictReason.ambiguousYear),
      revision: ParseField.resolve(
        revisions,
        conflict: ConflictReason.ambiguousRevision,
      ),
      releaseGroup: group,
      resolution: ParseField.resolve(
        resolutions,
        conflict: ConflictReason.ambiguousResolution,
      ),
    );
  }

  // Keep technical evidence even in brackets. Interpret a tag as a unit:
  // words inside a free-form group like "[Studio 42]" are never episodes.
  void _readTags() {
    final tokens = text.tokens;
    final taggedYear = tokens.any(
      (t) => t.tag != null && _year.hasMatch(t.normalized),
    );
    MediaTag? ignored;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final word = token.normalized;
      final tag = token.tag;
      if (tag != null &&
          (i == 0 || tokens[i - 1].tag != tag) &&
          !_isMarkerTag(i, tag)) {
        ignored = tag;
        if (i == 0 &&
            '[［【「『《'.contains(text.original[tag.start]) &&
            token.kind == MediaTokenKind.word &&
            !_number.hasMatch(word) &&
            !_checksum.hasMatch(word)) {
          group = ParseField.high(
            text.original.substring(tag.start + 1, tag.end - 1).trim(),
            EvidenceReason.leadingGroup,
          );
        }
      }
      if (token.kind == MediaTokenKind.resolution) {
        resolutions.add(
          FieldEvidence.high(word, EvidenceReason.resolutionMarker),
        );
      } else if (token.kind == MediaTokenKind.revision) {
        revisions.add(
          FieldEvidence.high(
            int.parse(word.substring(1)),
            EvidenceReason.revisionMarker,
          ),
        );
      } else if (token.kind == MediaTokenKind.word && word != 'hi10p') {
        if (tag != null && tag == ignored) continue;
        if (_readYear(token, taggedYear)) continue;
        words.add(token);
        if (tag == null) titleWords.add(token.start);
      }
    }
  }

  // A standalone year can be part of a title. Only remove it from display
  // text with a tag or release separator; a tagged year takes precedence.
  bool _readYear(MediaToken token, bool taggedYear) {
    if (!_year.hasMatch(token.normalized)) return false;
    if (words.isNotEmpty && _episodeLabels.contains(words.last.normalized)) {
      return false;
    }
    final year = int.parse(token.normalized);
    if (token.tag == null) {
      if (taggedYear || words.isEmpty) return false;
      final gap = text.original.substring(words.last.end, token.start);
      if (!_yearSeparator.hasMatch(gap)) {
        if (gap.trim().isEmpty) {
          years.add(FieldEvidence.medium(year, EvidenceReason.releaseYear));
        }
        return false;
      }
    }
    years.add(FieldEvidence.high(year, EvidenceReason.releaseYear));
    return true;
  }

  bool _isMarkerTag(int index, MediaTag tag) {
    final tokens = text.tokens;
    final first = tokens[index].normalized;
    if (_seasonEpisode.hasMatch(first) ||
        _special.hasMatch(first) ||
        _episode.hasMatch(first) ||
        _season.hasMatch(first)) {
      return true;
    }
    if (!_number.hasMatch(first)) return false;
    if (index + 1 == tokens.length || tokens[index + 1].tag != tag) return true;
    final next = tokens[index + 1];
    return next.kind == MediaTokenKind.revision ||
        (_number.hasMatch(next.normalized) &&
            _dash.hasMatch(
              text.original.substring(tokens[index].end, next.start),
            ));
  }

  void _cut(MediaToken token) {
    final start = token.tag?.start ?? token.start;
    if (token.tag != null &&
        titleWords.isNotEmpty &&
        start < titleWords.first) {
      return;
    }
    if (start < titleEnd) titleEnd = start;
  }

  String _gap(int i) {
    final left = words[i - 1];
    final right = words[i];
    final source = left.tag != null && left.tag == right.tag
        ? text.original
        : visible;
    return source.substring(left.end, right.start);
  }

  String _word(int i) => i < words.length ? words[i].normalized : '';

  void _readMarkers() {
    for (var i = 0; i < words.length; i++) {
      final token = words[i];
      final word = token.normalized;
      final combined = _seasonEpisode.firstMatch(word);
      final season = _season.firstMatch(word);
      final special = _special.firstMatch(word);
      final episode = _episode.firstMatch(word);
      String? digits;
      if (combined != null) {
        seasons.add(
          FieldEvidence.high(
            int.parse(combined[1] ?? combined[2]!),
            EvidenceReason.explicitSeasonMarker,
          ),
        );
        digits = combined[3];
      } else if (season != null) {
        seasons.add(
          FieldEvidence.high(
            int.parse(season[1]!),
            EvidenceReason.explicitSeasonMarker,
          ),
        );
      } else if (special != null) {
        // "Special A" and "Special Edition" are ordinary title words.
        if (token.tag == null &&
            special[2] == null &&
            i + 1 < words.length &&
            !_number.hasMatch(_word(i + 1)) &&
            !_episode.hasMatch(_word(i + 1))) {
          continue;
        }
        final type = special[1] == 'special' ? 'sp' : special[1]!;
        specials.add(
          FieldEvidence.high(
            AnimeSpecial.values.byName(type),
            EvidenceReason.specialMarker,
          ),
        );
        digits = special[2];
      } else if (episode != null) {
        digits = episode[1];
        if (digits == null && !_number.hasMatch(_word(i + 1))) continue;
      } else {
        continue;
      }
      _markStart(i);
      if (digits == null && _number.hasMatch(_word(i + 1))) {
        digits = _word(++i);
      }
      if (digits != null) {
        final number = int.parse(digits);
        episodes.add(
          FieldEvidence.high(number, EvidenceReason.explicitEpisodeMarker),
        );
        i = _readEnd(i, number);
      }
      nextMarker = i + 1;
    }
  }

  void _markStart(int i) {
    if (nextMarker != null && nextMarker != i) hasMarkerGap = true;
    _cut(words[i]);
  }

  int _readEnd(int i, int start) {
    episodeMarkerEnd ??= words[i].end;
    final next = _word(i + 1);
    if (next.isEmpty) return i;
    final digits = _episode.firstMatch(next)?[1] ?? next;
    if (!_number.hasMatch(digits)) return i;
    final gap = _gap(i + 1);
    if (_decimal.hasMatch(gap)) invalidEpisode = true;
    if (!_dash.hasMatch(gap)) return i;
    final end = int.parse(digits);
    if (end <= start ||
        rangeEnd != null ||
        (_number.hasMatch(_word(i + 2)) && _dash.hasMatch(_gap(i + 2)))) {
      invalidEpisode = true;
    }
    rangeEnd = end;
    episodeMarkerEnd = words[i + 1].end;
    return i + 1;
  }

  // Find the start, not the last pair in a chain. A dash on the left
  // distinguishes "Show - 01 - Title" from "Mob Psycho 100 - 03".
  int? _suffixStart() {
    for (var i = 0; i < words.length; i++) {
      final digits = _word(i);
      if (!_number.hasMatch(digits)) continue;
      if (i == words.length - 1) return i;
      final gap = _gap(i + 1);
      if (!_dash.hasMatch(gap)) continue;
      if (i > 0 && _dash.hasMatch(_gap(i))) return i;
      if (_number.hasMatch(_word(i + 1)) &&
          (gap.length == 1 || digits.startsWith('0'))) {
        return i;
      }
    }
    return null;
  }

  void _readSuffix(Iterable<String> adjacent) {
    final i = _suffixStart();
    if (i == null) return;
    if (i > 0 && _number.hasMatch(_word(i - 1)) && _decimal.hasMatch(_gap(i))) {
      invalidEpisode = true;
      return;
    }
    final token = words[i];
    final digits = token.normalized;
    final number = int.parse(digits);
    if (number == 0 || number >= 1900 || _sizes.contains(number)) return;
    _readEnd(i, number);
    final marked =
        rangeEnd != null ||
        token.tag != null ||
        (i > 0 && (_dash.hasMatch(_gap(i)) || digits.startsWith('0'))) ||
        text.tokens.any(
          (t) => t.start == token.end && t.kind == MediaTokenKind.revision,
        );
    if (marked) {
      episodes.add(
        FieldEvidence.high(
          number,
          rangeEnd == null
              ? EvidenceReason.delimitedEpisode
              : EvidenceReason.episodeRange,
        ),
      );
    } else {
      episodes.add(FieldEvidence.medium(number, EvidenceReason.numericSuffix));
      if (!adjacent.any((other) => _corroborates(other, i, number))) return;
      episodes.add(
        FieldEvidence.medium(number, EvidenceReason.adjacentEpisodes),
      );
    }
    _markStart(i);
  }

  bool _corroborates(String other, int index, int number) {
    final neighbor = _AnimeName(other).._readTags();
    if (neighbor.words.length != index + 1 ||
        neighbor.years.length != years.length) {
      return false;
    }
    for (var i = 0; i < years.length; i++) {
      if (years[i].value != neighbor.years[i].value) return false;
    }
    for (var i = 0; i < index; i++) {
      if (_word(i) != neighbor._word(i)) return false;
    }
    final digits = neighbor._word(index);
    if (!_number.hasMatch(digits)) return false;
    final value = int.parse(digits);
    return value > 0 &&
        value < 1900 &&
        !_sizes.contains(value) &&
        (value - number).abs() == 1;
  }

  // Preserve UTF-16 offsets while hiding codecs, tags and years from both
  // the title and the separators between episode numbers.
  String _maskMetadata() {
    final output = StringBuffer();
    var offset = 0;
    for (final token in text.tokens) {
      if (token.start < offset) continue;
      if (titleWords.contains(token.start)) continue;
      final start = token.tag?.start ?? token.start;
      output.write(text.original.substring(offset, start));
      offset = token.tag?.end ?? token.end;
      output.write(' ' * (offset - start));
    }
    output.write(text.original.substring(offset));
    return output.toString();
  }

  String _displayTitle() {
    return visible
        .substring(0, titleEnd)
        .replaceAll(RegExp(r'[\s._＿．]+'), ' ')
        .replaceFirst(RegExp(r'[\s\-–—−－]+$'), '')
        .trim();
  }
}
