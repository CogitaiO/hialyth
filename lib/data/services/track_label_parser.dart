import 'media_parser/media_text.dart';
import 'media_parser/parse_field.dart';
import 'media_parser/track_language.dart';

enum TrackKind { audio, subtitle }

enum TrackSource { embedded, external }

enum TrackRole {
  original,
  dub,
  mvo,
  dvo,
  vo,
  commentary,
  audioDescription,
  full,
  signsSongs,
}

enum TrackFlag {
  defaultTrack,
  original,
  dub,
  commentary,
  audioDescription,
  forced,
  sdh,
  karaoke,
}

/// One actual track, excluding player controls such as Auto and Off.
/// Pass only release-relative folder segments, never a library root or URI.
final class TrackLabelInput {
  TrackLabelInput({
    required this.kind,
    this.source,
    this.title,
    this.language,
    this.codec,
    this.externalBasename,
    this.videoStem,
    Iterable<String> folderSegments = const [],
    Iterable<TrackFlag> flags = const [],
  }) : folderSegments = List.unmodifiable(folderSegments),
       flags = Set.unmodifiable(flags);

  final TrackKind kind;
  final TrackSource? source;
  final String? title;
  final String? language;
  final String? codec;
  final String? externalBasename;
  final String? videoStem;
  final List<String> folderSegments;
  final Set<TrackFlag> flags;
}

final class TrackLabel {
  const TrackLabel._({
    required this.input,
    required this.source,
    required this.language,
    required this.languages,
    required this.studio,
    required this.role,
    required this.format,
    required this.flags,
  });

  final TrackLabelInput input;
  final ParseField<TrackSource> source;
  final ParseField<String> language;

  /// All recognized codes, including both sides of a conflict. Only
  /// [language].value is suitable for single-language selection.
  final List<String> languages;
  final ParseField<String> studio;
  final ParseField<TrackRole> role;
  final ParseField<String> format;

  /// Only flags applicable to this kind. All caller-supplied flags, including
  /// unsupported ones, are preserved on [input].
  final Map<TrackFlag, ParseField<bool>> flags;

  ParseField<bool> flag(TrackFlag flag) => flags[flag] ?? ParseField.unknown();
}

enum _Hint {
  label(
    EvidenceReason.languageFromLabel,
    EvidenceReason.roleFromLabel,
    EvidenceReason.studioFromLabel,
    EvidenceReason.flagFromLabel,
  ),
  directory(
    EvidenceReason.languageFromDirectory,
    EvidenceReason.roleFromDirectory,
    EvidenceReason.studioFromDirectory,
    EvidenceReason.flagFromDirectory,
  ),
  filename(
    EvidenceReason.languageFromFilename,
    EvidenceReason.roleFromFilename,
    EvidenceReason.studioFromFilename,
    EvidenceReason.flagFromFilename,
  );

  const _Hint(this.language, this.role, this.studio, this.flag);
  final EvidenceReason language;
  final EvidenceReason role;
  final EvidenceReason studio;
  final EvidenceReason flag;
}

/// Pure parser. No file lookup, matching, player state or preference policy.
final class TrackLabelParser {
  TrackLabelParser._(this._input);

  static TrackLabel parse(TrackLabelInput input) =>
      TrackLabelParser._(input)._parse();

