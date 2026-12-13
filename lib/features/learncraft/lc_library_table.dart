import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_menus.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_space_icon.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// The Library as a table: every space and page in rows, like a database
/// table. Drag a column's header to move it, drag its right edge to make
/// it wider or narrower, click it to sort, right-click it to sort or hide
/// it. Columns, widths, sort and the filter are kept on this device.
class LcLibraryTable extends StatefulWidget {
  const LcLibraryTable({super.key, required this.onOpenSpace, required this.onOpenPage});
  final ValueChanged<String> onOpenSpace, onOpenPage;
  @override
  State<LcLibraryTable> createState() => _LcLibraryTableState();
}

/// One row: a space or a page.
class _Item {
  _Item.space(LcTrack this.space) : page = null;
  _Item.page(LcPage this.page) : space = null;
  final LcTrack? space;
  final LcPage? page;
  bool get isSpace => space != null;
  String get id => space?.id ?? page!.id;
  String get name => space?.name ?? page!.title;
}

/// A column: its key (saved), label, default width and how it shows and
/// sorts a row.
class _Col {
  const _Col(this.key, this.label, this.width, this.cell, this.sort);
  final String key, label;
  final double width;
  final Widget Function(BuildContext, _Item) cell;
  final Comparable<Object> Function(_Item) sort;
}

/// Table settings (per device).
class LcLibraryTablePrefs {
  LcLibraryTablePrefs(this._w);
  final WorkspaceController _w;

  /// Visible columns in order, each `key:width`.
  List<String>? get columns => _w.preferences.getStringList('lc.table.cols');
  set columns(List<String>? v) => v == null ? _w.preferences.remove('lc.table.cols') : _w.preferences.setStringList('lc.table.cols', v);

  /// Column key to sort by; a leading '-' sorts descending.
  String get sort => _w.preferences.getString('lc.table.sort') ?? 'name';
  set sort(String v) => _w.preferences.setString('lc.table.sort', v);

  /// 'all', 'spaces' or 'pages'.
  String get show => _w.preferences.getString('lc.table.show') ?? 'all';
  set show(String v) => _w.preferences.setString('lc.table.show', v);
}

const _defaultColumns = ['name', 'type', 'space', 'status', 'tags', 'pages', 'edited'];
const _minWidth = 60.0, _maxWidth = 640.0, _rowHeight = 38.0;

class _LcLibraryTableState extends State<LcLibraryTable> {
  /// Width while a column edge is dragged.
  final _dragWidth = <String, double>{};

  LcLibraryTablePrefs get _prefs => LcLibraryTablePrefs(context.read<WorkspaceController>());

