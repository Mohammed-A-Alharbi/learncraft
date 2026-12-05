import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_companion_jobs.dart';
import 'lc_controller.dart';
import 'lc_io.dart';
import 'lc_models.dart';
import 'lc_package.dart';
import 'lc_plugins.dart';
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// What you ask the AI Companion for.
class LcCompanionRequest {
  const LcCompanionRequest({
    required this.topic,
    this.type = LcTrackType.path,
    this.level = 'beginner',
    this.modules = 4,
    this.pages = 3,
    this.lang = 'en',
    this.into,
    this.plugins = const [],
    this.sources = '',
    this.notes = '',
  });
  final String topic, level, lang, sources, notes;
  final LcTrackType type;
  final int modules, pages;

  /// Add into this space instead of making a new one.
  final LcTrack? into;
  final List<String> plugins;

  String markdown({required String output, String? context}) {
    final b = StringBuffer()
      ..writeln('# LearnCraft request')
      ..writeln()
      ..writeln('- **Topic:** $topic')
      ..writeln('- **Kind:** ${type.name}')
      ..writeln('- **My level:** $level')
      ..writeln('- **Modules:** $modules, about $pages pages each')
      ..writeln('- **Language:** ${lang == 'ar' ? 'Arabic (set "lang": "ar")' : 'English'}');
    if (into != null) {
      b.writeln('- **Add into my existing space:** "${into!.name}" (do not repeat what it already has)');
      if (context != null) b.writeln('- **What the space already has:** `$context` (read its INDEX.md first, then the files you need)');
    }
    if (plugins.isNotEmpty) b.writeln('- **Plugins to turn on and use where they help:** ${plugins.join(', ')}');
    if (sources.trim().isNotEmpty) {
      b
        ..writeln()
        ..writeln('## Sources I want used')
        ..writeln(sources.trim());
    }
    if (notes.trim().isNotEmpty) {
      b
        ..writeln()
        ..writeln('## Notes from me')
        ..writeln(notes.trim());
    }
    b
      ..writeln()
      ..writeln('## Output')
      ..writeln('Write the package folder to: `$output`')
      ..writeln('Follow CLAUDE.md in this folder exactly. Check every JSON file parses before you finish.');
    return b.toString();
  }
}

