import 'dart:async';

import 'lc_ai_mate.dart';
import 'lc_find.dart';
import 'lc_preview.dart';
import 'lc_keys.dart';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_controller.dart';
import 'lc_editor.dart';
import 'lc_features.dart';
import 'lc_plugins.dart';
import 'lc_sidebar.dart' show LcResizeEdge, LcSidePrefs, lcSideChanged, lcTogglePin;
import 'lc_track_view.dart' show LcQuestionList;
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_occlusion.dart';
import 'plugins/lc_plugin_hear.dart' show LcHearPanel;
import 'lc_package.dart' show lcPageMarkdown;
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_table.dart';
import 'lc_text.dart';
import 'lc_thinking.dart';

/// One page: header (title, language, tags, phone sync), the block editor,
/// and its connections (backlinks, unlinked mentions, highlights, related
/// pages, cards and questions).
class LcPageView extends StatefulWidget {
  const LcPageView({
    super.key,
    required this.pageId,
    required this.onOpenPage,
    required this.onOpenTrack,
    required this.onTag,
    required this.onDeleted,
    this.onImport,
    this.wide = false,
    this.focus = false,
  });

  /// Focus mode: the page alone, no side panel.
  final bool focus;
  final String pageId;
  final ValueChanged<String> onOpenPage, onOpenTrack, onTag;
  final VoidCallback onDeleted;
  final VoidCallback? onImport;
  final bool wide;
  @override
  State<LcPageView> createState() => _LcPageViewState();
}

class _LcPageViewState extends State<LcPageView> {
  LcPageDoc? _doc;
  bool? _hasContent;
  final _editor = GlobalKey<LcEditorState>();
  final _pageScroll = ScrollController(), _sideScroll = ScrollController();

  /// Holds the keyboard when no block does (after deleting one, say), so
  /// Ctrl+Z and the other page shortcuts still work.
  final _pageFocus = FocusNode(debugLabel: 'lc.page', skipTraversal: true);

