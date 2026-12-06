import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderEditable, RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../core/search_text.dart';
import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_editing.dart';
import 'lc_features.dart';
import 'lc_plugins.dart';
import 'lc_preview.dart';
import 'lc_sheets.dart' show lcSay;
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_table.dart';
import 'lc_text.dart';

/// What the user asked to do with selected text or a block.
enum LcBlockAction { highlight, card, link, question, lens, delete }

typedef LcSelectionAction = void Function(LcBlock block, String selected, LcBlockAction action);

/// The block editor (outline-style, light): click a block to edit its markup,
/// Enter for a new block, Tab / Shift+Tab to indent, Backspace on an empty
/// block to remove it, `[[` to link a page, `#` to tag, `/` for block types.
/// Read-only when [readOnly] (phones, web).
class LcEditor extends StatefulWidget {
  const LcEditor({
    super.key,
    required this.page,
    required this.doc,
    required this.controller,
    required this.onChanged,
    this.readOnly = false,
    this.onLink,
    this.onTag,
    this.onAction,
    this.onHighlightTap,
    this.pageTitles = const [],
    this.tags = const [],
    this.plugins = const [],
    this.onInsertFile,
  });

  /// `/image`, `/file`, `/pdf`: picks files for the block [String] with id
  /// (kind: image, file, pdf-preview, pdf-file).
  final void Function(String kind, String blockId)? onInsertFile;

  /// Plugins turned on in this page's space: their `/` commands.
  final List<LcPlugin> plugins;
  final LcPage page;
  final LcPageDoc doc;
  final LcController controller;
  final ValueChanged<LcPageDoc> onChanged;
  final bool readOnly;
  final ValueChanged<String>? onLink, onTag;
  final LcSelectionAction? onAction;
  final ValueChanged<LcHighlight>? onHighlightTap;
  final List<String> pageTitles, tags;
  @override
  State<LcEditor> createState() => LcEditorState();
}

class LcEditorState extends State<LcEditor> {
  final _text = <String, TextEditingController>{};
  final _focus = <String, FocusNode>{};
  String? _editing;
  int _suggestIndex = 0;

  List<LcBlock> get _blocks => widget.doc.blocks;

