import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../../ui/design/design.dart';
import '../../calendar/calendar_fields.dart' show SoftPill;
import '../lc_io.dart';
import '../lc_models.dart';
import '../lc_plugin.dart';
import '../lc_preview.dart';
import '../lc_text.dart';

/// Hear it said: a list of words or phrases, each played in short clips of
/// real people saying it on YouTube, found by the YouGlish widget.
///
/// The block stores the words in `text` (one per line), the audio language
/// in `fields['lang']` and the accent in `fields['accent']` (empty: any).
///
/// On Windows the clips play inside the page (WebView2). The widget is
/// served from a local https host (`https://learncraft-hear.local/`) so
/// YouTube gets a real origin; a `file:` page has none and YouTube refuses
/// to play there. Elsewhere a word opens on youglish.com in the browser.
///
/// The YouGlish widget is free for non-commercial educational use; other
/// uses need YouGlish's permission (https://youglish.com/api/plans).
class LcHearPlugin extends LcPlugin {
  const LcHearPlugin();
  @override
  String get id => 'hear';
  @override
  String get name => 'Hear it said';
  @override
  String get category => 'language';
  @override
  String get blurb => 'Type a word or phrase and hear real people say it in YouTube clips, with captions, replay and slower speeds (YouGlish, needs internet).';
  @override
  IconData get icon => Icons.hearing_rounded;
  @override
  int get tone => 5;

  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('Hear it said'),
      keywords: 'hear pronounce pronunciation listen youglish video clip accent word english',
      create: () => LcBlock.create(type: LcBlockType.plugin, style: id),
    ),
  ];

  @override
  Widget block(BuildContext context, LcPluginBlockContext ctx) => _HearBlock(key: ValueKey(ctx.block.id), ctx: ctx);

  @override
  String? get adds => 'a "Hear" tab beside Questions on every page of the space, plus a /hear block';

  @override
  String plain(LcBlock b) => b.text;
}

/// Audio languages offered, with their accents (YouGlish's codes).
const lcHearLanguages = <String, List<String>>{
  'english': ['us', 'uk', 'aus', 'ca', 'ie', 'sco', 'nz'],
  'arabic': ['sa', 'eg', 'ma', 'lb', 'jo', 'ae'],
  'french': ['fr', 'qc', 'be', 'ch'],
  'spanish': ['es', 'la'],
  'german': [],
  'italian': [],
  'portuguese': ['pt', 'br'],
  'turkish': [],
  'japanese': [],
  'korean': [],
  'chinese': ['cn', 'tw'],
};

const _accentNames = {
  'us': 'US', 'uk': 'UK', 'aus': 'Australia', 'ca': 'Canada', 'ie': 'Ireland', 'sco': 'Scotland', 'nz': 'New Zealand', //
  'sa': 'Saudi', 'eg': 'Egypt', 'ma': 'Morocco', 'lb': 'Lebanon', 'jo': 'Jordan', 'ae': 'UAE',
  'fr': 'France', 'qc': 'Québec', 'be': 'Belgium', 'ch': 'Switzerland', 'es': 'Spain', 'la': 'Latin America',
  'pt': 'Portugal', 'br': 'Brazil', 'cn': 'Mainland', 'tw': 'Taiwan',
};

/// The words of a block: one per line, blanks and repeats dropped.
List<String> lcHearWords(String text) {
  final seen = <String>{};
  return [
    for (final raw in text.split('\n'))
      if (raw.trim().isNotEmpty && seen.add(raw.trim().toLowerCase())) raw.trim(),
  ];
}

/// The youglish.com page for [word] (opened in the browser).
Uri lcHearWebUri(String word, String lang, String accent) => Uri(scheme: 'https', host: 'youglish.com', pathSegments: ['pronounce', word, lang, if (accent.isNotEmpty) accent]);

const _host = 'learncraft-hear.local';

