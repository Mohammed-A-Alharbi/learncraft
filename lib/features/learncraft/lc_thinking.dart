import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_controller.dart';
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// The Socratic prompts of the question lens.
List<(String, String)> lcLensPrompts(LcText t) => [
  ('claim', t('What exactly is the claim or idea?')),
  ('evidence', t('What is the evidence? How do we know?')),
  ('assumption', t('What is being assumed?')),
  ('counter', t('A counter-example or when does it fail?')),
  ('connect', t('How does it connect to what I already know?')),
];

/// Question lens on a block or highlight: answers become child blocks.
Future<List<LcBlock>?> lcQuestionLens(BuildContext context, String subject, {required bool rtl, String? theme}) => lcSheet<List<LcBlock>>(
  context,
  (_) => _Lens(subject: subject, rtl: rtl),
  maxWidth: 640,
  theme: theme,
);

class _Lens extends StatefulWidget {
  const _Lens({required this.subject, required this.rtl});
  final String subject;
  final bool rtl;
  @override
  State<_Lens> createState() => _LensState();
}

class _LensState extends State<_Lens> {
  final _answers = <String, TextEditingController>{};
  @override
  void dispose() {
    for (final c in _answers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final prompts = lcLensPrompts(t);
    final dir = widget.rtl ? TextDirection.rtl : TextDirection.ltr;
    return LcSheetFrame(
      title: t('Question lens'),
      icon: Icons.psychology_alt_outlined,
      action: PrimaryButton(
        icon: Icons.check_rounded,
        tooltip: t('Add answers to the page'),
        label: t('Add to page'),
        onTap: () {
          final blocks = <LcBlock>[
            for (final (key, q) in prompts)
              if ((_answers[key]?.text.trim() ?? '').isNotEmpty) LcBlock.create(type: LcBlockType.callout, style: 'question', text: '**$q** ${_answers[key]!.text.trim()}'),
          ];
          Navigator.pop(context, blocks);
        },
      ),
      children: [
        Soft(
          color: p.field,
          child: Directionality(textDirection: dir, child: LcRichText(widget.subject)),
        ),
        const SizedBox(height: K.s18),
        for (final (key, q) in prompts) ...[
          Text(
            q,
            style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 14),
          ),
          const SizedBox(height: K.s6),
          TextField(controller: _answers[key] ??= TextEditingController(), textDirection: dir, maxLines: 4, minLines: 1, decoration: lcInput(t('Your answer'))),
          const SizedBox(height: K.s14),
        ],
      ],
    );
  }
}

/// Module wrap-up: a short summary and a confidence rating. Low confidence
/// brings the module back on the review screen.
Future<LcModule?> lcWrapUp(BuildContext context, LcModule module) => lcSheet<LcModule>(context, (_) => _WrapUp(module: module), maxWidth: 600);

class _WrapUp extends StatefulWidget {
  const _WrapUp({required this.module});
  final LcModule module;
  @override
  State<_WrapUp> createState() => _WrapUpState();
}

