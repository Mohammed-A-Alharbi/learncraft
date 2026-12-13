import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_features.dart';
import 'lc_menus.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_sources.dart' show lcOpenSource, lcSourceIcon;
import 'lc_space_icon.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// Where the shell can go: a kind plus an optional id.
typedef LcGo = void Function(String kind, [String? id]);

/// One place in LearnCraft's navigation.
class LcDestination {
  const LcDestination(this.kind, this.label, this.icon, {this.badge = 0, this.optional = true});
  final String kind, label;
  final IconData icon;
  final int badge;

  /// Can be hidden from the sidebar (Library and Settings always show).
  final bool optional;
}

/// LearnCraft's main places, in order.
List<LcDestination> lcDestinations(BuildContext context, {int companion = 0}) {
  final t = LcText.of(context);
  final w = context.watch<WorkspaceController>();
  final lc = context.watch<LcController>();
  return [
    LcDestination('home', t('Library'), LcIcons.library, optional: false),
    if (LcFeatures.cards) LcDestination('review', t('Review'), LcIcons.flashcards, badge: lc.dueCount()),
    LcDestination('questions', t('Open questions'), LcIcons.quiz, badge: w.lcQuestions.where((q) => q.open).length),
    LcDestination('graph', t('Graph'), LcIcons.graph),
    LcDestination('stats', t('Progress'), LcIcons.progress),
    LcDestination('plugins', t('Plugins'), Icons.extension_outlined),
    if (lc.local != null) LcDestination('companion', t('AI Companion'), Icons.auto_awesome_outlined, badge: companion),
    LcDestination('settings', t('Settings & backup'), LcIcons.settings, optional: false),
  ];
}

/// Sidebar preferences (per device).
class LcSidePrefs {
  LcSidePrefs(this._w);
  final WorkspaceController _w;
  bool get rail => _w.preferences.getBool('lc.side.rail') ?? false;
  set rail(bool v) => _w.preferences.setBool('lc.side.rail', v);
  Set<String> get hidden => (_w.preferences.getStringList('lc.side.hidden') ?? const []).toSet();
  set hidden(Set<String> v) => _w.preferences.setStringList('lc.side.hidden', v.toList());
  bool get loose => _w.preferences.getBool('lc.side.loose') ?? true;
  set loose(bool v) => _w.preferences.setBool('lc.side.loose', v);
  bool get pages => _w.preferences.getBool('lc.side.pages') ?? true;
  set pages(bool v) => _w.preferences.setBool('lc.side.pages', v);
  String get sort => _w.preferences.getString('lc.side.sort') ?? 'manual';

  /// Your order of the places at the top (their kinds); new ones go last.
  List<String> get order => _w.preferences.getStringList('lc.side.order') ?? const [];
  set order(List<String> v) => _w.preferences.setStringList('lc.side.order', v);

  /// [all] in your order.
  List<LcDestination> ordered(Iterable<LcDestination> all) {
    final rank = {for (final (i, k) in order.indexed) k: i};
    final list = all.toList();
    final base = {for (final (i, d) in list.indexed) d.kind: i};
    return list..sort((a, b) => (rank[a.kind] ?? 1000 + base[a.kind]!).compareTo(rank[b.kind] ?? 1000 + base[b.kind]!));
  }

  /// What is unfolded in the tree: `t:<space>`, `m:<module>`, and a
  /// space's `s:` (sources) and `q:` (open questions) folders.
  Set<String> get open => (_w.preferences.getStringList('lc.side.open') ?? const []).toSet();
  set open(Set<String> v) => _w.preferences.setStringList('lc.side.open', v.toList());
  set sort(String v) => _w.preferences.setString('lc.side.sort', v);
  List<String> get pins => _w.preferences.getStringList('lc.pins') ?? const [];

  /// Width of the open sidebar, dragged by its edge.
  static const minWidth = 200.0, maxWidth = 480.0;
  double get width => (_w.preferences.getDouble('lc.side.width') ?? LcSidebar.wide).clamp(minWidth, maxWidth);
  set width(double v) => _w.preferences.setDouble('lc.side.width', v.clamp(minWidth, maxWidth));

  /// Width of a page's side panel (connections, questions).
  static const minPanel = 220.0, maxPanel = 620.0, defaultPanel = 300.0;
  double get panel => (_w.preferences.getDouble('lc.panel.width') ?? defaultPanel).clamp(minPanel, maxPanel);
  set panel(double v) => _w.preferences.setDouble('lc.panel.width', v.clamp(minPanel, maxPanel));

  /// True while an edge is being dragged (widths follow without animating).
  static bool dragging = false;
  set pins(List<String> v) => _w.preferences.setStringList('lc.pins', v);
}

/// Pins or unpins a page in the sidebar.
void lcTogglePin(WorkspaceController w, String pageId) {
  final prefs = LcSidePrefs(w);
  final pins = [...prefs.pins];
  pins.contains(pageId) ? pins.remove(pageId) : pins.insert(0, pageId);
  prefs.pins = pins;
  lcSideChanged.value++;
}

/// Bumped when sidebar preferences change elsewhere (e.g. pinning a page
/// from its own menu).
final lcSideChanged = ValueNotifier(0);

/// A thin edge you drag to make the panel beside it wider or narrower;
/// double-click puts it back. [grow] is +1 when dragging toward the end side
/// widens the panel, -1 when it narrows it.
class LcResizeEdge extends StatefulWidget {
  const LcResizeEdge({super.key, required this.onDrag, required this.onReset, this.grow = 1, this.tooltip = 'Drag to resize'});
  final ValueChanged<double> onDrag;
  final VoidCallback onReset;
  final double grow;
  final String tooltip;
  @override
  State<LcResizeEdge> createState() => _LcResizeEdgeState();
}