/// YouGlish's frame is laid out at this width and scaled to fit; at this
/// width its video is [_videoH] pixels tall, so the frame is cut just under
/// the video (YouGlish's own panels below it are not shown).
const _frameW = 640, _videoH = 288;

/// Height of the player for a [width]: the video, then the caption and
/// the buttons drawn by the page itself.
double lcHearPlayerHeight(double width) => width * _videoH / _frameW + 128;

/// The page that runs the widget: YouGlish's video, then its caption and
/// buttons drawn here in the app's colours. It reads the word, language,
/// accent and colours from its own address, so nothing from a page is
/// written into code, and captions are added as text, never as HTML.
const _playerHtml = r'''<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
  html, body { margin: 0; overflow: hidden; font-family: "Segoe UI", system-ui, sans-serif; }
  body { background: var(--bg); color: var(--fg); }
  #clip { position: relative; overflow: hidden; border-radius: 10px; background: #000; }
  #scale { width: 640px; transform-origin: 0 0; }
  #cap { min-height: 46px; max-height: 66px; overflow: hidden; margin: 10px 4px 6px; font-size: 15.5px; line-height: 1.4; text-align: center; }
  #cap mark { background: var(--kwbg); color: var(--fg); border-radius: 4px; padding: 0 3px; font-weight: 700; }
  #bar { display: flex; align-items: center; gap: 2px; padding: 0 2px; }
  button { display: inline-flex; align-items: center; justify-content: center; min-width: 34px; height: 34px; padding: 0 8px;
           border: 0; border-radius: 9px; background: transparent; color: var(--fg); cursor: pointer; font: 600 12.5px "Segoe UI", system-ui, sans-serif; }
  button:hover { background: var(--hover); }
  button:disabled { opacity: .35; cursor: default; background: transparent; }
  button svg { width: 19px; height: 19px; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; }
  #play svg { fill: currentColor; }
  #count { margin-left: auto; color: var(--mute); font-size: 12px; padding-right: 4px; white-space: nowrap; }
  #msg { color: var(--mute); font-size: 13px; padding: 4px; text-align: center; }
</style>
</head>
<body>
<div id="clip"><div id="scale"><div id="yg"></div></div></div>
<div id="cap"></div>
<div id="bar">
  <button id="prev" title="Previous clip"><svg viewBox="0 0 24 24"><path d="M6 5v14M18 6l-9 6 9 6z"/></svg></button>
  <button id="back" title="Back 5 seconds"><svg viewBox="0 0 24 24"><path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/></svg></button>
  <button id="play" title="Play or pause"><svg viewBox="0 0 24 24"><path id="playIcon" d="M7 5l12 7-12 7z"/></svg></button>
  <button id="replay" title="Replay this clip"><svg viewBox="0 0 24 24"><path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/></svg></button>
  <button id="next" title="Next clip"><svg viewBox="0 0 24 24"><path d="M18 5v14M6 6l9 6-9 6z"/></svg></button>
  <button id="speed" title="Speed">1×</button>
  <span id="count"></span>
</div>
<div id="msg"></div>
<script>
  var q = new URLSearchParams(location.search);
  function color(name, fallback) { var v = q.get(name); return /^#[0-9a-fA-F]{6}$/.test(v || '') ? v : fallback; }
  var root = document.documentElement.style;
  root.setProperty('--bg', color('bg', '#ffffff'));
  root.setProperty('--fg', color('fg', '#1f1f1f'));
  root.setProperty('--mute', color('mute', '#6b6b6b'));
  root.setProperty('--kwbg', color('kw', '#ffd54f') + '66');
  root.setProperty('--hover', color('fg', '#1f1f1f') + '1a');

  var FRAME_W = 640, VIDEO_H = 288;
  function fit() {
    var w = document.getElementById('clip').clientWidth, s = w / FRAME_W;
    document.getElementById('scale').style.transform = 'scale(' + s + ')';
    document.getElementById('clip').style.height = Math.round(VIDEO_H * s) + 'px';
  }
  fit();
  window.addEventListener('resize', fit);

  function el(id) { return document.getElementById(id); }
  function say(text) { el('msg').textContent = text; }
  function caption(text) {
    try { if (/%5B|%20/.test(text)) text = decodeURIComponent(text); } catch (e) {}
    var box = el('cap');
    box.textContent = '';
    text.split(/(\[\[\[.*?\]\]\])/).forEach(function (part) {
      var m = /^\[\[\[(.*)\]\]\]$/.exec(part);
      if (m) { var k = document.createElement('mark'); k.textContent = m[1]; box.appendChild(k); }
      else if (part) box.appendChild(document.createTextNode(part));
    });
  }

  var widget, total = 0, track = 0, playing = false, speeds = [1, 0.75, 0.5], speedAt = 0;
  function count() { el('count').textContent = total ? track + ' / ' + total.toLocaleString() : ''; el('prev').disabled = track <= 1; el('next').disabled = track >= total; }
  function playIcon() { el('playIcon').setAttribute('d', playing ? 'M8 5v14M16 5v14' : 'M7 5l12 7-12 7z'); }

  function onYouglishAPIReady() {
    widget = new YG.Widget('yg', {
      width: FRAME_W,
      // Only the video: caption and buttons are drawn above, in the app's colours.
      components: 32,
      autoStart: 1,
      events: {
        onFetchDone: function (e) {
          total = e.totalResult || 0;
          if (!total) say('No clips found for this. Try another accent or a shorter phrase.');
          count();
        },
        onVideoChange: function (e) { track = e.trackNumber || 0; count(); },
        onCaptionChange: function (e) { caption(String(e.caption || '')); },
        onPlayerStateChange: function (e) { playing = e.state === 1 || e.state === 3; playIcon(); },
        onSpeedChange: function (e) { el('speed').textContent = e.speed + '×'; },
        onError: function (e) { say('The player stopped (' + e.code + '). Check the internet connection and try again.'); }
      }
    });
    var accent = q.get('accent');
    if (accent) widget.fetch(q.get('q') || '', q.get('lang') || 'english', accent);
    else widget.fetch(q.get('q') || '', q.get('lang') || 'english');
  }
  el('prev').onclick = function () { widget && widget.previous(); };
  el('next').onclick = function () { widget && widget.next(); };
  el('replay').onclick = function () { widget && widget.replay(); };
  el('back').onclick = function () { widget && widget.move(-5); };
  el('play').onclick = function () { if (widget) { playing ? widget.pause() : widget.play(); } };
  el('speed').onclick = function () {
    speedAt = (speedAt + 1) % speeds.length;
    el('speed').textContent = speeds[speedAt] + '×';
    widget && widget.setSpeed(speeds[speedAt]);
  };
  count();
  setTimeout(function () { if (!window.YG) say('Could not reach YouGlish. Check the internet connection.'); }, 15000);
</script>
<script async src="https://youglish.com/public/emb/widget.js" charset="utf-8"></script>
</body>
</html>''';