/// Writes the guide, the request (and the space's current content when
/// adding into one) into the companion folder. Returns the prompt.
///
/// [inApp]: the app runs Claude Code itself, locked to this folder: it
/// writes the package to `out/<slug>` here (the only place it may write)
/// and the app moves it into the inbox when it ends ([work] is that
/// folder). A run you start yourself writes straight to the inbox.
Future<({String folder, String prompt, String output, String? work, String? context})> lcPrepareCompanion(LcController lc, LcCompanionRequest r, {bool inApp = false}) async {
  final local = lc.local!;
  final folder = LcIo.join(local.root, 'companion');
  // Settings planted in the folder (hooks, permissions) never load.
  await LcIo.deleteTree(LcIo.join(folder, '.claude'));
  final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(RegExp(r'[^0-9]'), '');
  final slug = '${lcSlug(r.topic)}-$stamp';
  final work = inApp ? 'out/$slug' : null;
  final output = inApp ? LcIo.join(LcIo.join(folder, 'out'), slug) : LcIo.join(local.inboxPath, slug);
  String? context;
  if (r.into != null) {
    final exported = await lcExport(lc, track: r.into!.id, forAi: true);
    context = LcIo.join(LcIo.join(folder, 'context'), lcSlug(r.into!.name));
    // A list of its files: the companion reads files, it doesn't search folders.
    final index = ['# Files in this space', '', for (final k in exported.keys.toList()..sort()) '- `$k`'].join('\n');
    await LcIo.writeFolder(context, {...exported, 'INDEX.md': _utf8(index)});
  }
  final request = 'requests/$slug.md';
  await LcIo.writeFolder(folder, {'CLAUDE.md': _utf8(lcCompanionGuide(inbox: local.inboxPath, plugins: lcEnabledPlugins(lc.workspace))), request: _utf8(r.markdown(output: output, context: context))});
  final prompt = 'Read CLAUDE.md in this folder, then do the LearnCraft request in $request. Write the package to ${work ?? output}';
  return (folder: folder, prompt: prompt, output: output, work: work, context: context);
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

/// The composer at the top of AI Companion.
class LcCompanionComposer extends StatefulWidget {
  const LcCompanionComposer({super.key});
  @override
  State<LcCompanionComposer> createState() => _LcCompanionComposerState();
}

class _LcCompanionComposerState extends State<LcCompanionComposer> {
  final _topic = TextEditingController();
  final _sources = TextEditingController();
  final _notes = TextEditingController();
  LcTrackType _type = LcTrackType.path;
  String _level = 'beginner', _lang = 'en';
  int _modules = 4, _pages = 3;
  String? _into;
  final Set<String> _plugins = {};
  bool _busy = false;

  @override
  void dispose() {
    _topic.dispose();
    _sources.dispose();
    _notes.dispose();
    super.dispose();
  }

  LcCompanionRequest _request(WorkspaceController w) => LcCompanionRequest(
    topic: _topic.text.trim(),
    type: _type,
    level: _level,
    modules: _modules,
    pages: _pages,
    lang: _lang,
    into: w.lcTrack(_into),
    plugins: _plugins.toList(),
    sources: _sources.text,
    notes: _notes.text,
  );

  Future<void> _go({required bool launch}) async {
    final t = LcText.read(context);
    final lc = context.read<LcController>();
    final w = context.read<WorkspaceController>();
    if (_topic.text.trim().isEmpty) {
      lcSay(context, t('Say what you want to learn first.'), error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await lcPrepareCompanion(lc, _request(w), inApp: launch);
      // Runs quietly in the background; progress shows below.
      final job = launch
          ? await lcStartCompanionJob(
              topic: _topic.text.trim(),
              folder: r.folder,
              prompt: r.prompt,
              output: r.output,
              work: r.work!,
              inbox: lc.local!.inboxPath,
              onFinished: r.context == null ? null : () => LcIo.deleteTree(r.context!),
            )
          : null;
      final launched = job != null;
      if (!launched) await Clipboard.setData(ClipboardData(text: 'cd "${r.folder}"\nclaude "${r.prompt}"'));
      if (!mounted) return;
      if (launched) _topic.clear();
      lcSay(
        context,
        launched
            ? t('Claude Code is building it. Follow it below.')
            : launch
            ? t('Claude Code was not found. Command copied: paste it in a terminal.')
            : t('Command copied: paste it in a terminal.'),
        error: launch && !launched,
      );
    } catch (e) {
      if (mounted) lcSay(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final w = context.watch<WorkspaceController>();
    InputDecoration deco(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput)),
    );
    Widget label(String s) => Padding(
      padding: const EdgeInsets.only(top: K.s14, bottom: K.s6),
      child: Text(
        s,
        style: TextStyle(color: p.mute, fontSize: 12.5, fontWeight: FontWeight.w700),
      ),
    );
    Widget stepper(String name, int value, int min, int max, ValueChanged<int> on) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: t('Fewer {n}', {'n': name}), visualDensity: VisualDensity.compact, icon: const Icon(LcIcons.remove, size: 18), onPressed: value > min ? () => on(value - 1) : null),
          Text(
            '$value $name',
            style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
          ),
          IconButton(tooltip: t('More {n}', {'n': name}), visualDensity: VisualDensity.compact, icon: const Icon(LcIcons.add, size: 18), onPressed: value < max ? () => on(value + 1) : null),
        ],
      ),
    );
    return Soft(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GradientChip(icon: Icons.auto_awesome_rounded, gradient: p.gradients[2], size: 40),
              const SizedBox(width: K.s12),
              Expanded(
                child: Text(
                  t('What do you want to learn?'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: K.s14),
          TextField(
            controller: _topic,
            decoration: deco(t('Topic'), hint: t('e.g. Linear algebra for machine learning')),
            onSubmitted: (_) => _go(launch: true),
          ),
          label(t('KIND')),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              for (final type in LcTrackType.values)
                SoftPill(label: lcTypeName(t, type), tooltip: lcTypeName(t, type), icon: lcTypeIcon(type), selected: _type == type, onTap: () => setState(() => _type = type)),
            ],
          ),
          label(t('SIZE AND LEVEL')),
          Wrap(
            spacing: K.s12,
            runSpacing: K.s6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              stepper(t('modules'), _modules, 1, 20, (v) => setState(() => _modules = v)),
              stepper(t('pages each'), _pages, 1, 12, (v) => setState(() => _pages = v)),
              for (final l in ['beginner', 'intermediate', 'advanced'])
                SoftPill(label: t(l[0].toUpperCase() + l.substring(1)), tooltip: t('My level'), selected: _level == l, onTap: () => setState(() => _level = l)),
              SoftPill(label: 'EN', tooltip: t('English pages'), selected: _lang == 'en', onTap: () => setState(() => _lang = 'en')),
              SoftPill(label: 'AR', tooltip: t('Arabic pages (right-to-left)'), selected: _lang == 'ar', onTap: () => setState(() => _lang = 'ar')),
            ],
          ),
          label(t('WHERE')),
          DropdownButtonFormField<String?>(
            initialValue: _into,
            isExpanded: true,
            decoration: deco(t('Put it in')),
            items: [
              DropdownMenuItem(value: null, child: Text(t('A new space'))),
              for (final tr in w.lcTracks)
                DropdownMenuItem(
                  value: tr.id,
                  child: Text(t('Add into {n}', {'n': tr.name}), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _into = v),
          ),
          label(t('PLUGINS IT MAY USE')),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              for (final plugin in lcEnabledPlugins(w))
                FilterChip(
                  avatar: Icon(plugin.icon, size: 16),
                  label: Text(plugin.name),
                  tooltip: plugin.blurb,
                  selected: _plugins.contains(plugin.id),
                  onSelected: (on) => setState(() => on ? _plugins.add(plugin.id) : _plugins.remove(plugin.id)),
                ),
            ],
          ),
          const SizedBox(height: K.s14),
          TextField(
            controller: _sources,
            minLines: 2,
            maxLines: 5,
            decoration: deco(t('Sources to use (optional)'), hint: t('Links, books, a syllabus, lecture titles… one per line')),
          ),
          const SizedBox(height: K.s12),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            decoration: deco(t('Anything else (optional)'), hint: t('Your goal, time per week, what you already know, an exam date…')),
          ),
          const SizedBox(height: K.s14),
          Wrap(
            spacing: K.s12,
            runSpacing: K.s6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : () => _go(launch: true),
                icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(t('Ask Claude Code')),
              ),
              TextButton.icon(onPressed: _busy ? null : () => _go(launch: false), icon: const Icon(LcIcons.duplicate, size: 18), label: Text(t('Copy command'))),
            ],
          ),
          const SizedBox(height: K.s6),
          Text(
            t(
              'Claude Code works in the background (no window): it reads a guide on how LearnCraft structures modules, pages and sources, and may only read, write its files and look things up on the web. The result appears below for you to check and add.',
            ),
            style: TextStyle(color: p.mute, fontSize: 12.5),
          ),
          const LcCompanionJobList(),
        ],
      ),
    );
  }
}