class _LcResizeEdgeState extends State<LcResizeEdge> {
  bool _hover = false, _drag = false;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final active = _hover || _drag;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 900),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: widget.onReset,
          onHorizontalDragStart: (_) {
            LcSidePrefs.dragging = true;
            setState(() => _drag = true);
          },
          onHorizontalDragUpdate: (e) => widget.onDrag(e.delta.dx * (rtl ? -1 : 1) * widget.grow),
          onHorizontalDragEnd: (_) {
            LcSidePrefs.dragging = false;
            setState(() => _drag = false);
          },
          onHorizontalDragCancel: () {
            LcSidePrefs.dragging = false;
            setState(() => _drag = false);
          },
          child: SizedBox(
            width: 9,
            child: Center(
              child: AnimatedContainer(
                duration: K.state,
                width: active ? 3 : 1,
                decoration: BoxDecoration(color: active ? p.gradients[1][1] : Colors.transparent, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LcSidebar extends StatefulWidget {
  const LcSidebar({
    super.key,
    required this.kind,
    required this.id,
    required this.currentTrack,
    required this.companion,
    required this.onGo,
    required this.onNewTrack,
    required this.onNewPage,
    required this.onSearch,
    required this.onEditTrack,
  });
  final String kind;
  final String? id, currentTrack;
  final int companion;
  final LcGo onGo;
  final VoidCallback onNewTrack, onSearch;
  final VoidCallback? onNewPage;
  final ValueChanged<LcTrack> onEditTrack;

  /// Width when open / folded to icons.
  static const wide = 272.0, narrow = 68.0;

  @override
  State<LcSidebar> createState() => _LcSidebarState();
}

class _LcSidebarState extends State<LcSidebar> {
  /// Unfolded spaces, modules and folders (see [LcSidePrefs.open]).
  late final Set<String> _open = _prefs.open;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(LcSidebar old) {
    super.didUpdateWidget(old);
    if (old.currentTrack != widget.currentTrack || old.id != widget.id || old.kind != widget.kind) _reveal();
  }

  /// Unfolds the space you went to and the module of the page you opened.
  void _reveal() {
    final w = context.read<WorkspaceController>();
    final add = <String>{if (widget.currentTrack != null) 't:${widget.currentTrack}', if (widget.kind == 'page' && w.lcPage(widget.id)?.module != null) 'm:${w.lcPage(widget.id)!.module}'};
    if (add.every(_open.contains)) return;
    _open.addAll(add);
    _prefs.open = _open;
  }

  bool _isOpen(String key) => _open.contains(key);
  void _toggle(String key) {
    _set(() => _open.contains(key) ? _open.remove(key) : _open.add(key));
    _prefs.open = _open;
  }

  /// A place at the top (Library, Graph…): drag it to reorder, right-click
  /// to hide it or move it.
  Widget _place(LcDestination d, List<LcDestination> all) {
    final row = _Row(icon: d.icon, label: d.label, selected: widget.kind == d.kind, badge: d.badge, onTap: () => widget.onGo(d.kind), onSecondary: (at) => _placeMenu(d, all, at));
    return _Drop<LcDestination>(
      key: ValueKey('drop-place-${d.kind}'),
      accept: (x) => x.kind != d.kind,
      onDrop: (x) => _movePlace(all, x.kind, before: d.kind),
      child: _DragSource<LcDestination>(data: d, label: d.label, icon: d.icon, onStart: () => _dragStart(LcDestination), onEnd: _dragEnd, onTouchMenu: () => _placeMenu(d, all, null), child: row),
    );
  }

  /// Puts place [kind] just before [before] (or [by] steps along).
  void _movePlace(List<LcDestination> all, String kind, {String? before, int by = 0}) {
    _dragEnd();
    final kinds = [for (final d in all) d.kind];
    final from = kinds.indexOf(kind);
    if (from < 0) return;
    kinds.removeAt(from);
    var to = before != null ? kinds.indexOf(before) : from + by;
    to = to.clamp(0, kinds.length);
    kinds.insert(to, kind);
    _set(() => _prefs.order = kinds);
  }

  Future<void> _placeMenu(LcDestination d, List<LcDestination> all, Offset? at) async {
    final t = LcText.read(context);
    final i = all.indexWhere((x) => x.kind == d.kind);
    final choice = await showContextMenu(
      context,
      at: at,
      title: d.label,
      items: [
        LcMenuItem('up', t('Move up'), icon: LcIcons.chevronUp, enabled: i > 0),
        LcMenuItem('down', t('Move down'), icon: LcIcons.chevronDown, enabled: i < all.length - 1),
        if (d.optional) ...[const LcMenuItem.divider(), LcMenuItem('hide', t('Hide from the sidebar'), icon: Icons.visibility_off_outlined)],
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'up' || 'down':
        _movePlace(all, d.kind, by: choice == 'up' ? -1 : 1);
      case 'hide':
        _set(() => _prefs.hidden = {..._prefs.hidden, d.kind});
        lcSay(context, t('Hidden. Bring it back from the sidebar settings (the sliders button).'));
    }
  }

  /// Folds every space, module and folder (the status groups stay).
  void _collapseAll() {
    _set(_open.clear);
    _prefs.open = _open;
  }

  /// What is being dragged in the tree: a space shows the status bar.
  Type? _dragging;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _dragStart(Type kind) => _set(() => _dragging = kind);
  void _dragEnd() {
    if (mounted && _dragging != null) _set(() => _dragging = null);
  }

  /// Scrolls the tree while a drag hovers near its top or bottom edge.
  void _edgeScroll(PointerMoveEvent e) {
    if (_dragging == null || !_scroll.hasClients) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final y = box.globalToLocal(e.position).dy, h = box.size.height;
    final step = y < 120 ? -14.0 : (y > h - 60 ? 14.0 : 0.0);
    if (step == 0) return;
    final pos = _scroll.position;
    _scroll.jumpTo((pos.pixels + step).clamp(pos.minScrollExtent, pos.maxScrollExtent));
  }

  Future<void> _movePage(LcPage page, {required String? track, String? module, LcPage? before}) async {
    _dragEnd();
    if (before?.id == page.id) return;
    await lcRun(context, () => context.read<LcController>().placePage(page, track: track, module: module, before: before));
  }

  Future<void> _moveSpace(LcTrack track, LcTrackStatus status, {Object? before}) async {
    _dragEnd();
    if (before is LcTrack && before.id == track.id) return;
    if (before != null) _useOwnOrder();
    await lcRun(context, () => context.read<LcController>().placeTrack(track, status: status, before: before));
  }

  Future<void> _moveMark(LcSideMark mark, LcTrackStatus status, {Object? before}) async {
    _dragEnd();
    if (before is LcSideMark && before.id == mark.id) return;
    _useOwnOrder();
    await lcRun(context, () => context.read<LcController>().placeMark(mark, status: status, before: before));
  }

  /// Reordering by hand only shows in "Your order"; switch to it, and say so.
  void _useOwnOrder() {
    if (_prefs.sort == 'manual') return;
    _set(() => _prefs.sort = 'manual');
    lcSay(context, LcText.read(context)('Spaces are now in your order.'));
  }

  /// Spaces, dividers and headings of one status group, as shown.
  List<Object> _groupItems(LcTrackStatus status) {
    if (_prefs.sort != 'manual') return _sorted(context.read<WorkspaceController>().lcTracks.where((x) => x.status == status));
    return [
      for (final x in context.read<LcController>().sideItems)
        if ((x is LcTrack ? x.status : (x as LcSideMark).status) == status) x,
    ];
  }

  Future<void> _addMark(LcMarkKind kind, {LcTrackStatus status = LcTrackStatus.active, Object? before}) async {
    final t = LcText.read(context);
    var title = '';
    if (kind == LcMarkKind.heading) {
      final got = await lcPrompt(context, title: t('New heading'), label: t('Heading'), icon: Icons.title_rounded);
      if (got == null || got.trim().isEmpty || !mounted) return;
      title = got;
    }
    _useOwnOrder();
    await lcRun(context, () => context.read<LcController>().addMark(kind, title: title, status: status, before: before));
  }

  Future<void> _groupMenu(LcTrackStatus status, Offset? at) async {
    if (!context.read<LcController>().authoring) return;
    final t = LcText.read(context);
    final choice = await showContextMenu(
      context,
      at: at,
      title: lcStatusName(t, status),
      items: [
        LcMenuItem('heading', t('Add a heading'), icon: Icons.title_rounded),
        LcMenuItem('line', t('Add a divider'), icon: Icons.horizontal_rule_rounded),
      ],
    );
    if (choice == null || !mounted) return;
    await _addMark(choice == 'line' ? LcMarkKind.line : LcMarkKind.heading, status: status);
  }

  Future<void> _markMenu(LcSideMark m, Offset? at) async {
    final lc = context.read<LcController>();
    if (!lc.authoring) return;
    final t = LcText.read(context);
    final heading = m.kind == LcMarkKind.heading;
    final choice = await showContextMenu(
      context,
      at: at,
      title: heading ? m.title : t('Divider'),
      items: [
        if (heading) LcMenuItem('rename', t('Rename…'), icon: LcIcons.edit),
        LcMenuItem('turn', heading ? t('Turn into a divider') : t('Turn into a heading'), icon: heading ? Icons.horizontal_rule_rounded : Icons.title_rounded),
        const LcMenuItem.divider(),
        LcMenuItem('up', t('Move up'), icon: LcIcons.chevronUp),
        LcMenuItem('down', t('Move down'), icon: LcIcons.chevronDown),
        LcMenuItem.header(t('Move to')),
        for (final s in LcTrackStatus.values) LcMenuItem('status:${s.name}', lcStatusName(t, s), icon: lcStatusIcon(s), checked: s == m.status, enabled: s != m.status),
        const LcMenuItem.divider(),
        LcMenuItem('delete', heading ? t('Delete heading') : t('Delete divider'), icon: LcIcons.delete, destructive: true),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'rename':
        final title = await lcPrompt(context, title: t('Rename heading'), label: t('Heading'), initial: m.title, icon: Icons.title_rounded);
        if (title != null && title.trim().isNotEmpty && mounted) await lcRun(context, () => lc.saveMark(m.copyWith(title: title.trim())));
      case 'turn':
        if (heading) {
          await lcRun(context, () => lc.saveMark(m.copyWith(kind: LcMarkKind.line)));
        } else {
          final title = await lcPrompt(context, title: t('New heading'), label: t('Heading'), icon: Icons.title_rounded);
          if (title != null && title.trim().isNotEmpty && mounted) await lcRun(context, () => lc.saveMark(m.copyWith(kind: LcMarkKind.heading, title: title.trim())));
        }
      case 'up' || 'down':
        _useOwnOrder();
        await lcRun(context, () => lc.nudgeSide(m, choice == 'up' ? -1 : 1));
      case 'delete':
        await lcRun(context, () => lc.deleteMark(m));
      default:
        if (choice.startsWith('status:')) await _moveMark(m, LcTrackStatus.values.byName(choice.substring(7)));
    }
  }

  /// The Tags section: one fold per tag (folded at first), and the spaces
  /// with no tag. Drop a space on a tag to tag it.
  List<Widget> _tagGroups(Widget Function(String, {List<Widget> trailing}) label) {
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    if (w.lcTracks.isEmpty) return const [];
    final tags = w.lcSpaceTags;
    final untagged = _sorted(w.lcTracks.where((x) => x.tags.isEmpty));
    Widget header(IconData icon, String text, bool open) => Padding(
      padding: const EdgeInsetsDirectional.only(start: K.s12, top: K.s12, bottom: 4, end: K.s6),
      child: Row(
        children: [
          Icon(icon, size: 15, color: p.mute),
          const SizedBox(width: K.s6),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.mute, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          Icon(open ? LcIcons.chevronUp : LcIcons.chevronDown, size: 18, color: p.mute),
        ],
      ),
    );
    Widget row(LcTrack tr) => _Row(
      label: tr.name,
      selected: widget.kind == 'track' && widget.id == tr.id,
      leading: LcSpaceMark(track: tr),
      trailing: Text('${w.lcPagesOf(tr.id).length}', style: TextStyle(color: p.mute, fontSize: 12)),
      onTap: () => widget.onGo('track', tr.id),
      onSecondary: (pos) => _spaceMenu(tr, pos),
    );
    return [
      label(
        t('TAGS'),
        trailing: [
          if (lc.authoring)
            IconButton(
              key: const ValueKey('side-new-tag'),
              tooltip: t('New tag'),
              icon: Icon(LcIcons.add, color: p.mute, size: 20),
              onPressed: () => lcChooseTagSpaces(context),
            ),
        ],
      ),
      if (tags.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: K.s6),
          child: Text(t('Tag spaces to group them here.'), style: TextStyle(color: p.mute, fontSize: 12.5)),
        ),
      for (final tag in tags)
        LcFold(
          key: ValueKey('fold-tag-${tag.toLowerCase()}'),
          id: 'side-tag-${tag.toLowerCase()}',
          header: (open) => _Drop<LcTrack>(
            onDrop: (tr) => _tagSpace(tr, tag),
            accept: (tr) => !tr.hasTag(tag),
            child: ContextMenuRegion(enabled: lc.authoring, onMenu: (pos) => _tagMenu(tag, pos), child: header(LcIcons.tag, '$tag · ${w.lcTracks.where((x) => x.hasTag(tag)).length}', open)),
          ),
          children: [for (final tr in _sorted(w.lcTracks.where((x) => x.hasTag(tag)))) row(tr)],
        ),
      if (tags.isNotEmpty && untagged.isNotEmpty)
        LcFold(
          key: const ValueKey('fold-untagged'),
          id: 'side-untagged',
          header: (open) => header(Icons.label_off_outlined, t('No tag · {n}', {'n': untagged.length}), open),
          children: [for (final tr in untagged) row(tr)],
        ),
    ];
  }

  Future<void> _tagSpace(LcTrack tr, String tag) async {
    _dragEnd();
    await lcRun(context, () => context.read<LcController>().saveTrack(tr.copyWith(tags: lcCleanTags([...tr.tags, tag]))));
  }

  Future<void> _tagMenu(String tag, Offset? at) async {
    final t = LcText.read(context);
    final lc = context.read<LcController>();
    final choice = await showContextMenu(
      context,
      at: at,
      title: '#$tag',
      items: [
        LcMenuItem('spaces', t('Choose spaces…'), icon: Icons.checklist_rounded),
        LcMenuItem('rename', t('Rename tag…'), icon: LcIcons.edit),
        const LcMenuItem.divider(),
        LcMenuItem('delete', t('Delete tag'), icon: LcIcons.delete, destructive: true),
      ],
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'spaces':
        await lcChooseTagSpaces(context, tag: tag);
      case 'rename':
        final name = await lcPrompt(context, title: t('Rename tag'), label: t('Tag'), initial: tag, icon: LcIcons.tag);
        if (name != null && name.trim().isNotEmpty && mounted) await lcRun(context, () => lc.renameSpaceTag(tag, name));
      case 'delete':
        final ok = await lcConfirm(
          context,
          icon: LcIcons.delete,
          label: t('Delete tag'),
          title: t('Delete #{t}?', {'t': tag}),
          message: t('The tag is taken off its spaces. The spaces stay.'),
          confirmLabel: t('Delete'),
          cancelLabel: t('Cancel'),
          destructive: true,
        );
        if (ok && mounted) await lcRun(context, () => lc.deleteSpaceTag(tag));
    }
  }

  /// A divider or heading among the spaces.
  Widget _mark(LcSideMark m) {
    final p = context.palette;
    final edit = context.read<LcController>().authoring;
    final heading = m.kind == LcMarkKind.heading;
    final body = ContextMenuRegion(
      enabled: edit,
      longPress: false,
      onMenu: (pos) => _markMenu(m, pos),
      child: Container(
        key: ValueKey('mark-${m.id}'),
        color: Colors.transparent, // the whole strip takes pointers
        padding: heading ? const EdgeInsetsDirectional.only(start: K.s12, end: K.s6, top: K.s12, bottom: 4) : const EdgeInsets.symmetric(horizontal: K.s12, vertical: 9),
        child: heading
            ? Text(
                m.title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.mute, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: .8),
              )
            : Container(height: 1, color: p.line),
      ),
    );
    if (!edit) return body;
    return _Drop<LcTrack>(
      onDrop: (tr) => _moveSpace(tr, m.status, before: m),
      child: _Drop<LcSideMark>(
        onDrop: (x) => _moveMark(x, m.status, before: m),
        accept: (x) => x.id != m.id,
        child: _DragSource<LcSideMark>(
          data: m,
          label: heading ? m.title : LcText.read(context)('Divider'),
          icon: heading ? Icons.title_rounded : Icons.horizontal_rule_rounded,
          onStart: () => _dragStart(LcSideMark),
          onEnd: _dragEnd,
          onTouchMenu: () => _markMenu(m, null),
          child: body,
        ),
      ),
    );
  }

  LcSidePrefs get _prefs => LcSidePrefs(context.read<WorkspaceController>());

  void _set(VoidCallback change) => setState(change);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: lcSideChanged, builder: (context, _, _) => _build(context));

  Widget _build(BuildContext context) {
    final rail = _prefs.rail;
    final p = context.palette;
    return AnimatedContainer(
      duration: LcSidePrefs.dragging ? Duration.zero : K.state,
      curve: K.ease,
      width: rail ? LcSidebar.narrow : _prefs.width,
      decoration: BoxDecoration(
        color: p.surface,
        border: BorderDirectional(end: BorderSide(color: p.line)),
      ),
      // While it folds or unfolds, show whichever layout fits the width now.
      child: ClipRect(child: LayoutBuilder(builder: (context, box) => box.maxWidth < LcSidePrefs.minWidth ? _rail(context) : _full(context))),
    );
  }

  // -------------------------------------------------------------------------
  // Folded: icons only
  // -------------------------------------------------------------------------

  Widget _rail(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final w = context.watch<WorkspaceController>();
    final hidden = _prefs.hidden;
    final dests = _prefs.ordered(lcDestinations(context, companion: widget.companion).where((d) => !d.optional || !hidden.contains(d.kind)));
    Widget icon(IconData icon, String tip, VoidCallback onTap, {bool selected = false, int badge = 0, Widget? child}) => Tooltip(
      message: tip,
      preferBelow: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: selected ? p.field : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              width: 46,
              height: 42,
              child: Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                backgroundColor: p.gradients[1][1],
                child: Center(child: child ?? Icon(icon, size: 21, color: selected ? p.ink : p.mute)),
              ),
            ),
          ),
        ),
      ),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(11, K.s12, 11, navClearance(context) + K.s12),
      children: [
        icon(Icons.keyboard_double_arrow_right_rounded, t('Open the sidebar'), () => _set(() => _prefs.rail = false)),
        icon(LcIcons.search, t('Find (Ctrl+K)'), widget.onSearch),
        const Divider(height: K.s14),
        for (final d in dests) icon(d.icon, d.label, () => widget.onGo(d.kind), selected: widget.kind == d.kind, badge: d.badge),
        const Divider(height: K.s14),
        for (final tr in _sorted(w.lcTracks.where((x) => x.status == LcTrackStatus.active || x.status == LcTrackStatus.planned)))
          icon(
            Icons.circle,
            tr.name,
            () => widget.onGo('track', tr.id),
            selected: widget.currentTrack == tr.id,
            child: tr.icon.isNotEmpty
                ? LcSpaceBadge(track: tr, size: 30)
                : Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(gradient: K.grad(p.gradients[tr.tone]), shape: BoxShape.circle),
                    child: Text(
                      tr.name.isEmpty ? '?' : tr.name.characters.first.toUpperCase(),
                      style: TextStyle(color: Palette.on(p.gradients[tr.tone][1]), fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
          ),
        icon(LcIcons.add, t('New space'), widget.onNewTrack),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Open
  // -------------------------------------------------------------------------

  List<LcTrack> _sorted(Iterable<LcTrack> tracks) {
    final w = context.read<WorkspaceController>();
    final list = tracks.toList();
    switch (_prefs.sort) {
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case 'recent':
        DateTime last(LcTrack t) => w.lcPagesOf(t.id).map((p) => p.updated ?? DateTime(0)).fold(t.created ?? DateTime(0), (a, b) => b.isAfter(a) ? b : a);
        list.sort((a, b) => last(b).compareTo(last(a)));
      default:
        list.sort((a, b) => a.order.compareTo(b.order));
    }
    return list;
  }

  Widget _full(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.watch<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final prefs = _prefs;
    final hidden = prefs.hidden;
    final dests = prefs.ordered(lcDestinations(context, companion: widget.companion));
    final pins = [for (final id in prefs.pins) ?w.lcPage(id)];
    final loose = w.lcPages.where((x) => x.track == null && x.daily == null).toList();

    Widget label(String text, {List<Widget> trailing = const []}) => Padding(
      padding: const EdgeInsetsDirectional.only(start: K.s12, top: K.s14, bottom: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: p.mute, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: .8),
            ),
          ),
          ...trailing,
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: search, new, customize, fold.
        Padding(
          padding: const EdgeInsets.fromLTRB(K.s12, K.s12, K.s6, K.s6),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: p.field,
                  borderRadius: BorderRadius.circular(K.rInput),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(K.rInput),
                    onTap: widget.onSearch,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 10),
                      child: Row(
                        children: [
                          Icon(LcIcons.search, size: 19, color: p.mute),
                          const SizedBox(width: K.s6),
                          Expanded(
                            child: Text(t('Find…'), style: TextStyle(color: p.mute)),
                          ),
                          Text('Ctrl K', style: TextStyle(color: p.mute, fontSize: 11.5)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _CustomizeMenu(prefs: prefs, destinations: dests, onChanged: () => _set(() {})),
              IconButton(
                tooltip: t('Fold the sidebar'),
                icon: Icon(Icons.keyboard_double_arrow_left_rounded, color: p.mute, size: 20),
                onPressed: () => _set(() => prefs.rail = true),
              ),
            ],
          ),
        ),
        if (lc.authoring && lc.local != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(K.s12, 0, K.s12, K.s6),
            child: Row(
              children: [
                Expanded(
                  child: _NewButton(icon: LcIcons.add, label: t('Space'), tooltip: t('New space'), onTap: widget.onNewTrack),
                ),
                const SizedBox(width: K.s6),
                Expanded(
                  child: _NewButton(icon: LcIcons.edit, label: t('Page'), tooltip: t('New page (Ctrl+N)'), onTap: widget.onNewPage),
                ),
              ],
            ),
          ),
        Expanded(
          child: Listener(
            onPointerMove: _edgeScroll,
            onPointerUp: (_) => _dragEnd(),
            onPointerCancel: (_) => _dragEnd(),
            child: ListView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(K.s12, 0, K.s12, navClearance(context) + K.s18),
              children: [
                for (final d in dests)
                  if (!d.optional || !hidden.contains(d.kind)) _place(d, dests),
                _SideDivider(),
                if (pins.isNotEmpty) ...[
                  label(t('PINNED')),
                  for (final x in pins)
                    _Row(
                      icon: LcIcons.pin,
                      label: x.title,
                      dense: true,
                      selected: widget.kind == 'page' && widget.id == x.id,
                      onTap: () => widget.onGo('page', x.id),
                      onSecondary: (pos) => _pageMenu(x, pos),
                    ),
                ],
                label(
                  t('SPACES'),
                  trailing: [
                    IconButton(
                      key: const ValueKey('side-collapse-all'),
                      tooltip: t('Collapse all'),
                      icon: Icon(Icons.unfold_less_rounded, size: 18, color: p.mute),
                      onPressed: _open.isEmpty ? null : _collapseAll,
                    ),
                    PopupMenuButton<String>(
                      tooltip: t('Sort spaces'),
                      color: p.surface,
                      icon: Icon(LcIcons.sort, size: 18, color: p.mute),
                      onSelected: (v) => _set(() => prefs.sort = v),
                      itemBuilder: (_) => [
                        for (final (v, l) in [('manual', t('Your order')), ('name', t('Name')), ('recent', t('Recently edited'))])
                          CheckedPopupMenuItem(value: v, checked: prefs.sort == v, child: Text(l)),
                      ],
                    ),
                    if (lc.authoring)
                      PopupMenuButton<String>(
                        key: const ValueKey('side-add'),
                        tooltip: t('Add to the sidebar'),
                        color: p.surface,
                        icon: Icon(LcIcons.add, color: p.mute, size: 20),
                        onSelected: (v) => switch (v) {
                          'heading' => _addMark(LcMarkKind.heading),
                          'line' => _addMark(LcMarkKind.line),
                          _ => widget.onNewTrack(),
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'space', child: _menuLine(LcIcons.add, t('New space'))),
                          PopupMenuItem(value: 'heading', child: _menuLine(Icons.title_rounded, t('Heading'))),
                          PopupMenuItem(value: 'line', child: _menuLine(Icons.horizontal_rule_rounded, t('Divider'))),
                        ],
                      ),
                  ],
                ),
                if (w.lcTracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: K.s6),
                    child: Text(t('No spaces yet.'), style: TextStyle(color: p.mute, fontSize: 13)),
                  ),
                if (_dragging == LcTrack)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(K.s6, 2, K.s6, K.s6),
                    child: Wrap(
                      spacing: K.s6,
                      runSpacing: K.s6,
                      children: [
                        for (final s in LcTrackStatus.values)
                          _Drop<LcTrack>(
                            key: ValueKey('drop-status-${s.name}'),
                            onDrop: (tr) => _moveSpace(tr, s),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                border: Border.all(color: p.line),
                                borderRadius: BorderRadius.circular(K.rChip),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(lcStatusIcon(s), size: 14, color: p.mute),
                                  const SizedBox(width: 4),
                                  Text(lcStatusName(t, s), style: TextStyle(color: p.ink, fontSize: 12.5)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                // One fold per status; Active starts open, the rest folded.
                for (final status in _statusOrder)
                  if (w.lcTracks.any((x) => x.status == status) || (prefs.sort == 'manual' && w.lcMarks.any((x) => x.status == status)))
                    LcFold(
                      key: ValueKey('fold-${status.name}'),
                      id: 'side-${status.name}',
                      initiallyOpen: status == LcTrackStatus.active,
                      open: w.lcTracks.any((x) => x.id == widget.currentTrack && x.status == status),
                      header: (open) => _Drop<LcTrack>(
                        onDrop: (tr) => _moveSpace(tr, status),
                        child: _Drop<LcSideMark>(
                          onDrop: (m) => _moveMark(m, status),
                          child: ContextMenuRegion(
                            enabled: lc.authoring,
                            onMenu: (pos) => _groupMenu(status, pos),
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(start: K.s12, top: K.s12, bottom: 4, end: K.s6),
                              child: Row(
                                children: [
                                  Icon(lcStatusIcon(status), size: 15, color: p.mute),
                                  const SizedBox(width: K.s6),
                                  Expanded(
                                    child: Text(
                                      '${lcStatusName(t, status)} · ${w.lcTracks.where((x) => x.status == status).length}',
                                      style: TextStyle(color: p.mute, fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                  ),
                                  Icon(open ? LcIcons.chevronUp : LcIcons.chevronDown, size: 18, color: p.mute),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      children: [
                        for (final x in _groupItems(status))
                          if (x is LcTrack) ..._space(x) else _mark(x as LcSideMark),
                      ],
                    ),
                _SideDivider(),
                ..._tagGroups(label),
                if (prefs.loose && loose.isNotEmpty)
                  LcFold(
                    id: 'side-loose',
                    open: widget.kind == 'page' && loose.any((x) => x.id == widget.id),
                    header: (open) => _Drop<LcPage>(
                      onDrop: (x) => _movePage(x, track: null),
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: K.s12, top: K.s14, bottom: 2, end: K.s6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                t('LOOSE PAGES · {n}', {'n': loose.length}),
                                style: TextStyle(color: p.mute, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: .8),
                              ),
                            ),
                            Icon(open ? LcIcons.chevronUp : LcIcons.chevronDown, size: 18, color: p.mute),
                          ],
                        ),
                      ),
                    ),
                    children: [
                      for (final x in loose)
                        _pageRow(
                          x,
                          _Row(
                            icon: LcIcons.notes,
                            label: x.title,
                            dense: true,
                            selected: widget.kind == 'page' && widget.id == x.id,
                            onTap: () => widget.onGo('page', x.id),
                            onSecondary: (pos) => _pageMenu(x, pos),
                            longPress: !lc.authoring,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Sidebar groups, top to bottom.
  static const _statusOrder = [LcTrackStatus.active, LcTrackStatus.planned, LcTrackStatus.paused, LcTrackStatus.done, LcTrackStatus.archived];

  /// A space row and, when it is open, its modules and pages.
  List<Widget> _space(LcTrack tr) {
    final w = context.read<WorkspaceController>();
    final p = context.palette;
    final t = LcText.of(context);
    final open = _prefs.pages && _isOpen('t:${tr.id}');
    final edit = context.read<LcController>().authoring;
    final spaceRow = _Row(
      label: tr.name,
      selected: widget.kind == 'track' && widget.id == tr.id,
      leading: LcSpaceMark(track: tr),
      trailing: _Count(
        w.lcPagesOf(tr.id).length,
        twisty: _prefs.pages ? _Twisty(key: ValueKey('twisty-t:${tr.id}'), open: open, onTap: () => _toggle('t:${tr.id}')) : null,
      ),
      onTap: () => widget.onGo('track', tr.id),
      onSecondary: (pos) => _spaceMenu(tr, pos),
      longPress: !edit,
    );
    final rows = <Widget>[
      if (!edit)
        spaceRow
      else
        _Drop<LcTrack>(
          key: ValueKey('drop-space-${tr.id}'),
          onDrop: (moved) => _moveSpace(moved, tr.status, before: tr),
          accept: (moved) => moved.id != tr.id,
          child: _Drop<LcSideMark>(
            onDrop: (m) => _moveMark(m, tr.status, before: tr),
            child: _Drop<LcPage>(
              onDrop: (x) => _movePage(x, track: tr.id),
              accept: (x) => x.track != tr.id || x.module != null,
              child: _DragSource<LcTrack>(
                data: tr,
                label: tr.name,
                icon: LcIcons.folder,
                onStart: () => _dragStart(LcTrack),
                onEnd: _dragEnd,
                onTouchMenu: () => _spaceMenu(tr, null),
                child: spaceRow,
              ),
            ),
          ),
        ),
    ];
    if (!open) return rows;
    Widget page(LcPage x) => _pageRow(
      x,
      _Row(
        label: x.title,
        dense: true,
        selected: widget.kind == 'page' && widget.id == x.id,
        leading: _ConfidenceDot(level: x.confidence, canvas: x.isCanvas),
        onTap: () => widget.onGo('page', x.id),
        onSecondary: (pos) => _pageMenu(x, pos),
        longPress: !edit,
      ),
    );
    // A folder in the tree: its row, then its items under a guide line.
    Widget folder(String key, IconData icon, String label, int count, List<Widget> children, {IconData? openIcon, Widget Function(Widget row)? wrap}) {
      final unfolded = _isOpen(key);
      final row = _Row(
        label: label,
        dense: true,
        leading: Icon(unfolded ? openIcon ?? icon : icon, size: 16, color: p.mute),
        trailing: _Count(count, twisty: _Twisty(open: unfolded)),
        onTap: () => _toggle(key),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          wrap?.call(row) ?? row,
          if (unfolded && children.isNotEmpty) _Branch(children: children),
        ],
      );
    }

    final items = <Widget>[];
    for (final m in w.lcModulesOf(tr.id)) {
      final pages = w.lcPagesOf(tr.id, module: m.id);
      items.add(
        folder(
          'm:${m.id}',
          LcIcons.folder,
          m.name,
          pages.length,
          [for (final x in pages) page(x)],
          openIcon: Icons.folder_open_outlined,
          wrap: !edit
              ? null
              : (row) => _Drop<LcPage>(
                  key: ValueKey('drop-module-${m.id}'),
                  onDrop: (x) {
                    _open.add('m:${m.id}');
                    _prefs.open = _open;
                    _movePage(x, track: m.track, module: m.id);
                  },
                  accept: (x) => x.module != m.id,
                  child: row,
                ),
        ),
      );
    }
    for (final x in w.lcPagesOf(tr.id).where((x) => x.module == null)) {
      items.add(page(x));
    }
    if (w.lcPagesOf(tr.id).isEmpty) {
      items.add(
        Padding(
          padding: const EdgeInsetsDirectional.only(start: K.s12, top: 4, bottom: 6),
          child: Text(t('No pages yet'), style: TextStyle(color: p.mute, fontSize: 12.5)),
        ),
      );
    }
    final sources = w.lcSources.where((s) => s.track == tr.id).toList();
    if (sources.isNotEmpty) {
      items.add(
        folder('s:${tr.id}', LcIcons.link, t('Sources'), sources.length, [
          for (final s in sources)
            _Row(
              label: s.title.isEmpty ? s.host : s.title,
              dense: true,
              selected: widget.kind == 'pdf' && widget.id == s.id,
              leading: Icon(lcSourceIcon(s), size: 15, color: p.mute),
              onTap: () async {
                final ok = await lcOpenSource(context, s, onOpenPdf: (id) => widget.onGo('pdf', id));
                if (!ok) widget.onGo('track', tr.id);
              },
            ),
        ]),
      );
    }
    final questions = w.lcQuestions.where((q) => q.track == tr.id && q.open).toList();
    if (questions.isNotEmpty) {
      items.add(
        folder('q:${tr.id}', LcIcons.quiz, t('Open questions'), questions.length, [
          for (final q in questions)
            _Row(
              label: q.text,
              dense: true,
              leading: Icon(Icons.help_outline_rounded, size: 15, color: p.mute),
              onTap: () => q.page != null && w.lcPage(q.page) != null ? widget.onGo('page', q.page) : widget.onGo('track', tr.id),
            ),
        ]),
      );
    }
    if (tr.plugins.contains('aimate') && context.read<LcController>().local != null) {
      items.add(
        _Row(
          label: t('AI chats'),
          dense: true,
          selected: widget.kind == 'chats' && widget.id == tr.id,
          leading: Icon(Icons.smart_toy_outlined, size: 16, color: p.mute),
          onTap: () => widget.onGo('chats', tr.id),
        ),
      );
    }
    rows.add(_Branch(children: items));
    return rows;
  }

  /// A page row that can be dragged to another module, space or place, and
  /// takes pages dropped on it (they go just above it).
  Widget _pageRow(LcPage x, _Row row) {
    if (!context.read<LcController>().authoring) return row;
    return _Drop<LcPage>(
      key: ValueKey('drop-page-${x.id}'),
      onDrop: (moved) => _movePage(moved, track: x.track, module: x.module, before: x),
      accept: (moved) => moved.id != x.id,
      child: _DragSource<LcPage>(
        data: x,
        label: x.title,
        icon: x.isCanvas ? Icons.gesture_rounded : LcIcons.notes,
        onStart: () => _dragStart(LcPage),
        onEnd: _dragEnd,
        onTouchMenu: () => _pageMenu(x, null),
        child: row,
      ),
    );
  }

  Future<void> _spaceMenu(LcTrack tr, Offset? at) => lcSpaceMenu(context, tr, at, onOpen: () => widget.onGo('track', tr.id));

  Future<void> _pageMenu(LcPage x, Offset? at) async {
    await lcPageMenu(context, x, at, onOpen: () => widget.onGo('page', x.id));
    if (mounted) _set(() {});
  }
}

/// The items under an unfolded space or folder, behind a thin guide line
/// that starts under the parent's icon.
class _Branch extends StatelessWidget {
  const _Branch({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 21, top: 1, bottom: 4),
      padding: const EdgeInsetsDirectional.only(start: 4),
      decoration: BoxDecoration(
        border: BorderDirectional(start: BorderSide(color: p.line)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// A row's count, then its fold arrow (if it folds).
/// A thin line between the sidebar's sections.
class _SideDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: K.s6, vertical: K.s12),
    child: Divider(height: 1, thickness: 1, color: context.palette.line),
  );
}

class _Count extends StatelessWidget {
  const _Count(this.n, {this.twisty});
  final int n;
  final Widget? twisty;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (n > 0) Text('$n', style: TextStyle(color: p.mute, fontSize: 11.5)),
        if (twisty != null) ...[const SizedBox(width: 4), twisty!],
      ],
    );
  }
}

/// The fold arrow of a tree row: points right when folded, down when open.
/// With [onTap] it folds on its own, without the row's tap.
class _Twisty extends StatelessWidget {
  const _Twisty({super.key, required this.open, this.onTap});
  final bool open;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = AnimatedRotation(
      turns: open ? .25 : 0,
      duration: K.press,
      child: Icon(Icons.chevron_right_rounded, size: 16, color: p.mute),
    );
    if (onTap == null) return icon;
    final t = LcText.of(context);
    return Tooltip(
      message: open ? t('Collapse') : t('Expand'),
      waitDuration: const Duration(milliseconds: 600),
      child: InkResponse(
        onTap: onTap,
        radius: 14,
        child: Padding(padding: const EdgeInsets.all(2), child: icon),
      ),
    );
  }
}

/// Small coloured dot for a page's confidence (nothing when unrated).
class _ConfidenceDot extends StatelessWidget {
  const _ConfidenceDot({required this.level, this.canvas = false});
  final int level;
  final bool canvas;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (level == 0 || canvas) return Icon(canvas ? Icons.gesture_rounded : LcIcons.notes, size: 15, color: p.mute);
    final c = lcConfidenceColor(p, level);
    return Tooltip(
      message: lcConfidenceName(LcText.of(context), level),
      child: Container(
        width: 9,
        height: 9,
        margin: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.onTap, this.icon, this.leading, this.trailing, this.badge = 0, this.selected = false, this.dense = false, this.onSecondary, this.longPress = true});
  final String label;
  final IconData? icon;
  final Widget? leading, trailing;
  final int badge;
  final bool selected, dense;
  final VoidCallback onTap;
  final ValueChanged<Offset?>? onSecondary;
  final bool longPress;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: Material(
        color: selected ? p.field : Colors.transparent,
        borderRadius: BorderRadius.circular(K.rTile),
        child: ContextMenuRegion(
          enabled: onSecondary != null,
          longPress: longPress,
          onMenu: (at) => onSecondary?.call(at),
          child: InkWell(
            borderRadius: BorderRadius.circular(K.rTile),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: K.s12, vertical: dense ? 6 : 8),
              child: Row(
                children: [
                  ?leading,
                  if (leading == null && icon != null) Icon(icon, size: dense ? 16 : 19, color: selected ? p.ink : p.mute),
                  if (leading != null || icon != null) SizedBox(width: dense ? K.s6 : K.s12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.ink, fontSize: dense ? 13 : 14, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
                    ),
                  ),
                  ?trailing,
                  if (badge > 0)
                    Container(
                      margin: const EdgeInsetsDirectional.only(start: K.s6),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(gradient: K.grad(p.gradients[1]), borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        '$badge',
                        style: TextStyle(color: Palette.on(p.gradients[1][1]), fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes [child] draggable: at once on desktop and the web, after a long
/// press on phones and tablets. A long press released without moving opens [onTouchMenu]
/// instead, so touch keeps its context menu.
class _DragSource<T extends Object> extends StatefulWidget {
  const _DragSource({required this.data, required this.label, required this.icon, required this.child, required this.onStart, required this.onEnd, this.onTouchMenu});
  final T data;
  final String label;
  final IconData icon;
  final Widget child;
  final VoidCallback onStart, onEnd;
  final VoidCallback? onTouchMenu;
  @override
  State<_DragSource<T>> createState() => _DragSourceState<T>();
}

class _DragSourceState<T extends Object> extends State<_DragSource<T>> {
  static const _lift = Offset(14, 10);
  Offset? _down;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final feedback = Material(
      color: p.surface,
      elevation: 6,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(K.rTile),
        side: BorderSide(color: p.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 15, color: p.mute),
              const SizedBox(width: K.s6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final dimmed = Opacity(opacity: .35, child: widget.child);
    Offset anchor(Draggable<Object> _, BuildContext _, Offset _) => -_lift;
    // Phones and tablets: long press to lift, so the list still scrolls.
    final touch = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    if (!touch) {
      return Draggable<T>(
        data: widget.data,
        feedback: feedback,
        childWhenDragging: dimmed,
        dragAnchorStrategy: anchor,
        onDragStarted: widget.onStart,
        onDragEnd: (_) => widget.onEnd(),
        child: widget.child,
      );
    }
    return Listener(
      onPointerDown: (e) => _down = e.position,
      child: LongPressDraggable<T>(
        data: widget.data,
        feedback: feedback,
        childWhenDragging: dimmed,
        dragAnchorStrategy: anchor,
        onDragStarted: widget.onStart,
        onDragEnd: (d) {
          widget.onEnd();
          final down = _down;
          if (!d.wasAccepted && down != null && (d.offset - _lift - down).distance < 16) widget.onTouchMenu?.call();
        },
        child: widget.child,
      ),
    );
  }
}

/// Takes drops of [T]: outlined in the accent while something hovers.
class _Drop<T extends Object> extends StatelessWidget {
  const _Drop({super.key, required this.child, required this.onDrop, this.accept});
  final Widget child;
  final ValueChanged<T> onDrop;
  final bool Function(T)? accept;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accent = p.gradients[1][1];
    return DragTarget<T>(
      onWillAcceptWithDetails: (d) => accept?.call(d.data) ?? true,
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidates, _) {
        final on = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: on ? accent.withValues(alpha: .10) : Colors.transparent,
            border: Border.all(color: on ? accent : Colors.transparent, width: 1.5),
            borderRadius: BorderRadius.circular(K.rTile),
          ),
          child: child,
        );
      },
    );
  }
}

class _NewButton extends StatelessWidget {
  const _NewButton({required this.icon, required this.label, required this.tooltip, required this.onTap});
  final IconData icon;
  final String label, tooltip;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(K.rButton),
          side: BorderSide(color: p.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(K.rButton),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: p.mute),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13.5, color: p.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Customize sidebar": which places show, page tree, loose pages.
class _CustomizeMenu extends StatelessWidget {
  const _CustomizeMenu({required this.prefs, required this.destinations, required this.onChanged});
  final LcSidePrefs prefs;
  final List<LcDestination> destinations;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final hidden = prefs.hidden;
    return PopupMenuButton<String>(
      tooltip: t('Customize the sidebar'),
      color: p.surface,
      icon: Icon(LcIcons.settings, color: p.mute, size: 19),
      onSelected: (v) {
        if (v == 'pages') {
          prefs.pages = !prefs.pages;
        } else if (v == 'loose') {
          prefs.loose = !prefs.loose;
        } else if (v == 'reset-order') {
          prefs.order = const [];
        } else {
          final next = {...hidden};
          next.contains(v) ? next.remove(v) : next.add(v);
          prefs.hidden = next;
        }
        onChanged();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          height: 30,
          child: Text(
            t('Show in the sidebar'),
            style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        for (final d in destinations.where((d) => d.optional)) CheckedPopupMenuItem(value: d.kind, checked: !hidden.contains(d.kind), child: Text(d.label)),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(value: 'pages', checked: prefs.pages, child: Text(t('Pages under spaces'))),
        CheckedPopupMenuItem(value: 'loose', checked: prefs.loose, child: Text(t('Loose pages'))),
        const PopupMenuDivider(),
        PopupMenuItem(value: 'reset-order', enabled: prefs.order.isNotEmpty, child: Text(t('Reset the order of places'))),
      ],
    );
  }
}

Widget _menuLine(IconData icon, String label) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(icon, size: 18),
    const SizedBox(width: K.s12),
    Text(label),
  ],
);