/// Writes the player page to a temp folder; its path. Windows only.
Future<String> _playerFolder() async {
  final folder = LcIo.join((await getTemporaryDirectory()).path, 'learncraft-hear');
  await LcIo.writeBytes(LcIo.join(folder, 'player.html'), utf8.encode(_playerHtml));
  return folder;
}

class _HearBlock extends StatefulWidget {
  const _HearBlock({super.key, required this.ctx});
  final LcPluginBlockContext ctx;
  @override
  State<_HearBlock> createState() => _HearBlockState();
}

class _HearBlockState extends State<_HearBlock> {
  late final _list = TextEditingController(text: widget.ctx.block.text);
  final _listFocus = FocusNode();
  late bool _editing = !widget.ctx.readOnly && widget.ctx.block.text.trim().isEmpty;

  /// The word playing (null: the player is closed).
  String? _playing;

  Map<String, String> get _f => widget.ctx.block.fields;
  String get _lang => lcHearLanguages.containsKey(_f['lang']) ? _f['lang']! : 'english';
  String get _accent {
    final a = _f['accent'] ?? '';
    return lcHearLanguages[_lang]!.contains(a) ? a : '';
  }

  @override
  void initState() {
    super.initState();
    if (widget.ctx.autofocus && _editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _listFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _list.dispose();
    _listFocus.dispose();
    super.dispose();
  }

  void _set(Map<String, String> m) {
    final b = widget.ctx.block;
    if (!widget.ctx.readOnly) widget.ctx.onChanged(b.copyWith(fields: {...b.fields, ...m}));
    setState(() {});
  }

  void _play(String word) {
    if (!lcCanPreviewWeb) {
      unawaited(lcOpenWeb(lcHearWebUri(word, _lang, _accent).toString()));
      return;
    }
    setState(() {
      _playing = word;
      _editing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final b = widget.ctx.block;
    final words = lcHearWords(_editing ? _list.text : b.text);
    final g = p.gradients[5 % p.gradients.length];
    final accents = lcHearLanguages[_lang]!;

    final settings = Wrap(
      spacing: K.s6,
      runSpacing: K.s6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        LcHearLanguageMenu(lang: _lang, onSelected: (l) => _set({'lang': l, 'accent': ''})),
        if (accents.isNotEmpty) ...[
          SoftPill(label: t('Any accent'), tooltip: t('Clips in any accent'), selected: _accent.isEmpty, onTap: () => _set({'accent': ''})),
          for (final a in accents) SoftPill(label: t(_accentNames[a] ?? a), tooltip: t('Only this accent'), selected: _accent == a, onTap: () => _set({'accent': a})),
        ],
      ],
    );

    final Widget list;
    if (_editing) {
      list = TextField(
        controller: _list,
        focusNode: _listFocus,
        maxLines: null,
        minLines: 3,
        style: TextStyle(color: p.ink, fontSize: 15, height: 1.5),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: p.field,
          hintText: t('One word or phrase per line: thorough, comfortable, I would rather'),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
        ),
        onChanged: (_) {
          widget.ctx.onChanged(b.copyWith(text: _list.text));
          setState(() {});
        },
      );
    } else if (words.isEmpty) {
      list = Text(t('No words yet.'), style: TextStyle(color: p.mute, fontSize: 13));
    } else {
      list = Wrap(
        spacing: K.s6,
        runSpacing: K.s6,
        children: [
          for (final w in words)
            ActionChip(
              avatar: Icon(_playing == w ? Icons.volume_up_rounded : Icons.play_arrow_rounded, size: 16, color: g[1]),
              label: Text(w),
              tooltip: lcCanPreviewWeb ? t('Hear “{w}”', {'w': w}) : t('Hear “{w}” on youglish.com', {'w': w}),
              backgroundColor: _playing == w ? g[0].withAlpha(90) : p.surface,
              side: BorderSide.none,
              shape: const StadiumBorder(),
              labelStyle: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 13.5),
              onPressed: () => _play(w),
            ),
        ],
      );
    }

    final playing = _playing;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: K.s6),
      padding: const EdgeInsets.all(K.s14),
      decoration: BoxDecoration(color: g[0].withAlpha(p.isDark ? 30 : 45), borderRadius: BorderRadius.circular(K.rInput)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.hearing_rounded, size: 18, color: g[1]),
              const SizedBox(width: K.s6),
              Expanded(
                child: Text(
                  words.isEmpty ? t('Hear it said') : t('Hear it said · {n}', {'n': words.length}),
                  style: TextStyle(fontWeight: FontWeight.w800, color: g[1], fontSize: 13),
                ),
              ),
              if (playing != null)
                IconButton(
                  tooltip: t('Open on youglish.com'),
                  iconSize: 18,
                  icon: Icon(LcIcons.externalLink, color: p.mute),
                  onPressed: () => lcOpenWeb(lcHearWebUri(playing, _lang, _accent).toString()),
                ),
              if (playing != null)
                IconButton(
                  tooltip: t('Close the player'),
                  iconSize: 18,
                  icon: Icon(Icons.stop_circle_outlined, color: p.mute),
                  onPressed: () => setState(() => _playing = null),
                ),
              if (!widget.ctx.readOnly)
                IconButton(
                  tooltip: _editing ? t('Done') : t('Edit words'),
                  iconSize: 18,
                  icon: Icon(_editing ? Icons.check_rounded : LcIcons.edit, color: p.mute),
                  onPressed: () => setState(() => _editing = !_editing),
                ),
              if (!widget.ctx.readOnly)
                IconButton(
                  tooltip: t('Remove'),
                  iconSize: 18,
                  icon: Icon(LcIcons.close, color: p.mute),
                  onPressed: widget.ctx.onDelete,
                ),
            ],
          ),
          const SizedBox(height: K.s6),
          list,
          const SizedBox(height: K.s12),
          settings,
          if (playing != null) ...[
            const SizedBox(height: K.s12),
            ClipRRect(
              borderRadius: BorderRadius.circular(K.rInput),
              child: _HearPlayer(word: playing, lang: _lang, accent: _accent),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(t('Clips from YouTube, found by YouGlish.'), style: TextStyle(color: p.mute, fontSize: 11.5)),
            ),
          ],
        ],
      ),
    );
  }
}

