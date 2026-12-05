/// One way to match text everywhere in the app (Home search, every service,
/// tags). Both the stored text and the query go through [normalize], so:
/// - case doesn't matter (Ali = ali), nor Latin accents (é = e);
/// - Arabic spelling variants match: أ إ آ ٱ → ا, ة → ه, ى → ي, ؤ → و,
///   ئ → ي; tashkeel (حَرَكات) and tatweel (ـ) are ignored;
/// - Arabic-Indic digits match Western ones (٣ = 3).
/// A query matches when every word appears somewhere (any order).
library;

final _marks = RegExp('[ؐ-ًؚ-ٰٟۖ-ۭـ]');

const _latin = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', //
  'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y',
};

String normalize(String text) {
  final lower = text.toLowerCase().replaceAll(_marks, '');
  final out = StringBuffer();
  for (final r in lower.runes) {
    switch (r) {
      case 0x0623 || 0x0625 || 0x0622 || 0x0671:
        out.writeCharCode(0x0627); // ا
      case 0x0629:
        out.writeCharCode(0x0647); // ه
      case 0x0649 || 0x0626:
        out.writeCharCode(0x064A); // ي
      case 0x0624:
        out.writeCharCode(0x0648); // و
      case >= 0x0660 && <= 0x0669:
        out.writeCharCode(r - 0x0660 + 0x30);
      case >= 0x06F0 && <= 0x06F9:
        out.writeCharCode(r - 0x06F0 + 0x30);
      case >= 0xC0 && <= 0xFF:
        final c = String.fromCharCode(r);
        out.write(_latin[c] ?? c);
      default:
        out.writeCharCode(r);
    }
  }
  return out.toString();
}

/// The query's words, normalized (empty words dropped).
List<String> queryTerms(String query) => normalize(query).split(RegExp(r'\s+'))..removeWhere((t) => t.isEmpty);

/// True when every term appears in [normalizedText].
bool matchesTerms(String normalizedText, List<String> terms) => terms.every(normalizedText.contains);

/// Convenience for one-off text: normalizes [text] then matches.
bool textMatches(String text, String query) => matchesTerms(normalize(text), queryTerms(query));
