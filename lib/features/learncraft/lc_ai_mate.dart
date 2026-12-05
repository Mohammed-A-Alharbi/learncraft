import 'plugins/lc_plugin_html.dart' show lcSafeFileName;

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:provider/provider.dart';

import '../../ui/design/design.dart';
import 'lc_companion.dart' show lcCompanionGuide;
import 'lc_companion_jobs.dart';
import 'lc_controller.dart';
import 'lc_editor.dart';
import 'lc_io.dart';
import 'lc_models.dart';
import 'lc_package.dart' show lcPageMarkdown, lcBlocksFromMarkdown, lcFrontMatter, lcSlug;
import 'lc_plugin.dart';
import 'lc_sheets.dart' show lcSay, lcConfirm;
import 'lc_store.dart';
import 'lc_text.dart';

/// AI mate: Claude Code, in the background, beside a page. Ask about the
/// page, attach images or files, or let it change the page (one Ctrl+Z
/// takes a change back). Add it to a space to get its tab.
class LcAiMatePlugin extends LcPlugin {
  const LcAiMatePlugin();
  static const pluginId = 'aimate';
  @override
  String get id => pluginId;
  @override
  String get name => 'AI mate';
  @override
  String get category => 'ai';
  @override
  String get blurb => 'Claude Code beside your page: ask about it, attach images or files, get examples, have code improved, or let it edit the page for you. Needs Claude Code on this PC.';
  @override
  String? get adds => 'an "AI mate" tab beside Questions on every page of the space';
  @override
  IconData get icon => Icons.smart_toy_outlined;
  @override
  int get tone => 2;
  @override
  List<LcPluginCommand> commands(LcText t) => const [];
}

/// One turn of a conversation.
class LcMateMessage {
  LcMateMessage.me(this.text, this.files, {DateTime? at}) : job = null, at = at ?? DateTime.now();
  LcMateMessage.mate(this.job, {DateTime? at}) : text = '', files = const [], at = at ?? DateTime.now();
  final String text;
  final List<String> files;
  final LcCompanionJob? job;
  final DateTime at;

  Map<String, dynamic> toJson() => job == null
      ? {'me': true, 'text': text, if (files.isNotEmpty) 'files': files, 'at': at.toIso8601String()}
      : {'me': false, 'text': job!.result, 'state': job!.state.name, if (edit == 'changed') 'edit': edit, 'at': at.toIso8601String()};

  static LcMateMessage? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at'] ?? ''}');
    if (j['me'] == true) return LcMateMessage.me('${j['text'] ?? ''}', [for (final f in (j['files'] as List? ?? const [])) '$f'], at: at);
    final job = LcCompanionJob('', '')
      ..result = '${j['text'] ?? ''}'
      ..state = LcJobState.values.where((s) => s.name == j['state'] && s != LcJobState.running).firstOrNull ?? LcJobState.done;
    return LcMateMessage.mate(job, at: at)..edit = '${j['edit'] ?? ''}';
  }

  /// What it did to the page: 'changed', 'waiting' (the page changed while
  /// it worked: apply by hand), '' nothing.
  String edit = '';
  LcPageDoc? pending;
}

/// A page's conversation (saved on this PC in `companion/mate/<page>/chat.json`).
class LcMateChat extends ChangeNotifier {
  LcMateChat(this.page);
  final String page;
  final messages = <LcMateMessage>[];
  String? session;

  /// What the session was allowed to see; changing it starts a new one, so
  /// nothing seen before leaks into a narrower conversation.
  String scope = '';
  LcCompanionJob? get running => messages.map((m) => m.job).whereType<LcCompanionJob>().where((j) => j.running).firstOrNull;

  void changed() => notifyListeners();

  bool _loaded = false;
  bool get loaded => _loaded;

  /// Reads the saved conversation (once).
  Future<void> load(LcController lc) async {
    if (_loaded) return;
    _loaded = true;
    final folder = lc.mateFolder(page);
    if (folder == null) return;
    try {
      final j = jsonDecode(utf8.decode(await LcIo.readBytes(LcIo.join(folder, 'chat.json'))));
      if (j is Map && messages.isEmpty) {
        session = j['session'] as String?;
        scope = '${j['scope'] ?? ''}';
        messages.addAll([for (final m in (j['messages'] as List? ?? const [])) ?LcMateMessage.fromJson(m)]);
      }
    } catch (_) {
      // No conversation yet.
    }
    notifyListeners();
  }