  void _keepKeys() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final now = FocusManager.instance.primaryFocus;
      final inPage = now != null && (now == _pageFocus || now.ancestors.contains(_pageFocus));
      // Nothing specific has it: a deleted block's focus fell back to the screen.
      if (!inPage && (now == null || now is FocusScopeNode || now.context == null || !now.context!.mounted)) {
        _pageFocus.requestFocus();
      }
    });
  }

  late final _title = TextEditingController();
  final _titleFocus = FocusNode();
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) unawaited(_rename());
    });
  }

  @override
  void dispose() {
    _pageFocus.dispose();
    _pageScroll.dispose();
    _sideScroll.dispose();
    final lc = _lc;
    if (lc != null && _loadedFor != null && lc.authoring) {
      unawaited(
        lc
            .flush(_loadedFor!)
            .then((_) {
              final page = lc.workspace.lcPage(_loadedFor);
              if (page != null) return lc.savePageMeta(page);
            })
            .catchError((_) {}),
      );
    }
    _title.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  LcController? _lc;

  Future<void> _load() async {
    final lc = context.read<LcController>();
    _lc = lc;
    final id = widget.pageId;
    if (_loadedFor != null && _loadedFor != id && lc.authoring) {
      await lc.flush(_loadedFor!);
    }
    _loadedFor = id;
    final has = await lc.hasContent(id);
    final doc = await lc.doc(id);
    if (!mounted || widget.pageId != id) return;
    setState(() {
      _doc = doc.blocks.isEmpty && lc.authoring ? doc.copyWith(blocks: [LcBlock.create()]) : doc;
      _hasContent = has;
      _title.text = lc.workspace.lcPage(id)?.title ?? '';
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedFor != widget.pageId) unawaited(_load());
  }

  @override
  void didUpdateWidget(LcPageView old) {
    super.didUpdateWidget(old);
    if (old.pageId != widget.pageId) {
      _doc = null;
      unawaited(_load());
    }
  }

  void _changed(LcPageDoc doc) {
    lcFindClear();
    final before = _doc;
    if (before != null && before.page == doc.page) context.read<LcController>().history.record(before, doc);
    _apply(doc);
    if (before != null && before.blocks.length != doc.blocks.length) _keepKeys();
  }

  void _apply(LcPageDoc doc) {
    setState(() {
      _doc = doc;
      _hasContent = true;
    });
    context.read<LcController>().updateDoc(doc);
  }

  /// Ctrl+Z / Ctrl+Y: steps back or forward through recent edits.
  void _undo({bool redo = false}) {
    final doc = _doc;
    if (doc == null || !context.read<LcController>().authoring) return;
    final h = context.read<LcController>().history;
    final to = redo ? h.redo(doc) : h.undo(doc);
    final t = LcText.read(context);
    if (to == null) {
      lcSay(context, redo ? t('Nothing to redo') : t('Nothing to undo'));
      return;
    }
    _apply(to);
    _editor.currentState?.syncFrom(to);
    _keepKeys();
    lcSay(context, redo ? t('Redone') : t('Undone'));
  }

  Future<void> _rename() async {
    final lc = context.read<LcController>();
    final page = lc.workspace.lcPage(widget.pageId);
    if (page == null || _title.text.trim() == page.title || !lc.authoring) return;
    if (_title.text.trim().isEmpty) {
      _title.text = page.title;
      return;
    }
    final ok = await lcRun(context, () => lc.renamePage(page, _title.text));
    if (!ok && mounted) _title.text = page.title;
    if (ok && mounted) setState(() => _doc = lc.cachedDoc(page.id) ?? _doc);
  }

  // ---------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------

  Future<void> _onAction(LcPage page, LcBlock block, String selected, LcBlockAction action) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final doc = _doc!;
    switch (action) {
      case LcBlockAction.highlight:
        final h = LcHighlight(id: lcNewId(), block: block.id, text: selected.trim(), created: lc.now);
        _changed(doc.copyWith(highlights: [...doc.highlights, h]));
        unawaited(_editHighlight(page, h));
      case LcBlockAction.card:
        if (block.type == LcBlockType.image && block.file != null) {
          final cards = await lcOcclusion(context, page: page, image: block.file!);
          if (cards != null && mounted) lcSay(context, t('{n} cards made', {'n': cards.length}));
          return;
        }
        if (selected.trim().isNotEmpty) {
          final i = block.text.indexOf(selected);
          final front = i < 0 ? '{{$selected}}' : block.text.replaceRange(i, i + selected.length, '{{$selected}}');
          final cards = await lcEditCard(context, track: page.track, page: page.id, front: front, lang: page.lang);
          if (cards != null && mounted) lcSay(context, t('{n} cards made', {'n': cards.length}));
          return;
        }
        final auto = lc.cardsFromBlock(page, block);
        final direct = lcClozeGroups(block.text).isNotEmpty || block.text.contains('::');
        if (direct && auto.isNotEmpty) {
          final ok = await lcRun(context, () => lc.saveCards(auto));
          if (ok && mounted) lcSay(context, t('{n} cards made', {'n': auto.length}));
        } else {
          final cards = await lcEditCard(context, track: page.track, page: page.id, back: block.text, lang: page.lang);
          if (cards != null && mounted) lcSay(context, t('{n} cards made', {'n': cards.length}));
        }
      case LcBlockAction.question:
        if (selected.trim().isEmpty) return;
        final ok = await lcRun(context, () => lc.addQuestion(selected, track: page.track, page: page.id));
        if (ok && mounted) lcSay(context, t('Added to open questions'));
      case LcBlockAction.lens:
        final blocks = await lcQuestionLens(context, block.text, rtl: page.rtl);
        if (blocks == null || blocks.isEmpty || !mounted) return;
        final current = _doc!.blocks;
        final i = current.indexWhere((b) => b.id == block.id);
        var end = i + 1;
        while (end < current.length && current[end].indent > block.indent) {
          end++;
        }
        final next = [...current]..insertAll(end, [for (final b in blocks) b.copyWith(indent: (block.indent + 1).clamp(0, 8))]);
        _changed(_doc!.copyWith(blocks: next));
      case LcBlockAction.link:
      case LcBlockAction.delete:
        break;
    }
  }

  Future<void> _editHighlight(LcPage page, LcHighlight h) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final theme = _themeOf(page);
    final result = await lcEditHighlight(context, h, theme: theme);
    if (result == null || !mounted) return;
    final (action, value) = result;
    final doc = _doc!;
    switch (action) {
      case LcHighlightResult.deleted:
        _changed(doc.copyWith(highlights: doc.highlights.where((x) => x.id != h.id).toList()));
      case LcHighlightResult.saved:
      case LcHighlightResult.card:
        _changed(doc.copyWith(highlights: [for (final x in doc.highlights) x.id == h.id ? value : x]));
        if (value.link.isNotEmpty && lc.workspace.lcPageByTitle(value.link) == null) {
          await lcRun(context, () => lc.pageForLink(value.link, track: page.track, lang: page.lang));
        }
        if (action == LcHighlightResult.card && mounted) {
          final block = doc.blocks.where((b) => b.id == h.block).firstOrNull;
          final text = block?.text ?? h.text;
          final i = text.indexOf(h.text);
          final front = i < 0 ? '{{${h.text}}}' : text.replaceRange(i, i + h.text.length, '{{${h.text}}}');
          final cards = await lcEditCard(context, track: page.track, page: page.id, front: front, back: value.note, lang: page.lang);
          if (cards != null && mounted) lcSay(context, t('{n} cards made', {'n': cards.length}));
        }
    }
  }

  String? _themeOf(LcPage page) {
    final id = context.read<WorkspaceController>().lcSettings.theme;
    return id == 'app' ? null : id;
  }

  Future<void> _insertFiles(List<LcPick> paths, {String? pdfView, String? at}) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    // PDFs: shown in the page, or kept as a file to open?
    if (pdfView == null && paths.any((x) => x.isPdf)) {
      pdfView = await lcAskPdfView(context);
      if (pdfView == null || !mounted) return;
    }
    var added = 0;
    final made = <LcBlock>[];
    for (final path in paths) {
      await lcRun(context, () async {
        final ref = await lc.addPicked(path);
        final block = LcBlock.create(type: ref.isImage ? LcBlockType.image : LcBlockType.file, file: ref, fields: ref.isPdf && pdfView != null ? {'view': pdfView} : const {});
        if (at == null) {
          _editor.currentState?.insert(block, edit: false);
        } else {
          made.add(block);
        }
        added++;
      });
    }
    if (at != null && made.isNotEmpty) _editor.currentState?.placeAt(at, made);
    if (added > 0 && mounted) lcSay(context, t('{n} files added', {'n': added}));
  }

  Future<void> _pickFiles({required bool images}) async {
    final picked = await FilePicker.pickFiles(type: images ? FileType.image : FileType.any);
    final paths = [for (final f in picked) LcPick(f.name, path: f.path, read: f.readAsBytes)];
    if (paths.isNotEmpty) await _insertFiles(paths);
  }

  /// From `/image`, `/pdf`, `/file` in block [at].
  Future<void> _pickFor(String kind, String at) async {
    final picked = await FilePicker.pickFiles(
      type: switch (kind) {
        'image' => FileType.image,
        'pdf-preview' || 'pdf-file' => FileType.custom,
        _ => FileType.any,
      },
      allowedExtensions: kind.startsWith('pdf') ? const ['pdf'] : null,
    );
    final paths = [for (final f in picked) LcPick(f.name, path: f.path, read: f.readAsBytes)];
    if (paths.isEmpty || !mounted) return;
    await _insertFiles(
      paths,
      at: at,
      pdfView: switch (kind) {
        'pdf-preview' => 'preview',
        'pdf-file' => 'file',
        _ => null,
      },
    );
  }

  void _insertBlock(LcBlockType type, {String style = ''}) => _editor.currentState?.insert(LcBlock.create(type: type, style: style));

  Future<void> _makeAllCards(LcPage page) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final existing = {for (final c in lc.workspace.lcCardsOf(page: page.id)) '${c.block}:${c.cloze}'};
    final cards = [
      for (final b in _doc!.blocks)
        if (lcClozeGroups(b.text).isNotEmpty || b.text.contains('::'))
          for (final c in lc.cardsFromBlock(page, b))
            if (!existing.contains('${c.block}:${c.cloze}')) c,
    ];
    if (cards.isEmpty) {
      lcSay(context, t('No new cards: write {{cloze}} or question :: answer in the page.'), error: true);
      return;
    }
    final ok = await lcRun(context, () => lc.saveCards(cards));
    if (ok && mounted) lcSay(context, t('{n} cards made', {'n': cards.length}));
  }

  Future<void> _menu(LcPage page, String action) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    switch (action) {
      case 'recall':
        await lc.flush(page.id);
        if (mounted) await lcRecall(context, page, _doc!, theme: _themeOf(page));
      case 'cards':
        await _makeAllCards(page);
      case 'pin':
        lcTogglePin(lc.workspace, page.id);
        if (mounted) setState(() {});
      case 'question':
        final q = await lcPrompt(context, title: t('Open question'), label: t('What don\'t you understand yet?'), icon: LcIcons.quiz, maxLines: 3);
        if (q != null && mounted) await lcRun(context, () => lc.addQuestion(q, track: page.track, page: page.id));
      case 'move':
        await _move(page);
      case 'markdown':
        await Clipboard.setData(ClipboardData(text: lcPlainMarkdown(page, _doc!)));
        if (mounted) lcSay(context, t('Copied as Markdown'));
      case 'delete':
        final ok = await lcConfirm(
          context,
          icon: LcIcons.delete,
          label: t('Delete this page'),
          title: t('Delete this page?'),
          message: t('Its content, highlights and cards are deleted. This can\'t be undone.'),
          confirmLabel: t('Delete'),
          cancelLabel: t('Cancel'),
          destructive: true,
        );
        if (!ok || !mounted) return;
        if (await lcRun(context, () => lc.deletePage(page))) widget.onDeleted();
    }
  }

  Future<void> _move(LcPage page) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final w = lc.workspace;
    final target = await lcSheet<(String?, String?)>(context, (context) {
      final p = context.palette;
      return LcSheetFrame(
        title: t('Move page'),
        icon: Icons.drive_file_move_outline,
        children: [
          Soft(
            margin: const EdgeInsets.only(bottom: K.s12),
            color: p.field,
            label: t('No space'),
            onTap: () => Navigator.pop(context, (null, null)),
            child: Text(
              t('No space (loose page)'),
              style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
            ),
          ),
          for (final tr in w.lcTracks) ...[
            Soft(
              margin: const EdgeInsets.only(bottom: K.s6),
              color: p.field,
              label: tr.name,
              onTap: () => Navigator.pop(context, (tr.id, null)),
              child: Text(
                tr.name,
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
              ),
            ),
            for (final m in w.lcModulesOf(tr.id))
              Padding(
                padding: const EdgeInsetsDirectional.only(start: K.s26, bottom: K.s6),
                child: Soft(
                  color: p.field,
                  padding: const EdgeInsets.all(K.s12),
                  label: m.name,
                  onTap: () => Navigator.pop(context, (tr.id, m.id)),
                  child: Text(m.name, style: TextStyle(color: p.ink)),
                ),
              ),
            const SizedBox(height: K.s12),
          ],
        ],
      );
    });
    if (target == null || !mounted) return;
    await lcRun(context, () => lc.movePage(page, track: target.$1, module: target.$2));
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.watch<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final page = w.lcPage(widget.pageId);
    if (page == null) {
      return EmptyState(icon: LcIcons.notes, label: t('This page was deleted.'));
    }
    final doc = _doc;
    if (doc == null) {
      return const Padding(
        padding: EdgeInsets.all(K.s40),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final readOnly = !lc.authoring || lc.local == null;
    final missing = _hasContent == false && doc.blocks.every((b) => b.text.isEmpty && b.file == null && b.fields.isEmpty);
    final track = w.lcTrack(page.track);
    final module = w.lcModule(page.module);
    final pageTitles = [for (final x in w.lcPages) x.title];
    final allTags = w.tags; // the app's tags, LearnCraft's included

    final header = _header(context, page, track, module, readOnly);
    final Widget body;
    if (missing && lc.authoring && page.words > 0) {
      body = Soft(
        color: p.field,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t('This page\'s content file is missing from the vault.'),
              style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
            ),
            const SizedBox(height: K.s6),
            Text(t('If the vault is synced by another app, wait for it to finish and reload. Or import a LearnCraft backup to bring it back.'), style: TextStyle(color: p.mute)),
            if (widget.onImport != null) ...[
              const SizedBox(height: K.s12),
              SoftPill(label: t('Import backup'), tooltip: t('Import backup'), icon: LcIcons.upload, gradient: p.gradients[1], selected: true, onTap: widget.onImport),
            ],
          ],
        ),
      );
    } else {
      body = LcEditor(
        key: _editor,
        page: page,
        doc: doc,
        controller: lc,
        readOnly: readOnly,
        onChanged: _changed,
        pageTitles: pageTitles,
        tags: allTags,
        plugins: lcPluginsFor(lc.workspace, track),
        onInsertFile: readOnly || lc.local == null ? null : (kind, at) => unawaited(_pickFor(kind, at)),
        onLink: (title) async {
          if (title.startsWith('http')) {
            await launchLink(title);
            return;
          }
          if (readOnly) {
            final target = w.lcPageByTitle(title);
            if (target != null) widget.onOpenPage(target.id);
            return;
          }
          LcPage? target;
          await lcRun(context, () async => target = await lc.pageForLink(title, track: page.track, lang: page.lang));
          if (target != null) widget.onOpenPage(target!.id);
        },
        onTag: widget.onTag,
        onAction: readOnly ? null : (b, s, a) => _onAction(page, b, s, a),
        onHighlightTap: readOnly ? null : (h) => _editHighlight(page, h),
      );
    }

    final connections = _SidePanel(
      page: page,
      doc: doc,
      edit: !readOnly,
      onOpenPage: widget.onOpenPage,
      onHighlight: readOnly ? null : (h) => _editHighlight(page, h),
      scroll: _sideScroll,
      mate: lcPluginsFor(lc.workspace, track).any((x) => x.id == LcAiMatePlugin.pluginId),
      hear: lcPluginsFor(lc.workspace, track).any((x) => x.id == 'hear'),
      // Its edits go through the same path as yours: one Ctrl+Z undoes them.
      onEdit: (d) {
        _changed(d);
        _editor.currentState?.syncFrom(d);
      },
      onInsert: (blocks) {
        final e = _editor.currentState;
        final at = e?.editingId ?? _doc?.blocks.lastOrNull?.id;
        if (e != null && at != null) e.placeAt(at, [for (final b in blocks) LcBlock.create(type: b.type, text: b.text, style: b.style, indent: b.indent, fields: b.fields)]);
      },
    );
    final dir = page.rtl ? TextDirection.rtl : TextDirection.ltr;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (!readOnly && !widget.focus) ...[const SizedBox(height: K.s12), _toolbar(context, page, track)],
        const SizedBox(height: K.s18),
        Directionality(textDirection: dir, child: body),
        if (!widget.wide && !widget.focus) ...[const SizedBox(height: K.s32), connections],
      ],
    );
    final shortcuts = CallbackShortcuts(
      bindings: {
        if (LcFeatures.cards)
          const SingleActivator(LogicalKeyboardKey.keyC, control: true, shift: true): () {
            final b = _editor.currentState?.editingBlock;
            if (b != null) unawaited(_onAction(page, b, '', LcBlockAction.card));
          },
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () => _undo(redo: true),
      },
      // Yours to change in Settings → Keyboard shortcuts (matched by the key
      // itself, so Shift and the keyboard layout don't matter).
      child: Focus(
        focusNode: _pageFocus,
        onKeyEvent: (node, e) {
          final actions = _pageActions(page);
          final id = LcKeys.current.match(actions.keys, e);
          if (id == null) return KeyEventResult.ignored;
          actions[id]!();
          return KeyEventResult.handled;
        },
        child: content,
      ),
    );
    final framed = readOnly
        ? shortcuts
        : DropTarget(
            onDragDone: (d) => _insertFiles([for (final f in d.files) LcPick(f.name, path: kIsWeb ? null : f.path, read: f.readAsBytes)]),
            child: shortcuts,
          );
    if (!widget.wide || widget.focus) return framed;
    final prefs = LcSidePrefs(context.read<WorkspaceController>());
    final bottom = navClearance(context) + K.s22;
    return ValueListenableBuilder<int>(
      valueListenable: lcSideChanged,
      builder: (context, _, _) => LayoutBuilder(
        builder: (context, box) {
          // The page keeps at least 360 px; the panel takes what you drag.
          final panel = prefs.panel.clamp(LcSidePrefs.minPanel, (box.maxWidth - 360 - 30).clamp(LcSidePrefs.minPanel, LcSidePrefs.maxPanel));
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Each side scrolls on its own.
              Expanded(
                child: SingleChildScrollView(
                  controller: _pageScroll,
                  padding: EdgeInsets.only(bottom: bottom, right: K.s6),
                  child: framed,
                ),
              ),
              const SizedBox(width: K.s6),
              SizedBox(
                height: box.maxHeight.isFinite ? box.maxHeight * .9 : MediaQuery.sizeOf(context).height * .7,
                child: LcResizeEdge(
                  grow: -1,
                  tooltip: LcText.read(context)('Drag to resize · double-click to reset'),
                  onDrag: (dx) {
                    prefs.panel = panel + dx;
                    lcSideChanged.value++;
                  },
                  onReset: () {
                    prefs.panel = LcSidePrefs.defaultPanel;
                    lcSideChanged.value++;
                  },
                ),
              ),
              const SizedBox(width: K.s6),
              SizedBox(width: panel, height: box.maxHeight.isFinite ? box.maxHeight : MediaQuery.sizeOf(context).height * .85, child: connections),
            ],
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, LcPage page, LcTrack? track, LcModule? module, bool readOnly) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    final dir = page.rtl ? TextDirection.rtl : TextDirection.ltr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (track != null) SoftPill(label: track.name, tooltip: t('Open space'), icon: LcIcons.book, onTap: () => widget.onOpenTrack(track.id)),
            if (module != null) SoftPill(label: module.name, tooltip: t('Module'), icon: LcIcons.module),
            if (page.daily != null) SoftPill(label: t('Daily log'), tooltip: t('Daily log'), icon: Icons.today_outlined),
            if (page.ai)
              SoftPill(
                label: readOnly ? t('Made with AI') : t('Made with AI · Approve'),
                tooltip: t('Mark as reviewed by you'),
                icon: Icons.auto_awesome_outlined,
                gradient: p.gradients[2],
                selected: true,
                onTap: readOnly ? null : () => lcRun(context, () => lc.workspace.lcSave([lc.workspace.lcPageRecord(page.copyWith(ai: false))])),
              ),
          ],
        ),
        const SizedBox(height: K.s12),
        Directionality(
          textDirection: dir,
          child: readOnly
              ? Text(
                  page.title,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: p.ink, height: 1.25),
                )
              : TextField(
                  controller: _title,
                  focusNode: _titleFocus,
                  maxLines: null,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: p.ink, height: 1.25),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onSubmitted: (_) => _rename(),
                ),
        ),
        const SizedBox(height: K.s12),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!readOnly) ...[_Confidence(page: page)] else SoftPill(label: t('Read only'), tooltip: t('This library is open read-only'), icon: Icons.visibility_outlined),
            if (!readOnly)
              PopupMenuButton<String>(
                tooltip: t('Page actions'),
                color: p.surface,
                icon: Icon(LcIcons.more, color: p.mute),
                onSelected: (a) => _menu(page, a),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'recall', child: Text(t('Recall first (Ctrl+Shift+R)'))),
                  if (LcFeatures.cards) PopupMenuItem(value: 'cards', child: Text(t('Make cards from the page'))),
                  PopupMenuItem(value: 'pin', child: Text(LcSidePrefs(lc.workspace).pins.contains(page.id) ? t('Unpin from sidebar') : t('Pin to sidebar'))),
                  PopupMenuItem(value: 'question', child: Text(t('Add an open question'))),
                  PopupMenuItem(value: 'move', child: Text(t('Move to…'))),
                  PopupMenuItem(value: 'markdown', child: Text(t('Copy as Markdown'))),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(t('Delete page'), style: TextStyle(color: p.error[1])),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: K.s12),
        LcTagEditor(
          tags: page.manualTags,
          readOnly: readOnly,
          suggestions: lc.workspace.tags, // every tag in the app
          onOpen: widget.onTag,
          onChanged: (tags) => lcRun(context, () => lc.savePageMeta(page.copyWith(manualTags: tags))),
        ),
        if (readOnly && page.confidence > 0) ...[
          const SizedBox(height: K.s6),
          Row(
            children: [
              Icon(lcConfidenceIcon(page.confidence), size: 18, color: lcConfidenceColor(p, page.confidence)),
              const SizedBox(width: K.s6),
              Text(
                lcConfidenceName(t, page.confidence),
                style: TextStyle(color: lcConfidenceColor(p, page.confidence), fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// The toolbar is open (saved per PC); Ctrl+\ or its button toggles it.
  bool get _toolbarOpen => context.read<WorkspaceController>().preferences.getBool('lc.toolbar') ?? true;
  void _toggleToolbar() {
    final prefs = context.read<WorkspaceController>().preferences;
    unawaited(prefs.setBool('lc.toolbar', !_toolbarOpen));
    setState(() {});
  }

  /// Asks for a web address and links the selected text to it.
  Future<void> _askLink() async {
    final editor = _editor.currentState;
    if (editor == null) return;
    final t = LcText.read(context);
    final label = editor.selectedText;
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!mounted) return;
    final url = await lcPrompt(
      context,
      title: label.isEmpty ? t('Insert a link') : t('Link "{t}"', {'t': label.length > 40 ? '${label.substring(0, 40)}…' : label}),
      label: t('Web address'),
      initial: lcWebAddress(clip) ?? '',
      icon: LcIcons.link,
    );
    if (url == null || url.trim().isEmpty) return;
    editor.link(url);
  }

  /// What each shortcut does on a page.
  Map<String, VoidCallback> _pageActions(LcPage page) {
    final e = _editor.currentState;
    return {
      'bold': () => e?.format('**'),
      'italic': () => e?.format('*'),
      'underline': () => e?.format('<u>', '</u>'),
      'strike': () => e?.format('~~'),
      'highlight': () => e?.format('=='),
      'code': () => e?.format('`'),
      'link': () => unawaited(_askLink()),
      'pagelink': () => e?.format('[[', ']]'),
      'h1': () => e?.setKind(LcBlockType.heading, style: '1'),
      'h2': () => e?.setKind(LcBlockType.heading, style: '2'),
      'h3': () => e?.setKind(LcBlockType.heading, style: '3'),
      'paragraph': () => e?.setKind(LcBlockType.text),
      'bullet': () => e?.setKind(LcBlockType.text, style: 'bullet'),
      'numbered': () => e?.setKind(LcBlockType.text, style: 'number'),
      'equation': () => _insertBlock(LcBlockType.math),
      'codeblock': () => _insertBlock(LcBlockType.code, style: 'python'),
      'table': () => e?.insert(LcBlock.create(type: LcBlockType.table, text: LcTable.blank().toMarkdown()), edit: false),
      'undo': _undo,
      'redo': () => _undo(redo: true),
      'recall': () => unawaited(_menu(page, 'recall')),
      'toolbar': _toggleToolbar,
    };
  }

  Widget _toolbar(BuildContext context, LcPage page, LcTrack? track) {
    final t = LcText.of(context);
    final p = context.palette;
    final keys = LcKeys.current;
    final actions = _pageActions(page);
    // Buttons never take the focus: the selection in the text stays.
    Widget tool(IconData icon, String label, VoidCallback? onTap, {String? key, String? text}) => Tooltip(
      message: key == null ? label : '$label  ·  ${keys.label(key)}',
      waitDuration: const Duration(milliseconds: 350),
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          height: 32,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: text == null ? 7 : 8),
            child: Center(
              child: text == null
                  ? Icon(icon, size: 18, color: p.ink)
                  : Text(
                      text,
                      style: TextStyle(fontSize: 13, color: p.ink, fontWeight: FontWeight.w800),
                    ),
            ),
          ),
        ),
      ),
    );
    Widget gap() => Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 4), color: p.line);
    if (!_toolbarOpen) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextFieldTapRegion(
          child: Tooltip(
            message: '${t('Show the toolbar')}  ·  ${keys.label('toolbar')}',
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(16),
              onTap: _toggleToolbar,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(16)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.text_format_rounded, size: 18, color: p.mute),
                    const SizedBox(width: 4),
                    Icon(LcIcons.chevronDown, size: 16, color: p.mute),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final plugins = lcPluginsFor(context.read<LcController>().workspace, track);
    return TextFieldTapRegion(
      child: Container(
        decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    // The block you are on
                    tool(Icons.notes_rounded, t('Normal text'), actions['paragraph'], key: 'paragraph', text: 'P'),
                    tool(Icons.looks_one_outlined, t('Heading 1'), actions['h1'], key: 'h1', text: 'H1'),
                    tool(Icons.looks_two_outlined, t('Heading 2'), actions['h2'], key: 'h2', text: 'H2'),
                    tool(Icons.looks_3_outlined, t('Heading 3'), actions['h3'], key: 'h3', text: 'H3'),
                    tool(Icons.format_list_bulleted_rounded, t('Bullet list'), actions['bullet'], key: 'bullet'),
                    tool(Icons.format_list_numbered_rounded, t('Numbered list'), actions['numbered'], key: 'numbered'),
                    gap(),
                    // The selected text
                    tool(Icons.format_bold_rounded, t('Bold'), actions['bold'], key: 'bold'),
                    tool(Icons.format_italic_rounded, t('Italic'), actions['italic'], key: 'italic'),
                    tool(Icons.format_underlined_rounded, t('Underline'), actions['underline'], key: 'underline'),
                    tool(Icons.format_strikethrough_rounded, t('Strikethrough'), actions['strike'], key: 'strike'),
                    tool(Icons.border_color_outlined, t('Highlight'), actions['highlight'], key: 'highlight'),
                    tool(Icons.data_object_rounded, t('Inline code'), actions['code'], key: 'code'),
                    tool(LcIcons.link, t('Link'), actions['link'], key: 'link'),
                    tool(LcIcons.notes, t('Link to a page'), actions['pagelink'], key: 'pagelink'),
                    gap(),
                    // Insert
                    tool(Icons.table_chart_outlined, t('Table'), actions['table'], key: 'table'),
                    tool(LcIcons.code, t('Code block'), actions['codeblock'], key: 'codeblock'),
                    tool(LcIcons.equation, t('Equation'), actions['equation'], key: 'equation'),
                    tool(LcIcons.image, t('Image'), () => _pickFiles(images: true)),
                    tool(LcIcons.attachment, t('File'), () => _pickFiles(images: false)),
                    tool(LcIcons.info, t('Callout'), () => _insertBlock(LcBlockType.callout, style: 'definition')),
                    tool(Icons.horizontal_rule_rounded, t('Divider'), () => _editor.currentState?.insert(LcBlock.create(type: LcBlockType.divider), edit: false)),
                    gap(),
                    tool(Icons.psychology_outlined, t('Recall first'), actions['recall'], key: 'recall'),
                    if (LcFeatures.cards) tool(LcIcons.flashcards, t('Cards'), () => _makeAllCards(page)),
                    if (plugins.isNotEmpty)
                      PopupMenuButton<LcPluginCommand>(
                        tooltip: t('Plugins'),
                        color: p.surface,
                        onSelected: (cmd) => _editor.currentState?.insert(cmd.create()),
                        itemBuilder: (_) => [
                          for (final plugin in plugins)
                            for (final cmd in plugin.commands(t))
                              PopupMenuItem(
                                value: cmd,
                                child: Row(
                                  children: [
                                    Icon(cmd.icon, size: 18, color: p.gradients[plugin.tone % p.gradients.length][1]),
                                    const SizedBox(width: K.s12),
                                    Flexible(child: Text(cmd.label)),
                                  ],
                                ),
                              ),
                        ],
                        child: SizedBox(
                          height: 32,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.extension_outlined, size: 18, color: p.ink),
                                Icon(Icons.arrow_drop_down_rounded, size: 16, color: p.mute),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            tool(Icons.keyboard_outlined, t('Keyboard shortcuts'), () => lcShowKeys(context), key: 'keys'),
            tool(LcIcons.chevronUp, t('Hide the toolbar'), _toggleToolbar, key: 'toolbar'),
          ],
        ),
      ),
    );
  }
}

