import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Typing helpers shared by every LearnCraft text field: auto-closed pairs,
/// typing over a closer, deleting an empty pair, and code indentation.

const _closers = {'(': ')', '[': ']', '{': '}', '"': '"', '`': '`'};
const _codeClosers = {..._closers, "'": "'"};

/// Handles a key for auto-pairing. Returns true when it changed the text.
///
/// - Typing `(`, `[`, `{`, `"` or `` ` `` inserts its closer with the cursor
///   between (so `[[` gives `[[|]]`); with a selection, wraps it.
/// - Typing a closer right before the same closer just steps over it.
/// - Backspace between an empty pair deletes both.
bool lcAutoPair(TextEditingController c, KeyEvent e, {bool code = false}) {
  if (e is! KeyDownEvent && e is! KeyRepeatEvent) return false;
  final text = c.text;
  final sel = c.selection.isValid ? c.selection : TextSelection.collapsed(offset: text.length);
  final pairs = code ? _codeClosers : _closers;

  if (e.logicalKey == LogicalKeyboardKey.backspace) {
    if (!sel.isCollapsed || sel.start == 0 || sel.start >= text.length) return false;
    final open = text[sel.start - 1];
    final close = pairs[open];
    if (close == null || text[sel.start] != close) return false;
    c.value = TextEditingValue(
      text: text.replaceRange(sel.start - 1, sel.start + 1, ''),
      selection: TextSelection.collapsed(offset: sel.start - 1),
    );
    return true;
  }

  final ch = e.character;
  if (ch == null || ch.length != 1) return false;
  if (HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isAltPressed) return false;
  final start = sel.start, end = sel.end;
  final next = end < text.length ? text[end] : '';
  final prev = start > 0 ? text[start - 1] : '';

  // Step over a closer that is already there.
  final isCloser = pairs.containsValue(ch);
  if (sel.isCollapsed && isCloser && next == ch) {
    c.selection = TextSelection.collapsed(offset: end + 1);
    return true;
  }

  final close = pairs[ch];
  if (close == null) return false;

  // Wrap a selection: "word" → [word], [[word]] with a second [.
  if (!sel.isCollapsed) {
    final inner = text.substring(start, end);
    c.value = TextEditingValue(
      text: text.replaceRange(start, end, '$ch$inner$close'),
      selection: TextSelection(baseOffset: start + 1, extentOffset: start + 1 + inner.length),
    );
    return true;
  }

  // Quotes pair only at a word boundary (don't, it's, 5" stay single).
  final symmetric = ch == close;
  final word = RegExp(r'[\p{L}\p{N}_]', unicode: true);
  if (symmetric && (word.hasMatch(prev) || word.hasMatch(next))) return false;
  // Don't pair before a word: typing ( in front of text wraps nothing.
  if (!symmetric && next.isNotEmpty && word.hasMatch(next)) return false;

  c.value = TextEditingValue(
    text: text.replaceRange(start, end, '$ch$close'),
    selection: TextSelection.collapsed(offset: start + 1),
  );
  return true;
}

/// Enter in a code block: keeps the line's indentation and adds a level
/// after `{`, `(`, `[` or a trailing `:` (Python). Between `{}` it opens the
/// pair onto its own lines.
void lcCodeNewline(TextEditingController c, {String unit = '  '}) {
  final sel = c.selection;
  final text = c.text;
  final at = sel.isValid ? sel.start : text.length;
  final end = sel.isValid ? sel.end : text.length;
  final lineStart = text.lastIndexOf('\n', at - 1) + 1;
  final line = text.substring(lineStart, at);
  final indent = RegExp(r'^[ \t]*').firstMatch(line)![0]!;
  final trimmed = line.trimRight();
  final opens = trimmed.endsWith('{') || trimmed.endsWith('(') || trimmed.endsWith('[') || trimmed.endsWith(':');
  final next = end < text.length ? text[end] : '';
  final closesRight = opens && (next == '}' || next == ')' || next == ']');
  final insert = closesRight ? '\n$indent$unit\n$indent' : '\n$indent${opens ? unit : ''}';
  final cursor = at + (closesRight ? 1 + indent.length + unit.length : insert.length);
  c.value = TextEditingValue(
    text: text.replaceRange(at, end, insert),
    selection: TextSelection.collapsed(offset: cursor),
  );
}

