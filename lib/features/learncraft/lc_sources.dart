import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_controller.dart';
import 'lc_models.dart';
import 'lc_preview.dart' show lcOpenWeb, lcOpenOutside;
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_text.dart';

// Sources: what you learn from. Each has a title, a type, a description,
// a link and/or a file kept in the vault. See docs/CONCEPTS.md › Source.

IconData lcSourceIcon(LcSource s) => switch (s.kind) {
  LcSourceKind.file => s.file == null ? LcIcons.attachment : (s.file!.isPdf ? LcIcons.pdf : (s.file!.isImage ? LcIcons.image : LcIcons.file)),
  LcSourceKind.video => LcIcons.video,
  LcSourceKind.book => LcIcons.book,
  LcSourceKind.article => LcIcons.notes,
  LcSourceKind.link => LcIcons.link,
};

String lcSourceKindName(LcText t, LcSourceKind k) => switch (k) {
  LcSourceKind.link => t('Link'),
  LcSourceKind.video => t('Video'),
  LcSourceKind.book => t('Book'),
  LcSourceKind.article => t('Article'),
  LcSourceKind.file => t('File'),
};

/// "1.2 MB".
String lcFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// A readable title from a link: "coursera.org · machine-learning" →
/// "Machine learning (coursera.org)".
String lcTitleFromUrl(String url) {
  final u = Uri.tryParse(url.contains('://') ? url : 'https://$url');
  if (u == null || u.host.isEmpty) return url;
  final host = u.host.replaceFirst(RegExp(r'^www\.'), '');
  final last = u.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
  if (last == null) return host;
  final words = Uri.decodeComponent(last).replaceAll(RegExp(r'\.[a-z0-9]{2,5}$'), '').replaceAll(RegExp(r'[-_+]+'), ' ').trim();
  if (words.isEmpty || RegExp(r'^[0-9a-f]{8,}$').hasMatch(words)) return host;
  return '${words[0].toUpperCase()}${words.substring(1)} ($host)';
}

/// "notes-week-1.pdf" → "Notes week 1".
String lcTitleFromFile(String name) {
  final base = name.replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '').replaceAll(RegExp(r'[-_]+'), ' ').trim();
  return base.isEmpty ? name : '${base[0].toUpperCase()}${base.substring(1)}';
}

/// Opens [s]: its file (a PDF in LearnCraft's reader via [onOpenPdf], other
/// files in their app) or else its link. Returns false when there is
/// nothing to open.
Future<bool> lcOpenSource(BuildContext context, LcSource s, {required ValueChanged<String> onOpenPdf, bool preferLink = false}) async {
  final lc = context.read<LcController>();
  if (preferLink && s.url.isNotEmpty) return lcOpenWeb(s.url);
  if (s.file?.isPdf ?? false) {
    onOpenPdf(s.id);
    return true;
  }
  if (s.file != null) {
    final path = lc.local?.pathOf(s.file!);
    if (path != null && context.mounted) {
      await lcOpenOutside(context, path);
      return true;
    }
  }
  if (s.url.isNotEmpty) return lcOpenWeb(s.url);
  return false;
}

/// New sources, one per file dropped or picked (title from the file name).
Future<void> lcAddFileSources(BuildContext context, String track, List<LcPick> files) async {
  final lc = context.read<LcController>();
  final t = LcText.read(context);
  if (files.isEmpty) return;
  final ok = await lcRun(context, () async {
    for (final f in files) {
      final ref = await lc.addPicked(f);
      await lc.saveSource(LcSource(id: lcNewId(), title: lcTitleFromFile(ref.name), track: track, kind: LcSourceKind.file, file: ref, created: lc.now));
    }
  });
  if (ok && context.mounted) lcSay(context, files.length == 1 ? t('Source added') : t('{n} sources added', {'n': files.length}));
}

// ---------------------------------------------------------------------------
// Editor
// ---------------------------------------------------------------------------

Future<LcSource?> lcEditSource(BuildContext context, {required String track, LcSource? source}) => lcSheet<LcSource>(context, (_) => _SourceEditor(track: track, source: source));