  /// Matching requires the entire suffix to be understood. A partial label
  /// (e.g. "eng" in "Other Show.eng") is insufficient to identify a video.
  /// Yield longest possible stems first, never splitting a bracket group.
  static Iterable<String> stemsWithoutTrackSuffix(
    String stem,
    TrackKind kind,
  ) sync* {
    final tokens = MediaText.parse(stem).tokens;
    final audio = kind == TrackKind.audio;
    var end = stem.length;
    for (var i = tokens.length - 1; i > 0;) {
      final last = tokens[i];
      final tag = last.tag;
      final start = tag?.start ?? last.start;
      final after = tag?.end ?? last.end;
      if (stem.substring(after, end).trim().isNotEmpty) break;
      final lastIndex = i;
      while (i > 0 && tag != null && tokens[i - 1].tag == tag) {
        i--;
      }
      if (tag == null && i > 1) {
        final previous = tokens[i - 1];
        final code = TrackLanguage.canonical(previous.normalized);
        final gap = stem.substring(previous.end, start);
        if (previous.tag == null &&
            (((gap == '-' || gap == '_') &&
                    _regions[code]?.contains(last.normalized) == true) ||
                (_studioWords.contains(previous.normalized) &&
                    _studioName.hasMatch(last.normalized)) ||
                (audio &&
                    gap == '.' &&
                    _channelPair.hasMatch(
                      '${previous.normalized}.${last.normalized}',
                    )))) {
          i--;
        }
      }
      if (i == 0) break;
      final words = tokens.getRange(i, lastIndex + 1).map((t) => t.normalized);
      final locale =
          words.length == 2 &&
          _regions[TrackLanguage.canonical(words.first)]?.contains(
                words.last,
              ) ==
              true;
      final studio =
          _studioWords.contains(words.first) &&
          words.length == 2 &&
          _studioName.hasMatch(words.last);
      final channels =
          audio &&
          _channelPair.hasMatch(stem.substring(tokens[i].start, last.end));
      if (!studio &&
          !locale &&
          !channels &&
          !words.every(
            (word) =>
                TrackLanguage.canonical(word) != null ||
                (audio ? _audioRoles : _subtitleRoles).containsKey(word) ||
                (!audio && _subtitleFlags.containsKey(word)) ||
                (audio ? _audioFormats : _subtitleFormats).containsKey(word) ||
                _unknown.contains(word) ||
                _multiple.contains(word) ||
                (_technical.hasMatch(word) && !_onlyDigits.hasMatch(word)) ||
                word == 'default' ||
                _folders.contains(word) ||
                word == 'commentary',
          )) {
        break;
      }
      final before = tokens[i - 1];
      final gapStart = before.tag?.end ?? before.end;
      final gap = stem.substring(gapStart, tag?.start ?? tokens[i].start);
      final separator = _suffixSeparator.firstMatch(gap);
      if (separator == null && tag == null) break;
      end = gapStart + (separator?.start ?? gap.length);
      yield stem.substring(0, end);
      i--;
    }
  }

  static final _suffixSeparator = RegExp(r'[\s._\-–—+&]+$');
  static final _studioName = RegExp(r'^\p{L}+$', unicode: true);
  static final _channelPair = RegExp(r'^[12567]\.[01](?:ch)?$');
  static final _onlyDigits = RegExp(r'^\d+$');

  static bool isTrackFolder(String segment, {bool insideTrackTree = false}) {
    final words = MediaText.parse(segment).tokens.map((t) => t.normalized);
    if (words.length == 2 && _studioWords.contains(words.first)) return true;
    // "It", "No", "Full" and "Signs" can also be titles. A bare
    // episode needs an explicit category before such folder qualifiers.
    return (insideTrackTree || words.any(_folders.contains)) &&
        words.isNotEmpty &&
        words.every(
          (word) =>
              _folders.contains(word) ||
              _unknown.contains(word) ||
              _multiple.contains(word) ||
              _audioFormats.containsKey(word) ||
              _subtitleFormats.containsKey(word) ||
              TrackLanguage.canonical(word) != null ||
              _subtitleRoles.containsKey(word) ||
              _subtitleFlags.containsKey(word) ||
              _audioRoles.containsKey(word),
        );
  }

  final TrackLabelInput _input;
  bool get _audio => _input.kind == TrackKind.audio;
  final _languages = <FieldEvidence<String>>[];
  final _roles = <FieldEvidence<TrackRole>>[];
  final _formats = <FieldEvidence<String>>[];
  final _studios = <FieldEvidence<String>>[];
  final _spellings = <String, String>{};
  final _flags = <TrackFlag, List<FieldEvidence<bool>>>{};
  bool _multilingual = false;

