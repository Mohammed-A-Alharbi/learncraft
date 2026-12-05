import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/design/design.dart';
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_text.dart';

/// A Markdown table: header, rows, and each column's alignment
/// ('l', 'c' or 'r'). A table block keeps it as Markdown text, so search,
/// export and the AI read it as-is; column widths are in `fields['w']`.
class LcTable {
  LcTable(this.header, this.rows, this.align);
  final List<String> header;
  final List<List<String>> rows;
  final List<String> align;

  int get columns => header.length;

  static List<String> _cells(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|') && !s.endsWith(r'\|')) s = s.substring(0, s.length - 1);
    final out = <String>[];
    final cell = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (s[i] == r'\' && i + 1 < s.length && s[i + 1] == '|') {
        cell.write('|');
        i++;
      } else if (s[i] == '|') {
        out.add(cell.toString().trim());
        cell.clear();
      } else {
        cell.write(s[i]);
      }
    }
    out.add(cell.toString().trim());
    return out;
  }

  static final _sep = RegExp(r'^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?\s*$');

  /// True for Markdown table text (a header line, then `|---|` under it).
  static bool looks(String text) {
    final lines = text.trim().split('\n');
    return lines.length >= 2 && lines[0].contains('|') && _sep.hasMatch(lines[1]);
  }

  /// A table whose lines were joined into one paragraph by an old importer:
  /// `| a | b | |---|---| | 1 | 2 |`. Returns it with its lines back.
  static String? unflatten(String text) {
    final s = text.trim();
    if (s.contains('\n') || !s.startsWith('|') || !s.endsWith('|')) return null;
    if (!RegExp(r'\|\s*:?-{3,}:?\s*\|').hasMatch(s)) return null;
    final rows = s.split(RegExp(r'\|\s+\|(?=\s*\S)')).map((r) => r.trim()).toList();
    if (rows.length < 3) return null;
    final lines = [for (var i = 0; i < rows.length; i++) '${i == 0 ? '' : '|'}${rows[i]}${i == rows.length - 1 ? '' : '|'}'];
    final joined = lines.join('\n');
    return looks(joined) ? joined : null;
  }

  static LcTable parse(String text) {
    final lines = text.trim().split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length < 2 || !_sep.hasMatch(lines[1])) {
      return LcTable(
        ['', ''],
        [
          ['', ''],
        ],
        ['l', 'l'],
      );
    }
    final header = _cells(lines[0]);
    final align = [
      for (final c in _cells(lines[1]))
        c.startsWith(':') && c.endsWith(':')
            ? 'c'
            : c.endsWith(':')
            ? 'r'
            : 'l',
    ];
    final n = header.length;
    List<String> fit(List<String> r) => [for (var i = 0; i < n; i++) i < r.length ? r[i] : ''];
    return LcTable(header, [for (final l in lines.skip(2)) fit(_cells(l))], fit(align).map((a) => a.isEmpty ? 'l' : a).toList());
  }

  static String _esc(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ');

  String toMarkdown() {
    String row(List<String> r) => '| ${r.map(_esc).join(' | ')} |';
    final sep = [
      for (final a in align)
        switch (a) {
          'c' => ':---:',
          'r' => '---:',
          _ => '---',
        },
    ];
    return [row(header), '|${sep.join('|')}|', for (final r in rows) row(r)].join('\n');
  }

  /// Plain text for search and previews.
  String get plain => [header.join(' '), for (final r in rows) r.join(' ')].join('\n');

  static LcTable blank() => LcTable(
    ['Column 1', 'Column 2'],
    [
      ['', ''],
      ['', ''],
    ],
    ['l', 'l'],
  );
}

/// A table on a page. Click a cell to edit it (Tab / Enter move on); drag a
/// column's edge to resize; the header menu aligns, adds and removes.
class LcTableBlock extends StatefulWidget {
  const LcTableBlock({super.key, required this.block, required this.readOnly, required this.onChanged, this.onLink, this.onTag, this.onDelete, this.onExit});
  final LcBlock block;
  final bool readOnly;
  final ValueChanged<LcBlock> onChanged;
  final ValueChanged<String>? onLink, onTag;
  final VoidCallback? onDelete, onExit;
  @override
  State<LcTableBlock> createState() => _LcTableBlockState();
}

class _LcTableBlockState extends State<LcTableBlock> {
  late LcTable _t = LcTable.parse(widget.block.text);

  /// The cell being edited: (row, column); row -1 is the header.
  (int, int)? _cell;
  final _field = TextEditingController();
  final _focus = FocusNode();

  /// Widths while dragging (saved when the drag ends).
  List<double>? _dragW;