class _SourceEditor extends StatefulWidget {
  const _SourceEditor({required this.track, this.source});
  final String track;
  final LcSource? source;
  @override
  State<_SourceEditor> createState() => _SourceEditorState();
}

class _SourceEditorState extends State<_SourceEditor> {
  late final _title = TextEditingController(text: widget.source?.title ?? '');
  late final _url = TextEditingController(text: widget.source?.url ?? '');
  late final _about = TextEditingController(text: widget.source?.about ?? '');
  late LcSourceKind _kind = widget.source?.kind ?? LcSourceKind.link;
  late LcFileRef? _file = widget.source?.file;
  bool _busy = false, _dropping = false;

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _attach(LcPick pick) async {
    final lc = context.read<LcController>();
    setState(() => _busy = true);
    await lcRun(context, () async {
      final ref = await lc.addPicked(pick);
      if (!mounted) return;
      setState(() {
        _file = ref;
        if (_kind == LcSourceKind.link && _url.text.trim().isEmpty) _kind = LcSourceKind.file;
        if (_title.text.trim().isEmpty) _title.text = lcTitleFromFile(ref.name);
      });
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pick() async {
    final picked = await FilePicker.pickFile();
    if (picked == null || !mounted) return;
    await _attach(LcPick(picked.name, path: kIsWeb ? null : picked.path, read: picked.readAsBytes));
  }

  Future<void> _save() async {
    final t = LcText.read(context);
    final lc = context.read<LcController>();
    final url = _url.text.trim();
    var title = _title.text.trim();
    if (title.isEmpty && url.isNotEmpty) title = lcTitleFromUrl(url);
    if (title.isEmpty && _file != null) title = lcTitleFromFile(_file!.name);
    if (title.isEmpty) {
      lcSay(context, t('Give the source a title, a link or a file.'), error: true);
      return;
    }
    final old = widget.source;
    final s = old == null
        ? LcSource(id: lcNewId(), title: title, track: widget.track, kind: _kind, url: url, about: _about.text.trim(), file: _file, created: lc.now)
        : old.copyWith(title: title, url: url, about: _about.text.trim(), kind: _kind, file: _file, clearFile: _file == null);
    final ok = await lcRun(context, () => lc.saveSource(s));
    if (ok && mounted) Navigator.pop(context, s);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final file = _file;
    final attach = Soft(
      color: _dropping ? p.gradients[1][1].withAlpha(30) : p.field,
      onTap: _busy ? null : _pick,
      label: t('Attach a file'),
      child: Row(
        children: [
          Icon(file == null ? LcIcons.upload : (file.isPdf ? LcIcons.pdf : (file.isImage ? LcIcons.image : LcIcons.file)), color: file == null ? p.mute : p.ink),
          const SizedBox(width: K.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file?.name ?? t('Attach a file (PDF, slides, image…)'),
                  style: TextStyle(color: p.ink, fontWeight: file == null ? FontWeight.w500 : FontWeight.w600),
                ),
                Text(
                  file == null ? (kIsWeb ? t('Kept in the vault.') : t('Kept in the vault. You can also drop a file here.')) : '${lcFileSize(file.size)} · ${t('kept in the vault')}',
                  style: TextStyle(color: p.mute, fontSize: 12),
                ),
              ],
            ),
          ),
          if (_busy) const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          if (file != null && !_busy) ...[
            TextButton(onPressed: _pick, child: Text(t('Replace'))),
            IconButton(
              tooltip: t('Remove the file'),
              icon: Icon(LcIcons.close, size: 18, color: p.mute),
              onPressed: () => setState(() => _file = null),
            ),
          ],
        ],
      ),
    );
    return LcSheetFrame(
      title: widget.source == null ? t('New source') : t('Edit source'),
      icon: Icons.library_books_outlined,
      enterSaves: false,
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), busy: _busy, onTap: _save),
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (final k in [LcSourceKind.link, LcSourceKind.video, LcSourceKind.article, LcSourceKind.book, LcSourceKind.file])
              SoftPill(
                label: lcSourceKindName(t, k),
                tooltip: lcSourceKindName(t, k),
                icon: lcSourceIcon(LcSource(id: '', title: '', kind: k)),
                selected: _kind == k,
                gradient: p.gradients[1],
                onTap: () => setState(() => _kind = k),
              ),
          ],
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          autofocus: widget.source == null,
          decoration: lcInput(t('Link (optional)'), icon: LcIcons.link, hint: 'https://'),
          onChanged: (v) {
            // Suggest a title from the link while the title is still empty.
            if (widget.source == null && _title.text.trim().isEmpty && v.trim().contains('.')) setState(() {});
          },
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _title,
          decoration: lcInput(t('Title'), icon: Icons.title_rounded, hint: _url.text.trim().isEmpty ? null : lcTitleFromUrl(_url.text.trim())),
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _about,
          minLines: 2,
          maxLines: 6,
          decoration: lcInput(t('Description (optional)'), icon: LcIcons.notes, hint: t('What it is, which chapters matter, why you use it…')),
        ),
        const SizedBox(height: K.s14),
        if (kIsWeb)
          attach
        else
          DropTarget(
            onDragEntered: (_) => setState(() => _dropping = true),
            onDragExited: (_) => setState(() => _dropping = false),
            onDragDone: (d) async {
              setState(() => _dropping = false);
              final f = d.files.firstOrNull;
              if (f != null) await _attach(LcPick(f.name, path: f.path, read: f.readAsBytes));
            },
            child: attach,
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// The Sources section of a space
// ---------------------------------------------------------------------------

/// A space's sources: add, open, edit; drop files to add them (desktop).
class LcSourcesSection extends StatefulWidget {
  const LcSourcesSection({super.key, required this.track, required this.edit, required this.onOpenSource});
  final LcTrack track;
  final bool edit;
  final ValueChanged<String> onOpenSource;
  @override
  State<LcSourcesSection> createState() => _LcSourcesSectionState();
}

class _LcSourcesSectionState extends State<LcSourcesSection> {
  bool _dropping = false;

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final track = widget.track;
    final sources = w.lcSources.where((s) => s.track == track.id).toList();
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: SectionLabel(t('Sources · {n}', {'n': sources.length}))),
            if (widget.edit)
              TextButton.icon(
                onPressed: () => lcEditSource(context, track: track.id),
                icon: const Icon(LcIcons.add),
                label: Text(t('Source')),
              ),
          ],
        ),
        if (sources.isEmpty)
          Text(
            widget.edit && !kIsWeb ? t('PDFs, slides, links, videos and books you learn from. Drop files here to add them.') : t('PDFs, slides, links, videos and books you learn from.'),
            style: TextStyle(color: p.mute, fontSize: 13),
          ),
        for (final s in sources)
          Padding(
            padding: const EdgeInsets.only(bottom: K.s6),
            child: _SourceCard(source: s, tone: track.tone, edit: widget.edit, onOpenPdf: widget.onOpenSource),
          ),
      ],
    );
    if (!widget.edit || kIsWeb) return body;
    return DropTarget(
      onDragEntered: (_) => setState(() => _dropping = true),
      onDragExited: (_) => setState(() => _dropping = false),
      onDragDone: (d) async {
        setState(() => _dropping = false);
        await lcAddFileSources(context, track.id, [for (final f in d.files) LcPick(f.name, path: f.path, read: f.readAsBytes)]);
      },
      child: AnimatedContainer(
        duration: K.press,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: _dropping ? p.gradients[1][1].withAlpha(20) : Colors.transparent,
          border: Border.all(color: _dropping ? p.gradients[1][1] : Colors.transparent, width: 1.5),
          borderRadius: BorderRadius.circular(K.rCard),
        ),
        child: body,
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.source, required this.tone, required this.edit, required this.onOpenPdf});
  final LcSource source;
  final int tone;
  final bool edit;
  final ValueChanged<String> onOpenPdf;

  Future<void> _menu(BuildContext context, Offset? at) async {
    final t = LcText.read(context);
    final lc = context.read<LcController>();
    final s = source;
    final choice = await showContextMenu(
      context,
      at: at,
      title: s.title,
      items: [
        if (s.file != null) LcMenuItem('file', s.file!.isPdf ? t('Open the PDF') : t('Open the file'), icon: s.file!.isPdf ? LcIcons.pdf : LcIcons.file),
        if (s.url.isNotEmpty) ...[LcMenuItem('link', t('Open the link'), icon: LcIcons.link), LcMenuItem('copy', t('Copy the link'), icon: LcIcons.duplicate)],
        if (edit) ...[const LcMenuItem.divider(), LcMenuItem('edit', t('Edit source…'), icon: LcIcons.edit), LcMenuItem('delete', t('Delete source…'), icon: LcIcons.delete, destructive: true)],
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'file':
        await lcOpenSource(context, s, onOpenPdf: onOpenPdf);
      case 'link':
        await lcOpenWeb(s.url);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: s.url));
        if (context.mounted) lcSay(context, t('Link copied'));
      case 'edit':
        await lcEditSource(context, track: s.track ?? '', source: s);
      case 'delete':
        final ok = await lcConfirm(
          context,
          icon: LcIcons.delete,
          label: t('Delete source'),
          message: s.file == null ? t('The source is removed from this space.') : t('The source and its file are removed from the vault.'),
          confirmLabel: t('Delete'),
          destructive: true,
        );
        if (ok && context.mounted) await lcRun(context, () => lc.deleteSource(s));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final s = source;
    final accent = p.isDark ? p.gradients[tone][0] : p.gradients[tone][1];
    final meta = [
      lcSourceKindName(t, s.kind),
      if (s.url.isNotEmpty) s.host,
      if (s.file != null) '${s.file!.name} · ${lcFileSize(s.file!.size)}',
      if (s.progress > 0) t('{n}% read', {'n': s.progress}),
    ].join(' · ');
    return ContextMenuRegion(
      onMenu: (at) => _menu(context, at),
      child: Soft(
        padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
        radius: K.rInput,
        label: s.title,
        onTap: () async {
          final opened = await lcOpenSource(context, s, onOpenPdf: onOpenPdf);
          if (!opened && edit && context.mounted) await lcEditSource(context, track: s.track ?? '', source: s);
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Thumb(source: s, color: accent),
            const SizedBox(width: K.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title,
                    style: TextStyle(fontWeight: FontWeight.w700, color: p.ink, fontSize: 14.5),
                  ),
                  if (s.about.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        s.about,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.ink.withAlpha(210), fontSize: 13, height: 1.35),
                      ),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.mute),
                  ),
                ],
              ),
            ),
            // With both a file and a link, the card opens the file; this
            // opens the link.
            if (s.file != null && s.url.isNotEmpty)
              IconButton(
                tooltip: t('Open the link'),
                icon: Icon(LcIcons.link, size: 18, color: p.mute),
                onPressed: () => lcOpenWeb(s.url),
              ),
            if (edit)
              IconButton(
                tooltip: t('Edit source'),
                icon: Icon(LcIcons.edit, size: 18, color: p.mute),
                onPressed: () => lcEditSource(context, track: s.track ?? '', source: s),
              ),
          ],
        ),
      ),
    );
  }
}

/// The source's icon, or a small preview when its file is an image.
class _Thumb extends StatefulWidget {
  const _Thumb({required this.source, required this.color});
  final LcSource source;
  final Color color;
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  Future<Uint8List?>? _bytes;
  String? _hash;

  @override
  Widget build(BuildContext context) {
    final file = widget.source.file;
    if (file != null && file.isImage) {
      if (_hash != file.hash) {
        _hash = file.hash;
        _bytes = context.read<LcController>().imageBytes(file);
      }
      return FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null) return _icon();
          return ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(bytes, width: 44, height: 44, fit: BoxFit.cover, errorBuilder: (_, _, _) => _icon()),
          );
        },
      );
    }
    return _icon();
  }

  Widget _icon() => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Icon(lcSourceIcon(widget.source), color: widget.color),
  );
}