  @override
  void dispose() {
    _dragEnd();
    for (final c in _text.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(LcEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    final ids = {for (final b in _blocks) b.id};
    for (final id in _text.keys.where((k) => !ids.contains(k)).toList()) {
      _text.remove(id)?.dispose();
      _focus.remove(id)?.dispose();
    }
    if (old.page.id != widget.page.id) _editing = null;
  }

  TextEditingController _ctl(LcBlock b) {
    final c = _text[b.id];
    if (c == null) {
      final created = TextEditingController(text: b.text);
      created.addListener(() => _typed(b.id, created));
      return _text[b.id] = created;
    }
    // Only replace text that isn't being typed (an outside change).
    if (_editing != b.id && c.text != b.text) c.text = b.text;
    return c;
  }

  /// After undo/redo: fields show the restored text (once the page has
  /// rebuilt, so their listeners see no change to report).
  void syncFrom(LcPageDoc doc) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final b in doc.blocks) {
        final c = _text[b.id];
        if (c == null || c.text == b.text) continue;
        final at = c.selection.baseOffset.clamp(0, b.text.length);
        c.value = TextEditingValue(
          text: b.text,
          selection: TextSelection.collapsed(offset: at),
        );
      }
      if (_editing != null && !doc.blocks.any((b) => b.id == _editing)) setState(() => _editing = null);
    });
  }

  FocusNode _node(LcBlock b) => _focus[b.id] ??= FocusNode(debugLabel: 'block ${b.id}', onKeyEvent: (node, event) => _key(b.id, event))..addListener(() => _focusChanged(b.id));

  void _focusChanged(String id) {
    final has = _focus[id]?.hasFocus ?? false;
    if (has) _last = id;
    if (has && _editing != id) {
      setState(() {
        _editing = id;
        _suggestIndex = 0;
      });
    } else if (!has && _editing == id) {
      // Leave edit mode a moment later so taps on suggestions still land.
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted && _editing == id && !(_focus[id]?.hasFocus ?? false)) {
          setState(() => _editing = null);
        }
      });
    }
  }

  void _emit(List<LcBlock> blocks) => widget.onChanged(widget.doc.copyWith(blocks: blocks));

  void _typed(String id, TextEditingController c) {
    final i = _blocks.indexWhere((b) => b.id == id);
    if (i < 0 || _blocks[i].text == c.text) {
      if (mounted) setState(() {}); // suggestions follow the cursor
      return;
    }
    final next = [..._blocks];
    next[i] = next[i].copyWith(text: c.text, ai: false);
    _suggestIndex = 0;
    final shortcut = _shortcut(next[i], c);
    if (shortcut != null) next[i] = shortcut;
    _emit(next);
  }

  /// Markdown shortcuts typed at the start of a text block:
  /// `# `, `## `, `### ` headings, `- ` / `* ` bullet, `> ` quote,
  /// ` ``` ` code, `$$` equation.
  LcBlock? _shortcut(LcBlock b, TextEditingController c) {
    if (b.type != LcBlockType.text) return null;
    final text = c.text;
    LcBlock? to;
    var cut = 0;
    final h = RegExp(r'^(#{1,3}) ').firstMatch(text);
    if (h != null) {
      to = b.copyWith(type: LcBlockType.heading, style: '${h[1]!.length}');
      cut = h.end;
    } else if (RegExp(r'^[-*] ').hasMatch(text) && !b.bullet) {
      to = b.copyWith(style: 'bullet');
      cut = 2;
    } else if (RegExp(r'^1[.)] ').hasMatch(text) && !b.numbered) {
      to = b.copyWith(style: 'number');
      cut = 3;
    } else if (text.startsWith('> ')) {
      to = b.copyWith(type: LcBlockType.quote, style: '');
      cut = 2;
    } else if (text == '```') {
      to = b.copyWith(type: LcBlockType.code, style: 'python');
      cut = 3;
    } else if (text == r'$$') {
      to = b.copyWith(type: LcBlockType.math, style: '');
      cut = 2;
    }
    if (to == null) return null;
    final rest = text.substring(cut);
    // Change the field after this frame (we are inside its listener).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (c.text == text) {
        c.value = TextEditingValue(text: rest, selection: const TextSelection.collapsed(offset: 0));
      }
    });
    return to.copyWith(text: rest);
  }

  void editBlock(String id, {int? at, Offset? point}) {
    setState(() => _editing = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _focus[id];
      node?.requestFocus();
      final c = _text[id];
      if (c != null) {
        // A click on the text puts the cursor where you clicked.
        final hit = point == null ? null : _offsetAt(id, point);
        final pos = (hit ?? at ?? c.text.length).clamp(0, c.text.length);
        c.selection = TextSelection.collapsed(offset: pos);
      }
    });
  }

  /// The place in block [id]'s text under [global] (once it is a field).
  int? _offsetAt(String id, Offset global) {
    final ctx = _focus[id]?.context;
    if (ctx == null || !ctx.mounted) return null;
    RenderEditable? editable;
    try {
      editable = ctx.findAncestorStateOfType<EditableTextState>()?.renderEditable;
    } catch (_) {
      // The field is being rebuilt (between frames): no position yet; the
      // next pointer move asks again.
      return null;
    }
    if (editable == null || !editable.attached) return null;
    return editable.getPositionForPoint(global).offset;
  }

  // Dragging across a block you aren't editing selects its text at once:
  // the block becomes editable under the mouse and the drag carries on
  // as a selection.
  String? _dragBlock;
  Offset? _dragFrom;
  int? _dragBase;

  /// Where in block [id]'s source text the formatted text under [global]
  /// is. Measured on what you see (before the block opens for editing and
  /// shows its ** and [[ ]] marks), so the cursor lands where you pointed.
  int? _sourceAt(String id, Offset global) {
    final b = _blocks.where((x) => x.id == id).firstOrNull;
    if (b == null || !mounted) return null;
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hits, global, View.of(context).viewId);
    for (final e in hits.path) {
      final t = e.target;
      if (t is RenderParagraph) {
        final at = t.getPositionForOffset(t.globalToLocal(global)).offset;
        return lcSourceOffset(b.text, t.text.toPlainText(), at);
      }
    }
    return null;
  }

  void _press(String id, Offset global) {
    final at = _sourceAt(id, global);
    editBlock(id, at: at, point: at == null ? global : null);
  }

  void _dragStart(String id, Offset global) {
    _dragEnd();
    _dragBlock = id;
    _dragFrom = global;
    _dragBase = _sourceAt(id, global);
    editBlock(id, at: _dragBase, point: _dragBase == null ? global : null);
    // The formatted view is swapped for the field right away (which ends
    // its own gesture), so the rest of the drag is followed globally.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_dragRoute);
  }

  void _dragRoute(PointerEvent e) {
    if (!mounted) return _dragEnd();
    if (e is PointerMoveEvent) {
      _dragUpdate(e.position);
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _dragEnd();
    }
  }

  void _dragUpdate(Offset global) {
    final id = _dragBlock, from = _dragFrom;
    if (id == null || from == null) return;
    final c = _text[id];
    final a = _dragBase ?? _offsetAt(id, from), e = _offsetAt(id, global);
    if (c == null || a == null || e == null) return;
    c.selection = TextSelection(baseOffset: a.clamp(0, c.text.length), extentOffset: e.clamp(0, c.text.length));
  }

  void _dragEnd() {
    if (_dragBlock != null) GestureBinding.instance.pointerRouter.removeGlobalRoute(_dragRoute);
    _dragBlock = null;
    _dragFrom = null;
    _dragBase = null;
  }

  /// Click and mouse-drag handling for a block shown as formatted text.
  Widget _pressable(String id, Widget child) => MouseRegion(
    cursor: SystemMouseCursors.text,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _press(id, d.globalPosition),
      dragStartBehavior: DragStartBehavior.down,
      onPanStart: (d) => _dragStart(id, d.globalPosition),
      supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.trackpad},
      child: child,
    ),
  );

  /// Adds a block after the one being edited (or at the end).
  void insert(LcBlock block, {bool edit = true}) {
    final i = _editing == null ? _blocks.length - 1 : _blocks.indexWhere((b) => b.id == _editing);
    final indent = i >= 0 && i < _blocks.length ? _blocks[i].indent : 0;
    final next = [..._blocks];
    // Replace an empty text block instead of leaving it behind.
    if (i >= 0 && i < next.length && next[i].type == LcBlockType.text && next[i].text.trim().isEmpty && block.type != LcBlockType.text) {
      next[i] = block.copyWith(indent: indent);
    } else {
      next.insert(i + 1, block.copyWith(indent: indent));
    }
    _emit(next);
    if (edit && block.type != LcBlockType.image && block.type != LcBlockType.file) {
      editBlock(block.id);
    }
  }

  /// Puts [blocks] where block [id] is: it replaces it when it is an empty
  /// line, otherwise they go right after it.
  void placeAt(String id, List<LcBlock> blocks) {
    if (blocks.isEmpty) return;
    final i = _blocks.indexWhere((b) => b.id == id);
    if (i < 0) {
      for (final b in blocks) {
        insert(b, edit: false);
      }
      return;
    }
    final indent = _blocks[i].indent;
    final next = [..._blocks];
    final placed = [for (final b in blocks) b.copyWith(indent: indent)];
    if (next[i].type == LcBlockType.text && next[i].text.trim().isEmpty) {
      next.replaceRange(i, i + 1, placed);
    } else {
      next.insertAll(i + 1, placed);
    }
    _emit(next);
  }

  String? get editingId => _editing;
  LcBlock? get editingBlock => _blocks.where((b) => b.id == _editing).firstOrNull;

  /// The block you were last in (the toolbar takes focus away from it).
  String? _last;

  static const _textual = {LcBlockType.text, LcBlockType.heading, LcBlockType.quote, LcBlockType.callout};

  /// The text block you are on (or were last on) and its field.
  (String, TextEditingController)? _target() {
    final id = _editing ?? _last;
    if (id == null) return null;
    final b = _blocks.where((x) => x.id == id).firstOrNull;
    final c = _text[id];
    if (b == null || c == null || !_textual.contains(b.type) || widget.readOnly) return null;
    return (id, c);
  }

  /// Changes a field's text and selection, keeps it focused, and saves.
  void _setText(String id, TextEditingController c, String text, TextSelection sel) {
    if (_editing != id) setState(() => _editing = id);
    c.value = TextEditingValue(text: text, selection: sel);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = _focus[id];
      if (node != null && !node.hasFocus) node.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (c.text == text) c.selection = sel;
      });
    });
  }

  /// Bold, italic… on the selected text: wraps it in [open]/[close], or
  /// unwraps it when it already is. With nothing selected the markers go
  /// around the cursor, ready to type into.
  void format(String open, [String? close]) {
    close ??= open;
    final target = _target();
    if (target == null) return;
    final (id, c) = target;
    final text = c.text;
    final sel = c.selection.isValid ? c.selection : TextSelection.collapsed(offset: text.length);
    final s = sel.start, e = sel.end;
    bool at(int i, String m) => i >= 0 && i + m.length <= text.length && text.substring(i, i + m.length) == m;
    if (at(s - open.length, open) && at(e, close)) {
      // **[selected]** → selected
      _setText(id, c, text.substring(0, s - open.length) + text.substring(s, e) + text.substring(e + close.length), TextSelection(baseOffset: s - open.length, extentOffset: e - open.length));
      return;
    }
    if (e - s >= open.length + close.length && at(s, open) && at(e - close.length, close)) {
      // [**selected**] → selected
      _setText(id, c, text.substring(0, s) + text.substring(s + open.length, e - close.length) + text.substring(e), TextSelection(baseOffset: s, extentOffset: e - open.length - close.length));
      return;
    }
    // Spaces at the edges of the selection stay outside the markers.
    var a = s, z = e;
    while (a < z && text[a] == ' ') {
      a++;
    }
    while (z > a && text[z - 1] == ' ') {
      z--;
    }
    _setText(
      id,
      c,
      text.substring(0, a) + open + text.substring(a, z) + close + text.substring(z),
      a == z ? TextSelection.collapsed(offset: a + open.length) : TextSelection(baseOffset: a + open.length, extentOffset: z + open.length),
    );
  }

  /// Makes the selected text a link to [url] (`[text](url)`); with nothing
  /// selected, inserts the address.
  void link(String url) {
    final target = _target();
    if (target == null) return;
    final (id, c) = target;
    final text = c.text;
    final sel = c.selection.isValid ? c.selection : TextSelection.collapsed(offset: text.length);
    final href = lcWebAddress(url) ?? url.trim();
    final label = sel.textInside(text).trim();
    final insert = label.isEmpty ? href : '[$label]($href)';
    final next = text.replaceRange(sel.start, sel.end, insert);
    _setText(id, c, next, TextSelection.collapsed(offset: sel.start + insert.length));
  }

  /// The selected text, if any (for the link prompt).
  String get selectedText {
    final target = _target();
    if (target == null) return '';
    final c = target.$2;
    return c.selection.isValid ? c.selection.textInside(c.text) : '';
  }

  /// Ctrl+V over selected text: a web address links the text; anything else
  /// replaces it as usual.
  Future<void> _pasteOver(String id, TextEditingController c, TextSelection sel) async {
    final data = await Clipboard.getData('text/plain');
    final pasted = data?.text ?? '';
    if (pasted.isEmpty || c.text.length < sel.end) return;
    final url = lcWebAddress(pasted);
    if (url != null && !sel.textInside(c.text).contains('\n')) {
      c.selection = sel;
      link(url);
      return;
    }
    final next = c.text.replaceRange(sel.start, sel.end, pasted);
    _setText(id, c, next, TextSelection.collapsed(offset: sel.start + pasted.length));
  }

  /// Toolbar H1/H2/H3/Bullets: turns the block you are on into that kind,
  /// keeping its text (pressing it again turns it back into a paragraph).
  /// With no text block to change, adds a new one.
  void setKind(LcBlockType type, {String style = ''}) {
    final id = _editing ?? _last;
    final i = _blocks.indexWhere((b) => b.id == id);
    final b = i < 0 ? null : _blocks[i];
    const textual = {LcBlockType.text, LcBlockType.heading, LcBlockType.quote, LcBlockType.callout};
    if (b == null || !textual.contains(b.type)) {
      insert(LcBlock.create(type: type, style: style));
      return;
    }
    final same = b.type == type && b.style == style;
    final c = _text[b.id];
    final at = c?.selection.baseOffset;
    replaceBlock(same ? b.copyWith(type: LcBlockType.text, style: '') : b.copyWith(type: type, style: style));
    editBlock(b.id, at: at != null && at >= 0 ? at : null);
  }

  // ---------------------------------------------------------------------
  // Keyboard
  // ---------------------------------------------------------------------

  KeyEventResult _key(String id, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final i = _blocks.indexWhere((b) => b.id == id);
    if (i < 0) return KeyEventResult.ignored;
    final block = _blocks[i];
    final c = _text[id];
    if (c == null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final sel = c.selection;
    final multiLine = block.type == LcBlockType.code || block.type == LcBlockType.math;

    final suggestions = _suggestions(block, c);
    if (suggestions.isNotEmpty) {
      if (key == LogicalKeyboardKey.arrowDown) {
        setState(() => _suggestIndex = (_suggestIndex + 1) % suggestions.length);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        setState(() => _suggestIndex = (_suggestIndex - 1 + suggestions.length) % suggestions.length);
        return KeyEventResult.handled;
      }
      if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.tab) && !keys.isShiftPressed) {
        suggestions[_suggestIndex.clamp(0, suggestions.length - 1)].apply();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        c.selection = TextSelection.collapsed(offset: c.text.length);
        _suggestIndex = -1000;
        setState(() {});
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.escape) {
      _focus[id]?.unfocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyV && (keys.isControlPressed || keys.isMetaPressed)) {
      if (!c.selection.isCollapsed && _textual.contains(block.type) && !keys.isShiftPressed) {
        unawaited(_pasteOver(id, c, c.selection));
        return KeyEventResult.handled;
      }
      unawaited(_pasteImage());
      return KeyEventResult.ignored;
    }
    if (lcAutoPair(c, event, code: multiLine)) return KeyEventResult.handled;
    if (multiLine) {
      final ctrl = keys.isControlPressed || keys.isMetaPressed;
      if (block.type == LcBlockType.code) {
        final unit = lcIndentUnit(block.style);
        if (key == LogicalKeyboardKey.keyF && keys.isShiftPressed && keys.isAltPressed) {
          beautify(block);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.tab) {
          _replaceSelection(c, unit);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter && ctrl) {
          exitAfter(block.id);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.enter && !keys.isShiftPressed) {
          // Enter on an empty last line leaves the code block.
          final atEnd = sel.isCollapsed && sel.start == c.text.length;
          if (atEnd && c.text.isNotEmpty && c.text.endsWith('\n') && c.text.split('\n').last.trim().isEmpty) {
            final trimmed = c.text.trimRight();
            c.value = TextEditingValue(
              text: trimmed,
              selection: TextSelection.collapsed(offset: trimmed.length),
            );
            exitAfter(block.id);
            return KeyEventResult.handled;
          }
          lcCodeNewline(c, unit: unit);
          return KeyEventResult.handled;
        }
      } else if (key == LogicalKeyboardKey.enter && !keys.isShiftPressed) {
        // An equation is one expression: Enter moves on (Shift+Enter breaks a line).
        exitAfter(block.id);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.enter && !keys.isShiftPressed) {
      _split(i, c);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      _indent(i, keys.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && sel.isCollapsed && sel.baseOffset == 0) {
      if (block.bullet && block.indent == 0) {
        replaceBlock(block.copyWith(style: ''));
        return KeyEventResult.handled;
      }
      if (block.type == LcBlockType.heading || block.type == LcBlockType.quote) {
        replaceBlock(block.copyWith(type: LcBlockType.text, style: ''));
        return KeyEventResult.handled;
      }
      if (block.indent > 0) {
        _indent(i, -1);
        return KeyEventResult.handled;
      }
      if (i > 0) {
        _merge(i);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowUp && sel.isCollapsed && !c.text.substring(0, sel.baseOffset.clamp(0, c.text.length)).contains('\n')) {
      if (keys.isAltPressed) {
        _move(i, -1);
        return KeyEventResult.handled;
      }
      final prev = _visibleNeighbour(i, -1);
      if (prev != null) {
        editBlock(prev);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowDown && sel.isCollapsed && !c.text.substring(sel.baseOffset.clamp(0, c.text.length)).contains('\n')) {
      if (keys.isAltPressed) {
        _move(i, 1);
        return KeyEventResult.handled;
      }
      final next = _visibleNeighbour(i, 1);
      if (next != null) {
        editBlock(next, at: 0);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  String? _visibleNeighbour(int i, int dir) {
    final hidden = _hiddenIds();
    for (var j = i + dir; j >= 0 && j < _blocks.length; j += dir) {
      final b = _blocks[j];
      if (hidden.contains(b.id)) continue;
      if (_isTextLike(b.type)) return b.id;
    }
    return null;
  }

  static bool _isTextLike(LcBlockType t) => switch (t) {
    LcBlockType.text || LcBlockType.heading || LcBlockType.callout || LcBlockType.quote || LcBlockType.code || LcBlockType.math => true,
    _ => false,
  };

  void _replaceSelection(TextEditingController c, String insert) {
    final sel = c.selection;
    final start = sel.start < 0 ? c.text.length : sel.start;
    final end = sel.end < 0 ? c.text.length : sel.end;
    c.value = TextEditingValue(
      text: c.text.replaceRange(start, end, insert),
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
  }

  void _split(int i, TextEditingController c) {
    final block = _blocks[i];
    final at = c.selection.baseOffset.clamp(0, c.text.length);
    final before = c.text.substring(0, at);
    final after = c.text.substring(at);
    // Enter on an empty indented block outdents it (like outliners); an
    // empty bullet at the left edge ends the list.
    if (before.isEmpty && after.isEmpty && block.indent > 0) {
      _indent(i, -1);
      return;
    }
    if (before.isEmpty && after.isEmpty && block.bullet) {
      replaceBlock(block.copyWith(style: ''));
      return;
    }
    final next = [..._blocks];
    next[i] = block.copyWith(text: before);
    // Enter at the end of a callout or quote continues with normal text;
    // in the middle it splits the callout in two.
    final keep = (block.type == LcBlockType.callout || block.type == LcBlockType.quote) && after.isNotEmpty;
    final created = LcBlock.create(
      type: keep ? block.type : LcBlockType.text,
      text: after,
      indent: block.indent,
      style: keep && block.type == LcBlockType.callout ? block.style : (block.bullet ? block.style : ''),
    );
    next.insert(i + 1, created);
    _text[block.id]?.value = TextEditingValue(
      text: before,
      selection: TextSelection.collapsed(offset: before.length),
    );
    _emit(next);
    editBlock(created.id, at: 0);
  }

  void _merge(int i) {
    final block = _blocks[i];
    var j = i - 1;
    while (j >= 0 && !_isTextLike(_blocks[j].type)) {
      j--;
    }
    final next = [..._blocks];
    if (j < 0) return;
    final prev = _blocks[j];
    if (block.text.isEmpty) {
      next.removeAt(i);
      _emit(next);
      editBlock(prev.id);
      return;
    }
    if (prev.type == LcBlockType.code || prev.type == LcBlockType.math) return;
    final joinAt = prev.text.length;
    next[j] = prev.copyWith(text: prev.text + block.text);
    next.removeAt(i);
    _text[prev.id]?.text = prev.text + block.text;
    _emit(next);
    editBlock(prev.id, at: joinAt);
  }

  /// Indents a block and its children together.
  void _indent(int i, int delta) {
    final block = _blocks[i];
    final target = block.indent + delta;
    if (target < 0 || target > 8) return;
    if (delta > 0 && (i == 0 || _blocks[i - 1].indent < block.indent)) return;
    final next = [..._blocks];
    next[i] = block.copyWith(indent: target);
    for (var j = i + 1; j < next.length && _blocks[j].indent > block.indent; j++) {
      next[j] = next[j].copyWith(indent: (next[j].indent + delta).clamp(0, 8));
    }
    _emit(next);
  }

  /// Moves a block (with its children) up or down past its neighbour.
  void _move(int i, int dir) {
    final end = _subtreeEnd(i);
    final group = _blocks.sublist(i, end);
    final rest = [..._blocks]..removeRange(i, end);
    int at;
    if (dir < 0) {
      if (i == 0) return;
      at = i - 1;
      while (at > 0 && rest[at].indent > group.first.indent) {
        at--;
      }
    } else {
      if (end >= _blocks.length) return;
      at = i + 1;
      while (at < rest.length && rest[at].indent > group.first.indent) {
        at++;
      }
      at = at.clamp(0, rest.length);
    }
    rest.insertAll(at.clamp(0, rest.length), group);
    _emit(rest);
    editBlock(group.first.id);
  }

  int _subtreeEnd(int i) {
    var end = i + 1;
    while (end < _blocks.length && _blocks[end].indent > _blocks[i].indent) {
      end++;
    }
    return end;
  }

  Set<String> _hiddenIds() {
    final hidden = <String>{};
    int? under;
    for (final b in _blocks) {
      if (under != null && b.indent > under) {
        hidden.add(b.id);
        continue;
      }
      under = b.collapsed ? b.indent : null;
    }
    return hidden;
  }

  bool _hasChildren(int i) => i + 1 < _blocks.length && _blocks[i + 1].indent > _blocks[i].indent;

  void _toggleCollapse(int i) {
    final next = [..._blocks];
    next[i] = next[i].copyWith(collapsed: !next[i].collapsed);
    _emit(next);
  }

  /// Moves on from a block: into the text block right below it, or a new
  /// empty one when the next block isn't plain writing.
  void exitAfter(String id) {
    final i = _blocks.indexWhere((b) => b.id == id);
    if (i < 0) return;
    final hidden = _hiddenIds();
    var j = i + 1;
    while (j < _blocks.length && hidden.contains(_blocks[j].id)) {
      j++;
    }
    if (j < _blocks.length && const {LcBlockType.text, LcBlockType.heading, LcBlockType.callout, LcBlockType.quote}.contains(_blocks[j].type)) {
      editBlock(_blocks[j].id, at: 0);
      return;
    }
    final b = LcBlock.create(indent: _blocks[i].indent);
    _emit([..._blocks]..insert(j, b));
    editBlock(b.id);
  }

  /// Tidies a code block (Shift+Alt+F).
  void beautify(LcBlock block) {
    final t = LcText.read(context);
    final tidy = lcBeautify(block.text, block.style);
    if (tidy == block.text) {
      lcSay(context, t('Code is already tidy'));
      return;
    }
    final c = _text[block.id];
    if (c != null) {
      c.value = TextEditingValue(
        text: tidy,
        selection: TextSelection.collapsed(offset: tidy.length),
      );
    }
    replaceBlock(block.copyWith(text: tidy));
    lcSay(context, t('Code tidied'));
  }

  void replaceBlock(LcBlock block) {
    final i = _blocks.indexWhere((b) => b.id == block.id);
    if (i < 0) return;
    final next = [..._blocks]..[i] = block;
    _emit(next);
  }

  void deleteBlock(String id) {
    final next = _blocks.where((b) => b.id != id).toList();
    _emit(next.isEmpty ? [LcBlock.create()] : next);
  }

  Future<void> _pasteImage() async {
    if (widget.readOnly || !lcDesktop) return;
    try {
      final text = await Clipboard.getData('text/plain');
      if ((text?.text ?? '').isNotEmpty) return;
      final Uint8List? bytes = await Pasteboard.image;
      if (bytes == null || bytes.isEmpty) return;
      final ref = await widget.controller.addFile('pasted-${DateTime.now().millisecondsSinceEpoch}.png', bytes);
      insert(LcBlock.create(type: LcBlockType.image, file: ref));
    } catch (_) {
      // Nothing usable on the clipboard.
    }
  }

  // ---------------------------------------------------------------------
  // Suggestions: [[links]], #tags and /commands
  // ---------------------------------------------------------------------

  List<_Suggestion> _suggestions(LcBlock block, TextEditingController c) {
    if (_suggestIndex < -100 || !c.selection.isValid) return const [];
    final at = c.selection.baseOffset.clamp(0, c.text.length);
    final before = c.text.substring(0, at);
    final t = LcText.read(context);
    final link = RegExp(r'\[\[([^\[\]\n]*)$').firstMatch(before);
    if (link != null) {
      final q = link[1]!;
      final terms = queryTerms(q);
      final matches = widget.pageTitles.where((title) => terms.isEmpty || matchesTerms(normalize(title), terms)).take(7).toList();
      void put(String title) {
        final start = at - q.length;
        final rest = c.text.substring(at);
        final closes = rest.startsWith(']]');
        final text = c.text.substring(0, start) + title + (closes ? '' : ']]') + rest;
        c.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: start + title.length + 2),
        );
      }

      return [
        for (final title in matches) _Suggestion(LcIcons.notes, title, () => put(title)),
        if (q.trim().isNotEmpty && !matches.any((m) => normalize(m) == normalize(q.trim()))) _Suggestion(LcIcons.add, t('New page "{q}"', {'q': q.trim()}), () => put(q.trim())),
      ];
    }
    final tag = RegExp(r'(?:^|\s)#([\p{L}\p{N}_\-]*)$', unicode: true).firstMatch(before);
    if (tag != null && block.type != LcBlockType.code) {
      final q = tag[1]!;
      final terms = queryTerms(q);
      return [
        for (final name in widget.tags.where((n) => terms.isEmpty || matchesTerms(normalize(n), terms)).where((n) => n != q).take(6))
          _Suggestion(LcIcons.tag, '#$name', () {
            final start = at - q.length;
            final tagText = name.contains(' ') ? '[[$name]]' : name;
            c.value = TextEditingValue(
              text: c.text.replaceRange(start, at, '$tagText '),
              selection: TextSelection.collapsed(offset: start + tagText.length + 1),
            );
          }),
      ];
    }
    if (block.type == LcBlockType.text && c.text.startsWith('/') && !c.text.contains('\n') && c.text.length <= 40) {
      final terms = queryTerms(c.text.substring(1));
      return [
        for (final cmd in _commands(t))
          if (terms.isEmpty || matchesTerms(normalize('${cmd.$2} ${cmd.$4} ${cmd.$5}'), terms))
            _Suggestion(cmd.$1, cmd.$2, () {
              c.text = '';
              cmd.$3(block);
            }, group: cmd.$5),
      ];
    }
    return const [];
  }

  /// Everything `/` offers: (icon, label, action, keywords, group).
  List<(IconData, String, void Function(LcBlock), String, String)> _commands(LcText t) {
    final text = t('Text'), blocks = t('Blocks'), files = t('Files');
    final pick = widget.onInsertFile;
    return [
      (Icons.notes_rounded, t('Paragraph'), (b) => _turnInto(b, LcBlockType.text), 'paragraph text plain p', text),
      (Icons.looks_one_outlined, t('Heading 1'), (b) => _turnInto(b, LcBlockType.heading, style: '1'), 'heading h1 title', text),
      (Icons.looks_two_outlined, t('Heading 2'), (b) => _turnInto(b, LcBlockType.heading, style: '2'), 'heading h2 subtitle', text),
      (Icons.looks_3_outlined, t('Heading 3'), (b) => _turnInto(b, LcBlockType.heading, style: '3'), 'heading h3', text),
      (Icons.format_list_bulleted_rounded, t('Bullet list'), (b) => _turnInto(b, LcBlockType.text, style: 'bullet'), 'bullet list point ul', text),
      (Icons.format_list_numbered_rounded, t('Numbered list'), (b) => _turnInto(b, LcBlockType.text, style: 'number'), 'numbered list ordered ol 1.', text),
      (Icons.format_quote_rounded, t('Quote'), (b) => _turnInto(b, LcBlockType.quote), 'quote citation', text),
      (LcIcons.info, t('Callout'), (b) => _turnInto(b, LcBlockType.callout, style: 'note'), 'callout note box', text),
      (LcIcons.book, t('Definition'), (b) => _turnInto(b, LcBlockType.callout, style: 'definition'), 'definition callout', text),
      (Icons.lightbulb_outline_rounded, t('Example'), (b) => _turnInto(b, LcBlockType.callout, style: 'example'), 'example callout', text),
      (LcIcons.code, t('Code'), (b) => _turnInto(b, LcBlockType.code, style: 'python'), 'code snippet program', blocks),
      (LcIcons.equation, t('Equation'), (b) => _turnInto(b, LcBlockType.math), 'math equation latex formula', blocks),
      (
        Icons.table_chart_outlined,
        t('Table'),
        (b) {
          replaceBlock(b.copyWith(type: LcBlockType.table, text: LcTable.blank().toMarkdown(), style: ''));
        },
        'table grid rows columns',
        blocks,
      ),
      (
        Icons.horizontal_rule_rounded,
        t('Divider'),
        (b) {
          replaceBlock(b.copyWith(type: LcBlockType.divider, text: '', style: ''));
          exitAfter(b.id);
        },
        'divider line separator hr',
        blocks,
      ),
      if (pick != null) ...[
        (LcIcons.image, t('Image'), (b) => pick('image', b.id), 'image picture photo screenshot png jpg import', files),
        (Icons.chrome_reader_mode_outlined, t('PDF · preview in the page'), (b) => pick('pdf-preview', b.id), 'pdf document preview read import', files),
        (LcIcons.pdf, t('PDF · as a file'), (b) => pick('pdf-file', b.id), 'pdf document file attach import', files),
        (LcIcons.attachment, t('File'), (b) => pick('file', b.id), 'file attach attachment import upload document', files),
      ],
      for (final plugin in widget.plugins)
        for (final cmd in plugin.commands(t))
          (
            cmd.icon,
            cmd.label,
            (b) {
              final made = cmd.create();
              replaceBlock(made.copyWith(indent: b.indent).withId(b.id));
              editBlock(b.id);
            },
            '${normalize(cmd.keywords)} ${normalize(plugin.name)} plugin',
            t('Plugin · {n}', {'n': plugin.name}),
          ),
    ];
  }

  final _suggestScroll = ScrollController();

  void _turnInto(LcBlock b, LcBlockType type, {String style = ''}) {
    replaceBlock(b.copyWith(type: type, text: '', style: style));
    editBlock(b.id);
  }

  // ---------------------------------------------------------------------
  // Building
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final dir = widget.page.rtl ? TextDirection.rtl : TextDirection.ltr;
    final hidden = _hiddenIds();
    final items = <Widget>[];
    for (var i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      if (hidden.contains(b.id)) continue;
      items.add(KeyedSubtree(key: ValueKey(b.id), child: _blockRow(context, i, b)));
    }
    return Directionality(
      textDirection: dir,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...items,
          if (!widget.readOnly)
            // Click below the last block to continue writing.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final last = _blocks.lastOrNull;
                if (last != null && last.type == LcBlockType.text && last.text.isEmpty) {
                  editBlock(last.id);
                } else {
                  final b = LcBlock.create();
                  _emit([..._blocks, b]);
                  editBlock(b.id);
                }
              },
              child: const SizedBox(height: 120),
            ),
        ],
      ),
    );
  }

  /// A numbered item's number: 1 + the numbered items right above it at the
  /// same indent (deeper items in between don't break the count).
  int _number(int i) {
    final indent = _blocks[i].indent;
    var n = 1;
    for (var k = i - 1; k >= 0; k--) {
      final x = _blocks[k];
      if (x.indent > indent) continue;
      if (x.indent < indent || !x.numbered) break;
      n++;
    }
    return n;
  }

  Widget _blockRow(BuildContext context, int i, LcBlock b) {
    final p = context.palette;
    final editing = _editing == b.id && !widget.readOnly;
    final children = _hasChildren(i);
    final bullet = b.bullet;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: b.indent * 26.0, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 26,
            height: 30,
            child: bullet || children
                ? Tooltip(
                    message: children ? (b.collapsed ? 'Expand' : 'Collapse') : '',
                    child: InkResponse(
                      radius: 14,
                      onTap: children ? () => _toggleCollapse(i) : null,
                      child: Center(
                        child: children
                            ? Icon(
                                b.collapsed ? (Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded) : LcIcons.chevronDown,
                                size: 18,
                                color: p.mute,
                              )
                            : b.numbered
                            ? Text(
                                '${_number(i)}.',
                                style: TextStyle(color: p.mute, fontWeight: FontWeight.w700, fontSize: 14.5),
                              )
                            : Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(color: p.mute, shape: BoxShape.circle),
                              ),
                      ),
                    ),
                  )
                : null,
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_content(context, b, editing), if (editing) _suggestionList(context, b)]),
          ),
          if (!widget.readOnly)
            SizedBox(
              width: 32,
              child: AnimatedOpacity(
                duration: K.press,
                opacity: editing ? 1 : .0,
                child: IgnorePointer(
                  ignoring: !editing,
                  child: _BlockMenu(block: b, onAction: (a) => _blockAction(i, b, a)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _blockAction(int i, LcBlock b, _MenuAction a) {
    switch (a) {
      case _MenuAction.up:
        _move(i, -1);
      case _MenuAction.down:
        _move(i, 1);
      case _MenuAction.indent:
        _indent(i, 1);
      case _MenuAction.outdent:
        _indent(i, -1);
      case _MenuAction.text:
        replaceBlock(b.copyWith(type: LcBlockType.text, style: ''));
      case _MenuAction.heading:
        replaceBlock(b.copyWith(type: LcBlockType.heading, style: '2'));
      case _MenuAction.h1:
        replaceBlock(b.copyWith(type: LcBlockType.heading, style: '1'));
      case _MenuAction.h3:
        replaceBlock(b.copyWith(type: LcBlockType.heading, style: '3'));
      case _MenuAction.bullet:
        replaceBlock(b.copyWith(type: LcBlockType.text, style: b.bullet ? '' : 'bullet'));
      case _MenuAction.callout:
        replaceBlock(b.copyWith(type: LcBlockType.callout, style: 'note'));
      case _MenuAction.card:
        widget.onAction?.call(b, '', LcBlockAction.card);
      case _MenuAction.lens:
        widget.onAction?.call(b, '', LcBlockAction.lens);
      case _MenuAction.question:
        widget.onAction?.call(b, lcPlain(b.text), LcBlockAction.question);
      case _MenuAction.delete:
        deleteBlock(b.id);
    }
  }

  Widget _suggestionList(BuildContext context, LcBlock b) {
    final c = _text[b.id];
    if (c == null) return const SizedBox.shrink();
    final list = _suggestions(b, c);
    if (list.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    const rowH = 36.0, headH = 26.0;
    // Where each row starts, to keep the selected one in view.
    final tops = <double>[];
    var y = 0.0;
    final rows = <Widget>[];
    for (var k = 0; k < list.length; k++) {
      final s = list[k];
      if (s.group.isNotEmpty && (k == 0 || list[k - 1].group != s.group)) {
        rows.add(
          SizedBox(
            height: headH,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(K.s14, 8, K.s14, 0),
              child: Text(
                s.group.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.mute, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .6),
              ),
            ),
          ),
        );
        y += headH;
      }
      tops.add(y);
      rows.add(
        InkWell(
          onTap: s.apply,
          child: Container(
            height: rowH,
            color: k == _suggestIndex ? p.field : null,
            padding: const EdgeInsets.symmetric(horizontal: K.s14),
            child: Row(
              children: [
                Icon(s.icon, size: 18, color: k == _suggestIndex ? p.ink : p.mute),
                const SizedBox(width: K.s12),
                Expanded(
                  child: Text(
                    s.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.ink, fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      y += rowH;
    }
    const maxH = 330.0;
    if (_suggestIndex >= 0 && _suggestIndex < tops.length) {
      final top = tops[_suggestIndex];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_suggestScroll.hasClients) return;
        final at = _suggestScroll.offset;
        // Keep the group heading in view with the first item.
        final want = _suggestIndex == 0 ? 0.0 : top;
        if (want < at) {
          _suggestScroll.jumpTo(want);
        } else if (top + rowH > at + maxH - 12) {
          _suggestScroll.jumpTo((top + rowH - maxH + 12).clamp(0, _suggestScroll.position.maxScrollExtent));
        }
      });
    }
    return Container(
      margin: const EdgeInsets.only(top: K.s6, bottom: K.s6),
      constraints: const BoxConstraints(maxWidth: 420, maxHeight: maxH),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(K.rInput), boxShadow: K.shadow(p)),
      clipBehavior: Clip.antiAlias,
      child: Scrollbar(
        controller: _suggestScroll,
        thumbVisibility: y > maxH,
        child: SingleChildScrollView(
          controller: _suggestScroll,
          padding: const EdgeInsets.symmetric(vertical: K.s6),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      ),
    );
  }

  TextStyle _style(BuildContext context, LcBlock b) {
    final p = context.palette;
    return switch (b.type) {
      LcBlockType.heading => TextStyle(
        fontSize: switch (b.level) {
          1 => 26.0,
          2 => 21.0,
          _ => 18.0,
        },
        fontWeight: FontWeight.w800,
        height: 1.3,
        color: p.ink,
      ),
      LcBlockType.quote => TextStyle(fontSize: 16, height: 1.5, fontStyle: FontStyle.italic, color: p.mute),
      _ => TextStyle(fontSize: 16, height: 1.5, color: p.ink),
    };
  }

  Widget _field(BuildContext context, LcBlock b, {TextStyle? style, TextDirection? direction, String hint = '', bool mono = false}) {
    final p = context.palette;
    return TextField(
      controller: _ctl(b),
      focusNode: _node(b),
      maxLines: null,
      style: style ?? _style(context, b),
      textDirection: direction,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        isDense: true,
        filled: mono,
        fillColor: p.field,
        hintText: hint,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: mono ? const EdgeInsets.all(K.s14) : const EdgeInsets.symmetric(vertical: 4),
      ),
      contextMenuBuilder: (context, state) {
        final value = state.textEditingValue;
        final selected = value.selection.isValid && !value.selection.isCollapsed ? value.selection.textInside(value.text) : '';
        final t = LcText.read(context);
        final items = [
          ...state.contextMenuButtonItems,
          if (selected.trim().isNotEmpty && widget.onAction != null) ...[
            ContextMenuButtonItem(
              label: t('Highlight'),
              onPressed: () {
                ContextMenuController.removeAny();
                widget.onAction!(b, selected, LcBlockAction.highlight);
              },
            ),
            if (LcFeatures.cards)
              ContextMenuButtonItem(
                label: t('Make card'),
                onPressed: () {
                  ContextMenuController.removeAny();
                  widget.onAction!(b, selected, LcBlockAction.card);
                },
              ),
            ContextMenuButtonItem(
              label: t('Link page'),
              onPressed: () {
                ContextMenuController.removeAny();
                final c = _text[b.id]!;
                final s = c.selection;
                c.value = TextEditingValue(
                  text: c.text.replaceRange(s.start, s.end, '[[$selected]]'),
                  selection: TextSelection.collapsed(offset: s.start + selected.length + 4),
                );
              },
            ),
            ContextMenuButtonItem(
              label: t('Ask a question'),
              onPressed: () {
                ContextMenuController.removeAny();
                widget.onAction!(b, selected, LcBlockAction.question);
              },
            ),
          ],
        ];
        return AdaptiveTextSelectionToolbar.buttonItems(anchors: state.contextMenuAnchors, buttonItems: items);
      },
    );
  }

  Widget _view(BuildContext context, LcBlock b, {TextStyle? style}) {
    final hl = widget.doc.highlights.where((h) => h.block == b.id).toList();
    final empty = b.text.isEmpty;
    final p = context.palette;
    final view = empty
        ? Text(widget.readOnly ? '' : ' ', style: (style ?? _style(context, b)).copyWith(color: p.mute))
        : LcRichText(b.text, style: style ?? _style(context, b), onLink: widget.onLink, onTag: widget.onTag, highlights: hl, onHighlightTap: widget.onHighlightTap);
    if (widget.readOnly) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: view);
    }
    // Touch still taps in; the mouse can also drag-select straight away.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => editBlock(b.id),
      child: _pressable(b.id, Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: view)),
    );
  }

  Widget _content(BuildContext context, LcBlock b, bool editing) {
    final p = context.palette;
    final t = LcText.of(context);
    switch (b.type) {
      case LcBlockType.text:
      case LcBlockType.heading:
      case LcBlockType.quote:
        final inner = editing ? _field(context, b, hint: b.type == LcBlockType.heading ? t('Heading') : t('Type, [[ to link, / for blocks')) : _view(context, b);
        if (b.type != LcBlockType.quote) return inner;
        return Container(
          padding: const EdgeInsetsDirectional.only(start: K.s14),
          decoration: BoxDecoration(
            border: BorderDirectional(start: BorderSide(color: p.line, width: 3)),
          ),
          child: inner,
        );
      case LcBlockType.callout:
        final g = switch (b.style) {
          'warning' => p.warning,
          'question' => p.gradients[2],
          'example' => p.success,
          'definition' => p.gradients[3],
          _ => p.gradients[1],
        };
        final icon = switch (b.style) {
          'warning' => LcIcons.warning,
          'question' => LcIcons.quiz,
          'example' => Icons.lightbulb_outline_rounded,
          'definition' => LcIcons.book,
          _ => LcIcons.info,
        };
        // The tint sits on the page (bg or a surface card); the heading and
        // icon are checked against the tinted colour itself.
        final tint = g[0].withAlpha(p.isDark ? 40 : 55);
        final strong = p.readableOn(p.readableOn(g[1], Color.alphaBlend(tint, p.bg)), Color.alphaBlend(tint, p.surface));
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(K.s12, K.s12, K.s12, K.s12),
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(K.rInput),
            border: BorderDirectional(start: BorderSide(color: strong, width: 4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: strong),
                  const SizedBox(width: K.s6),
                  Text(
                    lcCalloutName(b.style, arabic: widget.page.rtl),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: strong),
                  ),
                  if (editing) ...[
                    const Spacer(),
                    _StylePicker(
                      value: b.style,
                      options: [for (final k in lcCalloutKinds) (k, lcCalloutName(k, arabic: widget.page.rtl))],
                      onPick: (s) => replaceBlock(b.copyWith(style: s)),
                    ),
                  ],
                ],
              ),
              editing ? _field(context, b, hint: t('Write…')) : _view(context, b),
            ],
          ),
        );
      case LcBlockType.code:
        final mono = TextStyle(fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas', 'Cascadia Mono', 'Courier New'], fontSize: 14, height: 1.45, color: p.ink);
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(K.s14, K.s6, K.s6, 0),
                  child: Row(
                    children: [
                      if (widget.readOnly)
                        Text(
                          b.style.isEmpty ? 'code' : b.style,
                          style: TextStyle(fontSize: 12, color: p.mute, fontWeight: FontWeight.w700),
                        ),
                      const Spacer(),
                      if (!widget.readOnly) ...[
                        _LangPicker(
                          value: b.style,
                          onPick: (s) => replaceBlock(b.copyWith(style: s)),
                        ),
                        IconButton(
                          tooltip: t('Beautify code (Shift+Alt+F)'),
                          iconSize: 18,
                          icon: Icon(Icons.auto_fix_high_rounded, color: p.mute),
                          onPressed: () => beautify(b),
                        ),
                      ],
                      IconButton(
                        tooltip: t('Copy code'),
                        iconSize: 18,
                        icon: Icon(LcIcons.duplicate, color: p.mute),
                        onPressed: () => Clipboard.setData(ClipboardData(text: b.text)),
                      ),
                    ],
                  ),
                ),
                if (editing)
                  _field(context, b, style: mono, direction: TextDirection.ltr, hint: t('Code'), mono: true)
                else
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.readOnly ? null : () => editBlock(b.id),
                    child: HScroll(
                      padding: const EdgeInsets.fromLTRB(K.s14, K.s6, K.s14, K.s14),
                      child: SelectableText.rich(lcCodeSpan(b.text.isEmpty ? ' ' : b.text, b.style, p, mono), onTap: widget.readOnly ? null : () => editBlock(b.id)),
                    ),
                  ),
              ],
            ),
          ),
        );
      case LcBlockType.math:
        final preview = Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: HScroll(
              child: Math.tex(
                b.text.isEmpty ? r'\square' : b.text,
                mathStyle: MathStyle.display,
                textStyle: TextStyle(fontSize: 20, color: p.ink),
                onErrorFallback: (e) => Text(e.message, style: TextStyle(color: p.error[1], fontSize: 13)),
              ),
            ),
          ),
        );
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(vertical: K.s12),
          child: editing
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _field(
                      context,
                      b,
                      direction: TextDirection.ltr,
                      mono: true,
                      hint: r'LaTeX, e.g. \int_0^1 x^2\,dx',
                      style: TextStyle(fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas'], fontSize: 14, color: p.ink),
                    ),
                    const SizedBox(height: K.s12),
                    preview,
                  ],
                )
              : GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.readOnly ? null : () => editBlock(b.id), child: preview),
        );
      case LcBlockType.image:
        return _ImageBlock(
          block: b,
          page: widget.page,
          controller: widget.controller,
          readOnly: widget.readOnly,
          onCaption: (c) => replaceBlock(b.copyWith(caption: c)),
          onFields: (m) => replaceBlock(b.copyWith(fields: {...b.fields, ...m})),
          onDelete: () => deleteBlock(b.id),
          onOcclusion: widget.onAction == null || !LcFeatures.cards ? null : () => widget.onAction!(b, '', LcBlockAction.card),
        );
      case LcBlockType.file:
        return _FileBlock(
          block: b,
          controller: widget.controller,
          readOnly: widget.readOnly,
          onDelete: () => deleteBlock(b.id),
          onFields: (m) => replaceBlock(b.copyWith(fields: {...b.fields, ...m})),
        );
      case LcBlockType.table:
        return LcTableBlock(block: b, readOnly: widget.readOnly, onChanged: replaceBlock, onLink: widget.onLink, onTag: widget.onTag, onDelete: () => deleteBlock(b.id), onExit: () => exitAfter(b.id));
      case LcBlockType.divider:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.readOnly ? null : () => editBlock(b.id),
          child: Focus(
            focusNode: _node(b),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Container(height: 1.5, color: _editing == b.id ? p.gradients[1][1] : p.line),
            ),
          ),
        );
      case LcBlockType.cer:
        return _CerBlock(block: b, readOnly: widget.readOnly, onChanged: replaceBlock, onLink: widget.onLink, autofocus: _editing == b.id, onExit: () => exitAfter(b.id));
      case LcBlockType.plugin:
        final plugin = lcPluginById(b.style, widget.controller.workspace);
        final ctx = LcPluginBlockContext(
          block: b,
          page: widget.page,
          controller: widget.controller,
          readOnly: widget.readOnly,
          onChanged: replaceBlock,
          onExit: () => exitAfter(b.id),
          onDelete: () => deleteBlock(b.id),
          autofocus: _editing == b.id,
          onQuestion: widget.onAction == null ? null : (text) => widget.onAction!(b, text, LcBlockAction.question),
        );
        final built = plugin?.block(context, ctx);
        if (built != null) return built;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: K.s6),
          padding: const EdgeInsets.all(K.s14),
          decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
          child: Text(t('A "{id}" plugin block (plugin not installed).', {'id': b.style}), style: TextStyle(color: p.mute)),
        );
      case LcBlockType.feynman:
        return LcFeynmanBlock(
          block: b,
          readOnly: widget.readOnly,
          onChanged: replaceBlock,
          onUnclear: (text) => widget.onAction?.call(b, text, LcBlockAction.question),
          jargon: widget.pageTitles,
          autofocus: _editing == b.id,
          onExit: () => exitAfter(b.id),
        );
    }
  }
}