  /// Keeps the conversation with the page, on this PC.
  Future<void> save(LcController lc) async {
    final folder = lc.mateFolder(page);
    if (folder == null) return;
    final done = messages.where((m) => m.job?.running != true).toList();
    try {
      if (done.isEmpty) {
        // Nothing kept: the whole folder goes (pasted images, work copies).
        await LcIo.deleteTree(folder);
        return;
      }
      await LcIo.writeBytes(
        LcIo.join(folder, 'chat.json'),
        utf8.encode(
          const JsonEncoder.withIndent(' ').convert({
            'page': page,
            'session': session,
            'scope': scope,
            'messages': [for (final m in done) m.toJson()],
          }),
        ),
      );
    } catch (_) {}
  }

  DateTime? get last => messages.isEmpty ? null : messages.last.at;

  Future<void> clear(LcController lc) async {
    running?.stop();
    messages.clear();
    session = null;
    notifyListeners();
    await save(lc);
  }
}

/// Pages of [track] you have talked to AI mate about, latest first.
Future<List<(LcPage, LcMateChat)>> lcMateChatsOf(LcController lc, String track) async {
  final out = <(LcPage, LcMateChat)>[];
  for (final page in lc.workspace.lcPages.where((p) => p.track == track)) {
    final chat = lcMateChat(page.id);
    await chat.load(lc);
    if (chat.messages.isNotEmpty) out.add((page, chat));
  }
  out.sort((a, b) => (b.$2.last ?? DateTime(0)).compareTo(a.$2.last ?? DateTime(0)));
  return out;
}

final _chats = <String, LcMateChat>{};
LcMateChat lcMateChat(String page) => _chats.putIfAbsent(page, () => LcMateChat(page));

/// LearnCraft's Markdown, for the mate (from the AI Companion guide).
String lcMateRules() {
  final g = lcCompanionGuide(inbox: '');
  final a = g.indexOf('| Write | You get |');
  final b = g.indexOf('### Plugins: use them');
  final c = g.indexOf('### Plugin blocks');
  final d = g.indexOf('\n', g.indexOf("- `voice`", c < 0 ? 0 : c));
  final buf = StringBuffer('# LearnCraft Markdown\n\n');
  if (a >= 0 && b > a) buf.writeln(g.substring(a, b));
  if (c >= 0 && d > c) buf.writeln(g.substring(c, d));
  return buf.toString();
}

/// The Markdown of one block (front matter left out).
String _chunk(LcPage page, LcBlock b, String Function(LcFileRef) asset) {
  final md = lcPageMarkdown(
    page,
    LcPageDoc(page: page.id, blocks: [b]),
    assetPath: asset,
  );
  return lcFrontMatter(md).$2.trim();
}

/// [edited] (Markdown the mate wrote) back into blocks. Blocks it left as
/// they were keep everything (ids, files, plugin settings).
LcPageDoc lcMateMerge(LcPage page, LcPageDoc before, String edited, {required String Function(LcFileRef) asset}) {
  final byPath = <String, LcFileRef>{
    for (final b in before.blocks)
      if (b.file != null) asset(b.file!): b.file!,
  };
  final parsed = lcBlocksFromMarkdown(lcFrontMatter(edited).$2, asset: (path) => byPath[path] ?? byPath[path.replaceAll('\\', '/')]);
  final pool = <String, List<LcBlock>>{};
  for (final b in before.blocks) {
    pool.putIfAbsent(_chunk(page, b, asset), () => []).add(b);
  }
  final out = <LcBlock>[];
  for (final b in parsed) {
    final same = pool[_chunk(page, b, asset)];
    out.add(same != null && same.isNotEmpty ? same.removeAt(0) : b);
  }
  return before.copyWith(blocks: out.isEmpty ? [LcBlock.create()] : out);
}

/// What AI mate may see (saved on this PC). Default: this page only.
class LcMateAccess {
  const LcMateAccess({this.page = true, this.space = false, this.edit = false});
  final bool page, space, edit;

  /// Editing needs the page.
  bool get canEdit => edit && page;
  String get key => 'p${page ? 1 : 0}s${space ? 1 : 0}e${canEdit ? 1 : 0}';

  static LcMateAccess read(LcController lc) {
    final prefs = lc.workspace.preferences;
    return LcMateAccess(page: prefs.getBool('lc.mate.page') ?? true, space: prefs.getBool('lc.mate.space') ?? false, edit: prefs.getBool('lc.mate.edit2') ?? false);
  }

