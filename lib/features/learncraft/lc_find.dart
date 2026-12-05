import 'package:flutter/material.dart';

import '../../core/search_text.dart';
import '../../ui/design/design.dart';

/// Words to mark on the page you opened from a search (empty: none). Set
/// when a search result opens a page; cleared when you go elsewhere or edit.
final lcFind = ValueNotifier<List<String>>(const []);

/// True until the first match on the newly opened page has scrolled into view.
bool lcFindScroll = false;

/// Opens the next page with [query]'s words marked.
void lcFindNext(String query) {
  final terms = queryTerms(query).where((t) => !t.startsWith('#') && t.length > 1).toList();
  lcFindScroll = terms.isNotEmpty;
  lcFind.value = terms;
}

void lcFindClear() {
  lcFindScroll = false;
  if (lcFind.value.isNotEmpty) lcFind.value = const [];
}

/// Where [terms] (normalized) occur in [text], as ranges of [text] itself
/// (matching ignores case, accents and Arabic letter forms).
List<(int, int)> lcFindRanges(String text, List<String> terms) {
  if (terms.isEmpty || text.isEmpty) return const [];
  final norm = StringBuffer();
  final map = <int>[]; // normalized index -> text index
  for (var i = 0; i < text.length; i++) {
    final n = normalize(text[i]);
    for (var k = 0; k < n.length; k++) {
      map.add(i);
    }
    norm.write(n);
  }
  final s = norm.toString();
  final out = <(int, int)>[];
  for (final term in terms) {
    var at = s.indexOf(term);
    while (at >= 0) {
      out.add((map[at], map[at + term.length - 1] + 1));
      at = s.indexOf(term, at + term.length);
    }
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  // Merge overlaps.
  final merged = <(int, int)>[];
  for (final r in out) {
    if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, r.$2 > last.$2 ? r.$2 : last.$2));
    } else {
      merged.add(r);
    }
  }
  return merged;
}

/// The look of a found word.
TextStyle lcFoundStyle(Palette p) => TextStyle(backgroundColor: const Color(0xFFFFD54F).withValues(alpha: .55), color: p.ink, fontWeight: FontWeight.w800);

/// [text] as spans with [terms] marked.
List<InlineSpan> lcFindSpans(String text, List<String> terms, Palette p) {
  final ranges = lcFindRanges(text, terms);
  if (ranges.isEmpty) return [TextSpan(text: text)];
  final out = <InlineSpan>[];
  var at = 0;
  for (final (a, b) in ranges) {
    if (a > at) out.add(TextSpan(text: text.substring(at, a)));
    out.add(TextSpan(text: text.substring(a, b), style: lcFoundStyle(p)));
    at = b;
  }
  if (at < text.length) out.add(TextSpan(text: text.substring(at)));
  return out;
}

/// Text with the words of [query] marked (search results).
class LcFound extends StatelessWidget {
  const LcFound(this.text, {super.key, required this.query, this.style, this.maxLines = 1});
  final String text, query;
  final TextStyle? style;
  final int maxLines;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(children: lcFindSpans(text, queryTerms(query), context.palette)),
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}
