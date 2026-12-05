import 'package:flutter/gestures.dart';

import 'lc_find.dart';

import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:highlight/highlight.dart' show highlight, Node;

import '../../ui/design/design.dart';
import 'lc_models.dart';

/// LearnCraft's inline markup, shared by the editor, the viewer, cards and
/// the AI package format:
///
/// | write | shows |
/// |---|---|
/// | `[[Page]]` | link to a page (created if missing) |
/// | `#tag`, `#[[two words]]` | tag |
/// | `**bold**`, `*italic*`, `` `code` `` | formatting |
/// | `$x^2$` | inline equation (LaTeX) |
/// | `==text==` | highlighted |
/// | `{{answer}}`, `{{c2::answer}}` | cloze deletion (makes cards) |
/// | `https://…` | web link |
enum LcTok { text, link, tag, bold, italic, code, math, mark, cloze, url, strike, weblink, underline }

class LcToken {
  const LcToken(this.kind, this.text, {this.group = 0, this.target = ''});
  final LcTok kind;
  final String text;

  /// The address of a `[text](url)` link.
  final String target;

  /// Cloze group (1-based) for [LcTok.cloze].
  final int group;
}

final _pattern = RegExp(
  r'(\[\[([^\[\]\n]+)\]\])' // 1,2 link
  r'|(#\[\[([^\[\]\n]+)\]\])' // 3,4 tag with spaces
  r'|(#([\p{L}\p{N}_][\p{L}\p{N}_\-]*))' // 5,6 tag
  r'|(\*\*([^\n]+?)\*\*(?!\*))' // 7,8 bold (***x*** is bold around *x*)
  r'|(\*([^\s*][^\n*]*?)\*)' // 9,10 italic
  r'|(`([^`\n]+)`)' // 11,12 code
  r'|(\$([^\$\n]+)\$)' // 13,14 math
  r'|(==([^\n]+?)==)' // 15,16 mark
  r'|(\{\{(?:c(\d+)::)?([^\n]+?)\}\})' // 17,18,19 cloze
  r'|(https?://[^\s)\]]+)' // 20 url
  r'|(~~([^\n]+?)~~)' // 21,22 strike
  r'|((?<!\[)\[([^\[\]\n]+)\]\(([^)\s]+)\))' // 23,24,25 [text](url)
  r'|(<u>([^\n]+?)</u>|\+\+([^\n+][^\n]*?)\+\+)', // 26,27,28 underline
  unicode: true,
);

List<LcToken> lcTokens(String text) {
  final out = <LcToken>[];
  var at = 0;
  // Cloze groups without a number count up in order.
  var autoGroup = 0;
  for (final m in _pattern.allMatches(text)) {
    // A '#' in the middle of a word ("C#") is not a tag.
    if (m[5] != null && m.start > 0 && RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text[m.start - 1])) {
      continue;
    }
    // A colour ("#05070f", "#c00") is not a tag.
    if (m[5] != null && _isHexColor(m[6]!)) continue;
    if (m.start > at) out.add(LcToken(LcTok.text, text.substring(at, m.start)));
    if (m[1] != null) {
      out.add(LcToken(LcTok.link, m[2]!.trim()));
    } else if (m[3] != null) {
      out.add(LcToken(LcTok.tag, m[4]!.trim()));
    } else if (m[5] != null) {
      out.add(LcToken(LcTok.tag, m[6]!));
    } else if (m[7] != null) {
      out.add(LcToken(LcTok.bold, m[8]!));
    } else if (m[9] != null) {
      out.add(LcToken(LcTok.italic, m[10]!));
    } else if (m[11] != null) {
      out.add(LcToken(LcTok.code, m[12]!));
    } else if (m[13] != null) {
      out.add(LcToken(LcTok.math, m[14]!));
    } else if (m[15] != null) {
      out.add(LcToken(LcTok.mark, m[16]!));
    } else if (m[17] != null) {
      final g = int.tryParse(m[18] ?? '') ?? ++autoGroup;
      out.add(LcToken(LcTok.cloze, m[19]!, group: g));
    } else if (m[20] != null) {
      out.add(LcToken(LcTok.url, m[20]!));
    } else if (m[21] != null) {
      out.add(LcToken(LcTok.strike, m[22]!));
    } else if (m[23] != null) {
      out.add(LcToken(LcTok.weblink, m[24]!, target: m[25]!));
    } else if (m[26] != null) {
      out.add(LcToken(LcTok.underline, m[27] ?? m[28]!));
    }
    at = m.end;
  }
  if (at < text.length) out.add(LcToken(LcTok.text, text.substring(at)));
  return out;
}