  TrackLabel _parse() {
    final metadata = MediaText.parse(_input.language ?? '');
    _readLanguages(metadata, EvidenceReason.languageFromMetadata);
    for (final flag in _input.flags) {
      _flag(flag);
    }
    _format(_input.codec?.trim().toLowerCase(), EvidenceReason.trackCodec);

    final basename = _input.externalBasename?.trim() ?? '';
    final title = _input.title?.trim() ?? '';
    // The engine can echo the external filename as the title. Counting it
    // again would let a single source corroborate itself.
    if (title.isNotEmpty) {
      final last = title.replaceAll('\\', '/').split('/').last;
      if (_fileEnding.hasMatch(last)) {
        if (basename.isEmpty) _readFile(last);
      } else if (title != basename && !title.contains('://')) {
        _read(title, _Hint.label);
      }
    }
    if (basename.isNotEmpty) _readFile(basename);
    _readFolders();

    final source = ParseField<TrackSource>.resolve([
      if (_input.source != null)
        FieldEvidence.high(_input.source!, EvidenceReason.trackSource),
      if (basename.isNotEmpty)
        const FieldEvidence.high(
          TrackSource.external,
          EvidenceReason.externalFile,
        ),
    ], conflict: ConflictReason.conflictingSource);
    final language = ParseField.resolve(
      _languages,
      conflict: ConflictReason.conflictingLanguage,
    );
    final studio = ParseField.resolve(
      _studios,
      conflict: ConflictReason.conflictingStudio,
    );
    // Commentary can accompany either subtitle coverage. Keep the flag,
    // falling back to the commentary role only if coverage is unspecified.
    if (!_audio && _roles.any((r) => r.value != TrackRole.commentary)) {
      _roles.removeWhere((r) => r.value == TrackRole.commentary);
    }
    return TrackLabel._(
      input: _input,
      source: source,
      language:
          _multilingual && language.confidence != ParseConfidence.ambiguous
          ? ParseField.ambiguous(ConflictReason.multipleLanguages)
          : language,
      languages: List.unmodifiable(
        _languages.map((e) => e.value).toSet().toList()..sort(),
      ),
      studio: studio.map((key) => _spellings[key]!),
      role: ParseField.resolve(
        _roles,
        conflict: ConflictReason.conflictingRole,
      ),
      format: ParseField.resolve(
        _formats,
        conflict: ConflictReason.conflictingFormat,
      ),
      flags: Map.unmodifiable({
        for (final entry in _flags.entries)
          entry.key: ParseField.resolve(
            entry.value,
            conflict: ConflictReason.conflictingFlag,
          ),
      }),
    );
  }

  static const _unknown = {'und', 'unk', 'unknown', 'mis', 'zxx', 'неизвестно'};
  static const _multiple = {'mul', 'multilingual', 'bilingual', 'двуязычные'};
  static const _regions = {
    'en': {'us', 'gb', 'uk', 'au', 'nz', 'ca', 'in'},
    'pt': {'br', 'pt'},
    'fr': {'fr', 'ca', 'be', 'ch'},
    'es': {'es', 'mx', 'ar', '419'},
    'de': {'de', 'at', 'ch'},
    'zh': {'tw', 'hk', 'hans', 'hant', 'cn', 'sg'},
    'ja': {'jp'},
    'ko': {'kr'},
    'ru': {'ru'},
    'uk': {'ua'},
  };
  static final _localeGap = RegExp(r'^[\s_\-(\[]+$');
  static const _proseCodes = {
    'no',
    'it',
    'id',
    'he',
    'da',
    'de',
    'en',
    'es',
    'hi',
    'ja',
  };

  bool _isCode(MediaText text, int i, EvidenceReason reason) {
    final token = text.tokens[i];
    if (reason == EvidenceReason.languageFromMetadata ||
        !_proseCodes.contains(token.normalized)) {
      return true;
    }
    final raw = text.original.substring(token.start, token.end);
    if (raw != raw.toLowerCase() && raw != raw.toUpperCase()) return false;
    if (text.tokens.length == 1 ||
        reason == EvidenceReason.languageFromFilename) {
      return true;
    }
    if (token.tag != null &&
        (i == 0 || text.tokens[i - 1].tag != token.tag) &&
        (i + 1 == text.tokens.length || text.tokens[i + 1].tag != token.tag)) {
      return true;
    }
    // Both sides of a code pair count, even when the last code is a
    // lowercase word in another language (for example "ru/en").
    if (i > 0 &&
        TrackLanguage.canonical(text.tokens[i - 1].normalized) != null) {
      return true;
    }
    final next = i + 1 < text.tokens.length
        ? text.tokens[i + 1].normalized
        : '';
    return raw == raw.toUpperCase() ||
        TrackLanguage.canonical(next) != null ||
        _folders.contains(next) ||
        _regions[token.normalized]?.contains(next) == true ||
        _audioRoles.containsKey(next) ||
        _subtitleRoles.containsKey(next) ||
        _subtitleFlags.containsKey(next);
  }