  @override
  void didUpdateWidget(LcTableBlock old) {
    super.didUpdateWidget(old);
    if (old.block.text != widget.block.text && widget.block.text != _t.toMarkdown()) {
      _t = LcTable.parse(widget.block.text);
      _cell = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _cell != null) {
        Future.delayed(const Duration(milliseconds: 120), () {
          if (mounted && !_focus.hasFocus) {
            _commit();
            setState(() => _cell = null);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<double>? get _savedWidths {
    final raw = widget.block.fields['w'];
    if (raw == null || raw.isEmpty) return null;
    final w = raw.split(',').map((s) => double.tryParse(s) ?? 0).toList();
    return w.length == _t.columns && w.every((x) => x >= 40) ? w : null;
  }

  void _save({List<double>? widths}) {
    final fields = {...widget.block.fields};
    if (widths != null) fields['w'] = widths.map((w) => w.round()).join(',');
    if (widths == null && (_savedWidths?.length ?? _t.columns) != _t.columns) fields.remove('w');
    widget.onChanged(widget.block.copyWith(text: _t.toMarkdown(), fields: fields));
  }

  String _get(int r, int c) => r < 0 ? _t.header[c] : _t.rows[r][c];
  void _set(int r, int c, String v) => r < 0 ? _t.header[c] = v : _t.rows[r][c] = v;

  void _commit() {
    final cell = _cell;
    if (cell == null) return;
    if (_get(cell.$1, cell.$2) == _field.text) return;
    _set(cell.$1, cell.$2, _field.text);
    _save();
  }

  void _edit(int r, int c) {
    if (widget.readOnly) return;
    _commit();
    setState(() => _cell = (r, c));
    _field.value = TextEditingValue(
      text: _get(r, c),
      selection: TextSelection.collapsed(offset: _get(r, c).length),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  /// Tab: next cell (a new row after the last); Enter: the cell below.
  void _move({required bool down, bool back = false}) {
    final cell = _cell;
    if (cell == null) return;
    var (r, c) = cell;
    if (down) {
      r += back ? -1 : 1;
    } else {
      c += back ? -1 : 1;
      if (c >= _t.columns) {
        c = 0;
        r++;
      } else if (c < 0) {
        c = _t.columns - 1;
        r--;
      }
    }
    if (r < -1) return;
    if (r >= _t.rows.length) {
      _commit();
      if (down && _get(cell.$1, cell.$2).isEmpty && cell.$1 >= 0) {
        // Enter on an empty last row: done with the table.
        setState(() => _cell = null);
        _focus.unfocus();
        widget.onExit?.call();
        return;
      }
      _t.rows.add(List.filled(_t.columns, ''));
      _save();
    }
    _edit(r, c);
  }

  void _columnMenu(int c, Offset at) async {
    final t = LcText.read(context);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        PopupMenuItem(value: 'l', child: _item(Icons.format_align_left_rounded, t('Align left'), _t.align[c] == 'l')),
        PopupMenuItem(value: 'c', child: _item(Icons.format_align_center_rounded, t('Align center'), _t.align[c] == 'c')),
        PopupMenuItem(value: 'r', child: _item(Icons.format_align_right_rounded, t('Align right'), _t.align[c] == 'r')),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'before', child: _item(Icons.west_rounded, t('Insert column before'), false)),
        PopupMenuItem(value: 'after', child: _item(Icons.east_rounded, t('Insert column after'), false)),
        if (_t.columns > 1) PopupMenuItem(value: 'del', child: _item(LcIcons.delete, t('Delete column'), false)),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'fit', child: _item(Icons.fit_screen_outlined, t('Reset column widths'), false)),
      ],
    );
    if (choice == null || !mounted) return;
    _commit();
    setState(() {
      _cell = null;
      switch (choice) {
        case 'l' || 'c' || 'r':
          _t.align[c] = choice;
        case 'before' || 'after':
          final at = choice == 'before' ? c : c + 1;
          _t.header.insert(at, '');
          _t.align.insert(at, 'l');
          for (final r in _t.rows) {
            r.insert(at, '');
          }
        case 'del':
          _t.header.removeAt(c);
          _t.align.removeAt(c);
          for (final r in _t.rows) {
            r.removeAt(c);
          }
      }
    });
    if (choice == 'fit' || choice == 'before' || choice == 'after' || choice == 'del') {
      final fields = {...widget.block.fields}..remove('w');
      widget.onChanged(widget.block.copyWith(text: _t.toMarkdown(), fields: fields));
    } else {
      _save();
    }
  }

  void _rowMenu(int r, Offset at) async {
    final t = LcText.read(context);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        PopupMenuItem(value: 'above', child: _item(Icons.north_rounded, t('Insert row above'), false)),
        PopupMenuItem(value: 'below', child: _item(Icons.south_rounded, t('Insert row below'), false)),
        PopupMenuItem(value: 'del', child: _item(LcIcons.delete, t('Delete row'), false)),
      ],
    );
    if (choice == null || !mounted) return;
    _commit();
    setState(() {
      _cell = null;
      switch (choice) {
        case 'above':
          _t.rows.insert(r, List.filled(_t.columns, ''));
        case 'below':
          _t.rows.insert(r + 1, List.filled(_t.columns, ''));
        case 'del':
          _t.rows.removeAt(r);
      }
    });
    _save();
  }

  Widget _item(IconData icon, String label, bool on) => Row(
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: K.s12),
      Expanded(child: Text(label)),
      if (on) const Icon(Icons.check_rounded, size: 18),
    ],
  );

  TextAlign _align(int c) => switch (_t.align[c]) {
    'c' => TextAlign.center,
    'r' => TextAlign.end,
    _ => TextAlign.start,
  };

  Widget _cellView(BuildContext context, int r, int c, double width) {
    final p = context.palette;
    final head = r < 0;
    final style = TextStyle(fontSize: 15, height: 1.45, color: p.ink, fontWeight: head ? FontWeight.w800 : FontWeight.w400);
    final editing = _cell == (r, c);
    final Widget inner = editing
        ? Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (node, e) {
              if (e is! KeyDownEvent) return KeyEventResult.ignored;
              final shift = HardwareKeyboard.instance.isShiftPressed;
              if (e.logicalKey == LogicalKeyboardKey.tab) {
                _move(down: false, back: shift);
                return KeyEventResult.handled;
              }
              if ((e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) && !shift) {
                _move(down: true);
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.escape) {
                _commit();
                setState(() => _cell = null);
                _focus.unfocus();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              controller: _field,
              focusNode: _focus,
              maxLines: null,
              textAlign: _align(c),
              style: style,
              decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero, filled: false),
            ),
          )
        : _get(r, c).isEmpty
        ? Text(' ', style: style)
        : LcRichText(_get(r, c), style: style, textAlign: _align(c), onLink: widget.onLink, onTag: widget.onTag);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.readOnly || editing ? null : () => _edit(r, c),
      onSecondaryTapUp: widget.readOnly ? null : (d) => r < 0 ? _columnMenu(c, d.globalPosition) : _rowMenu(r, d.globalPosition),
      child: Container(width: width, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), color: editing ? p.field : (head ? p.field.withValues(alpha: .55) : null), child: inner),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: K.s6),
      child: LayoutBuilder(
        builder: (context, box) {
          final n = _t.columns;
          final avail = box.maxWidth - 2;
          final widths = _dragW ?? _savedWidths ?? List.filled(n, (avail / n).clamp(130.0, 600.0));
          final total = widths.fold<double>(0, (a, b) => a + b);
          Widget row(int r) => IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < n; c++) ...[_cellView(context, r, c, widths[c]), if (c < n - 1) Container(width: 1, color: p.line)],
              ],
            ),
          );
          final grid = Container(
            width: total + n - 1 + 2,
            decoration: BoxDecoration(
              border: Border.all(color: p.line),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      row(-1),
                      for (var r = 0; r < _t.rows.length; r++) ...[Container(height: 1, width: total + n - 1, color: p.line), row(r)],
                    ],
                  ),
                  // Column edges you drag to resize.
                  if (!widget.readOnly)
                    for (var c = 0; c < n; c++)
                      PositionedDirectional(
                        top: 0,
                        bottom: 0,
                        start: widths.take(c + 1).fold<double>(0, (a, b) => a + b) + c - 4,
                        width: 9,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeColumn,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onHorizontalDragStart: (_) => setState(() => _dragW = [...widths]),
                            onHorizontalDragUpdate: (e) => setState(() {
                              final w = _dragW!;
                              w[c] = (w[c] + e.delta.dx * (rtl ? -1 : 1)).clamp(48.0, 900.0);
                            }),
                            onHorizontalDragEnd: (_) {
                              final w = _dragW!;
                              setState(() => _dragW = null);
                              _save(widths: w);
                            },
                            onDoubleTap: () {
                              final fields = {...widget.block.fields}..remove('w');
                              widget.onChanged(widget.block.copyWith(fields: fields));
                            },
                          ),
                        ),
                      ),
                ],
              ),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              total + n + 1 > box.maxWidth ? HScroll(child: grid) : grid,
              if (!widget.readOnly)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(
                    spacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () {
                          _commit();
                          setState(() => _t.rows.add(List.filled(n, '')));
                          _save();
                        },
                        icon: const Icon(LcIcons.add, size: 16),
                        label: Text(t('Row'), style: const TextStyle(fontSize: 12.5)),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          _commit();
                          setState(() {
                            _t.header.add('');
                            _t.align.add('l');
                            for (final r in _t.rows) {
                              r.add('');
                            }
                          });
                          final fields = {...widget.block.fields}..remove('w');
                          widget.onChanged(widget.block.copyWith(text: _t.toMarkdown(), fields: fields));
                        },
                        icon: const Icon(LcIcons.add, size: 16),
                        label: Text(t('Column'), style: const TextStyle(fontSize: 12.5)),
                      ),
                      Text(t('Right-click a header or row for more · drag edges to resize'), style: TextStyle(color: p.mute, fontSize: 11.5)),
                      if (widget.onDelete != null)
                        IconButton(
                          tooltip: t('Delete table'),
                          visualDensity: VisualDensity.compact,
                          icon: Icon(LcIcons.delete, size: 17, color: p.mute),
                          onPressed: widget.onDelete,
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