/// Titles linked from [text] (as written).
Iterable<String> lcLinksIn(String text) => lcTokens(text).where((t) => t.kind == LcTok.link).map((t) => t.text);

final _hex = RegExp(r'^(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

/// "05070f", "c00", "ff6b6b": a CSS colour, not a tag. Hex words with no
/// digit ("decade", "fff") and short numbers ("333") stay tags.
bool _isHexColor(String s) => _hex.hasMatch(s) && s.contains(RegExp(r'[0-9]')) && (s.length != 3 || s.contains(RegExp(r'[a-fA-F]')));

/// The parts of [b] written in LearnCraft markup, where links and tags
/// count. Code, equations and the raw content of the HTML and plot plugins
/// are not markup ("#05070f" in CSS is a colour, not a tag).
Iterable<String> lcMarkupTextsOf(LcBlock b) sync* {
  switch (b.type) {
    case LcBlockType.code || LcBlockType.math || LcBlockType.divider:
      return;
    case LcBlockType.plugin when b.style == 'html' || b.style == 'plot':
      final title = b.fields['title'];
      if (title != null) yield title;
      return;
    default:
      yield b.text;
      yield* b.fields.values;
  }
}

/// Tags used in [text].
Iterable<String> lcTagsIn(String text) => lcTokens(text).where((t) => t.kind == LcTok.tag).map((t) => t.text);

/// Cloze groups in [text], sorted.
List<int> lcClozeGroups(String text) => (lcTokens(text).where((t) => t.kind == LcTok.cloze).map((t) => t.group).toSet().toList()..sort());

/// Text with markup removed, for previews, search and exports to plain text.
String lcPlain(String text) => lcTokens(text)
    .map(
      (t) => switch (t.kind) {
        LcTok.tag => '#${t.text}',
        LcTok.bold || LcTok.italic || LcTok.strike || LcTok.mark || LcTok.underline => lcPlain(t.text),
        _ => t.text,
      },
    )
    .join();

/// Replaces `[[old]]` links with `[[new]]` (page renames).
String lcRenameLinks(String text, String oldTitle, String newTitle) {
  final key = lcTitleKey(oldTitle);
  return text.replaceAllMapped(RegExp(r'(#?)\[\[([^\[\]\n]+)\]\]'), (m) => lcTitleKey(m[2]!) == key ? '${m[1]}[[$newTitle]]' : m[0]!);
}

/// How a cloze card shows its text: the asked group hidden ([…] or a hint)
/// on the front, revealed on the back; other groups always shown.
enum LcClozeMode { none, front, back }

/// Renders LearnCraft markup as rich text. Links and tags are tappable.
class LcRichText extends StatefulWidget {
  const LcRichText(
    this.text, {
    super.key,
    this.style,
    this.onLink,
    this.onTag,
    this.highlights = const [],
    this.clozeMode = LcClozeMode.none,
    this.clozeGroup = 0,
    this.textAlign = TextAlign.start,
    this.maxLines,
    this.onHighlightTap,
  });
  final String text;
  final TextStyle? style;
  final ValueChanged<String>? onLink, onTag;
  final List<LcHighlight> highlights;
  final ValueChanged<LcHighlight>? onHighlightTap;
  final LcClozeMode clozeMode;
  final int clozeGroup;
  final TextAlign textAlign;
  final int? maxLines;
  @override
  State<LcRichText> createState() => _LcRichTextState();
}

class _LcRichTextState extends State<LcRichText> {
  final _recognizers = <GestureRecognizer>[];

  void _clear() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    lcFind.removeListener(_findChanged);
    _clear();
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _recognizers.add(r);
    return r;
  }

  /// Plain text with found search words marked.
  List<InlineSpan> _found(String s, Palette p) {
    final terms = lcFind.value;
    if (terms.isEmpty) return [TextSpan(text: s)];
    final spans = lcFindSpans(s, terms, p);
    if (spans.length > 1 && lcFindScroll) {
      lcFindScroll = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.ensureVisible(context, alignment: .3, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      });
    }
    return spans;
  }

  List<InlineSpan> _plain(String s, TextStyle base, Palette p) {
    if (widget.highlights.isEmpty || s.isEmpty) return _found(s, p);
    // Mark every highlight's text where it occurs.
    final marks = <(int, int, LcHighlight)>[];
    for (final h in widget.highlights) {
      if (h.text.isEmpty) continue;
      var i = s.indexOf(h.text);
      while (i >= 0) {
        marks.add((i, i + h.text.length, h));
        i = s.indexOf(h.text, i + h.text.length);
      }
    }
    if (marks.isEmpty) return _found(s, p);
    marks.sort((a, b) => a.$1.compareTo(b.$1));
    final out = <InlineSpan>[];
    var at = 0;
    for (final (start, end, h) in marks) {
      if (start < at) continue;
      if (start > at) out.addAll(_found(s.substring(at, start), p));
      final color = p.gradients[h.color.clamp(0, 4)][0];
      out.add(
        TextSpan(
          text: s.substring(start, end),
          style: TextStyle(backgroundColor: color.withAlpha(90), decoration: h.note.isNotEmpty ? TextDecoration.underline : null, decorationStyle: TextDecorationStyle.dotted),
          recognizer: widget.onHighlightTap == null ? null : _tap(() => widget.onHighlightTap!(h)),
        ),
      );
      at = end;
    }
    if (at < s.length) out.addAll(_found(s.substring(at), p));
    return out;
  }

  @override
  void initState() {
    super.initState();
    lcFind.addListener(_findChanged);
  }

  void _findChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final p = context.palette;
    final base = widget.style ?? TextStyle(fontSize: 16, height: 1.45, color: p.ink);
    final accent = p.gradients[1][1];
    return Text.rich(
      TextSpan(style: base, children: _spans(widget.text, base, p, accent)),
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    );
  }

  /// [text]'s markup as spans; bold, italic, struck, underlined and marked
  /// text may hold more markup inside (`~~*text*~~`, `**[[Page]]**`).
  List<InlineSpan> _spans(String text, TextStyle base, Palette p, Color accent, {int depth = 0}) {
    List<InlineSpan> inner(String s) => depth > 4 ? _plain(s, base, p) : _spans(s, base, p, accent, depth: depth + 1);
    final spans = <InlineSpan>[];
    for (final t in lcTokens(text)) {
      switch (t.kind) {
        case LcTok.text:
          spans.addAll(_plain(t.text, base, p));
        case LcTok.link:
          spans.add(
            TextSpan(
              text: t.text,
              style: TextStyle(color: accent, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: accent.withAlpha(90)),
              recognizer: widget.onLink == null ? null : _tap(() => widget.onLink!(t.text)),
            ),
          );
        case LcTok.tag:
          spans.add(
            TextSpan(
              text: '#${t.text}',
              style: TextStyle(color: p.mute, fontWeight: FontWeight.w700),
              recognizer: widget.onTag == null ? null : _tap(() => widget.onTag!(t.text)),
            ),
          );
        case LcTok.bold:
          spans.add(
            TextSpan(
              children: inner(t.text),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          );
        case LcTok.italic:
          spans.add(
            TextSpan(
              children: inner(t.text),
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
          );
        case LcTok.code:
          spans.add(
            TextSpan(
              text: ' ${t.text} ',
              style: TextStyle(fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas', 'Courier New'], backgroundColor: p.field, fontSize: (base.fontSize ?? 16) * .92),
            ),
          );
        case LcTok.math:
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Math.tex(
                  t.text,
                  mathStyle: MathStyle.text,
                  textStyle: base.copyWith(color: base.color ?? p.ink),
                  onErrorFallback: (e) => Text('\$${t.text}\$', style: base.copyWith(color: p.error[1])),
                ),
              ),
            ),
          );
        case LcTok.mark:
          spans.add(
            TextSpan(
              text: t.text,
              style: TextStyle(backgroundColor: p.gradients[2][0].withAlpha(110)),
            ),
          );
        case LcTok.cloze:
          final asked = widget.clozeMode != LcClozeMode.none && t.group == widget.clozeGroup;
          if (asked && widget.clozeMode == LcClozeMode.front) {
            spans.add(
              TextSpan(
                text: ' [ … ] ',
                style: TextStyle(color: accent, fontWeight: FontWeight.w800, backgroundColor: accent.withAlpha(30)),
              ),
            );
          } else {
            spans.add(
              TextSpan(
                text: t.text,
                style: asked
                    ? TextStyle(color: accent, fontWeight: FontWeight.w800, backgroundColor: accent.withAlpha(30))
                    : TextStyle(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dashed, decorationColor: p.mute),
              ),
            );
          }
        case LcTok.strike:
          spans.add(
            TextSpan(
              children: inner(t.text),
              style: TextStyle(decoration: TextDecoration.lineThrough, color: p.mute),
            ),
          );
        case LcTok.weblink:
          spans.add(
            TextSpan(
              text: t.text,
              style: TextStyle(color: accent, decoration: TextDecoration.underline),
              recognizer: widget.onLink == null ? null : _tap(() => widget.onLink!(t.target)),
            ),
          );
        case LcTok.url:
          spans.add(
            TextSpan(
              text: t.text,
              style: TextStyle(color: accent, decoration: TextDecoration.underline),
              recognizer: widget.onLink == null ? null : _tap(() => widget.onLink!(t.text)),
            ),
          );
        case LcTok.underline:
          spans.add(
            TextSpan(
              children: inner(t.text),
              style: const TextStyle(decoration: TextDecoration.underline),
            ),
          );
      }
    }
    return spans;
  }
}