/// Web and mail links only (see [lcWebUri]).
Future<void> launchLink(String url) => lcOpenWeb(url);

/// Markdown of a page for the clipboard (assets by file name).
String lcPlainMarkdown(LcPage page, LcPageDoc doc) => lcPageMarkdown(page, doc, assetPath: (f) => f.name);

/// Backlinks, unlinked mentions, highlights, related pages, cards, questions.
class _Connections extends StatefulWidget {
  const _Connections({required this.page, required this.doc, required this.onOpenPage, this.onHighlight, this.showQuestions = true});
  final bool showQuestions;
  final LcPage page;
  final LcPageDoc doc;
  final ValueChanged<String> onOpenPage;
  final ValueChanged<LcHighlight>? onHighlight;
  @override
  State<_Connections> createState() => _ConnectionsState();
}

class _ConnectionsState extends State<_Connections> {
  Future<List<(LcPage, double)>>? _related;
  Future<List<String>>? _mentions;
  String? _for;

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final page = widget.page;
    if (_for != '${page.id}:${page.title}') {
      _for = '${page.id}:${page.title}';
      _related = lc.related(page);
      _mentions = lc.searchContent(page.title);
    }
    final backlinks = w.lcBacklinks(page);
    final cards = w.lcCardsOf(page: page.id);
    final questions = w.lcQuestions.where((q) => q.page == page.id).toList();
    Widget link(LcPage x, {String? note}) => Padding(
      padding: const EdgeInsets.only(bottom: K.s6),
      child: Soft(
        padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
        radius: K.rInput,
        label: x.title,
        onTap: () => widget.onOpenPage(x.id),
        child: Row(
          children: [
            Icon(LcIcons.notes, size: 18, color: p.mute),
            const SizedBox(width: K.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    x.title,
                    style: TextStyle(fontWeight: FontWeight.w700, color: p.ink, fontSize: 14),
                  ),
                  if (note != null) Text(note, style: TextStyle(fontSize: 12, color: p.mute)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(t('Linked here · {n}', {'n': backlinks.length})),
        if (backlinks.isEmpty) Text(t('No page links here yet. Write [[{p}]] on another page.', {'p': page.title}), style: TextStyle(color: p.mute, fontSize: 13)),
        for (final x in backlinks) link(x, note: w.lcTrack(x.track)?.name),
        FutureBuilder<List<String>>(
          future: _mentions,
          builder: (context, snap) {
            final ids = (snap.data ?? const []).where((id) => id != page.id && !backlinks.any((b) => b.id == id)).map(w.lcPage).whereType<LcPage>().take(6).toList();
            if (ids.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: K.s22),
                SectionLabel(t('Unlinked mentions · {n}', {'n': ids.length})),
                for (final x in ids) link(x, note: t('Mentions "{p}" without a link', {'p': page.title})),
              ],
            );
          },
        ),
        if (widget.doc.highlights.isNotEmpty) ...[
          const SizedBox(height: K.s22),
          SectionLabel(t('Highlights · {n}', {'n': widget.doc.highlights.length})),
          for (final h in widget.doc.highlights)
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: Soft(
                padding: const EdgeInsets.all(K.s12),
                radius: K.rInput,
                color: p.gradients[h.color][0].withAlpha(p.isDark ? 40 : 60),
                label: h.text,
                onTap: widget.onHighlight == null ? null : () => widget.onHighlight!(h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('“${h.text}”', style: TextStyle(color: p.ink, fontSize: 13.5)),
                    if (h.note.isNotEmpty)
                      Text(
                        h.note,
                        style: TextStyle(color: p.mute, fontSize: 12.5, fontStyle: FontStyle.italic),
                      ),
                    if (h.tags.isNotEmpty || h.link.isNotEmpty) Text([...h.tags.map((x) => '#$x'), if (h.link.isNotEmpty) '→ ${h.link}'].join('  '), style: TextStyle(color: p.mute, fontSize: 12)),
                  ],
                ),
              ),
            ),
        ],
        if (lc.authoring)
          FutureBuilder<List<(LcPage, double)>>(
            future: _related,
            builder: (context, snap) {
              final list = snap.data ?? const [];
              if (list.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: K.s22),
                  SectionLabel(t('Connect to what you know')),
                  for (final (x, _) in list) link(x, note: t('Related: share ideas or tags')),
                ],
              );
            },
          ),
        if (LcFeatures.cards) ...[
          const SizedBox(height: K.s22),
          SectionLabel(t('Cards from this page · {n}', {'n': cards.length})),
          if (cards.isEmpty) Text(t('Write {{cloze}} or question :: answer, then press Cards.'), style: TextStyle(color: p.mute, fontSize: 13)),
          for (final c in cards.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: HoldToDelete(
                what: 'card',
                action: t('Delete'),
                cancelLabel: t('Cancel'),
                radius: K.rInput,
                onDelete: () => lc.deleteCard(c),
                child: Soft(
                  padding: const EdgeInsets.all(K.s12),
                  radius: K.rInput,
                  label: c.front,
                  onTap: () => lcEditCard(context, card: c),
                  child: Directionality(
                    textDirection: c.rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: LcRichText(
                      c.type == LcCardType.occlusion ? '🖼 ${c.front} #${c.mask + 1}' : c.front,
                      maxLines: 3,
                      clozeMode: c.type == LcCardType.cloze ? LcClozeMode.front : LcClozeMode.none,
                      clozeGroup: c.cloze,
                      style: TextStyle(fontSize: 13.5, color: p.ink),
                    ),
                  ),
                ),
              ),
            ),
          if (cards.length > 8) Text(t('+{n} more', {'n': cards.length - 8}), style: TextStyle(color: p.mute, fontSize: 13)),
        ],
        if (questions.isNotEmpty && widget.showQuestions) ...[
          const SizedBox(height: K.s22),
          SectionLabel(t('Questions · {n}', {'n': questions.length})),
          for (final q in questions)
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: Row(
                children: [
                  Icon(q.open ? LcIcons.quiz : LcIcons.success, size: 18, color: q.open ? p.warning[1] : p.success[1]),
                  const SizedBox(width: K.s6),
                  Expanded(
                    child: Text(q.text, style: TextStyle(color: p.ink, fontSize: 13.5)),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// The page's side panel: connections, or its open questions, as tabs.
class _SidePanel extends StatefulWidget {
  const _SidePanel({
    required this.page,
    required this.doc,
    required this.edit,
    required this.onOpenPage,
    this.onHighlight,
    this.mate = false,
    this.hear = false,
    this.onEdit,
    this.onInsert,
    this.scroll,
  });
  final LcPage page;
  final ScrollController? scroll;

  /// The space has AI mate: its tab shows.
  final bool mate;

  /// The space has Hear it said: its tab shows (read-only too: listening
  /// changes nothing).
  final bool hear;
  final ValueChanged<LcPageDoc>? onEdit;
  final ValueChanged<List<LcBlock>>? onInsert;
  final LcPageDoc doc;
  final bool edit;
  final ValueChanged<String> onOpenPage;
  final ValueChanged<LcHighlight>? onHighlight;
  @override
  State<_SidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<_SidePanel> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final w = context.watch<WorkspaceController>();
    final open = w.lcQuestions.where((q) => q.page == widget.page.id && q.open).length;
    Widget tab(int i, IconData icon, String label, {int badge = 0}) {
      final on = _tab == i;
      return Expanded(
        child: Tooltip(
          message: label,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _tab = i),
            child: AnimatedContainer(
              duration: K.press,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              decoration: BoxDecoration(color: on ? p.surface : Colors.transparent, borderRadius: BorderRadius.circular(12), boxShadow: on ? K.shadow(p) : null),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: on ? p.ink : p.mute),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      badge > 0 ? '$label · $badge' : label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? p.ink : p.mute),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final tabs = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(15)),
      child: Row(
        children: [
          tab(0, LcIcons.graph, t('Connections')),
          tab(1, LcIcons.quiz, t('Questions'), badge: open),
          if (widget.mate && widget.edit) tab(2, Icons.smart_toy_outlined, t('AI mate')),
          if (widget.hear) tab(3, Icons.hearing_rounded, t('Hear')),
        ],
      ),
    );
    final mate = _tab == 2 && widget.mate && widget.edit
        ? LcMatePanel(page: widget.page, doc: widget.doc, onEdit: (d) => widget.onEdit?.call(d), onInsert: (b) => widget.onInsert?.call(b))
        : _tab == 3 && widget.hear
        ? LcHearPanel(doc: widget.doc, onInsert: widget.edit ? widget.onInsert : null)
        : null;
    final list = _tab == 0
        ? _Connections(page: widget.page, doc: widget.doc, onOpenPage: widget.onOpenPage, onHighlight: widget.onHighlight, showQuestions: false)
        : LcQuestionList(track: widget.page.track, page: widget.page.id, edit: widget.edit, onOpenPage: widget.onOpenPage, showResolved: true);
    return LayoutBuilder(
      builder: (context, box) {
        // Beside the page (a fixed height): each tab scrolls inside it.
        if (box.maxHeight.isFinite) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tabs,
              const SizedBox(height: K.s14),
              Expanded(
                // The chat scrolls inside (its box stays at the bottom).
                child:
                    mate ??
                    SingleChildScrollView(
                      controller: widget.scroll,
                      padding: const EdgeInsets.only(bottom: K.s22, right: K.s6),
                      child: list,
                    ),
              ),
            ],
          );
        }
        // Under the page (it all scrolls together): the chat gets a fixed height.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tabs,
            const SizedBox(height: K.s14),
            mate == null ? list : SizedBox(height: (MediaQuery.sizeOf(context).height * .7).clamp(360.0, 720.0), child: mate),
          ],
        );
      },
    );
  }
}

