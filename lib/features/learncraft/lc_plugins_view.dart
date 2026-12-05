import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_models.dart';
import 'lc_plugins.dart';
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// Plugins: switch each on or off for the whole app, see its definition,
/// and make your own from JSON.
class LcPluginsView extends StatefulWidget {
  const LcPluginsView({super.key, required this.onOpenTrack});
  final ValueChanged<String> onOpenTrack;
  @override
  State<LcPluginsView> createState() => _LcPluginsViewState();
}

class _LcPluginsViewState extends State<LcPluginsView> {
  final _search = TextEditingController();
  String _category = '';

  /// Least used first, to find the ones worth deleting.
  bool _byUse = false;
  Future<Map<String, (int, DateTime?)>>? _usage;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.watch<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final all = lcAllPlugins(w);
    final q = _search.text.trim().toLowerCase();
    final shown = all.where((pl) {
      if (_category.isNotEmpty && pl.category.toLowerCase() != _category) return false;
      return q.isEmpty || '${pl.name} ${pl.blurb} ${pl.id} ${pl.category}'.toLowerCase().contains(q);
    }).toList();
    final categories = {for (final pl in all) pl.category.toLowerCase()}.toList()..sort();
    final edit = lc.authoring;
    _usage ??= lc.local == null ? Future.value(const {}) : lc.pluginUsage();
    final removed = w.lcSettings.pluginsRemoved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: K.s6,
          children: [
            Text(
              t('Plugins'),
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: p.ink),
            ),
            if (edit)
              Wrap(
                spacing: K.s6,
                children: [
                  TextButton.icon(onPressed: () => _import(context), icon: const Icon(LcIcons.file, size: 18), label: Text(t('Import'))),
                  FilledButton.icon(onPressed: () => lcEditPlugin(context), icon: const Icon(LcIcons.add, size: 18), label: Text(t('New plugin'))),
                ],
              ),
          ],
        ),
        const SizedBox(height: K.s6),
        Text(t('Switch a plugin on here, then add it to the spaces that need it (space → Plugins). Type / in a page to use it.'), style: TextStyle(color: p.mute, fontSize: 14)),
        const SizedBox(height: K.s14),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: t('Search plugins'),
            prefixIcon: const Icon(LcIcons.search),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput)),
          ),
        ),
        const SizedBox(height: K.s12),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            ChoiceChip(label: Text(t('All · {n}', {'n': all.length})), selected: _category.isEmpty, onSelected: (_) => setState(() => _category = '')),
            for (final c in categories) ChoiceChip(label: Text(c[0].toUpperCase() + c.substring(1)), selected: _category == c, onSelected: (on) => setState(() => _category = on ? c : '')),
            if (lc.local != null)
              FilterChip(avatar: const Icon(Icons.history_rounded, size: 16), label: Text(t('Least used first')), selected: _byUse, onSelected: (on) => setState(() => _byUse = on)),
          ],
        ),
        const SizedBox(height: K.s18),
        if (shown.isEmpty) Text(t('No plugin matches.'), style: TextStyle(color: p.mute)),
        FutureBuilder<Map<String, (int, DateTime?)>>(
          future: _usage,
          builder: (context, snap) => LayoutBuilder(
            builder: (context, box) {
              final usage = snap.data;
              if (_byUse && usage != null) {
                DateTime last(LcPlugin p) => usage[p.id]?.$2 ?? DateTime(0);
                shown.sort((a, b) => last(a).compareTo(last(b)));
              }
              final cols = box.maxWidth >= 900 ? 3 : (box.maxWidth >= 560 ? 2 : 1);
              final width = (box.maxWidth - (cols - 1) * K.s12) / cols;
              return Wrap(
                spacing: K.s12,
                runSpacing: K.s12,
                children: [
                  for (final plugin in shown)
                    SizedBox(
                      width: width,
                      child: _PluginCard(
                        plugin: plugin,
                        enabled: lcPluginEnabled(w, plugin.id),
                        spaces: w.lcTracks.where((tr) => tr.plugins.contains(plugin.id)).toList(),
                        edit: edit,
                        onOpenTrack: widget.onOpenTrack,
                        usage: usage == null ? null : (usage[plugin.id] ?? (0, null)),
                        onDeleted: () => setState(() => _usage = null),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (removed.isNotEmpty && edit) ...[
          const SizedBox(height: K.s12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => lcRun(context, lc.restoreBuiltInPlugins),
              icon: const Icon(Icons.restore_rounded, size: 18),
              label: Text(t('Restore built-in plugins you deleted ({n})', {'n': removed.length})),
            ),
          ),
        ],
        const SizedBox(height: K.s32),
        SectionLabel(t('Make your own')),
        Soft(
          color: p.field,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t(
                  'A plugin is a JSON definition: its name, icon and the blocks it adds, each with fields (text, long text, number, choice, yes/no, date, link, code, equation, rating). LearnCraft draws the form; nothing to install. Press "New plugin" for a template, or ask Claude Code to write one.',
                ),
                style: TextStyle(color: p.ink, fontSize: 14, height: 1.45),
              ),
              const SizedBox(height: K.s12),
              Wrap(
                spacing: K.s12,
                runSpacing: K.s6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(const ClipboardData(text: lcPluginPrompt));
                      if (context.mounted) lcSay(context, t('Prompt copied: paste it into Claude Code'));
                    },
                    icon: const Icon(LcIcons.duplicate, size: 18),
                    label: Text(t('Copy a prompt for Claude Code')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _import(BuildContext context) async {
    final t = LcText.read(context);
    final picked = await FilePicker.pickFiles(type: FileType.any);
    final file = picked.firstOrNull;
    if (file == null || !context.mounted) return;
    final bytes = await file.readAsBytes();
    if (!context.mounted) return;
    String text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      lcSay(context, t('That file is not text.'), error: true);
      return;
    }
    await lcEditPlugin(context, source: text);
  }
}

/// What to ask Claude Code for a new plugin.
const lcPluginPrompt = '''Write a LearnCraft plugin definition (JSON) for me.

The format is documented at the top of lib/features/learncraft/lc_plugin_def.dart in the LearnCraft repository (fields: id, name, description, icon, tone, category, version, blocks[ id, label, description, icon, keywords, summary, fields[ key, label, type, hint, options, default, required, language ] ]).
Field types: text, longtext, number, choice, toggle, date, url, code, math, rating.
Icons: extension, translate, spellcheck, mic, music, piano, graph, chart, function, calculate, science, biotech, code, terminal, web, balance, psychology, lightbulb, quiz, help, checklist, timeline, event, map, public, book, school, history, person, chat, image, video, link, star, flag, puzzle, compare, list, table, brush, fitness, language.

The plugin: <describe it, e.g. "a historical event with date, place, causes, consequences and my rating of its importance">.

Give me only the JSON, so I can paste it into LearnCraft → Plugins → New plugin.

(If it needs real code, such as audio or drawing, instead write a Dart plugin: read lib/features/learncraft/lc_plugin.dart and the examples in lib/features/learncraft/plugins/, register it in lcPluginRegistry, add a test, run flutter analyze and flutter test, and rebuild the Windows app.)''';

class _PluginCard extends StatelessWidget {
  const _PluginCard({required this.plugin, required this.enabled, required this.spaces, required this.edit, required this.onOpenTrack, this.usage, this.onDeleted});
  final LcPlugin plugin;

  /// Pages using it on this PC and when one last changed (null: unknown).
  final (int, DateTime?)? usage;
  final VoidCallback? onDeleted;
  final bool enabled, edit;
  final List<LcTrack> spaces;
  final ValueChanged<String> onOpenTrack;

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    final def = plugin.definition;
    return Opacity(
      opacity: enabled ? 1 : .6,
      child: Soft(
        label: plugin.name,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                GradientChip(icon: plugin.icon, gradient: p.gradients[plugin.tone % p.gradients.length], size: 40),
                const SizedBox(width: K.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plugin.name,
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: p.ink),
                      ),
                      Text([plugin.category, if (plugin.custom) t('yours') else t('built in')].join(' · '), style: TextStyle(color: p.mute, fontSize: 12)),
                    ],
                  ),
                ),
                Tooltip(
                  message: enabled ? t('On: spaces can add it') : t('Off everywhere'),
                  child: Switch(value: enabled, onChanged: !edit ? null : (on) => lcRun(context, () => lc.setPluginEnabled(plugin.id, on))),
                ),
              ],
            ),
            const SizedBox(height: K.s12),
            Text(plugin.blurb, style: TextStyle(color: p.mute, fontSize: 13.5, height: 1.4)),
            const SizedBox(height: K.s6),
            Text(t('Adds: {b}', {'b': plugin.adds ?? def.blocks.map((b) => b.label).join(', ')}), style: TextStyle(color: p.ink, fontSize: 12.5)),
            if (usage case final u?) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(Icons.history_rounded, size: 14, color: u.$1 == 0 ? p.warning[1] : p.mute),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      u.$1 == 0 ? t('Never used in a page') : t('Last used {d} · in {n} pages', {'d': u.$2 == null ? t('a while ago') : lcAgo(t, u.$2!), 'n': u.$1}),
                      style: TextStyle(color: u.$1 == 0 ? p.warning[1] : p.mute, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: K.s12),
            Wrap(
              spacing: K.s6,
              runSpacing: K.s6,
              children: [
                if (spaces.isEmpty) Text(t('Not in any space yet'), style: TextStyle(color: p.mute, fontSize: 12.5)),
                for (final s in spaces)
                  ActionChip(
                    avatar: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(gradient: K.grad(p.gradients[s.tone]), shape: BoxShape.circle),
                    ),
                    label: Text(s.name, style: const TextStyle(fontSize: 12.5)),
                    tooltip: t('Open {n}', {'n': s.name}),
                    onPressed: () => onOpenTrack(s.id),
                  ),
              ],
            ),
            if (edit) ...[
              const SizedBox(height: K.s6),
              Wrap(
                spacing: K.s6,
                children: [
                  if (enabled) TextButton.icon(onPressed: () => lcPluginSpaces(context, plugin), icon: const Icon(Icons.dashboard_customize_outlined, size: 18), label: Text(t('Spaces'))),
                  TextButton.icon(
                    onPressed: () => plugin.custom ? lcEditPlugin(context, existing: def) : _showDefinition(context, def),
                    icon: Icon(plugin.custom ? LcIcons.edit : Icons.data_object_rounded, size: 18),
                    label: Text(plugin.custom ? t('Edit') : t('Definition')),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await lcConfirm(
                        context,
                        icon: LcIcons.delete,
                        label: t('Delete plugin'),
                        title: t('Delete "{n}"?', {'n': plugin.name}),
                        message: plugin.custom
                            ? t('It is removed from every space. Blocks already in pages keep their text.')
                            : t('It is removed from every space. Blocks already in pages keep their text. Built-in plugins can be restored at the bottom of this page.'),
                        confirmLabel: t('Delete'),
                      );
                      if (ok && context.mounted && await lcRun(context, () => lc.deletePlugin(plugin.id))) {
                        onDeleted?.call();
                        if (context.mounted) lcSay(context, t('Deleted {n}', {'n': plugin.name}));
                      }
                    },
                    icon: Icon(LcIcons.delete, size: 18, color: p.error[1]),
                    label: Text(t('Delete'), style: TextStyle(color: p.error[1])),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showDefinition(BuildContext context, LcPluginDefinition def) => lcSheet<void>(context, (context) {
    final t = LcText.of(context);
    final p = context.palette;
    return LcSheetFrame(
      title: def.name,
      icon: Icons.data_object_rounded,
      children: [
        Text(t('Built-in plugins are written in Dart; this is how they describe themselves.'), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s12),
        Container(
          constraints: const BoxConstraints(maxHeight: 420),
          padding: const EdgeInsets.all(K.s12),
          decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
          child: SingleChildScrollView(
            child: SelectableText(
              def.prettyJson,
              style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5, color: p.ink),
            ),
          ),
        ),
      ],
    );
  });
}

/// Makes or changes a plugin from its JSON definition, checking it as you
/// type.
Future<void> lcEditPlugin(BuildContext context, {LcPluginDefinition? existing, String? source}) => lcSheet<void>(context, (_) => _PluginEditor(existing: existing, source: source), maxWidth: 760);

class _PluginEditor extends StatefulWidget {
  const _PluginEditor({this.existing, this.source});
  final LcPluginDefinition? existing;
  final String? source;
  @override
  State<_PluginEditor> createState() => _PluginEditorState();
}

class _PluginEditorState extends State<_PluginEditor> {
  late final _json = TextEditingController(text: widget.source ?? widget.existing?.prettyJson ?? lcPluginTemplate);
  LcPluginDefinition? _def;
  List<String> _problems = const [];

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _json.dispose();
    super.dispose();
  }

  void _check() {
    final w = context.read<WorkspaceController>();
    final taken = {
      for (final p in lcAllPlugins(w))
        if (p.id != widget.existing?.id) p.id,
    };
    final (def, problems) = LcPluginDefinition.parse(_json.text, taken: taken);
    if (def != null && widget.existing != null && def.id != widget.existing!.id) {
      problems.add('Keep the id "${widget.existing!.id}": pages already use it.');
    }
    setState(() {
      _def = def;
      _problems = problems;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    final def = _def;
    return LcSheetFrame(
      title: widget.existing == null ? t('New plugin') : t('Edit {n}', {'n': widget.existing!.name}),
      icon: Icons.extension_outlined,
      children: [
        Text(t('Describe the plugin in JSON. It is checked as you type; the preview shows the blocks it adds.'), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s12),
        TextField(
          controller: _json,
          minLines: 12,
          maxLines: 22,
          style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12.5, color: p.ink, height: 1.4),
          decoration: InputDecoration(
            filled: true,
            fillColor: p.field,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
          ),
          onChanged: (_) => _check(),
        ),
        const SizedBox(height: K.s12),
        if (_problems.isNotEmpty)
          for (final problem in _problems)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LcIcons.error, size: 16, color: p.error[1]),
                  const SizedBox(width: K.s6),
                  Expanded(
                    child: Text(problem, style: TextStyle(color: p.error[1], fontSize: 13)),
                  ),
                ],
              ),
            )
        else if (def != null) ...[
          Row(
            children: [
              Icon(LcIcons.success, size: 16, color: p.success[1]),
              const SizedBox(width: K.s6),
              Expanded(
                child: Text(
                  t('Looks good.'),
                  style: TextStyle(color: p.success[1], fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: K.s12),
          SectionLabel(t('Preview')),
          for (final b in def.blocks)
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: Soft(
                color: p.field,
                padding: const EdgeInsets.all(K.s12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(lcPluginIcon(b.icon.isEmpty ? def.icon : b.icon), size: 20, color: p.gradients[def.tone % p.gradients.length][1]),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.label,
                            style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                          ),
                          Text(b.fields.map((f) => '${f.label} (${f.type.name}${f.required ? ', required' : ''})').join(' · '), style: TextStyle(color: p.mute, fontSize: 12.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: K.s14),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Cancel'))),
            const SizedBox(width: K.s6),
            FilledButton.icon(
              onPressed: def == null || _problems.isNotEmpty
                  ? null
                  : () async {
                      final ok = await lcRun(context, () => lc.savePluginDef(def));
                      if (!ok || !context.mounted) return;
                      lcSay(context, widget.existing == null ? t('{n} added. Add it to a space to use it.', {'n': def.name}) : t('{n} saved', {'n': def.name}));
                      Navigator.pop(context);
                    },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(widget.existing == null ? t('Add plugin') : t('Save')),
            ),
          ],
        ),
      ],
    );
  }
}

/// Adds one plugin to, or takes it out of, each space.
Future<void> lcPluginSpaces(BuildContext context, LcPlugin plugin) => lcSheet<void>(context, (context) {
  final t = LcText.of(context);
  final w = context.watch<WorkspaceController>();
  final lc = context.read<LcController>();
  final p = context.palette;
  return LcSheetFrame(
    title: plugin.name,
    icon: plugin.icon,
    children: [
      Text(t('Add it to the spaces where it helps.'), style: TextStyle(color: p.mute, fontSize: 13)),
      const SizedBox(height: K.s12),
      if (w.lcTracks.isEmpty) Text(t('No spaces yet.'), style: TextStyle(color: p.mute)),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final tr in w.lcTracks)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: tr.plugins.contains(plugin.id),
                  title: Text(
                    tr.name,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(lcStatusName(t, tr.status), style: TextStyle(color: p.mute, fontSize: 12.5)),
                  onChanged: (on) => lcRun(context, () => lc.saveTrack(tr.copyWith(plugins: on ? [...tr.plugins, plugin.id] : tr.plugins.where((x) => x != plugin.id).toList()))),
                ),
            ],
          ),
        ),
      ),
    ],
  );
});

