import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../ui/design/design.dart';
import '../lc_controller.dart';
import '../lc_io.dart';
import '../lc_models.dart';
import '../lc_plugin.dart';
import '../lc_preview.dart';
import '../lc_sheets.dart' show lcSay;
import '../lc_text.dart';

/// HTML playground: write HTML/CSS/JS (charts, canvas, demos) in a page and
/// run it in the browser.
class LcHtmlPlugin extends LcPlugin {
  const LcHtmlPlugin();
  @override
  String get id => 'html';
  @override
  String get name => 'HTML playground';
  @override
  String get category => 'code';
  @override
  String get blurb => 'Write HTML, CSS and JavaScript and run it right in the page (or in your browser): charts, demos, experiments.';
  @override
  IconData get icon => Icons.html_rounded;
  @override
  int get tone => 0;

  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('HTML playground'),
      keywords: 'html css javascript js web canvas chart run',
      create: () => LcBlock.create(type: LcBlockType.plugin, style: id, text: lcHtmlStarter),
    ),
  ];

  @override
  Widget block(BuildContext context, LcPluginBlockContext ctx) => _HtmlBlock(key: ValueKey(ctx.block.id), ctx: ctx);

  @override
  String plain(LcBlock b) => [b.fields['title'] ?? '', b.text].where((s) => s.isNotEmpty).join('\n');
}

/// A ready-to-run example: a graph drawn on a canvas, no internet needed.
const lcHtmlStarter = r'''<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>Playground</title>
  <style>
    body { font-family: system-ui, sans-serif; margin: 24px; }
    canvas { border: 1px solid #ddd; border-radius: 8px; }
  </style>
</head>
<body>
  <h2>y = sin(x) · a</h2>
  <label>a = <input id="a" type="range" min="0.2" max="3" step="0.1" value="1"></label>
  <br><br>
  <canvas id="c" width="640" height="320"></canvas>
  <script>
    const c = document.getElementById('c'), g = c.getContext('2d');
    function draw() {
      const a = +document.getElementById('a').value;
      g.clearRect(0, 0, c.width, c.height);
      g.strokeStyle = '#ccc'; g.beginPath();
      g.moveTo(0, c.height / 2); g.lineTo(c.width, c.height / 2); g.stroke();
      g.strokeStyle = '#6a5acd'; g.lineWidth = 2; g.beginPath();
      for (let px = 0; px <= c.width; px++) {
        const x = (px / c.width) * 4 * Math.PI;
        const y = c.height / 2 - Math.sin(x) * a * 40;
        px ? g.lineTo(px, y) : g.moveTo(px, y);
      }
      g.stroke();
    }
    document.getElementById('a').oninput = draw;
    draw();
  </script>
</body>
</html>''';

/// Writes [html] to `<LearnCraft folder>/plugins/html/<id>.html` and returns
/// the path. Desktop only.
Future<String> lcWriteHtml(LcController lc, String blockId, String html) async {
  final local = lc.local;
  if (local == null) throw StateError('Available on the PC app.');
  final folder = LcIo.join(LcIo.join(local.root, 'plugins'), 'html');
  // Block ids can come from imported spaces: only a safe file name is used.
  final path = LcIo.join(folder, '${lcSafeFileName(blockId)}.html');
  await LcIo.writeBytes(path, utf8.encode(html));
  return path;
}

/// Writes [html] and opens it in the default browser.
Future<void> lcRunHtml(LcController lc, String blockId, String html) async {
  await launchUrl(Uri.file(await lcWriteHtml(lc, blockId, html)));
}

class _HtmlBlock extends StatefulWidget {
  const _HtmlBlock({super.key, required this.ctx});
  final LcPluginBlockContext ctx;
  @override
  State<_HtmlBlock> createState() => _HtmlBlockState();
}

class _HtmlBlockState extends State<_HtmlBlock> {
  late final _code = TextEditingController(text: widget.ctx.block.text);
  late final _title = TextEditingController(text: widget.ctx.block.fields['title'] ?? '');
  final _focus = FocusNode();
  late bool _editing = widget.ctx.autofocus && !widget.ctx.readOnly;

  /// The page as last run, shown under the code (null: not shown).
  String? _shown;
  int _version = 0;

  Map<String, String> get _f => widget.ctx.block.fields;

  /// The code is folded away: only the result shows.
  /// (Only where the result can show: elsewhere the code stays visible.)
  bool get _codeHidden => _f['code'] == 'hide' && lcCanPreviewWeb && widget.ctx.controller.local != null;
  double get _zoom => double.tryParse(_f['zoom'] ?? '') ?? 1;