  static Future<void> set(LcController lc, {bool? page, bool? space, bool? edit}) async {
    final prefs = lc.workspace.preferences;
    if (page != null) await prefs.setBool('lc.mate.page', page);
    if (space != null) await prefs.setBool('lc.mate.space', space);
    if (edit != null) await prefs.setBool('lc.mate.edit2', edit);
  }
}

String _name(String path) => path.replaceAll(r'\', '/').split('/').last;

/// Builds the only folder Claude Code may read: what [access] allows and
/// what you attached, as copies. Returns the page's Markdown (or null).
Future<String?> lcMateWorkspace({required LcController lc, required String work, required LcPage page, required LcPageDoc doc, required LcMateAccess access, required List<String> files}) async {
  final local = lc.local!;
  await LcIo.deleteTree(work);
  await LcIo.writeBytes(LcIo.join(work, 'RULES.md'), utf8.encode(lcMateRules()));
  String? md;
  if (access.page) {
    md = lcPageMarkdown(page, doc, assetPath: (f) => 'assets/${f.storedName}');
    await LcIo.writeBytes(LcIo.join(work, 'page.md'), utf8.encode(md));
    for (final f in doc.files) {
      final from = local.pathOf(f);
      if (from == null) continue;
      try {
        await LcIo.writeBytes(LcIo.join(LcIo.join(work, 'assets'), f.storedName), await LcIo.readBytes(from));
      } catch (_) {}
    }
  }
  if (access.space && page.track != null) {
    final w = lc.workspace;
    final space = w.lcTrack(page.track);
    final index = StringBuffer('# ${space?.name ?? 'Space'}\n\n');
    var n = 0;
    for (final m in [null, ...w.lcModulesOf(page.track!)]) {
      final pages = w.lcPagesOf(page.track, module: m?.id);
      if (pages.isEmpty) continue;
      index.writeln(m == null ? '## Pages' : '## ${m.name}');
      for (final other in pages) {
        n++;
        final file = '${n.toString().padLeft(2, '0')}-${lcSlug(other.title)}.md';
        index.writeln('- ${other.title}${other.id == page.id ? ' (the page the learner is on)' : ''}: space/$file');
        final d = other.id == page.id ? doc : await lc.doc(other.id);
        await LcIo.writeBytes(LcIo.join(LcIo.join(work, 'space'), file), utf8.encode(lcPageMarkdown(other, d, assetPath: (f) => '(image not included: ${f.name})')));
      }
    }
    await LcIo.writeBytes(LcIo.join(LcIo.join(work, 'space'), 'INDEX.md'), utf8.encode(index.toString()));
  }
  for (final f in files) {
    try {
      await LcIo.writeBytes(LcIo.join(LcIo.join(work, 'attached'), _name(f)), await LcIo.readBytes(f));
    } catch (_) {}
  }
  return md;
}

/// Asks the mate. [onEdit] gets the page it changed.
Future<void> lcAskMate({
  required LcController lc,
  required LcMateChat chat,
  required LcPage page,
  required LcPageDoc Function() currentDoc,
  required String question,
  required List<String> files,
  required LcMateAccess access,
  required ValueChanged<LcPageDoc> onEdit,
}) async {
  final local = lc.local;
  final base = lc.mateFolder(page.id);
  if (local == null || base == null) return;
  // Outside companion\ (whose CLAUDE.md Claude Code would load from a
  // parent folder): the work copy sees only what this question allows.
  final work = LcIo.join(LcIo.join(local.root, 'mate-work'), lcSafeFileName(page.id));
  final doc = currentDoc();
  final job = LcCompanionJob(question, work);
  chat.messages
    ..add(LcMateMessage.me(question, files))
    ..add(LcMateMessage.mate(job));
  chat.changed();
  // A different view than the conversation had: start a fresh one.
  if (chat.scope != access.key) {
    chat.session = null;
    chat.scope = access.key;
  }
  final md = await lcMateWorkspace(lc: lc, work: work, page: page, doc: doc, access: access, files: files);
  final ar = page.lang == 'ar';
  final sees = [
    if (access.page) './page.md: the page the learner is on (its images are in ./assets/)',
    if (access.space) './space/: every page of this space (./space/INDEX.md lists them)',
    if (files.isNotEmpty) './attached/: what the learner attached (${files.map(_name).join(', ')})',
  ];
  final prompt = StringBuffer()
    ..writeln('You are "AI mate", a study partner inside LearnCraft, the learner\'s note app.')
    ..writeln(sees.isEmpty ? 'You can\'t see the learner\'s notes: answer from the question alone.' : 'You may read only what is in this folder:\n${sees.map((x) => '- $x').join('\n')}')
    ..writeln('Nothing else on the PC is yours to read; don\'t try.')
    ..writeln('./RULES.md lists the Markdown LearnCraft renders.')
    ..writeln()
    ..writeln(
      access.canEdit
          ? 'If the learner asks you to change, add to, fix or restructure the page, edit ./page.md in place with Edit. '
                'Keep the front matter, change only what was asked, keep everything else byte for byte, and follow RULES.md. '
                'Then reply in one or two sentences saying what you changed. If they only ask a question, don\'t touch page.md.'
          : 'You can\'t change the page: answer only. If asked to change it, give the new text so the learner can add it.',
    )
    ..writeln('Answer in LearnCraft Markdown (RULES.md): short paragraphs, bullets, fenced code with a language, \$\$…\$\$ for equations, tables when they help.')
    ..writeln('Be accurate and concise; teach for understanding (why, then how, then an example). Never invent sources or URLs.')
    ..writeln(ar ? 'The page is in Arabic: answer in Arabic unless the learner writes in English.' : 'Answer in the language the learner writes in.')
    ..writeln()
    ..writeln('The learner says:')
    ..writeln(question);
  final run = await LcIo.runClaude(
    work,
    prompt.toString(),
    // Locked: these tools only, reading only inside the folder.
    only: ['Read', if (access.canEdit) 'Edit', 'WebSearch', 'WebFetch'],
    tools: ['Read(./**)', if (access.canEdit) 'Edit(./page.md)', 'WebSearch', 'WebFetch'],
    extra: [
      if (chat.session != null) ...['--resume', chat.session!],
    ],
  );
  if (run == null) {
    job.result = 'Claude Code isn\'t installed on this PC (or not on PATH). Install it from claude.com/claude-code, sign in once in a terminal, then ask again.';
    job.state = LcJobState.failed;
    job.changed();
    chat.changed();
    return;
  }
  job.attach(run);
  job.addListener(chat.changed);
  run.lines.listen(job.read);
  await run.exitCode;
  job.ended(run.errors);
  chat.session = job.session ?? chat.session;
  // Did it change the page?
  if (access.canEdit && md != null && job.state != LcJobState.stopped) {
    String? after;
    try {
      after = utf8.decode(await LcIo.readBytes(LcIo.join(work, 'page.md')));
    } catch (_) {}
    if (after != null && after != md) {
      String asset(LcFileRef f) => 'assets/${f.storedName}';
      final now = currentDoc();
      final changed = lcMateMerge(page, doc, after, asset: asset);
      final msg = chat.messages.lastWhere((m) => m.job == job);
      if (lcPageMarkdown(page, now, assetPath: asset) == md) {
        onEdit(changed);
        msg.edit = 'changed';
      } else {
        // You typed while it worked: don't overwrite, let you choose.
        msg
          ..edit = 'waiting'
          ..pending = changed;
      }
    }
  }
  // Copies of your notes don't stay behind.
  try {
    await LcIo.deleteTree(work);
  } catch (_) {}
  chat.changed();
  await chat.save(lc);
}

/// The AI mate tab: the conversation, quick asks, and the box to write in.
class LcMatePanel extends StatefulWidget {
  const LcMatePanel({super.key, required this.page, required this.doc, required this.onEdit, required this.onInsert});
  final LcPage page;
  final LcPageDoc doc;
  final ValueChanged<LcPageDoc> onEdit;
  final ValueChanged<List<LcBlock>> onInsert;
  @override
  State<LcMatePanel> createState() => _LcMatePanelState();
}

class _LcMatePanelState extends State<LcMatePanel> {
  final _ask = TextEditingController();
  final _focus = FocusNode();
  final _files = <String>[];
  late LcMateChat _chat = lcMateChat(widget.page.id);
  late LcPageDoc _doc = widget.doc;

  LcMateAccess get _access => LcMateAccess.read(context.read<LcController>());

  /// Ctrl+V with a picture on the clipboard attaches it.
  Future<void> _pasteImage() async {
    try {
      final bytes = await Pasteboard.image;
      if (bytes == null || bytes.isEmpty || !mounted) return;
      final folder = context.read<LcController>().mateFolder(widget.page.id);
      if (folder == null) return;
      final path = LcIo.join(LcIo.join(folder, 'pasted'), 'pasted-${DateTime.now().millisecondsSinceEpoch}.png');
      await LcIo.writeBytes(path, bytes);
      if (mounted) {
        setState(() {
          _files.add(path);
          _thumbs[path] = bytes;
        });
      }
    } catch (_) {}
  }

  final _thumbs = <String, Uint8List>{};

  @override
  void initState() {
    super.initState();
    _chat.addListener(_update);
    unawaited(_chat.load(context.read<LcController>()));
  }

  @override
  void didUpdateWidget(LcMatePanel old) {
    super.didUpdateWidget(old);
    _doc = widget.doc;
    if (old.page.id != widget.page.id) {
      _chat.removeListener(_update);
      _chat = lcMateChat(widget.page.id)..addListener(_update);
      unawaited(_chat.load(context.read<LcController>()));
    }
  }

  @override
  void dispose() {
    _chat.removeListener(_update);
    _list.dispose();
    _ask.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _update() {
    if (mounted) setState(() {});
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _ask.text).trim();
    if (text.isEmpty || _chat.running != null) return;
    final files = [..._files];
    _ask.clear();
    setState(_files.clear);
    await lcAskMate(
      lc: context.read<LcController>(),
      chat: _chat,
      page: widget.page,
      currentDoc: () => _doc,
      question: text,
      files: files,
      access: _access,
      onEdit: (d) {
        if (mounted) widget.onEdit(d);
      },
    );
  }

  Future<void> _attach() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final paths = [for (final f in picked) ?f.path];
    if (paths.isNotEmpty && mounted) setState(() => _files.addAll(paths.where((p) => !_files.contains(p))));
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (e.logicalKey == LogicalKeyboardKey.enter && !keys.isShiftPressed) {
      unawaited(_send());
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.keyV && keys.isControlPressed) {
      // Text still pastes as usual; a picture becomes an attachment.
      unawaited(_pasteImage());
    }
    return KeyEventResult.ignored;
  }

  final _list = ScrollController();
  int _seen = -1;

  /// New words arrive at the bottom: follow them unless you scrolled up.
  void _follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_list.hasClients) return;
      final pos = _list.position;
      if (_seen < 0 || pos.maxScrollExtent - pos.pixels < 160) _list.jumpTo(pos.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    if (lc.local == null) {
      return Text(t('AI mate runs on your PC.'), style: TextStyle(color: p.mute));
    }
    final busy = _chat.running != null;
    final quick = [
      (t('Explain simply'), 'Explain this page simply, as if to a smart beginner, then list the 3 ideas that matter most.'),
      (t('Give an example'), 'Give one clear, worked example of the main idea on this page.'),
      (t('Quiz me'), 'Ask me 3 short questions that test whether I understand this page. Don\'t give the answers yet.'),
      (t('Improve the code'), 'Improve the code on this page: make it clearer and more correct, and explain what you changed. Edit the page.'),
      (t('Fix formatting'), 'Fix spelling, grammar and formatting on this page without changing its meaning. Edit the page.'),
      (t('What\'s missing?'), 'What important points or misconceptions does this page miss? Be brief.'),
    ];
    final count = _chat.messages.length + (_chat.running?.steps.length ?? 0);
    if (count != _seen) {
      _follow();
      _seen = count;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Row(
          children: [
            Icon(Icons.smart_toy_outlined, size: 18, color: p.gradients[2][1]),
            const SizedBox(width: K.s6),
            Expanded(
              child: Text(
                t('AI mate'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
              ),
            ),
            _AccessButton(access: _access, onChanged: () => setState(() {})),
            if (_chat.messages.isNotEmpty)
              IconButton(
                tooltip: t('Delete this chat and start a new one'),
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.delete_sweep_outlined, color: p.mute),
                onPressed: () async {
                  final lc = context.read<LcController>();
                  final ok = await lcConfirm(
                    context,
                    icon: LcIcons.delete,
                    label: t('Delete chat'),
                    title: t('Delete this AI chat?'),
                    message: t('The conversation is deleted from this PC. The page itself stays as it is.'),
                    confirmLabel: t('Delete'),
                  );
                  if (ok && mounted) await _chat.clear(lc);
                },
              ),
          ],
        ),
        const SizedBox(height: K.s6),
        // The conversation: the only part that scrolls.
        Expanded(
          child: _chat.messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(K.s18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.forum_outlined, size: 36, color: p.mute.withAlpha(140)),
                        const SizedBox(height: K.s12),
                        Text(
                          t('Ask about this page, paste or attach a picture, or ask it to change the page.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.mute, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                )
              : Scrollbar(
                  controller: _list,
                  child: ListView.builder(
                    controller: _list,
                    padding: const EdgeInsets.only(right: K.s6, bottom: K.s6),
                    itemCount: _chat.messages.length,
                    itemBuilder: (context, k) => _message(context, _chat.messages[k]),
                  ),
                ),
        ),
        Divider(height: 1, color: p.line),
        const SizedBox(height: K.s6),
        // Quick asks: one row that scrolls sideways.
        if (!busy)
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: quick.length,
              separatorBuilder: (_, _) => const SizedBox(width: K.s6),
              itemBuilder: (context, k) => ActionChip(
                label: Text(quick[k].$1, style: const TextStyle(fontSize: 12)),
                visualDensity: VisualDensity.compact,
                onPressed: () => _send(quick[k].$2),
              ),
            ),
          ),
        if (_files.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 84),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: K.s6),
              child: Wrap(
                spacing: K.s6,
                runSpacing: K.s6,
                children: [
                  for (final f in _files)
                    InputChip(
                      avatar: _thumbs[f] != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.memory(_thumbs[f]!, width: 24, height: 24, fit: BoxFit.cover),
                            )
                          : const Icon(LcIcons.attachment, size: 16),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Text(_name(f), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                      ),
                      onDeleted: () => setState(() {
                        _files.remove(f);
                        _thumbs.remove(f);
                      }),
                    ),
                ],
              ),
            ),
          ),
        // The box: always at the bottom.
        Container(
          margin: const EdgeInsets.only(top: K.s6),
          decoration: BoxDecoration(
            color: p.field,
            borderRadius: BorderRadius.circular(K.rInput),
            border: Border.all(color: _focus.hasFocus ? p.gradients[2][1] : Colors.transparent),
          ),
          padding: const EdgeInsets.fromLTRB(K.s12, 2, 2, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: _key,
                  onFocusChange: (_) => setState(() {}),
                  child: TextField(
                    controller: _ask,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 6,
                    enabled: !busy,
                    style: TextStyle(color: p.ink, fontSize: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      hintText: busy ? t('Working…') : t('Ask… (Enter sends · Ctrl+V pastes a picture)'),
                      hintMaxLines: 2,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: t('Attach an image or file'),
                iconSize: 20,
                icon: Icon(LcIcons.attachment, color: p.mute),
                onPressed: busy ? null : _attach,
              ),
              busy
                  ? IconButton(
                      tooltip: t('Stop'),
                      iconSize: 20,
                      icon: Icon(Icons.stop_circle_outlined, color: p.error[1]),
                      onPressed: () => _chat.running?.stop(),
                    )
                  : IconButton(
                      tooltip: t('Send'),
                      iconSize: 20,
                      icon: Icon(Icons.send_rounded, color: p.gradients[2][1]),
                      onPressed: _send,
                    ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _message(BuildContext context, LcMateMessage m) {
    final t = LcText.of(context);
    final p = context.palette;
    final job = m.job;
    if (job == null) {
      return LayoutBuilder(
        builder: (context, box) => Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Container(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .88),
            margin: const EdgeInsets.only(bottom: K.s12, top: 2),
            padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 8),
            decoration: BoxDecoration(
              color: p.gradients[2][1].withAlpha(p.isDark ? 70 : 40),
              borderRadius: const BorderRadiusDirectional.only(topStart: Radius.circular(14), topEnd: Radius.circular(14), bottomStart: Radius.circular(14), bottomEnd: Radius.circular(4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(m.text, style: TextStyle(color: p.ink, fontSize: 13.5, height: 1.4)),
                for (final f in m.files)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _thumbs[f] != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 140),
                              child: Image.memory(_thumbs[f]!, fit: BoxFit.contain),
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(LcIcons.attachment, size: 14, color: p.mute),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _name(f),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.mute, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    Widget body;
    if (job.running) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: K.s6),
              Expanded(
                child: Text(
                  job.steps.isEmpty ? t('Starting…') : job.steps.last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.mute, fontSize: 12.5),
                ),
              ),
            ],
          ),
          if (job.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                job.note,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.ink, fontSize: 12.5),
              ),
            ),
        ],
      );
    } else if (job.state == LcJobState.stopped) {
      body = Text(t('Stopped.'), style: TextStyle(color: p.mute, fontSize: 13));
    } else if (job.state == LcJobState.failed && job.result.isEmpty) {
      body = Text(t('Something went wrong.'), style: TextStyle(color: p.error[1], fontSize: 13));
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (job.state == LcJobState.failed) SelectableText(job.result, style: TextStyle(color: p.error[1], fontSize: 13)) else LcMateReply(text: job.result, page: widget.page),
          if (m.edit == 'changed')
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                t('✓ Changed the page · Ctrl+Z undoes it'),
                style: TextStyle(color: p.success[1], fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          if (m.edit == 'waiting' && m.pending != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(t('You edited the page while it worked.'), style: TextStyle(color: p.warning[1], fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () {
                      widget.onEdit(m.pending!);
                      setState(() {
                        m.edit = 'changed';
                        m.pending = null;
                      });
                    },
                    child: Text(t('Apply its change')),
                  ),
                ],
              ),
            ),
          if (job.state == LcJobState.done && job.result.isNotEmpty && m.edit.isEmpty)
            Wrap(
              spacing: 2,
              children: [
                TextButton.icon(
                  onPressed: () {
                    widget.onInsert(lcBlocksFromMarkdown(job.result));
                    lcSay(context, t('Added to the page'));
                  },
                  icon: const Icon(Icons.playlist_add_rounded, size: 16),
                  label: Text(t('Add to page'), style: const TextStyle(fontSize: 12.5)),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: job.result));
                    lcSay(context, t('Copied'));
                  },
                  icon: const Icon(LcIcons.duplicate, size: 16),
                  label: Text(t('Copy'), style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
        ],
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: K.s12, top: 2),
      padding: const EdgeInsets.fromLTRB(K.s12, 8, K.s12, K.s12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.field,
        borderRadius: const BorderRadiusDirectional.only(topStart: Radius.circular(4), topEnd: Radius.circular(14), bottomStart: Radius.circular(14), bottomEnd: Radius.circular(14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.smart_toy_outlined, size: 14, color: p.gradients[2][1]),
              const SizedBox(width: 4),
              Text(
                t('AI mate'),
                style: TextStyle(color: p.gradients[2][1], fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 4),
          body,
        ],
      ),
    );
  }
}