  Set<int> _readLanguages(MediaText text, EvidenceReason reason) {
    final used = <int>{};
    for (var i = 0; i < text.tokens.length; i++) {
      final token = text.tokens[i];
      final word = token.normalized;
      if (_unknown.contains(word)) {
        used.add(i);
      } else if (_multiple.contains(word)) {
        if (reason != EvidenceReason.languageFromDirectory) {
          _multilingual = true;
        }
        used.add(i);
      } else {
        final code = TrackLanguage.canonical(word);
        if (code == null || !_isCode(text, i, reason)) continue;
        _languages.add(FieldEvidence.high(code, reason));
        used.add(i);
        while (i + 1 < text.tokens.length) {
          final next = text.tokens[i + 1];
          final gap = text.original.substring(text.tokens[i].end, next.start);
          if (!_localeGap.hasMatch(gap) ||
              _regions[code]?.contains(next.normalized) != true) {
            break;
          }
          used.add(++i);
        }
      }
    }
    return used;
  }

  static const _audioFormats = {
    'aac': 'aac',
    'flac': 'flac',
    'ac3': 'ac3',
    'ac-3': 'ac3',
    'eac3': 'eac3',
    'e-ac-3': 'eac3',
    'opus': 'opus',
    'mp3': 'mp3',
    'vorbis': 'vorbis',
    'dts': 'dts',
    'truehd': 'truehd',
  };
  static const _subtitleFormats = {
    'ass': 'ass',
    'ssa': 'ssa',
    'srt': 'srt',
    'subrip': 'srt',
    'vtt': 'webvtt',
    'webvtt': 'webvtt',
    'pgs': 'pgs',
    'hdmv_pgs_subtitle': 'pgs',
    'dvd_subtitle': 'vobsub',
    'vobsub': 'vobsub',
  };

  bool _format(String? word, EvidenceReason reason) {
    final value = (_audio ? _audioFormats : _subtitleFormats)[word];
    if (value == null) return false;
    _formats.add(FieldEvidence.high(value, reason));
    return true;
  }

  // File titles may themselves contain language or role words. Prefer the
  // supplied video stem, otherwise inspect only a recognizable suffix.
  static final _episode = RegExp(r'^(?:s\d{1,2}e|\d{1,2}x|ep?)?\d{1,4}$');
  static final _boundary = RegExp(r'^[\s._\-\[(【]');
  static final _fileEnding = RegExp(
    r'\.(?:mka|m4a|ac3|flac|ass|ssa|srt|vtt|sub)$',
    caseSensitive: false,
  );
  static final _channels = RegExp(r'(?<!\d)[12567]\.[01](?:ch)?(?!\d)');
  static const _studioWords = {'studio', 'студия'};

  void _readFile(String name) {
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    if (dot > 0) {
      _format(
        name.substring(dot + 1).toLowerCase(),
        EvidenceReason.fileExtension,
      );
    }
    final video = _input.videoStem;
    if (video != null &&
        video.isNotEmpty &&
        stem.length >= video.length &&
        stem.substring(0, video.length).toLowerCase() == video.toLowerCase()) {
      final tail = stem.substring(video.length);
      if (_boundary.hasMatch(tail)) _read(tail, _Hint.filename);
      return;
    }
    final text = MediaText.parse(stem.replaceAll(_channels, ' '));
    for (var i = text.tokens.length - 1; i >= 0; i--) {
      final token = text.tokens[i];
      if (i > 0 &&
          (_studioWords.contains(text.tokens[i - 1].normalized) ||
              text.tokens[i - 1].normalized == 'ac')) {
        continue;
      }
      if (token.tag == null && _episode.hasMatch(token.normalized)) {
        _read(text.original.substring(token.end), _Hint.filename);
        return;
      }
    }
    // Without a known video stem or episode, only a trailing run of
    // recognizable markers is safe. "English Teacher" is a title.
    int? start;
    for (final token in text.tokens.reversed) {
      final word = token.normalized;
      if (token.tag == null &&
          TrackLanguage.canonical(word) == null &&
          !_subtitleFlags.containsKey(word) &&
          !_subtitleRoles.containsKey(word) &&
          !_audioRoles.containsKey(word) &&
          !_folders.contains(word) &&
          !_audioFormats.containsKey(word) &&
          !_subtitleFormats.containsKey(word) &&
          word != 'commentary') {
        break;
      }
      start = token.tag?.start ?? token.start;
    }
    if (start != null) _read(text.original.substring(start), _Hint.filename);
  }