/// Languages offered for code blocks (highlight.js names).
const lcCodeLanguages = [
  'plaintext', 'python', 'dart', 'javascript', 'typescript', 'java', 'kotlin', //
  'cpp', 'c', 'cs', 'go', 'rust', 'sql', 'bash', 'powershell', 'json', 'yaml',
  'xml', 'css', 'php', 'ruby', 'swift', 'r', 'matlab', 'markdown',
];

/// Every language the highlighter knows; common ones first in pickers.
final List<String> lcAllCodeLanguages = [
  ...lcCodeLanguages,
  ...const [
    '1c',
    'abnf',
    'accesslog',
    'actionscript',
    'ada',
    'angelscript',
    'apache',
    'applescript',
    'arcade',
    'arduino',
    'armasm',
    'asciidoc',
    'aspectj',
    'autohotkey',
    'autoit',
    'avrasm',
    'awk',
    'axapta',
    'bash',
    'basic',
    'bnf',
    'brainfuck',
    'cal',
    'capnproto',
    'ceylon',
    'clean',
    'clojure',
    'clojure-repl',
    'cmake',
    'coffeescript',
    'coq',
    'cos',
    'cpp',
    'crmsh',
    'crystal',
    'cs',
    'csp',
    'css',
    'd',
    'dart',
    'delphi',
    'diff',
    'django',
    'dns',
    'dockerfile',
    'dos',
    'dsconfig',
    'dts',
    'dust',
    'ebnf',
    'elixir',
    'elm',
    'erb',
    'erlang',
    'erlang-repl',
    'excel',
    'fix',
    'flix',
    'fortran',
    'fsharp',
    'gams',
    'gauss',
    'gcode',
    'gherkin',
    'glsl',
    'gml',
    'gn',
    'go',
    'golo',
    'gradle',
    'graphql',
    'groovy',
    'haml',
    'handlebars',
    'haskell',
    'haxe',
    'hsp',
    'htmlbars',
    'http',
    'hy',
    'inform7',
    'ini',
    'irpf90',
    'isbl',
    'java',
    'javascript',
    'jboss-cli',
    'json',
    'julia',
    'julia-repl',
    'kotlin',
    'lasso',
    'ldif',
    'leaf',
    'less',
    'lisp',
    'livecodeserver',
    'livescript',
    'llvm',
    'lsl',
    'lua',
    'makefile',
    'markdown',
    'mathematica',
    'matlab',
    'maxima',
    'mel',
    'mercury',
    'mipsasm',
    'mizar',
    'mojolicious',
    'monkey',
    'moonscript',
    'n1ql',
    'nginx',
    'nimrod',
    'nix',
    'nsis',
    'objectivec',
    'ocaml',
    'openscad',
    'oxygene',
    'parser3',
    'perl',
    'pf',
    'pgsql',
    'php',
    'plaintext',
    'pony',
    'powershell',
    'processing',
    'profile',
    'prolog',
    'properties',
    'protobuf',
    'puppet',
    'purebasic',
    'python',
    'q',
    'qml',
    'r',
    'reasonml',
    'rib',
    'roboconf',
    'routeros',
    'rsl',
    'ruby',
    'ruleslanguage',
    'rust',
    'sas',
    'scala',
    'scheme',
    'scilab',
    'scss',
    'shell',
    'smali',
    'smalltalk',
    'sml',
    'solidity',
    'sqf',
    'sql',
    'stan',
    'stata',
    'step21',
    'stylus',
    'subunit',
    'swift',
    'taggerscript',
    'tap',
    'tcl',
    'tex',
    'thrift',
    'tp',
    'twig',
    'typescript',
    'vala',
    'vbnet',
    'vbscript',
    'vbscript-html',
    'verilog',
    'vhdl',
    'vim',
    'vue',
    'x86asm',
    'xl',
    'xml',
    'xquery',
    'yaml',
    'zephir',
  ].where((l) => !lcCodeLanguages.contains(l)),
];