/// The YouGlish widget in WebView2; a new word, language or accent loads
/// new clips.
class _HearPlayer extends StatefulWidget {
  const _HearPlayer({required this.word, required this.lang, required this.accent});
  final String word, lang, accent;
  @override
  State<_HearPlayer> createState() => _HearPlayerState();
}

class _HearPlayerState extends State<_HearPlayer> {
  WebviewController? _web;
  String? _error;
  bool _ready = false;

  /// The page's colours, from the app's theme.
  Map<String, String> _colors = const {};

  static String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  String get _url =>
      Uri(scheme: 'https', host: _host, path: '/player.html', queryParameters: {'q': widget.word, 'lang': widget.lang, if (widget.accent.isNotEmpty) 'accent': widget.accent, ..._colors}).toString();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.palette;
    final colors = {'bg': _hex(p.surface), 'fg': _hex(p.ink), 'mute': _hex(p.mute), 'kw': _hex(p.gradients[5 % p.gradients.length][1])};
    final changed = _colors.isNotEmpty && colors.toString() != _colors.toString();
    _colors = colors;
    // The theme changed: draw the player again in its colours.
    if (changed && _ready) unawaited(_web?.loadUrl(_url));
  }

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      if (await WebviewController.getWebViewVersion() == null) {
        throw StateError('Microsoft Edge WebView2 is not installed.');
      }
      final folder = await _playerFolder();
      final web = WebviewController();
      await web.initialize();
      if (!mounted) {
        unawaited(web.dispose());
        return;
      }
      _web = web;
      await web.setBackgroundColor(context.palette.surface);
      await web.addVirtualHostNameMapping(_host, folder, WebviewHostResourceAccessKind.deny);
      await web.loadUrl(_url);
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void didUpdateWidget(_HearPlayer old) {
    super.didUpdateWidget(old);
    if (_ready && (old.word != widget.word || old.lang != widget.lang || old.accent != widget.accent)) {
      unawaited(_web?.loadUrl(_url));
    }
  }

  @override
  void dispose() {
    unawaited(_web?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    if (_error != null) {
      return ColoredBox(
        color: p.field,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(K.s18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t('Could not show it here: {e}', {'e': _error!}),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.mute),
                ),
                const SizedBox(height: K.s12),
                TextButton.icon(
                  onPressed: () => lcOpenWeb(lcHearWebUri(widget.word, widget.lang, widget.accent).toString()),
                  icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                  label: Text(t('Open in browser')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: lcHearPlayerHeight(box.maxWidth),
        child: _ready
            ? Webview(_web!)
            : ColoredBox(
                color: p.surface,
                child: const Center(child: CircularProgressIndicator()),
              ),
      ),
    );
  }
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// A small text button that opens a menu of [values].
class _Menu extends StatelessWidget {
  const _Menu({required this.icon, required this.tooltip, required this.value, required this.values, required this.label, required this.onSelected});
  final IconData icon;
  final String tooltip, value;
  final List<String> values;
  final String Function(String) label;
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return PopupMenuButton<String>(
      tooltip: tooltip,
      initialValue: value,
      onSelected: onSelected,
      itemBuilder: (_) => [for (final v in values) PopupMenuItem(value: v, child: Text(label(v)))],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: p.mute),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label(value),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: p.mute),
          ],
        ),
      ),
    );
  }
}