  void _setField(Map<String, String> m) {
    final b = widget.ctx.block;
    widget.ctx.onChanged(
      b.copyWith(
        text: _editing ? _code.text : b.text,
        fields: {
          ...b.fields,
          ..._title.text.isEmpty ? const {} : {'title': _title.text},
          ...m,
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // The result was showing last time (or the code is hidden): show it again.
    if ((_f['show'] == '1' || _codeHidden) && lcCanPreviewWeb && widget.ctx.controller.local != null && widget.ctx.block.text.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_run(remember: false));
      });
    }
    if (_editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final b = widget.ctx.block;
    widget.ctx.onChanged(b.copyWith(text: _code.text, fields: {...b.fields, 'title': _title.text}));
  }

  String get _html => _editing ? _code.text : widget.ctx.block.text;

  /// Runs it inside the app (Windows), under the code; again: reloads.
  Future<void> _run({bool remember = true}) async {
    if (!lcCanPreviewWeb) return _browser();
    if (remember && _f['show'] != '1') _setField({'show': '1'});
    final t = LcText.read(context);
    try {
      final path = await lcWriteHtml(widget.ctx.controller, widget.ctx.block.id, _html);
      if (mounted) {
        setState(() {
          _shown = path;
          _version++;
        });
      }
    } catch (_) {
      if (mounted) lcSay(context, t('Could not run the page'), error: true);
    }
  }

  Future<void> _browser() async {
    final t = LcText.read(context);
    try {
      await lcRunHtml(widget.ctx.controller, widget.ctx.block.id, _html);
      if (mounted) lcSay(context, t('Opened in your browser'));
    } catch (_) {
      if (mounted) lcSay(context, t('Could not open the page in the browser'), error: true);
    }
  }

  Future<void> _large() async {
    final path = await lcWriteHtml(widget.ctx.controller, widget.ctx.block.id, _html);
    if (!mounted) return;
    final title = (widget.ctx.block.fields['title'] ?? '').trim();
    await lcPreviewWindow(
      context,
      title: title.isEmpty ? LcText.read(context)('HTML playground') : title,
      icon: Icons.html_rounded,
      outsidePath: path,
      outsideLabel: 'Open in browser',
      builder: (_) => LcWebFrame(path: path, zoom: _zoom),
    );
  }

  /// Tab inserts spaces instead of leaving the field.
  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.tab) {
      final s = _code.selection;
      final at = s.isValid ? s.start : _code.text.length;
      final end = s.isValid ? s.end : _code.text.length;
      _code.value = TextEditingValue(
        text: _code.text.replaceRange(at, end, '  '),
        selection: TextSelection.collapsed(offset: at + 2),
      );
      _save();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isControlPressed) {
      _run();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final b = widget.ctx.block;
    final canRun = widget.ctx.controller.local != null;
    final mono = TextStyle(fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas', 'Cascadia Mono', 'Courier New'], fontSize: 13.5, height: 1.45, color: p.ink);
    final g = p.gradients[0];
    final title = (b.fields['title'] ?? '').trim();
    final lines = '\n'.allMatches(b.text).length + 1;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: K.s6),
        decoration: BoxDecoration(
          color: p.field,
          borderRadius: BorderRadius.circular(K.rInput),
          border: Border(left: BorderSide(color: g[1], width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(K.s14, K.s6, K.s6, 0),
              child: Row(
                children: [
                  Icon(Icons.html_rounded, size: 20, color: g[1]),
                  const SizedBox(width: K.s6),
                  Expanded(
                    child: _editing
                        ? TextField(
                            controller: _title,
                            style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 13.5),
                            decoration: InputDecoration(isDense: true, hintText: t('HTML playground'), border: InputBorder.none),
                            onChanged: (_) => _save(),
                          )
                        : Text(
                            title.isEmpty ? t('HTML playground') : title,
                            style: TextStyle(fontWeight: FontWeight.w800, color: g[1], fontSize: 13),
                          ),
                  ),
                  Tooltip(
                    message: _codeHidden ? t('Show the code') : t('Hide the code (keep the result)'),
                    child: IconButton(
                      iconSize: 18,
                      icon: Icon(_codeHidden ? LcIcons.code : Icons.code_off_rounded, color: p.mute),
                      onPressed: () {
                        final hide = !_codeHidden;
                        if (hide) setState(() => _editing = false);
                        _setField({'code': hide ? 'hide' : 'show'});
                        if (hide && _shown == null && canRun) unawaited(_run());
                      },
                    ),
                  ),
                  if (canRun) ...[
                    Tooltip(
                      message: lcCanPreviewWeb ? t('Run it here  ·  Ctrl+Enter') : t('Run it in your browser'),
                      child: TextButton.icon(
                        onPressed: _run,
                        icon: Icon(_shown == null ? Icons.play_arrow_rounded : Icons.refresh_rounded, size: 18),
                        label: Text(_shown == null ? t('Run') : t('Run again')),
                      ),
                    ),
                    if (lcCanPreviewWeb)
                      IconButton(
                        tooltip: t('Open large in the app'),
                        iconSize: 18,
                        icon: Icon(Icons.open_in_full_rounded, color: p.mute),
                        onPressed: _large,
                      ),
                    IconButton(
                      tooltip: t('Open in browser'),
                      iconSize: 18,
                      icon: Icon(Icons.open_in_browser_rounded, color: p.mute),
                      onPressed: _browser,
                    ),
                  ],
                  if (!widget.ctx.readOnly) ...[
                    IconButton(
                      tooltip: t('Insert example'),
                      iconSize: 18,
                      icon: Icon(Icons.auto_awesome_outlined, color: p.mute),
                      onPressed: () {
                        _code.text = lcHtmlStarter;
                        setState(() => _editing = true);
                        _save();
                      },
                    ),
                    IconButton(
                      tooltip: _editing ? t('Done') : t('Edit HTML'),
                      iconSize: 18,
                      icon: Icon(_editing ? Icons.check_rounded : LcIcons.edit, color: p.mute),
                      onPressed: () => setState(() => _editing = !_editing),
                    ),
                  ],
                  IconButton(
                    tooltip: t('Copy code'),
                    iconSize: 18,
                    icon: Icon(LcIcons.duplicate, color: p.mute),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _editing ? _code.text : b.text));
                      lcSay(context, t('Code copied'));
                    },
                  ),
                  if (!widget.ctx.readOnly)
                    IconButton(
                      tooltip: t('Remove HTML playground'),
                      iconSize: 18,
                      icon: Icon(LcIcons.close, color: p.mute),
                      onPressed: widget.ctx.onDelete,
                    ),
                ],
              ),
            ),
            if (_codeHidden)
              const SizedBox(height: K.s6)
            else if (_editing)
              Focus(
                onKeyEvent: _key,
                child: TextField(
                  controller: _code,
                  focusNode: _focus,
                  maxLines: null,
                  minLines: 6,
                  style: mono,
                  decoration: InputDecoration(isDense: true, hintText: t('<html>… (Ctrl+Enter runs it)'), border: InputBorder.none, contentPadding: const EdgeInsets.all(K.s14)),
                  onChanged: (_) => _save(),
                ),
              )
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.ctx.readOnly ? null : () => setState(() => _editing = true),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(K.s14, K.s6, K.s14, K.s14),
                    child: HScroll(child: Text(b.text.isEmpty ? ' ' : b.text, style: mono)),
                  ),
                ),
              ),
            if (!_codeHidden && !_editing && lines > 12)
              Padding(
                padding: const EdgeInsets.fromLTRB(K.s14, 0, K.s14, K.s6),
                child: Text(t('{n} lines', {'n': lines}), style: TextStyle(color: p.mute, fontSize: 12)),
              ),
            if (_shown case final path?)
              Padding(
                padding: const EdgeInsets.fromLTRB(K.s6, 0, K.s6, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: K.s6),
                        Icon(Icons.visibility_outlined, size: 16, color: p.mute),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            t('Result'),
                            style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: t('Hide the result'),
                          iconSize: 16,
                          visualDensity: VisualDensity.compact,
                          icon: Icon(LcIcons.close, color: p.mute),
                          onPressed: () {
                            setState(() => _shown = null);
                            _setField({'show': '0', 'code': 'show'});
                          },
                        ),
                      ],
                    ),
                    LcResizable(
                      height: double.tryParse(b.fields['ph'] ?? '') ?? 360,
                      initial: 360,
                      min: 120,
                      onHeight: (h) => widget.ctx.onChanged(b.copyWith(fields: {...b.fields, 'ph': '${h.round()}'})),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(K.rInput),
                        child: LcWebFrame(path: path, version: _version, zoom: _zoom, onZoom: (z) => _setField({'zoom': '$z'})),
                      ),
                    ),
                  ],
                ),
              ),
            if (!canRun)
              Padding(
                padding: const EdgeInsets.fromLTRB(K.s14, 0, K.s14, K.s12),
                child: Text(t('Run it on your PC.'), style: TextStyle(color: p.mute, fontSize: 12.5)),
              ),
          ],
        ),
      ),
    );
  }
}

/// [id] as a plain file name: letters, digits, - and _ only (anything else,
/// such as ..\ or a drive, becomes _), at most 80 characters.
String lcSafeFileName(String id) {
  final clean = id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final cut = clean.length > 80 ? clean.substring(0, 80) : clean;
  return cut.isEmpty ? 'block' : cut;
}