/// Indent unit per language (Python and most C-family use 4; web and Dart 2).
String lcIndentUnit(String lang) => switch (lang) {
  'dart' || 'javascript' || 'typescript' || 'json' || 'yaml' || 'css' || 'scss' || 'xml' || 'html' || 'ruby' || 'r' => '  ',
  _ => '    ',
};

const _braceLanguages = {
  'c', 'cpp', 'cs', 'java', 'kotlin', 'javascript', 'typescript', 'dart', 'go', 'rust', //
  'swift', 'php', 'css', 'scss', 'scala', 'groovy', 'objectivec', 'json', 'powershell',
};

/// Tidies code: JSON is pretty-printed; brace languages are re-indented by
/// nesting; every language gets tabs → spaces, no trailing spaces, at most
/// one blank line in a row and common indentation removed. Python and other
/// indentation-sensitive code keep their structure.
String lcBeautify(String code, String lang) {
  var src = code.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final unit = lcIndentUnit(lang);
  if (lang == 'json') {
    try {
      return JsonEncoder.withIndent(unit).convert(jsonDecode(src));
    } catch (_) {
      // Not valid JSON: fall through to the general clean-up.
    }
  }
  src = src.replaceAll('\t', unit);
  var lines = [for (final l in src.split('\n')) l.trimRight()];

  if (_braceLanguages.contains(lang)) {
    var depth = 0;
    var inBlockComment = false;
    final out = <String>[];
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) {
        out.add('');
        continue;
      }
      final opensWithCloser = !inBlockComment && RegExp(r'^[}\])]').hasMatch(line);
      final level = (depth - (opensWithCloser ? 1 : 0)).clamp(0, 40);
      final continuation = inBlockComment && line.startsWith('*') ? ' ' : '';
      out.add('${unit * level}$continuation$line');
      final (delta, comment) = _braceDelta(line, inBlockComment);
      inBlockComment = comment;
      depth = (depth + delta).clamp(0, 40);
    }
    lines = out;
  } else {
    // Keep structure; only remove the indentation every line shares.
    final indents = [
      for (final l in lines)
        if (l.trim().isNotEmpty) l.length - l.trimLeft().length,
    ];
    final common = indents.isEmpty ? 0 : indents.reduce((a, b) => a < b ? a : b);
    if (common > 0) lines = [for (final l in lines) l.length >= common ? l.substring(common) : l.trimLeft()];
  }

  // At most one blank line in a row; none at the start or end.
  final tidy = <String>[];
  for (final l in lines) {
    if (l.isEmpty && (tidy.isEmpty || tidy.last.isEmpty)) continue;
    tidy.add(l);
  }
  while (tidy.isNotEmpty && tidy.last.isEmpty) {
    tidy.removeLast();
  }
  return tidy.join('\n');
}

/// Net bracket change on a line, ignoring strings and comments.
(int, bool) _braceDelta(String line, bool inBlockComment) {
  var delta = 0;
  String? quote;
  var comment = inBlockComment;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    final two = i + 1 < line.length ? line.substring(i, i + 2) : '';
    if (comment) {
      if (two == '*/') {
        comment = false;
        i++;
      }
      continue;
    }
    if (quote != null) {
      if (ch == r'\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (two == '//') break;
    if (two == '/*') {
      comment = true;
      i++;
      continue;
    }
    if (ch == '"' || ch == "'" || ch == '`') {
      quote = ch;
    } else if (ch == '{' || ch == '(' || ch == '[') {
      delta++;
    } else if (ch == '}' || ch == ')' || ch == ']') {
      delta--;
    }
  }
  return (delta, comment);
}