/// Picks the audio language.
class LcHearLanguageMenu extends StatelessWidget {
  const LcHearLanguageMenu({super.key, required this.lang, required this.onSelected});
  final String lang;
  final ValueChanged<String> onSelected;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    return _Menu(icon: Icons.translate_rounded, tooltip: t('Language'), value: lang, values: lcHearLanguages.keys.toList(), label: (l) => t(_cap(l)), onSelected: onSelected);
  }
}

/// What the Hear tab remembers while the app is open: the language, the
/// accent and the words you looked up last.
class _HearMemory {
  static String lang = 'english', accent = '';
  static final recent = <String>[];
  static void add(String word) {
    recent.removeWhere((w) => w.toLowerCase() == word.toLowerCase());
    recent.insert(0, word);
    if (recent.length > 12) recent.removeLast();
  }
}

/// The "Hear" tab beside a page (when the space has the plugin): type a
/// word or phrase and hear it said. Words from the page's Hear blocks are
/// one tap away; [onInsert] adds the word to the page as a Hear block.
class LcHearPanel extends StatefulWidget {
  const LcHearPanel({super.key, required this.doc, this.onInsert});
  final LcPageDoc doc;
  final ValueChanged<List<LcBlock>>? onInsert;
  @override
  State<LcHearPanel> createState() => _LcHearPanelState();
}