/// Weak · So-so · Confident: how well you know this page.
class _Confidence extends StatelessWidget {
  const _Confidence({required this.page});
  final LcPage page;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    final level = page.confidence;
    return PopupMenuButton<int>(
      tooltip: t('How well do you know this?'),
      color: p.surface,
      onSelected: (v) async {
        final ok = await lcRun(context, () => lc.savePageMeta(page.copyWith(confidence: v)));
        if (ok && context.mounted && v > 0) lcSay(context, t('Marked {c}', {'c': lcConfidenceName(t, v)}));
      },
      itemBuilder: (_) => [
        for (final v in [3, 2, 1, 0])
          CheckedPopupMenuItem(
            value: v,
            checked: level == v,
            child: Row(
              children: [
                Icon(lcConfidenceIcon(v), size: 18, color: lcConfidenceColor(p, v)),
                const SizedBox(width: K.s12),
                Text(v == 0 ? t('Clear') : lcConfidenceName(t, v)),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 7),
        decoration: BoxDecoration(
          color: level == 0 ? p.field : lcConfidenceColor(p, level).withAlpha(p.isDark ? 60 : 38),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: level == 0 ? Colors.transparent : lcConfidenceColor(p, level)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(lcConfidenceIcon(level), size: 17, color: lcConfidenceColor(p, level)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                level == 0 ? t('How well do I know it?') : lcConfidenceName(t, level),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: level == 0 ? p.mute : lcConfidenceColor(p, level)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tags as chips: × removes one; the field adds one (Enter or comma), with
/// suggestions from tags you already use.
class LcTagEditor extends StatefulWidget {
  const LcTagEditor({super.key, required this.tags, required this.onChanged, required this.onOpen, this.suggestions = const [], this.readOnly = false, this.openHint});

  /// Tooltip of a tag chip ('{t}' is the tag); defaults to "Pages tagged …".
  final String? openHint;
  final List<String> tags, suggestions;
  final ValueChanged<List<String>> onChanged;
  final ValueChanged<String> onOpen;
  final bool readOnly;
  @override
  State<LcTagEditor> createState() => _LcTagEditorState();
}

class _LcTagEditorState extends State<LcTagEditor> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  bool _adding = false;

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(String raw) {
    final tags = [...widget.tags];
    for (final part in raw.split(',')) {
      final clean = part.replaceAll('#', '').trim();
      if (clean.isNotEmpty && !tags.any((x) => x.toLowerCase() == clean.toLowerCase())) tags.add(clean);
    }
    _field.clear();
    if (tags.length != widget.tags.length) widget.onChanged(tags);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final q = _field.text.trim().toLowerCase();
    final suggest = q.isEmpty ? const <String>[] : widget.suggestions.where((s) => s.toLowerCase().contains(q) && !widget.tags.contains(s)).take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final tag in widget.tags)
              Container(
                padding: EdgeInsetsDirectional.only(start: K.s12, end: widget.readOnly ? K.s12 : 4, top: 4, bottom: 4),
                decoration: BoxDecoration(color: p.gradients[1][0].withAlpha(p.isDark ? 50 : 60), borderRadius: BorderRadius.circular(20)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () => widget.onOpen(tag),
                      child: Tooltip(
                        message: widget.openHint == null ? t('Pages tagged {t}', {'t': tag}) : widget.openHint!.replaceAll('{t}', tag),
                        child: Text(
                          '#$tag',
                          style: TextStyle(color: p.gradients[1][1], fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ),
                    if (!widget.readOnly)
                      InkResponse(
                        radius: 14,
                        onTap: () => widget.onChanged(widget.tags.where((x) => x != tag).toList()),
                        child: Tooltip(
                          message: t('Remove #{t}', {'t': tag}),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(LcIcons.close, size: 15, color: p.gradients[1][1]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (!widget.readOnly)
              _adding
                  ? SizedBox(
                      width: 170,
                      child: TextField(
                        controller: _field,
                        focusNode: _focus,
                        autofocus: true,
                        style: TextStyle(fontSize: 13.5, color: p.ink),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: t('Tag, then Enter'),
                          prefixText: '#',
                          contentPadding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                        onChanged: (v) {
                          if (v.endsWith(',')) {
                            _add(v);
                          } else {
                            setState(() {});
                          }
                        },
                        onSubmitted: (v) {
                          _add(v);
                          _focus.requestFocus();
                        },
                        onTapOutside: (_) {
                          if (_field.text.trim().isNotEmpty) _add(_field.text);
                          setState(() => _adding = false);
                        },
                      ),
                    )
                  : InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _adding = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: p.line),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LcIcons.add, size: 16, color: p.mute),
                            const SizedBox(width: 4),
                            Text(
                              widget.tags.isEmpty ? t('Add tags') : t('Tag'),
                              style: TextStyle(color: p.mute, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
          ],
        ),
        if (suggest.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: K.s6),
            child: Wrap(
              spacing: K.s6,
              children: [
                for (final s in suggest)
                  ActionChip(
                    label: Text('#$s', style: const TextStyle(fontSize: 12.5)),
                    tooltip: t('Add #{t}', {'t': s}),
                    onPressed: () => _add(s),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
