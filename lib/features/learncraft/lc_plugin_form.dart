import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../ui/design/design.dart';
import 'lc_preview.dart' show lcOpenWeb;
import 'lc_models.dart';
import 'lc_plugin.dart';
import 'lc_plugin_def.dart';
import 'lc_text.dart';

/// A plugin made only of a JSON [LcPluginDefinition]: each of its blocks is
/// a form built from the block's fields. No code, no rebuild.
class LcFormPlugin extends LcPlugin {
  const LcFormPlugin(this.def);
  final LcPluginDefinition def;

  @override
  LcPluginDefinition get definition => def;
  @override
  String get id => def.id;
  @override
  String get name => def.name;
  @override
  String get blurb => def.description;
  @override
  IconData get icon => lcPluginIcon(def.icon);
  @override
  int get tone => def.tone;
  @override
  String get category => def.category;
  @override
  bool get custom => true;

  @override
  List<LcPluginCommand> commands(LcText t) => [
    for (final b in def.blocks)
      LcPluginCommand(
        icon: b.icon.isEmpty ? icon : lcPluginIcon(b.icon),
        label: b.label,
        keywords: '${def.name} ${b.keywords} ${b.description}'.toLowerCase(),
        create: () => LcBlock.create(
          type: LcBlockType.plugin,
          style: def.id,
          fields: {
            '_b': b.id,
            for (final f in b.fields)
              if (f.initial.isNotEmpty) f.key: f.initial,
          },
        ),
      ),
  ];

  @override
  Widget? block(BuildContext context, LcPluginBlockContext ctx) => LcFormBlock(def: def, ctx: ctx);

  @override
  String plain(LcBlock b) => def.blockById(b.fields['_b'])?.plain(b.fields) ?? b.plain;
}

/// Renders one block of a form plugin, editable on the PC, read-only
/// elsewhere.
class LcFormBlock extends StatefulWidget {
  const LcFormBlock({super.key, required this.def, required this.ctx});
  final LcPluginDefinition def;
  final LcPluginBlockContext ctx;
  @override
  State<LcFormBlock> createState() => _LcFormBlockState();
}

class _LcFormBlockState extends State<LcFormBlock> {
  final Map<String, TextEditingController> _text = {};
  final Map<String, FocusNode> _focus = {};

  /// The latest values, including changes the page hasn't passed back yet
  /// (two quick edits must not overwrite each other).
  late Map<String, String> _values = {...widget.ctx.block.fields};

  LcPluginBlockDef? get _block => widget.def.blockById(_values['_b']);

  TextEditingController _controller(LcPluginField f) => _text.putIfAbsent(f.key, () => TextEditingController(text: _values[f.key] ?? ''));
  FocusNode _node(LcPluginField f) => _focus.putIfAbsent(f.key, FocusNode.new);

  @override
  void didUpdateWidget(LcFormBlock old) {
    super.didUpdateWidget(old);
    if (!identical(old.ctx.block, widget.ctx.block)) _values = {...widget.ctx.block.fields};
    // Outside changes (undo, import) win over what the fields show.
    for (final e in _text.entries) {
      final v = _values[e.key] ?? '';
      if (e.value.text != v && !(_focus[e.key]?.hasFocus ?? false)) e.value.text = v;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.ctx.autofocus && !widget.ctx.readOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final first = _block?.fields.where(_typed).firstOrNull;
        if (first != null && mounted) _node(first).requestFocus();
      });
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  static bool _typed(LcPluginField f) => const {LcFieldType.text, LcFieldType.longtext, LcFieldType.number, LcFieldType.url, LcFieldType.code, LcFieldType.math}.contains(f.type);

  void _set(String key, String value) {
    final fields = {..._values, key: value};
    if (value.isEmpty) fields.remove(key);
    _values = fields;
    widget.ctx.onChanged(widget.ctx.block.copyWith(fields: fields));
  }