class _LcHearPanelState extends State<LcHearPanel> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  String? _playing;

  String get _lang => lcHearLanguages.containsKey(_HearMemory.lang) ? _HearMemory.lang : 'english';
  String get _accent => lcHearLanguages[_lang]!.contains(_HearMemory.accent) ? _HearMemory.accent : '';

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _play(String word) {
    word = word.trim();
    if (word.isEmpty) return;
    _HearMemory.add(word);
    if (!lcCanPreviewWeb) {
      unawaited(lcOpenWeb(lcHearWebUri(word, _lang, _accent).toString()));
      setState(() {});
      return;
    }
    setState(() => _playing = word);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final g = p.gradients[5 % p.gradients.length];
    final onPage = lcHearWords(
      [
        for (final b in widget.doc.blocks)
          if (b.type == LcBlockType.plugin && b.style == 'hear') b.text,
      ].join('\n'),
    );
    final recent = [
      for (final w in _HearMemory.recent)
        if (!onPage.any((o) => o.toLowerCase() == w.toLowerCase())) w,
    ];
    final playing = _playing;
    final accents = lcHearLanguages[_lang]!;

    Widget chips(String title, List<String> words) => Padding(
      padding: const EdgeInsets.only(top: K.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: K.s6),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              for (final w in words)
                ActionChip(
                  avatar: Icon(playing == w ? Icons.volume_up_rounded : Icons.play_arrow_rounded, size: 16, color: g[1]),
                  label: Text(w),
                  tooltip: t('Hear “{w}”', {'w': w}),
                  backgroundColor: playing == w ? g[0].withAlpha(90) : p.surface,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  visualDensity: VisualDensity.compact,
                  labelStyle: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 13),
                  onPressed: () {
                    _query.text = w;
                    _play(w);
                  },
                ),
            ],
          ),
        ],
      ),
    );

    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _query,
          focusNode: _focus,
          textInputAction: TextInputAction.search,
          style: TextStyle(color: p.ink, fontSize: 14.5),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: p.field,
            hintText: t('A word or phrase, then Enter'),
            prefixIcon: Icon(Icons.hearing_rounded, size: 18, color: g[1]),
            suffixIcon: IconButton(
              tooltip: t('Hear it'),
              icon: Icon(Icons.play_arrow_rounded, color: p.ink),
              onPressed: () => _play(_query.text),
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
          ),
          onSubmitted: (v) {
            _play(v);
            _focus.requestFocus();
          },
        ),
        const SizedBox(height: K.s6),
        Row(
          children: [
            Flexible(
              child: LcHearLanguageMenu(
                lang: _lang,
                onSelected: (l) => setState(() {
                  _HearMemory.lang = l;
                  _HearMemory.accent = '';
                }),
              ),
            ),
            if (accents.isNotEmpty)
              Flexible(
                child: _Menu(
                  icon: Icons.record_voice_over_outlined,
                  tooltip: t('Accent'),
                  value: _accent,
                  values: ['', ...accents],
                  label: (a) => a.isEmpty ? t('Any accent') : t(_accentNames[a] ?? a),
                  onSelected: (a) => setState(() => _HearMemory.accent = a),
                ),
              ),
            const Spacer(),
            if (playing != null && widget.onInsert != null)
              IconButton(
                tooltip: t('Add “{w}” to the page', {'w': playing}),
                iconSize: 18,
                icon: Icon(Icons.playlist_add_rounded, color: p.mute),
                onPressed: () => widget.onInsert!([
                  LcBlock.create(type: LcBlockType.plugin, style: 'hear', text: playing, fields: {'lang': _lang, if (_accent.isNotEmpty) 'accent': _accent}),
                ]),
              ),
            if (playing != null)
              IconButton(
                tooltip: t('Open on youglish.com'),
                iconSize: 18,
                icon: Icon(LcIcons.externalLink, color: p.mute),
                onPressed: () => lcOpenWeb(lcHearWebUri(playing, _lang, _accent).toString()),
              ),
            if (playing != null)
              IconButton(
                tooltip: t('Close the player'),
                iconSize: 18,
                icon: Icon(Icons.stop_circle_outlined, color: p.mute),
                onPressed: () => setState(() => _playing = null),
              ),
          ],
        ),
      ],
    );
    final words = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (onPage.isNotEmpty) chips(t('On this page'), onPage), if (recent.isNotEmpty) chips(t('Recent'), recent)]);

    final Widget below = playing != null
        ? ClipRRect(
            borderRadius: BorderRadius.circular(K.rInput),
            child: _HearPlayer(word: playing, lang: _lang, accent: _accent),
          )
        : Padding(
            padding: const EdgeInsets.only(top: K.s18),
            child: Text(
              lcCanPreviewWeb
                  ? t('Type a word or phrase to hear real people say it in YouTube clips, with captions, replay and slower speeds.')
                  : t('Type a word or phrase: its clips open on youglish.com in your browser.'),
              style: TextStyle(color: p.mute, fontSize: 13),
            ),
          );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        if (playing != null) const SizedBox(height: K.s12),
        below,
        words,
      ],
    );
    // Beside the page (a fixed height) it scrolls; under the page it is
    // part of the page.
    return LayoutBuilder(builder: (context, box) => box.maxHeight.isFinite ? SingleChildScrollView(child: content) : content);
  }
}