  List<_Col> _all(BuildContext context) {
    final t = LcText.of(context);
    final w = context.read<WorkspaceController>();
    final p = context.palette;
    TextStyle mute() => TextStyle(color: p.mute, fontSize: 13);
    Widget text(String s, {TextStyle? style}) => Text(
      s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style ?? TextStyle(color: p.ink, fontSize: 13.5),
    );
    DateTime edited(_Item i) {
      if (i.page != null) return i.page!.updated ?? i.page!.created ?? DateTime(0);
      return w.lcPagesOf(i.space!.id).map((x) => x.updated ?? DateTime(0)).fold(i.space!.created ?? DateTime(0), (a, b) => b.isAfter(a) ? b : a);
    }

    DateTime created(_Item i) => i.space?.created ?? i.page!.created ?? DateTime(0);
    String spaceName(_Item i) => i.isSpace ? '' : (w.lcTrack(i.page!.track)?.name ?? '');
    String moduleName(_Item i) {
      final m = i.page?.module;
      if (m == null) return '';
      for (final x in w.lcModules) {
        if (x.id == m) return x.name;
      }
      return '';
    }

    List<String> tags(_Item i) => i.space?.tags ?? i.page!.tags;
    (int, int) modules(_Item i) {
      if (!i.isSpace) return (0, 0);
      final ms = w.lcModulesOf(i.space!.id);
      return (ms.where((m) => m.done).length, ms.length);
    }

    return [
      _Col('name', t('Name'), 240, (context, i) {
        return Row(
          children: [
            if (i.isSpace) LcSpaceMark(track: i.space!) else Icon(i.page!.isCanvas ? Icons.gesture_rounded : LcIcons.notes, size: 16, color: p.mute),
            const SizedBox(width: K.s6),
            Expanded(
              child: text(
                i.name.isEmpty ? t('Untitled') : i.name,
                style: TextStyle(color: p.ink, fontSize: 13.5, fontWeight: i.isSpace ? FontWeight.w700 : FontWeight.w500),
              ),
            ),
          ],
        );
      }, (i) => i.name.toLowerCase()),
      _Col('type', t('Type'), 96, (context, i) {
        final g = p.gradients[i.isSpace ? 1 : (i.page!.isCanvas ? 4 : 3)];
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: g[0].withAlpha(p.isDark ? 60 : 90), borderRadius: BorderRadius.circular(6)),
            child: Text(
              i.isSpace ? t('Space') : (i.page!.isCanvas ? t('Canvas') : t('Page')),
              style: TextStyle(color: p.ink, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        );
      }, (i) => i.isSpace ? 0 : (i.page!.isCanvas ? 2 : 1)),
      _Col('space', t('Space'), 180, (context, i) => text(spaceName(i)), (i) => spaceName(i).toLowerCase()),
      _Col('module', t('Module'), 180, (context, i) => text(moduleName(i)), (i) => moduleName(i).toLowerCase()),
      _Col('status', t('Status'), 120, (context, i) {
        if (!i.isSpace) return const SizedBox();
        final s = i.space!.status;
        return Row(
          children: [
            Icon(lcStatusIcon(s), size: 15, color: p.mute),
            const SizedBox(width: 4),
            Expanded(child: text(lcStatusName(t, s))),
          ],
        );
      }, (i) => i.isSpace ? i.space!.status.index : 99),
      _Col('kind', t('Kind'), 120, (context, i) => text(i.isSpace ? lcTypeName(t, i.space!.type) : ''), (i) => i.isSpace ? i.space!.type.index : 99),
      _Col('provider', t('Provider'), 140, (context, i) => text(i.space?.provider ?? ''), (i) => (i.space?.provider ?? '').toLowerCase()),
      _Col('tags', t('Tags'), 180, (context, i) {
        final list = tags(i);
        return ClipRect(
          child: Row(
            children: [
              for (final tag in list)
                Container(
                  margin: const EdgeInsetsDirectional.only(end: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(6)),
                  child: Text(tag, style: TextStyle(color: p.ink, fontSize: 12)),
                ),
            ],
          ),
        );
      }, (i) => tags(i).join(',').toLowerCase()),
      _Col('pages', t('Pages'), 80, (context, i) => text(i.isSpace ? '${w.lcPagesOf(i.space!.id).length}' : '', style: mute()), (i) => i.isSpace ? w.lcPagesOf(i.space!.id).length : -1),
      _Col(
        'progress',
        t('Progress'),
        140,
        (context, i) {
          final (d, n) = modules(i);
          if (n == 0) return const SizedBox();
          return Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: d / n, minHeight: 5, color: p.gradients[i.space!.tone][1], backgroundColor: p.field),
                ),
              ),
              const SizedBox(width: K.s6),
              Text('$d/$n', style: mute()),
            ],
          );
        },
        (i) {
          final (d, n) = modules(i);
          return n == 0 ? -1.0 : d / n;
        },
      ),
      _Col('confidence', t('Confidence'), 120, (context, i) {
        final c = i.page?.confidence ?? 0;
        if (c == 0) return const SizedBox();
        return Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: lcConfidenceColor(p, c), shape: BoxShape.circle),
            ),
            const SizedBox(width: K.s6),
            Expanded(child: text(lcConfidenceName(t, c))),
          ],
        );
      }, (i) => i.page?.confidence ?? -1),
      _Col('words', t('Words'), 80, (context, i) => text(i.page == null ? '' : '${i.page!.words}', style: mute()), (i) => i.page?.words ?? -1),
      _Col('target', t('Target date'), 120, (context, i) => text(i.space?.target == null ? '' : t.date(i.space!.target!), style: mute()), (i) => i.space?.target ?? DateTime(9999)),
      _Col('edited', t('Last edited'), 130, (context, i) => text(t.date(edited(i)), style: mute()), edited),
      _Col('created', t('Created'), 120, (context, i) => text(t.date(created(i)), style: mute()), created),
    ];
  }

  /// Visible columns in order with their widths.
  List<(_Col, double)> _columns(List<_Col> all) {
    final byKey = {for (final c in all) c.key: c};
    final saved = _prefs.columns ?? [for (final k in _defaultColumns) '$k:${byKey[k]!.width}'];
    final out = <(_Col, double)>[];
    for (final s in saved) {
      final cut = s.lastIndexOf(':');
      final key = cut < 0 ? s : s.substring(0, cut);
      final c = byKey[key];
      if (c == null || out.any((x) => x.$1.key == key)) continue;
      final width = double.tryParse(cut < 0 ? '' : s.substring(cut + 1)) ?? c.width;
      out.add((c, width.clamp(_minWidth, _maxWidth).toDouble()));
    }
    // The name column always shows.
    if (!out.any((x) => x.$1.key == 'name')) out.insert(0, (byKey['name']!, byKey['name']!.width));
    return out;
  }

  void _save(List<(_Col, double)> cols) {
    _prefs.columns = [for (final (c, width) in cols) '${c.key}:${width.round()}'];
    setState(() {});
  }

  void _move(List<(_Col, double)> cols, String key, String? before) {
    if (key == before) return;
    final list = [...cols];
    final at = list.indexWhere((x) => x.$1.key == key);
    if (at < 0) return;
    final item = list.removeAt(at);
    final to = before == null ? list.length : list.indexWhere((x) => x.$1.key == before);
    list.insert(to < 0 ? list.length : to, item);
    _save(list);
  }

  void _sortBy(String key, {bool? descending}) {
    final now = _prefs.sort;
    final desc = descending ?? (now == key);
    setState(() => _prefs.sort = desc ? '-$key' : key);
  }

  Future<void> _headerMenu(List<(_Col, double)> cols, _Col c, Offset? at) async {
    final t = LcText.read(context);
    final choice = await showContextMenu(
      context,
      at: at,
      title: c.label,
      items: [
        LcMenuItem('asc', t('Sort ascending'), icon: Icons.arrow_upward_rounded),
        LcMenuItem('desc', t('Sort descending'), icon: Icons.arrow_downward_rounded),
        if (c.key != 'name') ...[const LcMenuItem.divider(), LcMenuItem('hide', t('Hide column'), icon: Icons.visibility_off_outlined)],
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'asc':
        _sortBy(c.key, descending: false);
      case 'desc':
        _sortBy(c.key, descending: true);
      case 'hide':
        _save([...cols.where((x) => x.$1.key != c.key)]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final p = context.palette;
    final t = LcText.of(context);
    final all = _all(context);
    final cols = _columns(all);
    final show = _prefs.show;
    final sortKey = _prefs.sort.replaceFirst('-', '');
    final desc = _prefs.sort.startsWith('-');
    final sortCol = all.firstWhere((c) => c.key == sortKey, orElse: () => all.first);

    final items = [
      if (show != 'pages')
        for (final s in w.lcTracks) _Item.space(s),
      if (show != 'spaces')
        for (final x in w.lcPages) _Item.page(x),
    ];
    items.sort((a, b) {
      final r = sortCol.sort(a).compareTo(sortCol.sort(b));
      return desc ? -r : r;
    });

    double widthOf((_Col, double) c) => _dragWidth[c.$1.key] ?? c.$2;
    final total = cols.fold<double>(0, (sum, c) => sum + widthOf(c)) + 44;
    final border = BorderSide(color: p.line);

    Widget header((_Col, double) col) {
      final (c, _) = col;
      final width = widthOf(col);
      final sorted = sortKey == c.key;
      final label = Container(
        // The edge (6) and the cell's end line (1) share the width.
        width: width - 7,
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: K.s6),
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          children: [
            Flexible(
              child: Text(
                c.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.mute, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
            if (sorted) Icon(desc ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 13, color: p.mute),
          ],
        ),
      );
      return DragTarget<String>(
        onWillAcceptWithDetails: (d) => d.data != c.key,
        onAcceptWithDetails: (d) => _move(cols, d.data, c.key),
        builder: (context, candidates, _) => Container(
          decoration: BoxDecoration(border: BorderDirectional(end: border)),
          // Where a dragged column will land (drawn over, so it takes no room).
          foregroundDecoration: candidates.isNotEmpty
              ? BoxDecoration(
                  border: BorderDirectional(start: BorderSide(color: p.ink, width: 2)),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ContextMenuRegion(
                onMenu: (at) => _headerMenu(cols, c, at),
                child: Draggable<String>(
                  data: c.key,
                  feedback: Material(
                    color: p.surface,
                    elevation: 6,
                    borderRadius: BorderRadius.circular(6),
                    child: Opacity(opacity: .9, child: label),
                  ),
                  childWhenDragging: Opacity(opacity: .4, child: label),
                  child: Tooltip(
                    message: t('Click to sort · drag to move · right-click for more'),
                    waitDuration: const Duration(milliseconds: 900),
                    child: InkWell(key: ValueKey('col-${c.key}'), onTap: () => _sortBy(c.key), child: label),
                  ),
                ),
              ),
              // The edge: drag to resize, double-click for the default width.
              MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  key: ValueKey('col-edge-${c.key}'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => setState(() => _dragWidth[c.key] = width),
                  onHorizontalDragUpdate: (d) =>
                      setState(() => _dragWidth[c.key] = ((_dragWidth[c.key] ?? width) + (Directionality.of(context) == TextDirection.rtl ? -d.delta.dx : d.delta.dx)).clamp(_minWidth, _maxWidth)),
                  onHorizontalDragEnd: (_) {
                    final v = _dragWidth.remove(c.key);
                    if (v != null) _save([for (final x in cols) x.$1.key == c.key ? (x.$1, v) : x]);
                  },
                  onDoubleTap: () => _save([for (final x in cols) x.$1.key == c.key ? (x.$1, x.$1.width) : x]),
                  child: const SizedBox(width: 6, height: 34),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final hidden = [
      for (final c in all)
        if (!cols.any((x) => x.$1.key == c.key)) c,
    ];
    final addColumn = PopupMenuButton<String>(
      tooltip: t('Columns'),
      color: p.surface,
      icon: Icon(LcIcons.add, size: 18, color: p.mute),
      onSelected: (v) {
        if (v == 'reset') {
          _prefs.columns = null;
          setState(() {});
          return;
        }
        final c = all.firstWhere((x) => x.key == v);
        _save([...cols, (c, c.width)]);
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          height: 30,
          child: Text(
            hidden.isEmpty ? t('Every column is showing') : t('Add a column'),
            style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        for (final c in hidden) PopupMenuItem(value: c.key, child: Text(c.label)),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'reset', child: Text(t('Reset columns'))),
      ],
    );

    final table = SizedBox(
      width: total,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: border, top: border),
            ),
            child: Row(
              children: [
                for (final c in cols) header(c),
                // Dropping here moves a column to the end.
                DragTarget<String>(
                  onAcceptWithDetails: (d) => _move(cols, d.data, null),
                  builder: (context, candidates, _) => Container(
                    width: 44,
                    height: 34,
                    foregroundDecoration: candidates.isNotEmpty
                        ? BoxDecoration(
                            border: BorderDirectional(start: BorderSide(color: p.ink, width: 2)),
                          )
                        : null,
                    child: addColumn,
                  ),
                ),
              ],
            ),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(K.s14),
              child: Text(t('Nothing here yet.'), style: TextStyle(color: p.mute)),
            ),
          for (final i in items)
            ContextMenuRegion(
              onMenu: (at) => i.isSpace ? lcSpaceMenu(context, i.space!, at, onOpen: () => widget.onOpenSpace(i.id)) : lcPageMenu(context, i.page!, at, onOpen: () => widget.onOpenPage(i.id)),
              child: InkWell(
                key: ValueKey('row-${i.id}'),
                onTap: () => i.isSpace ? widget.onOpenSpace(i.id) : widget.onOpenPage(i.id),
                child: Container(
                  height: _rowHeight,
                  decoration: BoxDecoration(border: Border(bottom: border)),
                  child: Row(
                    children: [
                      for (final c in cols)
                        Container(
                          width: widthOf(c),
                          height: _rowHeight,
                          padding: const EdgeInsets.symmetric(horizontal: K.s6),
                          alignment: AlignmentDirectional.centerStart,
                          decoration: BoxDecoration(border: BorderDirectional(end: border)),
                          child: c.$1.cell(context, i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (final (v, l, n) in [('all', t('All'), w.lcTracks.length + w.lcPages.length), ('spaces', t('Spaces'), w.lcTracks.length), ('pages', t('Pages'), w.lcPages.length)])
              SoftPill(label: '$l · $n', tooltip: l, selected: show == v, onTap: () => setState(() => _prefs.show = v)),
          ],
        ),
        const SizedBox(height: K.s12),
        HScroll(child: table),
      ],
    );
  }
}