/// The plugins a space uses: the ones added show as chips (× removes);
/// below, a searchable, scrolling list of every enabled plugin to add.
class LcSpacePlugins extends StatefulWidget {
  const LcSpacePlugins({super.key, required this.value, required this.onChanged});
  final List<String> value;
  final ValueChanged<List<String>> onChanged;
  @override
  State<LcSpacePlugins> createState() => _LcSpacePluginsState();
}

class _LcSpacePluginsState extends State<LcSpacePlugins> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final w = context.watch<WorkspaceController>();
    final enabled = lcEnabledPlugins(w);
    final added = [for (final id in widget.value) ?lcPluginById(id, w)];
    final q = _search.text.trim().toLowerCase();
    final list = enabled.where((pl) => q.isEmpty || '${pl.name} ${pl.blurb} ${pl.category}'.toLowerCase().contains(q)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (added.isEmpty)
          Text(t('No plugins in this space yet.'), style: TextStyle(color: p.mute, fontSize: 13))
        else
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              for (final pl in added)
                InputChip(
                  avatar: Icon(pl.icon, size: 16, color: p.gradients[pl.tone % p.gradients.length][1]),
                  label: Text(pl.name),
                  tooltip: lcPluginEnabled(w, pl.id) ? pl.blurb : t('Switched off in Plugins'),
                  onDeleted: () => widget.onChanged(widget.value.where((x) => x != pl.id).toList()),
                  deleteButtonTooltipMessage: t('Remove from this space'),
                ),
            ],
          ),
        const SizedBox(height: K.s12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: t('Search plugins to add'),
            prefixIcon: const Icon(LcIcons.search, size: 20),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput)),
          ),
        ),
        const SizedBox(height: K.s6),
        Container(
          constraints: const BoxConstraints(maxHeight: 230),
          decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(K.rInput)),
          child: list.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(K.s14),
                  child: Text(enabled.isEmpty ? t('No plugin is switched on. Turn some on in Plugins.') : t('No plugin matches.'), style: TextStyle(color: p.mute, fontSize: 13)),
                )
              : Material(
                  type: MaterialType.transparency,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final pl = list[i];
                      final on = widget.value.contains(pl.id);
                      return CheckboxListTile(
                        dense: true,
                        value: on,
                        secondary: Icon(pl.icon, size: 20, color: p.gradients[pl.tone % p.gradients.length][1]),
                        title: Text(
                          pl.name,
                          style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        subtitle: Text(
                          pl.blurb,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.mute, fontSize: 12),
                        ),
                        onChanged: (v) => widget.onChanged(v == true ? [...widget.value, pl.id] : widget.value.where((x) => x != pl.id).toList()),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// "today", "yesterday", "3 days ago", "5 weeks ago", "2 months ago".
String lcAgo(LcText t, DateTime when, {DateTime? now}) {
  final days = (now ?? DateTime.now()).difference(when).inDays;
  if (days <= 0) return t('today');
  if (days == 1) return t('yesterday');
  if (days < 14) return t('{n} days ago', {'n': days});
  if (days < 60) return t('{n} weeks ago', {'n': days ~/ 7});
  return t('{n} months ago', {'n': days ~/ 30});
}
