import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/design/design.dart';
import '../lc_models.dart';
import '../lc_plugin.dart';
import '../lc_text.dart';

/// Spelling bee: a word list (`word :: meaning`) and a practice round that
/// shows the meaning and asks you to spell the word.
class LcSpellPlugin extends LcPlugin {
  const LcSpellPlugin();
  @override
  String get id => 'spell';
  @override
  String get name => 'Spelling bee';
  @override
  String get category => 'language';
  @override
  String get blurb => 'Practise spelling new words from their meaning.';
  @override
  IconData get icon => Icons.spellcheck_rounded;
  @override
  int get tone => 4;

  @override
  List<LcPluginCommand> commands(LcText t) => [
    LcPluginCommand(
      icon: icon,
      label: t('Spelling bee'),
      keywords: 'spelling bee words vocabulary english',
      create: () => LcBlock.create(type: LcBlockType.plugin, style: id),
    ),
  ];

  @override
  Widget block(BuildContext context, LcPluginBlockContext ctx) => _SpellBlock(key: ValueKey(ctx.block.id), ctx: ctx);

  @override
  String plain(LcBlock b) => b.text;
}

/// One word and its meaning.
class LcSpellWord {
  const LcSpellWord(this.word, this.meaning);
  final String word, meaning;
}

/// Parses `word :: meaning` lines (meaning optional; `-` or `=` also split).
List<LcSpellWord> lcSpellWords(String text) => [
  for (final raw in text.split('\n'))
    if (raw.trim().isNotEmpty)
      () {
        final m = RegExp(r'^(.*?)\s*(?:::|\s=\s|\s-\s)\s*(.*)$').firstMatch(raw.trim());
        return m == null ? LcSpellWord(raw.trim(), '') : LcSpellWord(m[1]!.trim(), m[2]!.trim());
      }(),
];

bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

class _SpellBlock extends StatefulWidget {
  const _SpellBlock({super.key, required this.ctx});
  final LcPluginBlockContext ctx;
  @override
  State<_SpellBlock> createState() => _SpellBlockState();
}

class _SpellBlockState extends State<_SpellBlock> {
  late final _list = TextEditingController(text: widget.ctx.block.text);
  final _answer = TextEditingController();
  final _listFocus = FocusNode();
  final _answerFocus = FocusNode();
  late bool _editing = !widget.ctx.readOnly && widget.ctx.block.text.trim().isEmpty;