class _Suggestion {
  const _Suggestion(this.icon, this.label, this.apply, {this.group = ''});
  final IconData icon;
  final String label;
  final VoidCallback apply;

  /// A heading shown above the first item of each group.
  final String group;
}

enum _MenuAction { up, down, indent, outdent, text, heading, h1, h3, bullet, callout, card, lens, question, delete }

class _BlockMenu extends StatelessWidget {
  const _BlockMenu({required this.block, required this.onAction});
  final LcBlock block;
  final ValueChanged<_MenuAction> onAction;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    PopupMenuItem<_MenuAction> item(_MenuAction a, IconData icon, String label, {bool danger = false}) => PopupMenuItem(
      value: a,
      child: Row(
        children: [
          Icon(icon, size: 18, color: danger ? p.error[1] : p.mute),
          const SizedBox(width: K.s12),
          Text(label, style: TextStyle(color: danger ? p.error[1] : p.ink)),
        ],
      ),
    );
    return PopupMenuButton<_MenuAction>(
      tooltip: t('Block actions'),
      icon: Icon(LcIcons.more, size: 18, color: p.mute),
      padding: EdgeInsets.zero,
      color: p.surface,
      onSelected: onAction,
      itemBuilder: (_) => [
        if (LcFeatures.cards) item(_MenuAction.card, LcIcons.flashcards, t('Make card')),
        item(_MenuAction.lens, Icons.psychology_alt_outlined, t('Question lens')),
        item(_MenuAction.question, LcIcons.quiz, t('Add to open questions')),
        item(_MenuAction.up, Icons.arrow_upward_rounded, t('Move up')),
        item(_MenuAction.down, Icons.arrow_downward_rounded, t('Move down')),
        item(_MenuAction.indent, Icons.format_indent_increase_rounded, t('Indent')),
        item(_MenuAction.outdent, Icons.format_indent_decrease_rounded, t('Outdent')),
        if (block.type != LcBlockType.text) item(_MenuAction.text, Icons.notes_rounded, t('Turn into text')),
        if (block.type == LcBlockType.text || block.type == LcBlockType.heading) ...[
          item(_MenuAction.h1, Icons.looks_one_outlined, t('Heading 1')),
          item(_MenuAction.heading, Icons.looks_two_outlined, t('Heading 2')),
          item(_MenuAction.h3, Icons.looks_3_outlined, t('Heading 3')),
        ],
        if (block.type == LcBlockType.text) ...[
          item(_MenuAction.bullet, Icons.format_list_bulleted_rounded, block.bullet ? t('Remove bullet') : t('Make bullet')),
          item(_MenuAction.callout, LcIcons.info, t('Turn into callout')),
        ],
        item(_MenuAction.delete, LcIcons.delete, t('Delete block'), danger: true),
      ],
    );
  }
}