  /// Enter in a one-line field: next field, or the block below after the last.
  void _next(LcPluginField f) {
    final typed = _block!.fields.where(_typed).toList();
    final i = typed.indexOf(f);
    if (i >= 0 && i < typed.length - 1) {
      _node(typed[i + 1]).requestFocus();
    } else {
      widget.ctx.onExit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final block = _block;
    final g = p.gradients[widget.def.tone % p.gradients.length];
    if (block == null) {
      return Text(t('This {p} block has no form.', {'p': widget.def.name}), style: TextStyle(color: p.mute));
    }
    final readOnly = widget.ctx.readOnly;
    return Container(
      padding: const EdgeInsets.all(K.s14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(K.rInput),
        border: Border.all(color: g[1].withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(block.icon.isEmpty ? lcPluginIcon(widget.def.icon) : lcPluginIcon(block.icon), size: 18, color: g[1]),
              const SizedBox(width: K.s6),
              Expanded(
                child: Text(
                  block.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: g[1], fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
              if (!readOnly)
                IconButton(
                  tooltip: t('Remove block'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(LcIcons.close, size: 18, color: p.mute),
                  onPressed: widget.ctx.onDelete,
                ),
            ],
          ),
          if (block.description.isNotEmpty) Text(block.description, style: TextStyle(color: p.mute, fontSize: 12.5)),
          const SizedBox(height: K.s6),
          for (final f in block.fields)
            Padding(
              padding: const EdgeInsets.only(top: K.s6),
              child: readOnly ? _show(f) : _edit(f),
            ),
        ],
      ),
    );
  }

  Widget _label(LcPluginField f) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text(
        f.required ? '${f.label} *' : f.label,
        style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _edit(LcPluginField f) {
    final p = context.palette;
    final t = LcText.of(context);
    final value = _values[f.key] ?? '';
    InputDecoration deco() => InputDecoration(
      isDense: true,
      filled: true,
      fillColor: p.field,
      hintText: f.hint.isEmpty ? null : f.hint,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    );
    switch (f.type) {
      case LcFieldType.text || LcFieldType.number || LcFieldType.url:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(f),
            TextField(
              controller: _controller(f),
              focusNode: _node(f),
              keyboardType: f.type == LcFieldType.number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
              inputFormatters: f.type == LcFieldType.number ? [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.,]'))] : null,
              style: TextStyle(color: p.ink, fontSize: 14.5),
              decoration: deco(),
              textInputAction: TextInputAction.next,
              onChanged: (v) => _set(f.key, v),
              onSubmitted: (_) => _next(f),
            ),
          ],
        );
      case LcFieldType.longtext || LcFieldType.code:
        final code = f.type == LcFieldType.code;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(f),
            TextField(
              controller: _controller(f),
              focusNode: _node(f),
              minLines: code ? 3 : 2,
              maxLines: null,
              style: TextStyle(color: p.ink, fontSize: code ? 13.5 : 14.5, fontFamily: code ? 'monospace' : null, height: 1.45),
              decoration: deco(),
              onChanged: (v) => _set(f.key, v),
            ),
          ],
        );
      case LcFieldType.math:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(f),
            TextField(
              controller: _controller(f),
              focusNode: _node(f),
              style: TextStyle(color: p.ink, fontSize: 14, fontFamily: 'JetBrainsMono'),
              decoration: deco(),
              onChanged: (v) {
                _set(f.key, v);
                setState(() {});
              },
              onSubmitted: (_) => _next(f),
            ),
            if (value.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: K.s6),
                child: _math(value),
              ),
          ],
        );
      case LcFieldType.choice:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(f),
            Wrap(
              spacing: K.s6,
              runSpacing: K.s6,
              children: [for (final o in f.options) ChoiceChip(label: Text(o), selected: value == o, onSelected: (on) => setState(() => _set(f.key, on ? o : '')))],
            ),
          ],
        );
      case LcFieldType.toggle:
        return Row(
          children: [
            Expanded(
              child: Text(
                f.label,
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
            Switch(value: value == 'true', onChanged: (on) => setState(() => _set(f.key, on ? 'true' : 'false'))),
          ],
        );
      case LcFieldType.date:
        final day = DateTime.tryParse(value);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(f),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(day == null ? t('Pick a day') : t.date(day)),
                onPressed: () async {
                  final picked = await showDatePicker(context: context, initialDate: day ?? DateTime.now(), firstDate: DateTime(1900), lastDate: DateTime(2200));
                  if (picked != null) setState(() => _set(f.key, picked.toIso8601String().substring(0, 10)));
                },
              ),
            ),
          ],
        );
      case LcFieldType.rating:
        final n = int.tryParse(value) ?? 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(f),
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i / 5',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(i <= n ? Icons.star_rounded : Icons.star_outline_rounded, color: p.warning[1]),
                    onPressed: () => setState(() => _set(f.key, i == n ? '' : '$i')),
                  ),
              ],
            ),
          ],
        );
    }
  }

  Widget _math(String tex) {
    final p = context.palette;
    return HScroll(
      child: Math.tex(
        tex,
        textStyle: TextStyle(color: p.ink, fontSize: 17),
        onErrorFallback: (e) => Text(
          tex,
          style: TextStyle(color: p.error[1], fontFamily: 'JetBrainsMono'),
        ),
      ),
    );
  }

  Widget _show(LcPluginField f) {
    final p = context.palette;
    final value = (_values[f.key] ?? '').trim();
    if (value.isEmpty) return const SizedBox.shrink();
    final Widget body = switch (f.type) {
      LcFieldType.toggle => Icon(value == 'true' ? LcIcons.success : Icons.radio_button_unchecked_rounded, color: value == 'true' ? p.success[1] : p.mute, size: 20),
      LcFieldType.rating => Row(children: [for (var i = 1; i <= 5; i++) Icon(i <= (int.tryParse(value) ?? 0) ? Icons.star_rounded : Icons.star_outline_rounded, color: p.warning[1], size: 18)]),
      LcFieldType.math => _math(value),
      LcFieldType.url => InkWell(
        onTap: () => lcOpenWeb(value),
        child: Text(
          value,
          style: TextStyle(color: p.gradients[1][1], decoration: TextDecoration.underline),
        ),
      ),
      LcFieldType.code => SelectableText(
        value,
        style: TextStyle(color: p.ink, fontFamily: 'JetBrainsMono', fontSize: 13.5),
      ),
      _ => SelectableText(value, style: TextStyle(color: p.ink, fontSize: 14.5, height: 1.45)),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(f),
        Align(alignment: AlignmentDirectional.centerStart, child: body),
      ],
    );
  }
}
