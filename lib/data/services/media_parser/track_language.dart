/// Canonical codes shared by track parsing and the existing display labels.
abstract final class TrackLanguage {
  // ISO 639-1 -> English display name, code aliases, additional label tokens.
  static const _languages = {
    'ar': ('Arabic', 'ara', 'арабский'),
    'bn': ('Bengali', 'ben', 'бенгальский'),
    'cs': ('Czech', 'ces cze', 'чешский'),
    'da': ('Danish', 'dan', 'датский'),
    'de': ('German', 'deu ger', 'немецкий deutsch'),
    'el': ('Greek', 'ell gre', 'греческий'),
    'en': ('English', 'eng', 'англ английский английская английские'),
    'es': ('Spanish', 'spa', 'испанский español'),
    'fi': ('Finnish', 'fin', 'финский'),
    'fr': ('French', 'fra fre', 'французский français'),
    'he': ('Hebrew', 'heb', 'иврит'),
    'hi': ('Hindi', 'hin', 'хинди'),
    'hu': ('Hungarian', 'hun', 'венгерский'),
    'id': ('Indonesian', 'ind', 'индонезийский'),
    'it': ('Italian', 'ita', 'итальянский'),
    'ja': ('Japanese', 'jpn jp', 'яп японский японская японские 日本語'),
    'ko': ('Korean', 'kor kr', 'корейский корейская корейские 한국어'),
    'nl': ('Dutch', 'nld dut', 'нидерландский'),
    'no': ('Norwegian', 'nor nb nob', 'норвежский'),
    'pl': ('Polish', 'pol', 'польский'),
    'pt': ('Portuguese', 'por', 'португальский português'),
    'ro': ('Romanian', 'ron rum', 'румынский'),
    'ru': ('Russian', 'rus', 'рус русская русский русские'),
    'sv': ('Swedish', 'swe', 'шведский'),
    'th': ('Thai', 'tha', 'тайский'),
    'tr': ('Turkish', 'tur', 'турецкий'),
    'uk': (
      'Ukrainian',
      'ukr',
      'укр украинский украинская украинские українська',
    ),
    'vi': ('Vietnamese', 'vie', 'вьетнамский'),
    'zh': ('Chinese', 'zho chi cn', 'китайский китайская китайские 中文'),
  };

  static final _codes = {
    for (final entry in _languages.entries) ...{
      entry.key: entry.key,
      for (final alias in entry.value.$2.split(' ')) alias: entry.key,
    },
  };
  static final _names = {
    for (final entry in _languages.entries) ...{
      entry.value.$1.toLowerCase(): entry.key,
      for (final name in entry.value.$3.split(' ')) name: entry.key,
    },
  };

  static String? canonical(String token) => _codes[token] ?? _names[token];

  static String? displayNameForCode(String code) =>
      _languages[_codes[code]]?.$1;
}