/// CLAUDE.md for the companion folder: how to write a LearnCraft package.
String lcCompanionGuide({required String inbox, List<LcPlugin> plugins = lcPluginRegistry}) =>
    r'''
# LearnCraft AI Companion: how to write a package

You are preparing learning material for LearnCraft, the user's learning app.
Each request is in `requests/`. Build what it asks as a **package folder** and write it to the output path the request gives
(when the prompt names a different path, use the prompt's; the finished package ends up in `{{INBOX}}`). The user reviews it in LearnCraft → AI Companion and adds it. Nothing you write changes their library until they approve.

## Quality rules
- Be accurate. Teach for understanding: why before how, intuition, then precise definitions, then a worked example.
- Prefer real, well-known sources (official docs, textbooks, university courses, standard references). Use web search if you have it.
  **Never invent URLs.** If you are not sure a link exists, give the source without a URL.
- Pages are study notes, not essays: headings, short bullets, nested bullets for detail, examples, code and equations where they help.
- End each page with 2–4 recall questions as a `> [!question]` callout, and a `### Sources` section naming which source (and chapter/section) the page draws on.
- Link related pages with `[[Exact page title]]`.
- Respect the requested number of modules and pages, the level and the language. For Arabic (`"lang": "ar"`), write the pages in Arabic; they render right-to-left.
- Do not create flashcards or a schedule (those features are paused).

## Package layout
```
<output folder>/
  manifest.json          {"format": "learncraft", "kind": "ai", "version": 1}
  track.json             the space: name, kind, modules, sources, plugins
  pages/01-intro.md      one Markdown file per page
  questions.json         open questions worth thinking about (optional)
  assets/…               images or files used by pages or sources (optional)
```

### track.json
```json
{
  "name": "Linear algebra for ML",
  "type": "path",
  "provider": "Self-study",
  "about": "Goal in one or two sentences.",
  "lang": "en",
  "target": "2027-03-01",
  "plugins": ["plot", "feynman"],
  "modules": [
    {"name": "1 · Vectors", "pages": ["01-vectors.md", "02-dot-product.md"]},
    {"name": "2 · Matrices", "pages": ["03-matrices.md"]}
  ],
  "sources": [
    {"title": "Gilbert Strang, Introduction to Linear Algebra (5th ed.)", "kind": "book"},
    {"title": "3Blue1Brown: Essence of linear algebra", "kind": "video", "url": "https://www.youtube.com/playlist?list=PLZHQObOWTQDPD3MizzM2xVFitgF8hE_ab"},
    {"title": "MIT 18.06 course page", "kind": "link", "url": "https://ocw.mit.edu/courses/18-06-linear-algebra-spring-2010/"},
    {"title": "Cheat sheet", "kind": "file", "file": "assets/cheatsheet.pdf"}
  ]
}
```
- `type`: course | certificate | path | curiosity.
- `sources` appear in the space's **Sources** section; `kind` is link | video | book | file (a file must be in `assets/`).
- `plugins` turns plugins on for the space. Available: {{PLUGINS}}.
- You may also invent a new plugin when a topic needs a structured block (a vocabulary card, a historical event, a chemical reaction…):
  put its JSON definition in `plugins.json` (a list) and use it like any other. The definition format and field types are in
  "Plugin blocks" below.
- When the request says to add into an existing space, its current content is in `context/…`; read it, keep `name` the same and add only new modules/pages.

### pages/*.md
```markdown
---
title: The dot product
module: 1 · Vectors
lang: en
tags: [vectors, geometry]
---

# The dot product

## Intuition
How much two vectors point the same way. See [[Vectors]].

## Definition
- For $a, b \in \mathbb{R}^n$:
  - $a \cdot b = \sum_i a_i b_i$
  - $a \cdot b = |a||b|\cos\theta$

$$
\cos\theta = \frac{a \cdot b}{|a||b|}
$$

```python
import numpy as np
np.dot([1, 2], [3, 4])  # 11
```

> [!definition] Orthogonal: $a \cdot b = 0$.

> [!example] Projections use the dot product.

> [!question] Why is the dot product of perpendicular vectors zero?

### Sources
- Strang, ch. 1.2
```

| Write | You get |
|---|---|
| `# `, `## `, `### ` | heading 1, 2, 3 |
| `- text` (2 spaces per nesting level) | bullet; nested bullets |
| a plain line | a paragraph |
| fenced code with a language | highlighted code |
| `$$ … $$` on their own lines / `$x^2$` inline | equation block / inline math |
| `[[Page title]]` | link to another page |
| `#tag` | tag |
| `> [!note \| definition \| example \| warning \| question] text` | callout |
| `> [!cer]` with `> claim:`, `> evidence:`, `> reasoning:` lines | claim–evidence–reasoning block |
| `> [!feynman] Topic` then `> explanation` and `> unclear: gaps` | Feynman block |
| `![alt](assets/x.png)` / `[file: name.pdf](assets/name.pdf)` | image / file |
| `1. text` | numbered list (nests like bullets) |
| a Markdown table (`\| a \| b \|` then `\|---\|---\|`, `:---:` centres a column) | table |
| `---` on its own line | divider |
| `**bold**`, `*italic*`, `***both***`, `~~struck~~`, `<u>underlined</u>` | inline styles; they nest: `~~*Smith blamed Jones*~~` |
| `` `code` ``, `==highlight==`, `[text](https://…)` | inline code, highlight, web link |

### Formatting rules
- Use only the Markdown above. LearnCraft renders exactly these; anything else shows as raw characters.
  No HTML except `<u>…</u>`, no footnotes, no `<br>`, no emoji shortcodes, no nested blockquotes.
- Keep each table row on its own line, with the `|---|` line right under the header. Escape a `|` inside a cell as `\|`.
- Put a blank line before and after tables, code, equations, callouts and dividers.
- Inline styles may wrap each other and links (`**[[Page]]**`), but must open and close on the same line.
- Headings: `#` for the page's big sections only, `##`/`###` below; never skip from `#` to `###`.
- Prefer short paragraphs and bullets; one idea per bullet.

### Plugins: use them when they help, build one only when needed
1. Read the plugin list below (and the request's "Plugins to turn on"). When a block would teach better than plain text
   (a graph for a function, a spelling drill for vocabulary, a runnable demo for code), use that plugin and add its id to
   `track.json` → `"plugins"`.
2. Don't force a plugin where text, a table or a callout does the job.
3. Only if no plugin fits **and** the material repeats one shape many times (a vocabulary card, a verb table, a case
   brief, a lab record), define a new plugin in `plugins.json` (format below), list it in `"plugins"`, and use it.
   Say in your final message which plugin you created and why. Never make a plugin for a one-off.

### Plugin blocks (only plugins the space turns on)
A fenced block named `lc-plugin:<id>` holding JSON:
````markdown
```lc-plugin:plot
{"text": "y = sin(x)\ny = x^2/4\n(1, 2)", "fields": {"xmin": "-6", "xmax": "6"}}
```

```lc-plugin:spell
{"text": "ephemeral :: lasting a very short time\nubiquitous :: found everywhere"}
```

```lc-plugin:html
{"text": "<!doctype html><canvas id=c></canvas><script>/* draw */</script>", "fields": {"title": "Interactive demo"}}
```
````
- `plot`: one expression per line (`y = …` in x, with sin cos tan sqrt abs exp ln log, pi, e) or `(x, y)` points; fields xmin/xmax/ymin/ymax.
- `spell`: one `word :: meaning` per line (a spelling drill).
- `html`: a self-contained page (no external scripts) the user can run in the browser.
- `voice` is for the user's own recordings; don't add it.

#### Plugins defined in JSON (the user's own, and any you add in `plugins.json`)
Their blocks are forms. Store the values in `fields`, with `_b` naming which of the plugin's blocks it is:
````markdown
```lc-plugin:vocab
{"fields": {"_b": "word", "word": "ephemeral", "meaning": "lasting a very short time", "level": "C1"}}
```
````
A definition: `{"id", "name", "description", "icon", "tone" (0-5), "category", "version": 1, "blocks": [{"id", "label",
"description", "icon", "keywords", "summary": "{word}: {meaning}", "fields": [{"key", "label", "type", "hint", "options",
"default", "required", "language"}]}]}`. Field types: text, longtext, number, choice (needs "options"), toggle ("true"/"false"),
date (yyyy-mm-dd), url, code, math (LaTeX), rating ("1"–"5"). Ids: lowercase letters, digits, dashes.

{{CATALOG}}

### questions.json
```json
["When is a matrix invertible?", {"text": "Why do eigenvectors matter for PCA?", "page": "Eigenvectors"}]
```

## Before you finish
1. `manifest.json`, `track.json` and `questions.json` parse as JSON.
2. Every page listed in a module exists in `pages/`, and every `assets/` path exists.
3. Tell the user: "Open LearnCraft → AI Companion and add it."
'''
        .replaceAll('{{INBOX}}', inbox)
        .replaceAll('{{PLUGINS}}', plugins.map((p) => '`${p.id}` (${p.name})').join(', '))
        .replaceAll('{{CATALOG}}', _catalog(plugins));

/// The user's own plugins, with their blocks and fields.
String _catalog(List<LcPlugin> plugins) {
  final mine = plugins.where((p) => p.custom).toList();
  if (mine.isEmpty) return '';
  final b = StringBuffer('The user\'s own plugins:\n');
  for (final p in mine) {
    for (final block in p.definition.blocks) {
      b.writeln('- `${p.id}` block `${block.id}` (${block.label}): ${block.fields.map((f) => '`${f.key}` ${f.type.name}${f.options.isEmpty ? '' : ' [${f.options.join('|')}]'}').join(', ')}');
    }
  }
  return b.toString();
}