  static const _folders = {
    'audio',
    'sound',
    'sounds',
    'аудио',
    'звук',
    'озвучка',
    'озвучки',
    'subs',
    'sub',
    'subtitle',
    'subtitles',
    'субтитры',
    'сабы',
  };

  void _readFolders() {
    final folders = _input.folderSegments;
    final anchor = folders.indexWhere(
      (part) =>
          MediaText.parse(part).tokens
              .any((t) => _folders.contains(t.normalized)),
    );
    var start = anchor < 0 ? 0 : anchor;
    if (anchor > 0) {
      final parent = MediaText.parse(folders[anchor - 1]).tokens;
      if (parent.length == 1 &&
          TrackLanguage.canonical(parent.single.normalized) != null) {
        start--;
      }
    }
    final previousStudios = _studios.length;
    for (var i = start; i < folders.length; i++) {
      _read(
        folders[i],
        _Hint.directory,
        studioFolder:
            anchor >= 0 && i > anchor && _studios.length == previousStudios,
      );
    }
  }

  static const _audioRoles = {
    'original': TrackRole.original,
    'оригинал': TrackRole.original,
    'оригинальная': TrackRole.original,
    'оригинальный': TrackRole.original,
    'dub': TrackRole.dub,
    'dubbed': TrackRole.dub,
    'дубляж': TrackRole.dub,
    'дублированный': TrackRole.dub,
    'дублированная': TrackRole.dub,
    'mvo': TrackRole.mvo,
    'мво': TrackRole.mvo,
    'многоголосая': TrackRole.mvo,
    'многоголосый': TrackRole.mvo,
    'dvo': TrackRole.dvo,
    'дво': TrackRole.dvo,
    'двухголосая': TrackRole.dvo,
    'двухголосый': TrackRole.dvo,
    'vo': TrackRole.vo,
    'voiceover': TrackRole.vo,
    'одноголосая': TrackRole.vo,
    'одноголосый': TrackRole.vo,
    'тифлокомментарий': TrackRole.audioDescription,
    'тифлокомментарии': TrackRole.audioDescription,
    'аудиодескрипция': TrackRole.audioDescription,
    'ad': TrackRole.audioDescription,
  };
  static const _subtitleRoles = {
    'full': TrackRole.full,
    'complete': TrackRole.full,
    'полные': TrackRole.full,
    'полный': TrackRole.full,
    'signs': TrackRole.signsSongs,
    'songs': TrackRole.signsSongs,
    'надписи': TrackRole.signsSongs,
    'песни': TrackRole.signsSongs,
  };
  static const _subtitleFlags = {
    'forced': TrackFlag.forced,
    'форсированные': TrackFlag.forced,
    'принудительные': TrackFlag.forced,
    'sdh': TrackFlag.sdh,
    'слабослышащих': TrackFlag.sdh,
    'karaoke': TrackFlag.karaoke,
    'караоке': TrackFlag.karaoke,
  };
  static const _noise = {
    ..._folders,
    ..._unknown,
    'track',
    'дорожка',
    'перевод',
    'закадровый',
    'закадровая',
    'professional',
    'профессиональный',
    'профессиональная',
    'and',
    'и',
    'для',
    'by',
    'от',
    'default',
    'stereo',
    'стерео',
    'mono',
    'channel',
    'channels',
    'ch',
    'only',
    'только',
    'main',
    'основная',
    'cc',
    'dolby',
    'digital',
    'plus',
    'atmos',
    'hd',
    'ma',
    'master',
    'hdmv',
    'dvd',
    'extras',
    'season',
    'сезон',
    'bdrip',
    'bd',
    'web',
    'dl',
    'webrip',
    'bluray',
    'remux',
    'hdr',
    'sdr',
  };
  static final _technical = RegExp(r'^(?:[a-f0-9]{8}|(?:8|10|12)bit|\dch)$');

  void _flag(TrackFlag flag, [_Hint? hint]) {
    final role = switch (flag) {
      TrackFlag.original when _audio => TrackRole.original,
      TrackFlag.dub when _audio => TrackRole.dub,
      TrackFlag.audioDescription when _audio => TrackRole.audioDescription,
      TrackFlag.commentary => TrackRole.commentary,
      _ => null,
    };
    if (role != null) {
      _roles.add(
        FieldEvidence.high(role, hint?.role ?? EvidenceReason.trackFlag),
      );
    }
    final subtitleFlag =
        !_audio &&
        const {
          TrackFlag.forced,
          TrackFlag.sdh,
          TrackFlag.karaoke,
        }.contains(flag);
    if (role == null && flag != TrackFlag.defaultTrack && !subtitleFlag) return;
    _flags
        .putIfAbsent(flag, () => [])
        .add(FieldEvidence.high(true, hint?.flag ?? EvidenceReason.trackFlag));
  }

