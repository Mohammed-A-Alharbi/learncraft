import 'package:flutter/material.dart';

/// English + Arabic support. Direction follows the first "strong" letter of
/// each paragraph: Arabic/Hebrew → right-to-left, Latin → left-to-right.
final _rtl = RegExp(r'[֐-ࣿיִ-﷿ﹰ-﻿]');
final _ltr = RegExp(r'[A-Za-zÀ-ɏͰ-ϿЀ-ӿ]');

TextDirection directionOf(String text, {TextDirection fallback = TextDirection.ltr}) {
  for (final rune in text.runes) {
    final c = String.fromCharCode(rune);
    if (_rtl.hasMatch(c)) return TextDirection.rtl;
    if (_ltr.hasMatch(c)) return TextDirection.ltr;
  }
  return fallback;
}

/// Shows text paragraph by paragraph, each in its own direction, so mixed
/// English and Arabic notes read naturally.
class BidiText extends StatelessWidget {
  const BidiText(this.text, {super.key, this.style, this.maxLines});
  final String text;
  final TextStyle? style;

  /// Total lines across paragraphs (null = all).
  final int? maxLines;
  @override
  Widget build(BuildContext context) {
    final paragraphs = text.split('\n');
    var budget = maxLines ?? 1 << 20;
    final children = <Widget>[];
    for (final p in paragraphs) {
      if (budget <= 0) break;
      final lines = budget;
      children.add(
        Text(
          p.isEmpty ? ' ' : p,
          textDirection: directionOf(p),
          textAlign: TextAlign.start,
          maxLines: maxLines == null ? null : lines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: style,
        ),
      );
      budget -= 1;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

/// A TextField whose direction follows the paragraph being edited: start a
/// line in Arabic and it switches to right-to-left.
class BidiTextField extends StatefulWidget {
  const BidiTextField({
    super.key,
    required this.controller,
    this.decoration,
    this.style,
    this.minLines,
    this.maxLines = 1,
    this.autofocus = false,
    this.focusNode,
    this.onSubmitted,
    this.textInputAction,
  });
  final TextEditingController controller;
  final InputDecoration? decoration;
  final TextStyle? style;
  final int? minLines, maxLines;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction? textInputAction;
  @override
  State<BidiTextField> createState() => _BidiTextFieldState();
}

class _BidiTextFieldState extends State<BidiTextField> {
  TextDirection _dir = TextDirection.ltr;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
    _update();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final text = widget.controller.text;
    final cursor = widget.controller.selection.baseOffset.clamp(0, text.length);
    final start = text.lastIndexOf('\n', cursor == 0 ? 0 : cursor - 1) + 1;
    var end = text.indexOf('\n', cursor);
    if (end < 0) end = text.length;
    final line = start <= end ? text.substring(start, end) : '';
    // Current paragraph decides; an empty one keeps the whole text's lead.
    final next = directionOf(line, fallback: directionOf(text, fallback: _dir));
    if (next != _dir && mounted) setState(() => _dir = next);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    textDirection: _dir,
    textAlign: TextAlign.start,
    minLines: widget.minLines,
    maxLines: widget.maxLines,
    style: widget.style,
    textCapitalization: TextCapitalization.sentences,
    textInputAction: widget.textInputAction,
    keyboardType: (widget.maxLines ?? 2) > 1 ? TextInputType.multiline : TextInputType.text,
    decoration: widget.decoration,
    onSubmitted: widget.onSubmitted,
  );
}