/// Syntax-coloured code (always left-to-right).
TextSpan lcCodeSpan(String code, String language, Palette p, TextStyle base) {
  final colors = <String, Color>{
    'keyword': p.gradients[1][1],
    'built_in': p.gradients[3][1],
    'type': p.gradients[3][1],
    'literal': p.gradients[0][1],
    'number': p.gradients[0][1],
    'string': p.success[1],
    'comment': p.mute,
    'meta': p.mute,
    'title': p.gradients[4][1],
    'function': p.gradients[4][1],
    'params': p.ink,
    'attr': p.warning[1],
    'variable': p.warning[1],
    'symbol': p.gradients[0][1],
  };
  List<TextSpan> walk(List<Node>? nodes) => [
    for (final n in nodes ?? const <Node>[])
      TextSpan(
        text: n.value,
        children: n.children == null ? null : walk(n.children),
        style: n.className == null ? null : TextStyle(color: colors[n.className!.split(' ').first], fontStyle: n.className == 'comment' ? FontStyle.italic : null),
      ),
  ];
  try {
    if (language.isEmpty || language == 'plaintext') {
      return TextSpan(text: code, style: base);
    }
    final result = highlight.parse(code, language: language);
    return TextSpan(style: base, children: walk(result.nodes));
  } catch (_) {
    return TextSpan(text: code, style: base);
  }
}

/// The place in [source] (with its **, [[ ]], [text](url) marks) that
/// matches [shown] offset [at] in the formatted text [shown]. Walks both
/// together: a shown character is found at the next equal source
/// character, marks in between are skipped; an inline object (equation)
/// stands for one placeholder character.
int lcSourceOffset(String source, String shown, int at) {
  var i = 0;
  for (var j = 0; j < at && j < shown.length; j++) {
    final c = shown[j];
    if (c == '\u{FFFC}') continue;
    final k = source.indexOf(c, i);
    if (k < 0) return source.length;
    i = k + 1;
  }
  return i.clamp(0, source.length);
}