class _WrapUpState extends State<_WrapUp> {
  late final _summary = TextEditingController(text: widget.module.summary);
  late int _confidence = widget.module.confidence == 0 ? 3 : widget.module.confidence;
  @override
  void dispose() {
    _summary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.read<LcController>();
    final pages = lc.workspace.lcPages.where((x) => x.module == widget.module.id).toList();
    final cards = lc.workspace.lcCards.where((c) => pages.any((x) => x.id == c.page)).length;
    final questions = lc.workspace.lcQuestions.where((q) => q.open && pages.any((x) => x.id == q.page)).length;
    final labels = [t('Lost'), t('Shaky'), t('Okay'), t('Solid'), t('Could teach it')];
    return LcSheetFrame(
      title: t('Wrap up: {m}', {'m': widget.module.name}),
      icon: Icons.task_alt_rounded,
      action: PrimaryButton(
        icon: Icons.check_rounded,
        tooltip: t('Save'),
        label: t('Save'),
        onTap: () async {
          final next = widget.module.copyWith(summary: _summary.text.trim(), confidence: _confidence, wrapped: DateTime.now(), done: true);
          final ok = await lcRun(context, () => lc.saveModule(next));
          if (ok && context.mounted) Navigator.pop(context, next);
        },
      ),
      children: [
        Text(t('{p} pages · {c} cards · {q} open questions', {'p': pages.length, 'c': cards, 'q': questions}), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s14),
        TextField(
          controller: _summary,
          maxLines: 5,
          minLines: 3,
          decoration: lcInput(t('Summary in 3 sentences'), icon: Icons.short_text_rounded, hint: t('What did this module teach you, in your own words?')),
        ),
        const SizedBox(height: K.s18),
        SectionLabel(t('How confident are you?')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (var i = 1; i <= 5; i++)
              SoftPill(label: '$i · ${labels[i - 1]}', tooltip: labels[i - 1], selected: _confidence == i, gradient: i <= 2 ? p.warning : p.gradients[1], onTap: () => setState(() => _confidence = i)),
          ],
        ),
        if (_confidence <= 2) ...[
          const SizedBox(height: K.s12),
          Text(
            t('This module will come back on the review screen until you feel better about it.'),
            style: TextStyle(color: p.warning[1], fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ],
    );
  }
}

/// Recall first (blurting): write what you remember before looking, then
/// compare and turn what you missed into cards.
Future<void> lcRecall(BuildContext context, LcPage page, LcPageDoc doc, {String? theme}) => lcSheet<void>(
  context,
  (_) => _Recall(page: page, doc: doc),
  maxWidth: 980,
  theme: theme,
);

class _Recall extends StatefulWidget {
  const _Recall({required this.page, required this.doc});
  final LcPage page;
  final LcPageDoc doc;
  @override
  State<_Recall> createState() => _RecallState();
}

class _RecallState extends State<_Recall> {
  final _text = TextEditingController();
  bool _compare = false;
  final _missed = <String>{};
  List<Map<String, dynamic>> _history = const [];

  @override
  void initState() {
    super.initState();
    final local = context.read<LcController>().local;
    local?.recalls(widget.page.id).then((h) {
      if (mounted) setState(() => _history = h);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<LcBlock> get _ideas =>
      widget.doc.blocks.where((b) => (b.type == LcBlockType.text || b.type == LcBlockType.callout || b.type == LcBlockType.heading) && lcPlain(b.text).trim().length > 3).toList();

  Future<void> _finish() async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final ideas = _ideas;
    final coverage = ideas.isEmpty ? 0 : ((ideas.length - _missed.length) / ideas.length * 100).round();
    final cards = [for (final b in ideas.where((b) => _missed.contains(b.id))) ...lc.cardsFromBlock(widget.page, b)];
    await lcRun(context, () async {
      if (cards.isNotEmpty) await lc.saveCards(cards);
      await lc.local?.addRecall(widget.page.id, {'at': DateTime.now().toUtc().toIso8601String(), 'coverage': coverage, 'missed': _missed.length, 'text': _text.text});
    });
    if (!mounted) return;
    lcSay(context, t('Recall saved · {n}% remembered · {c} cards made', {'n': coverage, 'c': cards.length}));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final dir = widget.page.rtl ? TextDirection.rtl : TextDirection.ltr;
    final ideas = _ideas;
    final recallBox = TextField(
      controller: _text,
      textDirection: dir,
      maxLines: _compare ? 12 : 16,
      minLines: 8,
      autofocus: true,
      readOnly: _compare,
      decoration: lcInput(t('Everything you remember'), hint: t('Write freely: key ideas, definitions, examples. Don\'t look!')),
    );
    final pageList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('Tick what you missed'),
          style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
        ),
        const SizedBox(height: K.s6),
        for (final b in ideas)
          InkWell(
            onTap: () => setState(() => _missed.contains(b.id) ? _missed.remove(b.id) : _missed.add(b.id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: K.s6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_missed.contains(b.id) ? Icons.cancel_rounded : LcIcons.success, color: _missed.contains(b.id) ? p.error[1] : p.success[1], size: 20),
                  const SizedBox(width: K.s12),
                  Expanded(
                    child: Directionality(textDirection: dir, child: LcRichText(b.text)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    final wide = MediaQuery.sizeOf(context).width > 900;
    return LcSheetFrame(
      title: t('Recall: {p}', {'p': widget.page.title}),
      icon: Icons.psychology_outlined,
      action: _compare
          ? PrimaryButton(icon: Icons.check_rounded, tooltip: t('Finish recall'), label: _missed.isEmpty ? t('Finish') : t('Finish · make {n} cards', {'n': _missed.length}), onTap: _finish)
          : PrimaryButton(icon: Icons.visibility_outlined, tooltip: t('Compare with the page'), label: t('Compare'), onTap: () => setState(() => _compare = true)),
      children: [
        if (_history.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: K.s12),
            child: Text(t('Last recall: {n}% remembered', {'n': _history.last['coverage'] ?? 0}), style: TextStyle(color: p.mute, fontSize: 13)),
          ),
        if (!_compare)
          recallBox
        else if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: recallBox),
              const SizedBox(width: K.s18),
              Expanded(child: pageList),
            ],
          )
        else ...[
          recallBox,
          const SizedBox(height: K.s18),
          pageList,
        ],
      ],
    );
  }
}
