/// Lexical hints only. A specialized parser decides whether a marker is
/// meaningful in context (for example, a manga volume named "v2").
enum MediaTokenKind { word, resolution, codec, revision }

/// Half-open offsets into the original string, including both delimiters.
typedef MediaTag = ({int start, int end});

typedef MediaToken = ({
  String normalized,
  MediaTokenKind kind,
  int start,
  int end,
  MediaTag? tag,
});

/// One basename, folder segment or embedded label. Keep these inputs separate:
/// they can provide independent (and sometimes conflicting) evidence.
final class MediaText {
  MediaText.parse(this.original)
    : tokens = List.unmodifiable(_tokenize(original));

  final String original;
  final List<MediaToken> tokens;

  // Fold only width variants here so offsets stay valid. Lowercase individual
  // tokens later; case conversion need not preserve UTF-16 length.
  static final _wideAscii = RegExp(r'[\uFF01-\uFF5E]');
  static const _closers = {
    '[': ']',
    '(': ')',
    '{': '}',
    '【': '】',
    '「': '」',
    '『': '』',
    '《': '》',
  };
  static final _brackets = RegExp.escape(
    _closers.keys.join() + _closers.values.join(),
  );
  static const _boundary = r'(?![\p{L}\p{M}\p{N}])';
  static const _scanLines = r'\d{3,4}[pPiI](?:\d{2,3})?';
  static const _codec26x = r'[HhXx]\.?26[45]';
  static final _lexeme = RegExp(
    // Split adjacent technical markers, never a codec inside a title word.
    '$_scanLines(?=$_codec26x$_boundary)|'
    '$_codec26x$_boundary|'
    r'\d{3,4}×\d{3,4}'
    '$_boundary|'
    r'[\p{L}\p{N}][\p{L}\p{M}\p{N}]*|'
    '[$_brackets]',
    unicode: true,
  );
  static final _resolution = RegExp(
    '^(?:$_scanLines|'
    r'\d{3,4}x\d{3,4}|[248]k)$',
  );
  static const _codecs = {
    'h264',
    'h265',
    'x264',
    'x265',
    'avc',
    'hevc',
    'av1',
    'vp9',
    'xvid',
    'divx',
    'mpeg4',
    'vc1',
    'aac',
    'mp3',
    'ac3',
    'eac3',
    'flac',
    'opus',
    'dts',
    'truehd',
  };
  static final _revision = RegExp(r'^v[1-9]\d?$');
  static final _attachedRevision = RegExp(
    r'^((?:s\d{1,3}e|\d{1,2}x|ep?)?\d{1,4})(v[1-9]\d?)$',
  );

  static MediaTokenKind _kind(String word) {
    if (_resolution.hasMatch(word)) return MediaTokenKind.resolution;
    if (_codecs.contains(word)) return MediaTokenKind.codec;
    if (_revision.hasMatch(word)) return MediaTokenKind.revision;
    return MediaTokenKind.word;
  }

  // Pair delimiters before classifying tokens. An unclosed tag must not
  // consume the rest of a filename. Nested tags retain their outer group.
  static Map<int, int> _tagEnds(List<RegExpMatch> parts) {
    final stack = <RegExpMatch>[];
    final ends = <int, int>{};
    for (final part in parts) {
      final text = part[0]!;
      if (_closers.containsKey(text)) {
        stack.add(part);
      } else if (_closers.containsValue(text) && stack.isNotEmpty) {
        if (_closers[stack.last[0]] == text) {
          ends[stack.removeLast().start] = part.end;
        } else {
          stack.clear();
        }
      }
    }
    return ends;
  }

  static Iterable<MediaToken> _tokenize(String original) sync* {
    final folded = original.replaceAllMapped(
      _wideAscii,
      (match) => String.fromCharCode(original.codeUnitAt(match.start) - 0xfee0),
    );
    final parts = _lexeme.allMatches(folded).toList();
    final ends = _tagEnds(parts);
    MediaTag? tag;
    for (final part in parts) {
      if (tag != null && part.start >= tag.end) tag = null;
      final raw = part[0]!;
      if (_closers.containsKey(raw)) {
        final end = ends[part.start];
        if (end != null) tag ??= (start: part.start, end: end);
        continue;
      }
      if (_closers.containsValue(raw)) continue;

      final word = raw.toLowerCase().replaceAll('.', '').replaceAll('×', 'x');
      final revision = _attachedRevision.firstMatch(word);
      final base = revision?[1] ?? word;
      final split = revision == null ? part.end : part.start + base.length;
      yield (
        normalized: base,
        kind: _kind(base),
        start: part.start,
        end: split,
        tag: tag,
      );
      if (revision != null) {
        yield (
          normalized: revision[2]!,
          kind: MediaTokenKind.revision,
          start: split,
          end: part.end,
          tag: tag,
        );
      }
    }
  }
}
