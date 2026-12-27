/// Cleans external description markup before it is stored or displayed.
///
/// Handles wiki/template links (`[[...]]`), paired or nested BBCode tags,
/// common HTML entities and line endings while preserving prose, paragraphs,
/// punctuation and non-Latin text. Running it twice yields the same result.
abstract final class MetadataSanitizer {
  static final _wikiLink = RegExp(r'\[\[([^\[\]]*)\]\]');
  static final _bbTag = RegExp(r'\[/?[a-zA-Z][^\]]*\]');
  static final _htmlBreak = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final _htmlFormatTag = RegExp(
    r'</?(?:i|b|em|strong|u|s|p|div|span)\b[^>]*>',
    caseSensitive: false,
  );
  static final _spacesBeforeNewline = RegExp(r'[ \t]+\n');
  static final _numericEntity = RegExp(r'&#(x[0-9a-fA-F]+|\d+);');
  static const _entities = <String, String>{
    '&nbsp;': ' ',
    '&amp;': '&',
    '&quot;': '"',
    '&apos;': "'",
    '&#39;': "'",
    '&lt;': '<',
    '&gt;': '>',
    '&mdash;': '—',
    '&ndash;': '–',
    '&hellip;': '…',
    '&laquo;': '«',
    '&raquo;': '»',
  };

  static String cleanDescription(String text) {
    if (text.trim().isEmpty) return '';
    var cleaned = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    // Resolve innermost wiki/template links repeatedly so nested pairs do not
    // leak brackets into the description.
    while (true) {
      final next = cleaned.replaceAllMapped(_wikiLink, (match) {
        final content = match.group(1) ?? '';
        final separator = content.lastIndexOf('|');
        if (separator >= 0) {
          final label = content.substring(separator + 1).trim();
          return label.isEmpty ? content.substring(0, separator).trim() : label;
        }
        return content.trim();
      });
      if (next == cleaned) break;
      cleaned = next;
    }
    cleaned = cleaned.replaceAll('[[', '').replaceAll(']]', '');
    cleaned = cleaned.replaceAll(_bbTag, '');
    cleaned = cleaned.replaceAll(_htmlBreak, '\n');
    cleaned = cleaned.replaceAll(_htmlFormatTag, '');

    for (final entry in _entities.entries) {
      cleaned = cleaned.replaceAll(entry.key, entry.value);
    }
    cleaned = cleaned.replaceAllMapped(_numericEntity, (match) {
      final raw = match.group(1)!;
      final code = raw.startsWith('x')
          ? int.tryParse(raw.substring(1), radix: 16)
          : int.tryParse(raw);
      if (code == null || code <= 0 || code > 0x10FFFF) return match.group(0)!;
      try {
        return String.fromCharCode(code);
      } catch (_) {
        return match.group(0)!;
      }
    });

    cleaned = cleaned.replaceAll(_spacesBeforeNewline, '\n').trim();
    return cleaned;
  }
}