class _StylePicker extends StatelessWidget {
  const _StylePicker({required this.value, required this.options, required this.onPick});
  final String value;
  final List<(String, String)> options;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = options.where((o) => o.$1 == value).firstOrNull?.$2 ?? value;
    return PopupMenuButton<String>(
      tooltip: label,
      color: p.surface,
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem(
            value: o.$1,
            child: Text(o.$2, style: TextStyle(color: p.ink)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: K.s6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, color: p.mute, fontWeight: FontWeight.w700),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: p.mute, size: 18),
          ],
        ),
      ),
    );
  }
}

/// Code language: a searchable, compact list (5 rows, scrolls).
class _LangPicker extends StatefulWidget {
  const _LangPicker({required this.value, required this.onPick});
  final String value;
  final ValueChanged<String> onPick;
  @override
  State<_LangPicker> createState() => _LangPickerState();
}

class _LangPickerState extends State<_LangPicker> {
  final _menu = MenuController();
  final _query = TextEditingController();
  int _index = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<String> get _matches {
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) return lcAllCodeLanguages;
    final starts = lcAllCodeLanguages.where((l) => l.startsWith(q));
    final contains = lcAllCodeLanguages.where((l) => !l.startsWith(q) && l.contains(q));
    return [...starts, ...contains];
  }

  void _pick(String l) {
    _menu.close();
    widget.onPick(l);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final label = widget.value.isEmpty ? 'plaintext' : widget.value;
    return MenuAnchor(
      controller: _menu,
      style: MenuStyle(backgroundColor: WidgetStatePropertyAll(p.surface), padding: const WidgetStatePropertyAll(EdgeInsets.all(K.s6))),
      onOpen: () => setState(() {
        _query.clear();
        _index = 0;
      }),
      menuChildren: [
        SizedBox(
          width: 230,
          child: StatefulBuilder(
            builder: (context, refresh) {
              final list = _matches;
              if (_index >= list.length) _index = 0;
              const row = 34.0;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () => refresh(() => _index = (_index + 1).clamp(0, list.length - 1)),
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () => refresh(() => _index = (_index - 1).clamp(0, list.length - 1)),
                      const SingleActivator(LogicalKeyboardKey.escape): _menu.close,
                    },
                    child: TextField(
                      controller: _query,
                      autofocus: true,
                      style: TextStyle(fontSize: 14, color: p.ink),
                      decoration: InputDecoration(isDense: true, hintText: t('Search languages'), prefixIcon: const Icon(LcIcons.search, size: 18)),
                      onChanged: (_) => refresh(() => _index = 0),
                      onSubmitted: (_) {
                        if (list.isNotEmpty) _pick(list[_index]);
                      },
                    ),
                  ),
                  const SizedBox(height: K.s6),
                  SizedBox(
                    height: row * 5,
                    child: list.isEmpty
                        ? Center(
                            child: Text(t('No match'), style: TextStyle(color: p.mute, fontSize: 13)),
                          )
                        : ListView.builder(
                            itemExtent: row,
                            itemCount: list.length,
                            itemBuilder: (context, i) {
                              final l = list[i];
                              final selected = l == label;
                              return Material(
                                color: i == _index ? p.field : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => _pick(l),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: K.s12),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            l,
                                            style: TextStyle(fontSize: 13.5, color: p.ink, fontWeight: selected ? FontWeight.w800 : FontWeight.w500),
                                          ),
                                        ),
                                        if (selected) Icon(Icons.check_rounded, size: 16, color: p.ink),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
      builder: (context, controller, _) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
        child: Tooltip(
          message: t('Code language'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: K.s6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: p.mute, fontWeight: FontWeight.w700),
                ),
                Icon(Icons.arrow_drop_down_rounded, color: p.mute, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-size image viewer: zoom and pan; closes with ✕, Esc or a tap outside.
Future<void> lcImagePreview(BuildContext context, Uint8List bytes, {String caption = '', String? path}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close',
  barrierColor: Colors.black.withAlpha(225),
  transitionDuration: const Duration(milliseconds: 160),
  pageBuilder: (context, _, _) => _ImagePreview(bytes: bytes, caption: caption, path: path),
  transitionBuilder: (context, a, _, child) => FadeTransition(opacity: a, child: child),
);

/// Full-size image: wheel or the buttons zoom, drag pans, Esc or × closes.
class _ImagePreview extends StatefulWidget {
  const _ImagePreview({required this.bytes, required this.caption, this.path});
  final Uint8List bytes;
  final String caption;
  final String? path;
  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  final _view = TransformationController();
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    _view.addListener(() {
      final s = _view.value.getMaxScaleOnAxis();
      if ((s - _scale).abs() > .001 && mounted) setState(() => _scale = s);
    });
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _zoom(double to, Size box) {
    final s = to.clamp(.25, 8.0);
    final c = Offset(box.width / 2, box.height / 2);
    _view.value = Matrix4.identity()
      ..translateByDouble(c.dx * (1 - s), c.dy * (1 - s), 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context).pop();
    Widget round(IconData icon, String tip, VoidCallback onTap) => Tooltip(
      message: tip,
      child: Material(
        color: Colors.white.withAlpha(36),
        shape: const CircleBorder(),
        child: IconButton(
          icon: Icon(icon, color: Colors.white),
          onPressed: onTap,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): close,
            const SingleActivator(LogicalKeyboardKey.equal, control: true): () => _zoom(_scale * 1.25, size),
            const SingleActivator(LogicalKeyboardKey.minus, control: true): () => _zoom(_scale / 1.25, size),
            const SingleActivator(LogicalKeyboardKey.digit0, control: true): () => _zoom(1, size),
          },
          child: Focus(
            autofocus: true,
            child: Material(
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: close),
                  ),
                  Positioned.fill(
                    child: InteractiveViewer(
                      transformationController: _view,
                      minScale: .25,
                      maxScale: 8,
                      boundaryMargin: const EdgeInsets.all(400),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 72, 24, 72),
                        child: Center(
                          child: GestureDetector(
                            onTap: () {}, // taps on the image don't close it
                            onDoubleTap: () => _zoom(_scale > 1.01 ? 1 : 2, size),
                            child: Image.memory(widget.bytes, fit: BoxFit.contain),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.caption.isNotEmpty)
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 80,
                      child: IgnorePointer(
                        child: Text(
                          widget.caption,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                        ),
                      ),
                    ),
                  // Zoom bar
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 20,
                    child: SafeArea(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(24)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Zoom out  ·  Ctrl+-',
                                icon: const Icon(Icons.zoom_out_rounded, color: Colors.white),
                                onPressed: () => _zoom(_scale / 1.25, size),
                              ),
                              SizedBox(
                                width: 140,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(trackHeight: 2, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
                                  child: Slider(value: _scale.clamp(.25, 8.0), min: .25, max: 8, activeColor: Colors.white, inactiveColor: Colors.white24, onChanged: (v) => _zoom(v, size)),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Zoom in  ·  Ctrl+=',
                                icon: const Icon(Icons.zoom_in_rounded, color: Colors.white),
                                onPressed: () => _zoom(_scale * 1.25, size),
                              ),
                              TextButton(
                                onPressed: () => _zoom(1, size),
                                child: Text(
                                  '${(_scale * 100).round()}%',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    top: 16,
                    end: 16,
                    child: SafeArea(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.path != null) ...[round(LcIcons.externalLink, 'Open in default app', () => lcOpenOutside(context, widget.path!)), const SizedBox(width: 8)],
                          round(LcIcons.close, 'Close (Esc)', close),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// An image block: a file in the vault, with caption, width and alignment.
class _ImageBlock extends StatefulWidget {
  const _ImageBlock({
    required this.block,
    required this.page,
    required this.controller,
    required this.readOnly,
    required this.onCaption,
    required this.onFields,
    required this.onDelete,
    this.onOcclusion,
  });
  final LcBlock block;
  final LcPage page;
  final LcController controller;
  final bool readOnly;
  final ValueChanged<String> onCaption;
  final ValueChanged<Map<String, String>> onFields;
  final VoidCallback onDelete;
  final VoidCallback? onOcclusion;
  @override
  State<_ImageBlock> createState() => _ImageBlockState();
}

class _ImageBlockState extends State<_ImageBlock> {
  Future<Uint8List?>? _bytes;
  late final _caption = TextEditingController(text: widget.block.caption);
  String? _hash;
  double? _drag;

  double get _frac => (double.tryParse(widget.block.fields['w'] ?? '') ?? 1).clamp(.15, 1);
  String get _align => widget.block.fields['align'] ?? 'start';

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.block.file;
    final p = context.palette;
    final t = LcText.of(context);
    if (file == null) return const SizedBox.shrink();
    if (_hash != file.hash) {
      _hash = file.hash;
      _bytes = widget.controller.imageBytes(file);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: K.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<Uint8List?>(
            future: _bytes,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return Container(
                  height: 160,
                  decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
                  child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                );
              }
              final bytes = snap.data;
              if (bytes == null) {
                return Container(
                  padding: const EdgeInsets.all(K.s18),
                  decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
                  child: Row(
                    children: [
                      Icon(Icons.image_not_supported_outlined, color: p.mute),
                      const SizedBox(width: K.s12),
                      Expanded(
                        child: Text(t('{name} · on your PC', {'name': file.name}), style: TextStyle(color: p.mute)),
                      ),
                    ],
                  ),
                );
              }
              return LayoutBuilder(
                builder: (context, box) {
                  final full = box.maxWidth;
                  final frac = _drag ?? _frac;
                  final width = (full * frac).clamp(math.min(80.0, full), full).toDouble();
                  final rtl = Directionality.of(context) == TextDirection.rtl;
                  final image = ClipRRect(
                    borderRadius: BorderRadius.circular(K.rInput),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.zoomIn,
                      child: GestureDetector(
                        onTap: () => lcImagePreview(context, bytes, caption: widget.block.caption, path: widget.block.file == null ? null : widget.controller.local?.pathOf(widget.block.file!)),
                        child: Image.memory(bytes, width: width, fit: BoxFit.contain, gaplessPlayback: true),
                      ),
                    ),
                  );
                  return Align(
                    alignment: switch (_align) {
                      'center' => Alignment.center,
                      'end' => AlignmentDirectional.centerEnd,
                      _ => AlignmentDirectional.centerStart,
                    },
                    child: SizedBox(
                      width: width,
                      child: Stack(
                        children: [
                          image,
                          if (!widget.readOnly)
                            PositionedDirectional(
                              end: 6,
                              bottom: 6,
                              child: Tooltip(
                                message: t('Drag to resize'),
                                child: MouseRegion(
                                  cursor: rtl ? SystemMouseCursors.resizeDownLeft : SystemMouseCursors.resizeDownRight,
                                  child: GestureDetector(
                                    onPanUpdate: (d) {
                                      // Centered images grow on both sides.
                                      final factor = _align == 'center' ? 2.0 : 1.0;
                                      final dx = (rtl ? -d.delta.dx : d.delta.dx) * factor;
                                      setState(() => _drag = ((width + dx) / full).clamp(.15, 1.0));
                                    },
                                    onPanEnd: (_) {
                                      final v = _drag;
                                      if (v != null) widget.onFields({'w': v.toStringAsFixed(3)});
                                    },
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(color: p.surface.withAlpha(220), borderRadius: BorderRadius.circular(6), boxShadow: K.shadow(p)),
                                      child: Icon(Icons.open_in_full_rounded, size: 14, color: p.ink),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
          if (!widget.readOnly)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _caption,
                    style: TextStyle(fontSize: 13, color: p.mute),
                    decoration: InputDecoration(isDense: true, hintText: t('Caption'), border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false),
                    onChanged: widget.onCaption,
                  ),
                ),
                for (final (value, icon, tip) in [
                  ('start', Icons.format_align_left_rounded, t('Align to the start')),
                  ('center', Icons.format_align_center_rounded, t('Center')),
                  ('end', Icons.format_align_right_rounded, t('Align to the end')),
                ])
                  IconButton(
                    tooltip: tip,
                    isSelected: _align == value,
                    iconSize: 18,
                    icon: Icon(icon, color: _align == value ? p.ink : p.mute),
                    onPressed: () => widget.onFields({'align': value}),
                  ),
                PopupMenuButton<double>(
                  tooltip: t('Image size'),
                  color: p.surface,
                  icon: Icon(Icons.photo_size_select_large_rounded, size: 18, color: p.mute),
                  onSelected: (v) {
                    setState(() => _drag = null);
                    widget.onFields({'w': v.toStringAsFixed(3)});
                  },
                  itemBuilder: (_) => [
                    for (final (v, label) in [(.25, t('Small · 25%')), (.5, t('Medium · 50%')), (.75, t('Large · 75%')), (1.0, t('Full width'))])
                      CheckedPopupMenuItem(value: v, checked: (_frac - v).abs() < .01, child: Text(label)),
                  ],
                ),
                if (widget.onOcclusion != null)
                  IconButton(
                    tooltip: t('Image occlusion cards'),
                    icon: Icon(Icons.flip_to_front_rounded, size: 18, color: p.mute),
                    onPressed: widget.onOcclusion,
                  ),
                IconButton(
                  tooltip: t('Remove image'),
                  icon: Icon(LcIcons.close, size: 18, color: p.mute),
                  onPressed: widget.onDelete,
                ),
              ],
            )
          else if (widget.block.caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: K.s6),
              child: Text(widget.block.caption, style: TextStyle(fontSize: 13, color: p.mute)),
            ),
        ],
      ),
    );
  }
}

/// A file. PDFs can show right in the page ("preview", with a height you
/// drag) or as a card; either opens in a large in-app window or outside.
class _FileBlock extends StatelessWidget {
  const _FileBlock({required this.block, required this.controller, required this.readOnly, required this.onDelete, required this.onFields});
  final LcBlock block;
  final LcController controller;
  final bool readOnly;
  final VoidCallback onDelete;
  final ValueChanged<Map<String, String>> onFields;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final file = block.file;
    if (file == null) return const SizedBox.shrink();
    final path = controller.local?.pathOf(file);
    final pdf = file.isPdf && path != null;
    final inline = pdf && block.fields['view'] == 'preview';
    void window() => lcPreviewWindow(
      context,
      title: file.name,
      icon: LcIcons.pdf,
      outsidePath: path,
      builder: (_) => LcPdfPreview(path: path!),
    );
    Widget small(IconData icon, String tip, VoidCallback onTap, {Color? color}) => IconButton(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      icon: Icon(icon, color: color ?? p.mute),
      onPressed: onTap,
    );
    final header = Row(
      children: [
        Icon(file.isPdf ? LcIcons.pdf : LcIcons.file, color: p.gradients[1][1]),
        const SizedBox(width: K.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
              ),
              Text(path == null ? t('On your PC') : lcSize(file.size), style: TextStyle(fontSize: 12, color: p.mute)),
            ],
          ),
        ),
        if (pdf) ...[
          if (!readOnly)
            inline
                ? small(Icons.unfold_less_rounded, t('Show as a file'), () => onFields({'view': 'file'}))
                : small(Icons.chrome_reader_mode_outlined, t('Preview in the page'), () => onFields({'view': 'preview'})),
          small(Icons.open_in_full_rounded, t('Open large in the app'), window),
        ],
        if (path != null) small(LcIcons.externalLink, t('Open in default app'), () => lcOpenOutside(context, path)),
        if (!readOnly) small(LcIcons.close, t('Remove file'), onDelete),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: K.s6),
      child: Soft(
        padding: const EdgeInsets.fromLTRB(K.s14, K.s6, K.s6, K.s6),
        radius: K.rInput,
        color: p.field,
        label: file.name,
        onTap: inline || path == null ? null : (pdf ? window : () => lcOpenOutside(context, path)),
        child: inline
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: K.s6),
                  LcResizable(
                    height: double.tryParse(block.fields['h'] ?? '') ?? 520,
                    initial: 520,
                    onHeight: readOnly ? (_) {} : (h) => onFields({'h': '${h.round()}'}),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(K.rInput),
                      child: LcPdfPreview(path: path),
                    ),
                  ),
                ],
              )
            : header,
      ),
    );
  }
}

String lcSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

/// Claim · Evidence · Reasoning.
class _CerBlock extends StatefulWidget {
  const _CerBlock({required this.block, required this.readOnly, required this.onChanged, this.onLink, this.autofocus = false, this.onExit});
  final LcBlock block;
  final bool readOnly;
  final ValueChanged<LcBlock> onChanged;
  final ValueChanged<String>? onLink;
  final bool autofocus;
  final VoidCallback? onExit;
  @override
  State<_CerBlock> createState() => _CerBlockState();
}

class _CerBlockState extends State<_CerBlock> {
  late final _c = {
    for (final k in ['claim', 'evidence', 'reasoning']) k: TextEditingController(text: widget.block.fields[k] ?? ''),
  };
  late final _f = {for (final k in _c.keys) k: FocusNode(onKeyEvent: (n, e) => _key(k, e))};

  @override
  void initState() {
    super.initState();
    if (widget.autofocus && !widget.readOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _f['claim']!.requestFocus();
      });
    }
  }

  /// Enter goes claim → evidence → reasoning → the block below;
  /// Shift+Enter adds a line inside a field.
  KeyEventResult _key(String k, KeyEvent e) {
    if (lcAutoPair(_c[k]!, e)) {
      _save();
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.enter) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    final keys = _c.keys.toList();
    final i = keys.indexOf(k);
    if (i + 1 < keys.length) {
      _f[keys[i + 1]]!.requestFocus();
      final c = _c[keys[i + 1]]!;
      c.selection = TextSelection.collapsed(offset: c.text.length);
    } else {
      widget.onExit?.call();
    }
    return KeyEventResult.handled;
  }

  void _save() => widget.onChanged(widget.block.copyWith(fields: {...widget.block.fields, for (final c in _c.entries) c.key: c.value.text}));

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    for (final f in _f.values) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final labels = {
      'claim': (t('Claim'), LcIcons.goal, t('What is being claimed?')),
      'evidence': (t('Evidence'), Icons.fact_check_outlined, t('What supports it? Data, sources, examples')),
      'reasoning': (t('Reasoning'), Icons.account_tree_outlined, t('Why does the evidence support the claim?')),
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: K.s6),
      padding: const EdgeInsets.all(K.s14),
      decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in labels.entries) ...[
            Row(
              children: [
                Icon(e.value.$2, size: 18, color: p.gradients[1][1]),
                const SizedBox(width: K.s6),
                Text(
                  e.value.$1,
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 13),
                ),
              ],
            ),
            if (widget.readOnly)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: K.s12),
                child: LcRichText(widget.block.fields[e.key] ?? '', onLink: widget.onLink),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: K.s12),
                child: TextField(
                  controller: _c[e.key],
                  focusNode: _f[e.key],
                  maxLines: null,
                  style: TextStyle(color: p.ink, fontSize: 15),
                  decoration: InputDecoration(isDense: true, hintText: e.value.$3, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false),
                  onChanged: (_) => _save(),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Feynman explanation: explain simply; long sentences and jargon are
/// flagged, and anything you couldn't explain goes to "unclear".
class LcFeynmanBlock extends StatefulWidget {
  const LcFeynmanBlock({super.key, required this.block, required this.readOnly, required this.onChanged, required this.onUnclear, this.jargon = const [], this.autofocus = false, this.onExit});
  final LcBlock block;
  final bool readOnly;
  final ValueChanged<LcBlock> onChanged;
  final ValueChanged<String> onUnclear;
  final List<String> jargon;
  final bool autofocus;
  final VoidCallback? onExit;
  @override
  State<LcFeynmanBlock> createState() => _LcFeynmanBlockState();
}

/// Analysis of a plain-language explanation.
class LcFeynmanCheck {
  LcFeynmanCheck(String text, {Iterable<String> jargon = const []}) {
    final sentences = text.split(RegExp(r'(?<=[.!?؟])\s+|\n+')).map((s) => s.trim()).where((s) => s.isNotEmpty);
    for (final s in sentences) {
      final words = RegExp(r'\S+').allMatches(s).length;
      if (words > 20) longSentences.add(s);
    }
    final known = {for (final j in jargon) normalize(j)};
    for (final w in text.split(RegExp(r'[^\p{L}\p{N}\-]+', unicode: true))) {
      if (w.isEmpty) continue;
      final n = normalize(w);
      if (w.length >= 13 || known.contains(n) || RegExp(r'^[A-Z]{2,}$').hasMatch(w)) {
        hardWords.add(w);
      }
    }
    words = RegExp(r'\S+').allMatches(text).length;
  }
  final longSentences = <String>[];
  final hardWords = <String>{};
  int words = 0;

  /// 0..100: higher is simpler.
  int get simplicity => words == 0 ? 0 : (100 - longSentences.length * 15 - hardWords.length * 6).clamp(0, 100);
}

class _LcFeynmanBlockState extends State<LcFeynmanBlock> {
  late final _text = TextEditingController(text: widget.block.fields['explain'] ?? widget.block.text);
  late final _topic = TextEditingController(text: widget.block.fields['topic'] ?? '');
  final _unclear = TextEditingController();
  late final _topicFocus = FocusNode(onKeyEvent: (n, e) => _key(_topic, e, () => _textFocus.requestFocus()));
  late final _textFocus = FocusNode(onKeyEvent: (n, e) => _key(_text, e, () => _unclearFocus.requestFocus()));
  late final _unclearFocus = FocusNode(onKeyEvent: (n, e) => _key(_unclear, e, null));

  @override
  void initState() {
    super.initState();
    if (widget.autofocus && !widget.readOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) (_topic.text.isEmpty ? _topicFocus : _textFocus).requestFocus();
      });
    }
  }

  /// Enter: concept → explanation → gaps; on an empty gap line it moves to
  /// the block below. Shift+Enter adds a line in the explanation.
  KeyEventResult _key(TextEditingController c, KeyEvent e, VoidCallback? next) {
    if (lcAutoPair(c, e)) {
      if (c != _unclear) {
        setState(() {});
        _save();
      }
      return KeyEventResult.handled;
    }
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.enter) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    if (next != null) {
      next();
      return KeyEventResult.handled;
    }
    // The gap field: add the gap, or leave the block when it is empty.
    if (_unclear.text.trim().isEmpty) {
      widget.onExit?.call();
    } else {
      _addUnclear(_unclearList);
    }
    return KeyEventResult.handled;
  }

  List<String> get _unclearList => (widget.block.fields['unclear'] ?? '').split('\n').where((s) => s.trim().isNotEmpty).toList();

  @override
  void dispose() {
    _text.dispose();
    _topic.dispose();
    _unclear.dispose();
    _topicFocus.dispose();
    _textFocus.dispose();
    _unclearFocus.dispose();
    super.dispose();
  }

  void _save() => widget.onChanged(widget.block.copyWith(fields: {...widget.block.fields, 'topic': _topic.text, 'explain': _text.text}));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final check = LcFeynmanCheck(_text.text, jargon: widget.jargon);
    final unclear = (widget.block.fields['unclear'] ?? '').split('\n').where((s) => s.trim().isNotEmpty).toList();
    final g = p.gradients[2];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: K.s6),
      padding: const EdgeInsets.all(K.s14),
      decoration: BoxDecoration(color: g[0].withAlpha(p.isDark ? 35 : 50), borderRadius: BorderRadius.circular(K.rInput)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.record_voice_over_outlined, size: 18, color: g[1]),
              const SizedBox(width: K.s6),
              Expanded(
                child: Text(
                  t('Explain it simply (Feynman)'),
                  style: TextStyle(fontWeight: FontWeight.w800, color: g[1], fontSize: 13),
                ),
              ),
              if (check.words > 0)
                Text(
                  t('Simplicity {n}%', {'n': check.simplicity}),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.mute),
                ),
            ],
          ),
          if (widget.readOnly) ...[
            if (_topic.text.isNotEmpty)
              Text(
                _topic.text,
                style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
              ),
            LcRichText(_text.text),
          ] else ...[
            TextField(
              controller: _topic,
              focusNode: _topicFocus,
              style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
              decoration: InputDecoration(isDense: true, hintText: t('Concept to explain'), border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false),
              onChanged: (_) => _save(),
            ),
            TextField(
              controller: _text,
              focusNode: _textFocus,
              maxLines: null,
              minLines: 3,
              style: TextStyle(color: p.ink, fontSize: 15, height: 1.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: t('Explain it to a 12-year-old. Short sentences, no jargon.'),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
              ),
              onChanged: (_) {
                setState(() {});
                _save();
              },
            ),
          ],
          if (check.longSentences.isNotEmpty || check.hardWords.isNotEmpty) ...[
            const SizedBox(height: K.s6),
            if (check.longSentences.isNotEmpty)
              Text(
                t('{n} long sentences: break them up.', {'n': check.longSentences.length}),
                style: TextStyle(fontSize: 12.5, color: p.warning[1], fontWeight: FontWeight.w700),
              ),
            if (check.hardWords.isNotEmpty)
              Text(
                t('Jargon to explain: {w}', {'w': check.hardWords.take(8).join(', ')}),
                style: TextStyle(fontSize: 12.5, color: p.warning[1], fontWeight: FontWeight.w700),
              ),
          ],
          const SizedBox(height: K.s6),
          Text(
            t('Unclear: what I could not explain'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.mute),
          ),
          for (final u in unclear)
            Row(
              children: [
                Icon(LcIcons.quiz, size: 16, color: p.mute),
                const SizedBox(width: K.s6),
                Expanded(
                  child: Text(u, style: TextStyle(color: p.ink, fontSize: 14)),
                ),
              ],
            ),
          if (!widget.readOnly)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _unclear,
                    focusNode: _unclearFocus,
                    style: TextStyle(color: p.ink, fontSize: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: t('Add a gap (it also goes to open questions)'),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('Add gap'),
                  icon: Icon(LcIcons.add, color: p.mute),
                  onPressed: () => _addUnclear(unclear),
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _addUnclear(List<String> current) {
    final text = _unclear.text.trim();
    if (text.isEmpty) return;
    _unclear.clear();
    widget.onChanged(
      widget.block.copyWith(
        fields: {
          ...widget.block.fields,
          'topic': _topic.text,
          'explain': _text.text,
          'unclear': [...current, text].join('\n'),
        },
      ),
    );
    widget.onUnclear(text);
  }
}

/// [s] as a web address (https:// added to www.…), or null when it isn't one.
String? lcWebAddress(String s) {
  final t = s.trim();
  if (t.contains(RegExp(r'\s'))) return null;
  if (RegExp(r'^https?://[^\s/$.?#].[^\s]*$', caseSensitive: false).hasMatch(t)) return t;
  if (RegExp(r'^www\.[^\s]+\.[^\s]+$', caseSensitive: false).hasMatch(t)) return 'https://$t';
  return null;
}