  void _read(String raw, _Hint hint, {bool studioFolder = false}) {
    final text = MediaText.parse(raw);
    final tokens = text.tokens;
    final used = _readLanguages(text, hint.language);
    final remaining = <MediaToken>[];
    final formatReason = hint == _Hint.label
        ? EvidenceReason.formatFromLabel
        : EvidenceReason.formatFromFilename;
    for (var i = 0; i < tokens.length; i++) {
      if (used.contains(i)) continue;
      final token = tokens[i];
      final word = token.normalized;
      final next = i + 1 < tokens.length ? tokens[i + 1].normalized : '';
      final pair = '$word $next';
      final role = (_audio ? _audioRoles : _subtitleRoles)[word];
      if (hint != _Hint.directory) {
        final third = i + 2 < tokens.length ? tokens[i + 2].normalized : '';
        final compound = switch (pair) {
          'e ac' when third == '3' => ('eac3', 2),
          'ac 3' => ('ac3', 1),
          'dolby digital' when third == 'plus' => ('eac3', 2),
          'dolby digital' => ('ac3', 1),
          'dvd subtitle' => ('vobsub', 1),
          _ => null,
        };
        if (compound != null && _format(compound.$1, formatReason)) {
          i += compound.$2;
          continue;
        }
      }
      if (const {'no', 'non', 'not', 'без'}.contains(word) &&
          (next == 'commentary' ||
              next == 'комментариев' ||
              _subtitleFlags.containsKey(next))) {
        i++;
        continue;
      }
      if (pair == 'dual audio') {
        if (hint != _Hint.directory) _multilingual = true;
        i++;
      } else if (_audio && pair == 'audio description') {
        _flag(TrackFlag.audioDescription, hint);
        i++;
      } else if (_audio && pair == 'voice over') {
        _roles.add(FieldEvidence.high(TrackRole.vo, hint.role));
        i++;
      } else if (!_audio && pair == 'hearing impaired') {
        _flag(TrackFlag.sdh, hint);
        i++;
      } else if (const {
        'commentary',
        'комментарий',
        'комментарии',
      }.contains(word)) {
        _flag(TrackFlag.commentary, hint);
      } else if (role != null) {
        _roles.add(FieldEvidence.high(role, hint.role));
      } else if (!_audio && _subtitleFlags.containsKey(word)) {
        _flag(_subtitleFlags[word]!, hint);
      } else if (hint != _Hint.directory && _format(word, formatReason)) {
        continue;
      } else if (!_noise.contains(word) &&
          !_technical.hasMatch(word) &&
          token.kind == MediaTokenKind.word &&
          (!_episode.hasMatch(word) ||
              (i > 0 && _studioWords.contains(tokens[i - 1].normalized)))) {
        remaining.add(token);
      }
    }
    _readStudio(text, remaining, hint, studioFolder);
  }

  void _readStudio(
    MediaText text,
    List<MediaToken> remaining,
    _Hint hint,
    bool studioFolder,
  ) {
    if (remaining.isEmpty || remaining.length > 5) return;
    final tokens = text.tokens;
    final first = remaining.first;
    final last = remaining.last;
    // Never splice a name across independent tags or discarded qualifiers.
    if (remaining.any((t) => t.tag != first.tag) ||
        tokens.indexOf(last) - tokens.indexOf(first) + 1 != remaining.length) {
      return;
    }
    final tagged = first.tag != null && first.tag == last.tag;
    final explicit = _studioWords.contains(first.normalized);
    if (explicit && remaining.length == 1) return;
    if (!tagged && !explicit && !studioFolder && hint != _Hint.label) return;
    final display = text.original.substring(first.start, last.end);
    if (display.contains('/') || display.contains('\\')) return;
    final key = remaining
        .skip(explicit ? 1 : 0)
        .map((t) => t.normalized)
        .join(' ');
    _spellings.putIfAbsent(key, () => display);
    final strong = explicit || studioFolder;
    _studios.add(
      strong
          ? FieldEvidence.high(key, hint.studio)
          : FieldEvidence.medium(key, hint.studio),
    );
  }
}