/// A reply, drawn like a page: headings, lists, tables, code, equations,
/// callouts (the same Markdown LearnCraft pages use).
class LcMateReply extends StatelessWidget {
  const LcMateReply({super.key, required this.text, required this.page});
  final String text;
  final LcPage page;
  @override
  Widget build(BuildContext context) {
    final blocks = lcBlocksFromMarkdown(text);
    // Arabic replies read right to left even on an English page.
    final ar = RegExp(r'[\u0600-\u06FF]').allMatches(text).length > text.length / 6;
    return LcEditor(
      key: ValueKey(text.hashCode),
      page: LcPage(id: 'mate:${page.id}', title: '', lang: ar ? 'ar' : page.lang),
      doc: LcPageDoc(page: 'mate:${page.id}', blocks: blocks),
      controller: context.read<LcController>(),
      readOnly: true,
      onChanged: (_) {},
    );
  }
}

/// A space's AI chats: every page you asked AI mate about, with the whole
/// conversation.
class LcMateChatsView extends StatefulWidget {
  const LcMateChatsView({super.key, required this.track, required this.onOpenPage});
  final String track;
  final ValueChanged<String> onOpenPage;
  @override
  State<LcMateChatsView> createState() => _LcMateChatsViewState();
}

class _LcMateChatsViewState extends State<LcMateChatsView> {
  late Future<List<(LcPage, LcMateChat)>> _chats = lcMateChatsOf(context.read<LcController>(), widget.track);
  final _search = TextEditingController();
  String? _open;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final w = context.watch<LcController>().workspace;
    final space = w.lcTrack(widget.track);
    final q = _search.text.trim().toLowerCase();
    return FutureBuilder<List<(LcPage, LcMateChat)>>(
      future: _chats,
      builder: (context, snap) {
        final all = snap.data ?? const [];
        final shown = [
          for (final (page, chat) in all)
            if (q.isEmpty || page.title.toLowerCase().contains(q) || chat.messages.any((m) => (m.job?.result ?? m.text).toLowerCase().contains(q))) (page, chat),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t('AI chats'),
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: p.ink),
            ),
            if (space != null) Text(space.name, style: TextStyle(color: p.mute)),
            const SizedBox(height: K.s14),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: t('Search the conversations'),
                prefixIcon: const Icon(LcIcons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput)),
              ),
            ),
            const SizedBox(height: K.s14),
            if (snap.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator())
            else if (shown.isEmpty)
              Text(all.isEmpty ? t('No conversations yet. Open a page and use its AI mate tab.') : t('Nothing matches.'), style: TextStyle(color: p.mute)),
            for (final (page, chat) in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: K.s12),
                child: Soft(
                  label: page.title,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: () => setState(() => _open = _open == page.id ? null : page.id),
                        child: Row(
                          children: [
                            Icon(Icons.smart_toy_outlined, size: 20, color: p.gradients[2][1]),
                            const SizedBox(width: K.s12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    page.title,
                                    style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                                  ),
                                  Text(
                                    t('{n} questions · last {d}', {
                                      'n': chat.messages.where((m) => m.job == null).length,
                                      'd': chat.last == null
                                          ? ''
                                          : '${chat.last!.day}/${chat.last!.month} ${chat.last!.hour.toString().padLeft(2, '0')}:${chat.last!.minute.toString().padLeft(2, '0')}',
                                    }),
                                    style: TextStyle(color: p.mute, fontSize: 12),
                                  ),
                                  if (_open != page.id)
                                    Text(
                                      chat.messages.lastWhere((m) => m.job == null, orElse: () => chat.messages.first).text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: p.ink, fontSize: 13),
                                    ),
                                ],
                              ),
                            ),
                            TextButton(onPressed: () => widget.onOpenPage(page.id), child: Text(t('Open page'))),
                            IconButton(
                              tooltip: t('Delete this chat'),
                              iconSize: 18,
                              icon: Icon(LcIcons.delete, color: p.mute),
                              onPressed: () async {
                                final lc = context.read<LcController>();
                                final ok = await lcConfirm(
                                  context,
                                  icon: LcIcons.delete,
                                  label: t('Delete chat'),
                                  title: t('Delete the AI chat on "{n}"?', {'n': page.title}),
                                  message: t('The conversation is deleted from this PC. The page itself stays as it is.'),
                                  confirmLabel: t('Delete'),
                                );
                                if (!ok || !mounted) return;
                                await chat.clear(lc);
                                setState(() => _chats = lcMateChatsOf(lc, widget.track));
                                if (context.mounted) lcSay(context, t('Chat deleted'));
                              },
                            ),
                            Icon(_open == page.id ? LcIcons.chevronUp : LcIcons.chevronDown, color: p.mute),
                          ],
                        ),
                      ),
                      if (_open == page.id) ...[
                        const SizedBox(height: K.s12),
                        for (final m in chat.messages)
                          if (m.job == null)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: K.s12, left: 60),
                                padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 8),
                                decoration: BoxDecoration(color: p.gradients[2][1].withAlpha(p.isDark ? 70 : 40), borderRadius: BorderRadius.circular(14)),
                                child: SelectableText(m.text, style: TextStyle(color: p.ink, fontSize: 13.5)),
                              ),
                            )
                          else if (m.job!.result.isNotEmpty)
                            Container(
                              margin: const EdgeInsets.only(bottom: K.s12, right: 24),
                              padding: const EdgeInsets.all(K.s12),
                              decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(14)),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  LcMateReply(text: m.job!.result, page: page),
                                  if (m.edit == 'changed')
                                    Text(
                                      t('✓ Changed the page'),
                                      style: TextStyle(color: p.success[1], fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                ],
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// What AI mate may see and do, in one small menu.
class _AccessButton extends StatelessWidget {
  const _AccessButton({required this.access, required this.onChanged});
  final LcMateAccess access;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    final label = [if (access.space) t('space') else if (access.page) t('page') else t('nothing'), if (access.canEdit) t('edits')].join(' · ');
    Future<void> set({bool? page, bool? space, bool? edit}) async {
      await LcMateAccess.set(lc, page: page, space: space, edit: edit);
      onChanged();
    }

    return PopupMenuButton<String>(
      tooltip: t('What AI mate can see'),
      color: p.surface,
      onSelected: (v) => switch (v) {
        'page' => set(page: !access.page),
        'space' => set(space: !access.space),
        _ => set(edit: !access.edit),
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(value: 'page', checked: access.page, child: Text(t('Can see this page'))),
        CheckedPopupMenuItem(value: 'space', checked: access.space, child: Text(t('Can see the whole space'))),
        CheckedPopupMenuItem(value: 'edit', checked: access.canEdit, enabled: access.page, child: Text(access.page ? t('Can edit this page') : t('Can edit this page (needs "see this page")'))),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(12)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.visibility_outlined, size: 14, color: p.mute),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 12, color: p.mute)),
            Icon(Icons.arrow_drop_down_rounded, size: 16, color: p.mute),
          ],
        ),
      ),
    );
  }
}