  // Practice round.
  List<LcSpellWord>? _round;
  int _at = 0, _right = 0;
  final _missed = <LcSpellWord>[];
  String? _checked; // the typed answer after Enter
  bool _hint = false;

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
    _answer.dispose();
    _listFocus.dispose();
    _answerFocus.dispose();
    super.dispose();
  }

  void _start(List<LcSpellWord> words) {
    if (words.isEmpty) return;
    setState(() {
      _round = [...words]..shuffle(math.Random());
      _at = 0;
      _right = 0;
      _missed.clear();
      _checked = null;
      _hint = false;
      _answer.clear();
      _editing = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _answerFocus.requestFocus();
    });
  }

  void _submit() {
    final round = _round;
    if (round == null) return;
    if (_checked != null) {
      _next();
      return;
    }
    final w = round[_at];
    setState(() {
      _checked = _answer.text;
      if (_same(_answer.text, w.word) && !_hint) {
        _right++;
      } else {
        _missed.add(w);
      }
    });
  }

  void _next() {
    final round = _round!;
    if (_at + 1 >= round.length) {
      _finish();
      return;
    }
    setState(() {
      _at++;
      _checked = null;
      _hint = false;
      _answer.clear();
    });
    _answerFocus.requestFocus();
  }

  void _finish() {
    final round = _round!;
    final b = widget.ctx.block;
    if (!widget.ctx.readOnly) {
      widget.ctx.onChanged(b.copyWith(fields: {...b.fields, 'best': '$_right/${round.length}', 'missed': _missed.map((w) => w.meaning.isEmpty ? w.word : '${w.word} :: ${w.meaning}').join('\n')}));
    }
    setState(() => _at = round.length);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final b = widget.ctx.block;
    final words = lcSpellWords(_editing ? _list.text : b.text);
    final missed = lcSpellWords(b.fields['missed'] ?? '');
    final g = p.gradients[4 % p.gradients.length];
    final round = _round;

    Widget body;
    if (_editing) {
      body = TextField(
        controller: _list,
        focusNode: _listFocus,
        maxLines: null,
        minLines: 4,
        style: TextStyle(color: p.ink, fontSize: 15, height: 1.5),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: p.field,
          hintText: t('One word per line: necessary :: needed, essential'),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
        ),
        onChanged: (_) {
          widget.ctx.onChanged(b.copyWith(text: _list.text));
          setState(() {});
        },
      );
    } else if (round != null && _at < round.length) {
      final w = round[_at];
      final ok = _checked != null && _same(_checked!, w.word);
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('Word {n} of {m}', {'n': _at + 1, 'm': round.length}),
            style: TextStyle(color: p.mute, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: K.s6),
          Text(
            w.meaning.isEmpty ? t('(no meaning given)') : w.meaning,
            style: TextStyle(color: p.ink, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            _hint ? '${w.word[0]}${' _' * (w.word.length - 1)}' : t('{n} letters', {'n': w.word.length}),
            style: TextStyle(color: p.mute, fontSize: 14, letterSpacing: _hint ? 2 : 0),
          ),
          const SizedBox(height: K.s12),
          TextField(
            controller: _answer,
            focusNode: _answerFocus,
            readOnly: _checked != null,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            style: TextStyle(color: p.ink, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 1),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: p.surface,
              hintText: t('Type the word, then Enter'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_checked != null) ...[
            const SizedBox(height: K.s12),
            Row(
              children: [
                Icon(ok ? LcIcons.success : Icons.cancel_rounded, color: ok ? p.success[1] : p.error[1], size: 20),
                const SizedBox(width: K.s6),
                if (ok)
                  Text(
                    t('Correct'),
                    style: TextStyle(color: p.success[1], fontWeight: FontWeight.w800),
                  )
                else
                  Expanded(
                    child: _Diff(typed: _checked!, word: w.word),
                  ),
              ],
            ),
          ],
          const SizedBox(height: K.s12),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              if (_checked == null) ...[
                FilledButton(onPressed: _submit, child: Text(t('Check'))),
                TextButton(onPressed: _hint ? null : () => setState(() => _hint = true), child: Text(t('First letter'))),
              ] else
                FilledButton(onPressed: _next, child: Text(_at + 1 >= round.length ? t('Finish') : t('Next word'))),
              TextButton(onPressed: () => setState(() => _round = null), child: Text(t('Stop'))),
            ],
          ),
        ],
      );
    } else if (round != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('Score {s}', {'s': '$_right/${round.length}'}),
            style: TextStyle(color: p.ink, fontSize: 22, fontWeight: FontWeight.w800),
          ),
          if (_missed.isNotEmpty) ...[
            const SizedBox(height: K.s6),
            Text(t('To practise: {w}', {'w': _missed.map((w) => w.word).join(', ')}), style: TextStyle(color: p.mute, fontSize: 13.5)),
          ],
          const SizedBox(height: K.s12),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              if (_missed.isNotEmpty) FilledButton(onPressed: () => _start([..._missed]), child: Text(t('Retry missed'))),
              TextButton(onPressed: () => _start(words), child: Text(t('Practise all again'))),
              TextButton(onPressed: () => setState(() => _round = null), child: Text(t('Close'))),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (words.isEmpty)
            Text(t('No words yet.'), style: TextStyle(color: p.mute, fontSize: 13))
          else
            Wrap(
              spacing: K.s6,
              runSpacing: K.s6,
              children: [
                for (final w in words)
                  Tooltip(
                    message: w.meaning,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(20)),
                      child: Text(
                        w.word,
                        style: TextStyle(color: p.ink, fontWeight: FontWeight.w600, fontSize: 13.5),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: K.s12),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(onPressed: words.isEmpty ? null : () => _start(words), icon: const Icon(Icons.play_arrow_rounded, size: 18), label: Text(t('Practise'))),
              if (missed.isNotEmpty) TextButton(onPressed: () => _start(missed), child: Text(t('Retry {n} missed', {'n': missed.length}))),
              if ((b.fields['best'] ?? '').isNotEmpty) Text(t('Last score {s}', {'s': b.fields['best']!}), style: TextStyle(color: p.mute, fontSize: 12.5)),
            ],
          ),
        ],
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: K.s6),
      padding: const EdgeInsets.all(K.s14),
      decoration: BoxDecoration(color: g[0].withAlpha(p.isDark ? 30 : 45), borderRadius: BorderRadius.circular(K.rInput)),
      child: CallbackShortcuts(
        bindings: {if (round != null && _at < round.length && _checked != null) const SingleActivator(LogicalKeyboardKey.enter): _next},
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.spellcheck_rounded, size: 18, color: g[1]),
                const SizedBox(width: K.s6),
                Expanded(
                  child: Text(
                    words.isEmpty ? t('Spelling bee') : t('Spelling bee · {n} words', {'n': words.length}),
                    style: TextStyle(fontWeight: FontWeight.w800, color: g[1], fontSize: 13),
                  ),
                ),
                if (!widget.ctx.readOnly && round == null)
                  IconButton(
                    tooltip: _editing ? t('Done') : t('Edit words'),
                    iconSize: 18,
                    icon: Icon(_editing ? Icons.check_rounded : LcIcons.edit, color: p.mute),
                    onPressed: () => setState(() => _editing = !_editing),
                  ),
                if (!widget.ctx.readOnly)
                  IconButton(
                    tooltip: t('Remove spelling bee'),
                    iconSize: 18,
                    icon: Icon(LcIcons.close, color: p.mute),
                    onPressed: widget.ctx.onDelete,
                  ),
              ],
            ),
            const SizedBox(height: K.s6),
            body,
          ],
        ),
      ),
    );
  }
}

/// The typed word with each letter marked right (green) or wrong (red),
/// then the right spelling.
class _Diff extends StatelessWidget {
  const _Diff({required this.typed, required this.word});
  final String typed, word;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final a = typed.trim().toLowerCase(), w = word.toLowerCase();
    final spans = <TextSpan>[
      for (var i = 0; i < math.max(a.length, 1); i++)
        if (i < a.length)
          TextSpan(
            text: typed.trim()[i],
            style: TextStyle(color: i < w.length && a[i] == w[i] ? p.success[1] : p.error[1], decoration: i < w.length && a[i] == w[i] ? null : TextDecoration.underline),
          ),
    ];
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1),
        children: [
          if (a.isEmpty)
            TextSpan(
              text: t('(empty)'),
              style: TextStyle(color: p.error[1]),
            )
          else
            ...spans,
          TextSpan(
            text: '  →  ',
            style: TextStyle(color: p.mute),
          ),
          TextSpan(
            text: word,
            style: TextStyle(color: p.ink),
          ),
        ],
      ),
    );
  }
}
