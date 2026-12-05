import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_controller.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// Reads a PDF source with highlights and notes. Select text, then
/// "Highlight": the note is kept with the source on this PC; it can become a
/// card or a quote on a page.
class LcPdfView extends StatefulWidget {
  const LcPdfView({super.key, required this.source, required this.onQuote});
  final LcSource source;

  /// Adds a quote (with its note) to a page; returns the page id.
  final Future<void> Function(LcAnnotation a) onQuote;
  @override
  State<LcPdfView> createState() => _LcPdfViewState();
}

class _LcPdfViewState extends State<LcPdfView> {
  final _controller = PdfViewerController();
  List<LcAnnotation> _notes = [];
  bool _hasSelection = false;
  int? _page;
  bool _panel = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final local = context.read<LcController>().local;
    final list = await local?.annotations(widget.source.id) ?? [];
    if (mounted) setState(() => _notes = list..sort((a, b) => a.page.compareTo(b.page)));
  }

  Future<void> _save(List<LcAnnotation> list) async {
    final lc = context.read<LcController>();
    await lc.local?.writeAnnotations(widget.source.id, list);
    if (mounted) setState(() => _notes = list..sort((a, b) => a.page.compareTo(b.page)));
  }

  /// One rectangle per line of the selected characters (PDF coordinates).
  static List<List<double>> _lineRects(PdfPageTextRange r) {
    final rects = r.pageText.charRects.sublist(r.start, r.end);
    final out = <List<double>>[];
    PdfRect? line;
    for (final c in rects) {
      if (c.width <= 0 && c.height <= 0) continue;
      if (line != null && (c.top - line.top).abs() < line.height * .6) {
        line = PdfRect(c.left < line.left ? c.left : line.left, c.top > line.top ? c.top : line.top, c.right > line.right ? c.right : line.right, c.bottom < line.bottom ? c.bottom : line.bottom);
      } else {
        if (line != null) out.add([line.left, line.top, line.right, line.bottom]);
        line = c;
      }
    }
    if (line != null) out.add([line.left, line.top, line.right, line.bottom]);
    return out;
  }

  Future<void> _highlight() async {
    final t = LcText.read(context);
    final ranges = await _controller.textSelectionDelegate.getSelectedTextRanges();
    if (ranges.isEmpty) return;
    final added = <LcAnnotation>[
      for (final r in ranges)
        if (r.text.trim().isNotEmpty) LcAnnotation(id: lcNewId(), page: r.pageNumber, text: r.text.trim(), rects: _lineRects(r), created: DateTime.now()),
    ];
    if (added.isEmpty) return;
    await _save([..._notes, ...added]);
    if (!mounted) return;
    lcSay(context, t('Highlighted'));
    unawaited(_edit(added.first));
  }

  Future<void> _edit(LcAnnotation a) async {
    final t = LcText.read(context);
    final lc = context.read<LcController>();
    final result = await lcEditHighlight(context, LcHighlight(id: a.id, block: '', text: a.text, note: a.note, tags: a.tags, color: a.color, created: a.created));
    if (result == null || !mounted) return;
    final (action, h) = result;
    switch (action) {
      case LcHighlightResult.deleted:
        await _save(_notes.where((x) => x.id != a.id).toList());
      case LcHighlightResult.saved:
      case LcHighlightResult.card:
        final next = a.copyWith(note: h.note, tags: h.tags, color: h.color);
        await _save([for (final x in _notes) x.id == a.id ? next : x]);
        if (action == LcHighlightResult.card && mounted) {
          await lcEditCard(
            context,
            track: widget.source.track,
            front: h.note.isNotEmpty ? h.note : '${widget.source.title} p.${a.page}: ?',
            back: a.text,
            lang: lc.workspace.lcTrack(widget.source.track)?.lang ?? (t.ar ? 'ar' : 'en'),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.watch<LcController>();
    final path = widget.source.file == null ? null : lc.local?.pathOf(widget.source.file!);
    if (path == null) {
      return EmptyState(icon: LcIcons.pdf, label: t('This PDF is on your PC.'));
    }
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final viewer = ClipRRect(
      borderRadius: BorderRadius.circular(K.rTile),
      child: ColoredBox(
        color: p.field,
        child: PdfViewer.file(
          path,
          controller: _controller,
          initialPageNumber: (widget.source.progress > 0 ? 1 : 1),
          params: PdfViewerParams(
            backgroundColor: p.field,
            onPageChanged: (n) {
              if (n != null && n != _page) {
                _page = n;
                final count = _controller.isReady ? _controller.pageCount : 0;
                if (count > 0) {
                  final progress = (n / count * 100).round();
                  if (progress > widget.source.progress) {
                    unawaited(lc.saveSource(widget.source.copyWith(progress: progress)).catchError((_) {}));
                  }
                }
              }
            },
            textSelectionParams: PdfTextSelectionParams(
              onTextSelectionChange: (s) {
                final has = s.hasSelectedText;
                if (has != _hasSelection && mounted) setState(() => _hasSelection = has);
              },
            ),
            pageOverlaysBuilder: (context, pageRect, page) => [
              for (final a in _notes.where((a) => a.page == page.pageNumber))
                for (final r in a.rects)
                  Positioned.fromRect(
                    rect: PdfRect(r[0], r[1], r[2], r[3]).toRect(page: page, scaledPageSize: pageRect.size),
                    child: GestureDetector(
                      onTap: () => _edit(a),
                      child: Tooltip(
                        message: a.note.isEmpty ? a.text : a.note,
                        child: Container(color: p.gradients[a.color.clamp(0, 4)][0].withAlpha(110)),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(t('Highlights · {n}', {'n': _notes.length})),
        if (_notes.isEmpty) Text(t('Select text in the PDF, then press Highlight.'), style: TextStyle(color: p.mute, fontSize: 13)),
        Expanded(
          child: ListView(
            children: [
              for (final a in _notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: K.s12),
                  child: Soft(
                    padding: const EdgeInsets.all(K.s14),
                    label: a.text,
                    onTap: () => _controller.goToPage(pageNumber: a.page),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          t('Page {n}', {'n': a.page}),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.gradients[a.color][1]),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          a.text,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.ink, fontSize: 13.5),
                        ),
                        if (a.note.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            a.note,
                            style: TextStyle(color: p.mute, fontSize: 13, fontStyle: FontStyle.italic),
                          ),
                        ],
                        Row(
                          children: [
                            TextButton(onPressed: () => _edit(a), child: Text(t('Edit'))),
                            TextButton(onPressed: () => widget.onQuote(a), child: Text(t('Quote to page'))),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            SoftPill(
              label: t('Highlight'),
              tooltip: t('Highlight the selected text'),
              icon: Icons.border_color_outlined,
              selected: _hasSelection,
              gradient: p.gradients[2],
              onTap: _hasSelection ? _highlight : null,
            ),
            SoftPill(label: _panel ? t('Hide notes') : t('Show notes'), tooltip: t('Highlights list'), icon: Icons.view_sidebar_outlined, onTap: () => setState(() => _panel = !_panel)),
            SoftPill(label: t('{n}% read', {'n': widget.source.progress}), tooltip: t('Progress'), icon: Icons.auto_stories_outlined),
          ],
        ),
        const SizedBox(height: K.s12),
        Expanded(
          child: wide && _panel
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: viewer),
                    const SizedBox(width: K.s14),
                    SizedBox(width: 320, child: panel),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: viewer),
                    if (_panel) ...[const SizedBox(height: K.s12), Expanded(flex: 2, child: panel)],
                  ],
                ),
        ),
      ],
    );
  }
}
