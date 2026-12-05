import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_markup.dart';
import 'lc_features.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_space_icon.dart';
import 'lc_store.dart';
import 'lc_text.dart';

/// A review session: due cards, then new ones. Space shows the answer,
/// 1-4 rate it (Again, Hard, Good, Easy).
class LcReviewView extends StatefulWidget {
  const LcReviewView({super.key, this.track, this.onOpenPage, this.onOpenModule});
  final String? track;
  final ValueChanged<String>? onOpenPage;
  final ValueChanged<LcModule>? onOpenModule;
  @override
  State<LcReviewView> createState() => _LcReviewViewState();
}

class _LcReviewViewState extends State<LcReviewView> {
  List<String>? _queue;
  int _done = 0, _again = 0;
  bool _shown = false, _busy = false;
  final _focus = FocusNode(debugLabel: 'review');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _load(LcController lc) {
    _queue ??= [for (final c in lc.queue(track: widget.track)) c.id];
  }

  Future<void> _rate(LcController lc, LcCard card, int g) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await lcRun(context, () async {
      final next = await lc.rate(card, g);
      _queue!.removeAt(0);
      // Cards still in learning come back in this session.
      if (next.state.due != null && next.state.due!.difference(lc.now).inMinutes < 30 && !next.suspended) {
        _queue!.insert(_queue!.length.clamp(0, 3), next.id);
      }
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        _done++;
        if (g == 1) _again++;
        _shown = false;
      }
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final lc = context.watch<LcController>();
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    _load(lc);
    final queue = _queue!;
    final card = queue.isEmpty ? null : w.lcCard(queue.first);
    if (card == null && queue.isNotEmpty) {
      // Deleted meanwhile.
      queue.removeAt(0);
      return const SizedBox.shrink();
    }
    final revisit = w.lcModules.where((m) => m.needsRevisit && (widget.track == null || m.track == widget.track)).toList();
    if (card == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: K.s32),
          Center(
            child: GradientChip(icon: Icons.celebration_outlined, gradient: p.success, size: 72),
          ),
          const SizedBox(height: K.s18),
          Text(
            _done == 0 ? t('Nothing to review right now.') : t('Session done · {n} cards reviewed', {'n': _done}),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink),
          ),
          if (_done > 0)
            Text(
              t('{n}% remembered on the first try', {'n': ((_done - _again) / _done * 100).round()}),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.mute),
            ),
          const SizedBox(height: K.s6),
          Text(
            t('Next reviews: {n} tomorrow', {'n': lc.forecast(days: 2)[1]}),
            textAlign: TextAlign.center,
            style: TextStyle(color: p.mute, fontSize: 13),
          ),
          if (revisit.isNotEmpty) ...[
            const SizedBox(height: K.s32),
            SectionLabel(t('Revisit these modules')),
            for (final m in revisit)
              Soft(
                margin: const EdgeInsets.only(bottom: K.s12),
                onTap: widget.onOpenModule == null ? null : () => widget.onOpenModule!(m),
                label: m.name,
                child: Row(
                  children: [
                    Icon(Icons.replay_rounded, color: p.warning[1]),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.name,
                            style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                          ),
                          Text('${w.lcTrack(m.track)?.name ?? ''} · ${t('Confidence {n}/5', {'n': m.confidence})}', style: TextStyle(fontSize: 13, color: p.mute)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
    }
    final previews = lc.previews(card);
    final dir = card.rtl ? TextDirection.rtl : TextDirection.ltr;
    final style = TextStyle(fontSize: 21, height: 1.5, color: p.ink, fontWeight: FontWeight.w600);
    final source = w.lcPage(card.page);
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.space || e.logicalKey == LogicalKeyboardKey.enter) {
          if (!_shown) {
            setState(() => _shown = true);
          } else {
            _rate(lc, card, 3);
          }
          return KeyEventResult.handled;
        }
        final n = int.tryParse(e.character ?? '');
        if (_shown && n != null && n >= 1 && n <= 4) {
          _rate(lc, card, n);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t('{n} left · {d} done', {'n': queue.length, 'd': _done}),
                  style: TextStyle(color: p.mute, fontWeight: FontWeight.w700),
                ),
              ),
              if (card.isNew)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: K.s6),
                  child: Text(
                    t('New'),
                    style: TextStyle(color: p.gradients[1][1], fontWeight: FontWeight.w800),
                  ),
                ),
              IconButton(
                tooltip: t('Edit card'),
                icon: Icon(LcIcons.edit, color: p.mute),
                onPressed: () => lcEditCard(context, card: card),
              ),
              IconButton(
                tooltip: t('Suspend card'),
                icon: Icon(Icons.pause_circle_outline_rounded, color: p.mute),
                onPressed: () async {
                  await lcRun(context, () => lc.saveCards([card.copyWith(suspended: true)]));
                  setState(() => queue.removeAt(0));
                },
              ),
            ],
          ),
          const SizedBox(height: K.s12),
          LinearProgressIndicator(
            value: _done + queue.length == 0 ? 0 : _done / (_done + queue.length),
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
            color: p.gradients[1][1],
            backgroundColor: p.field,
          ),
          const SizedBox(height: K.s22),
          Soft(
            padding: const EdgeInsets.fromLTRB(K.s26, K.s32, K.s26, K.s32),
            child: Directionality(
              textDirection: dir,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (card.type == LcCardType.occlusion)
                    LcOcclusionImage(card: card, reveal: _shown)
                  else
                    LcRichText(card.front, style: style, clozeMode: card.type == LcCardType.cloze ? (_shown ? LcClozeMode.back : LcClozeMode.front) : LcClozeMode.none, clozeGroup: card.cloze),
                  if (_shown && card.type != LcCardType.cloze && card.type != LcCardType.occlusion) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: K.s18),
                      child: Container(height: 1, color: p.line),
                    ),
                    LcRichText(card.back, style: style.copyWith(fontWeight: FontWeight.w500)),
                  ],
                  if (_shown && card.back.isNotEmpty && card.type != LcCardType.basic) ...[const SizedBox(height: K.s14), LcRichText(card.back, style: TextStyle(color: p.mute, fontSize: 15))],
                ],
              ),
            ),
          ),
          if (source != null) ...[
            const SizedBox(height: K.s12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: widget.onOpenPage == null ? null : () => widget.onOpenPage!(source.id),
                icon: const Icon(LcIcons.notes, size: 18),
                label: Text(t('From: {p}', {'p': source.title})),
              ),
            ),
          ],
          const SizedBox(height: K.s22),
          if (!_shown)
            Center(
              child: PrimaryButton(icon: Icons.visibility_outlined, tooltip: t('Show answer (Space)'), label: t('Show answer'), onTap: () => setState(() => _shown = true)),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                final buttons = [
                  for (final (g, name, colors) in [(1, t('Again'), p.error), (2, t('Hard'), p.warning), (3, t('Good'), p.success), (4, t('Easy'), p.gradients[1])])
                    _RateButton(label: name, wait: previews[g] ?? '', shortcut: '$g', gradient: colors, onTap: _busy ? null : () => _rate(lc, card, g)),
                ];
                if (box.maxWidth < 480) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: buttons[0]),
                          const SizedBox(width: K.s12),
                          Expanded(child: buttons[1]),
                        ],
                      ),
                      const SizedBox(height: K.s12),
                      Row(
                        children: [
                          Expanded(child: buttons[2]),
                          const SizedBox(width: K.s12),
                          Expanded(child: buttons[3]),
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[if (i > 0) const SizedBox(width: K.s12), Expanded(child: buttons[i])],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _RateButton extends StatelessWidget {
  const _RateButton({required this.label, required this.wait, required this.shortcut, required this.gradient, this.onTap});
  final String label, wait, shortcut;
  final List<Color> gradient;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: '$label ($shortcut)',
    child: Pressable(
      label: label,
      radius: K.rButton,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: K.s12),
        decoration: BoxDecoration(gradient: K.grad(gradient), borderRadius: BorderRadius.circular(K.rButton), boxShadow: K.glow(gradient)),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(color: Palette.on(gradient[1]), fontWeight: FontWeight.w800, fontSize: 16),
            ),
            Text(wait, style: TextStyle(color: Palette.on(gradient[1]), fontSize: 12.5)),
          ],
        ),
      ),
    ),
  );
}

/// Image with occlusion masks. The asked mask is shown in the accent colour
/// until [reveal]; other masks stay covered (hide one, guess one).
class LcOcclusionImage extends StatefulWidget {
  const LcOcclusionImage({super.key, required this.card, required this.reveal});
  final LcCard card;
  final bool reveal;
  @override
  State<LcOcclusionImage> createState() => _LcOcclusionImageState();
}

class _LcOcclusionImageState extends State<LcOcclusionImage> {
  Future<Uint8List?>? _bytes;
  String? _for;
  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final p = context.palette;
    if (_for != card.id && card.image != null) {
      _for = card.id;
      _bytes = context.read<LcController>().imageBytes(card.image!);
    }
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) {
          return SizedBox(
            height: 200,
            child: Center(child: snap.connectionState == ConnectionState.done ? Icon(Icons.image_not_supported_outlined, color: p.mute) : const CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 460),
            child: Stack(
              children: [
                Image.memory(bytes),
                Positioned.fill(
                  child: LayoutBuilder(
                    builder: (context, box) => Stack(
                      children: [
                        for (var i = 0; i < card.masks.length; i++)
                          if (!(widget.reveal && i == card.mask))
                            Positioned(
                              left: card.masks[i].x * box.maxWidth,
                              top: card.masks[i].y * box.maxHeight,
                              width: card.masks[i].w * box.maxWidth,
                              height: card.masks[i].h * box.maxHeight,
                              child: Container(
                                decoration: BoxDecoration(color: i == card.mask ? p.gradients[1][1] : p.mute, borderRadius: BorderRadius.circular(4)),
                                child: i == card.mask
                                    ? Center(
                                        child: Text(
                                          '?',
                                          style: TextStyle(color: Palette.on(p.gradients[1][1]), fontWeight: FontWeight.w800),
                                        ),
                                      )
                                    : null,
                              ),
                            )
                          else
                            Positioned(
                              left: card.masks[i].x * box.maxWidth,
                              top: card.masks[i].y * box.maxHeight,
                              width: card.masks[i].w * box.maxWidth,
                              height: card.masks[i].h * box.maxHeight,
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border.all(color: p.success[1], width: 3),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Learning stats: streak, retention, forecast and study time.
class LcStatsView extends StatelessWidget {
  const LcStatsView({super.key, this.onOpenPage, this.onOpenTrack});
  final ValueChanged<String>? onOpenPage, onOpenTrack;
  @override
  Widget build(BuildContext context) {
    final lc = context.watch<LcController>();
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final cards = w.lcCards;
    final retention = lc.retention();
    final forecast = lc.forecast();
    final days = [for (var i = 13; i >= 0; i--) lc.now.subtract(Duration(days: i))];
    final minutes = {for (final d in w.lcStudyDays) d.day: d.total};
    final reviewsByDay = <String, int>{};
    for (final c in cards) {
      for (final l in c.log) {
        reviewsByDay.update(lcDayKey(l.at), (v) => v + 1, ifAbsent: () => 1);
      }
    }
    final mature = cards.where((c) => c.state.stability >= 21).length;
    Widget tile(String value, String label, IconData icon, List<Color> g) => SizedBox(
      width: 200,
      child: Soft(
        child: Row(
          children: [
            GradientChip(icon: icon, gradient: g, size: 40),
            const SizedBox(width: K.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink),
                  ),
                  Text(label, style: TextStyle(fontSize: 13, color: p.mute)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!LcFeatures.cards) return _Understanding(tile: tile, onOpenPage: onOpenPage, onOpenTrack: onOpenTrack);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: K.s14,
          runSpacing: K.s14,
          children: [
            tile('${lc.streak()}', t('day streak'), LcIcons.streak, p.warning),
            tile(retention == null ? '—' : '${(retention * 100).round()}%', t('retention (30 days)'), Icons.psychology_outlined, p.success),
            tile('${lc.dueCount()}', t('to review today'), LcIcons.flashcards, p.gradients[1]),
            tile('${cards.length}', t('cards · {m} mature', {'m': mature}), LcIcons.module, p.gradients[3]),
          ],
        ),
        const SizedBox(height: K.s32),
        SectionLabel(t('Reviews due, next 14 days')),
        LcBars(
          values: forecast,
          labels: [for (var i = 0; i < 14; i++) i == 0 ? t('Today') : '${lc.now.add(Duration(days: i)).day}'],
          gradient: p.gradients[1],
        ),
        const SizedBox(height: K.s32),
        SectionLabel(t('Study minutes, last 14 days')),
        LcBars(values: [for (final d in days) minutes[lcDayKey(d)] ?? 0], labels: [for (final d in days) '${d.day}'], gradient: p.success),
        const SizedBox(height: K.s32),
        SectionLabel(t('Cards reviewed, last 14 days')),
        LcBars(values: [for (final d in days) reviewsByDay[lcDayKey(d)] ?? 0], labels: [for (final d in days) '${d.day}'], gradient: p.gradients[3]),
        const SizedBox(height: K.s32),
        SectionLabel(t('By space')),
        for (final tr in w.lcTracks)
          Padding(
            padding: const EdgeInsets.only(bottom: K.s12),
            child: Soft(
              child: Row(
                children: [
                  LcSpaceBadge(track: tr, size: 36),
                  const SizedBox(width: K.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.name,
                          style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                        ),
                        Text(
                          t('{c} cards · {d} due · {m} min this week', {'c': w.lcCardsOf(track: tr.id).length, 'd': lc.dueCount(track: tr.id), 'm': lc.minutesOn(tr.id)}),
                          style: TextStyle(fontSize: 13, color: p.mute),
                        ),
                      ],
                    ),
                  ),
                  if (lc.retention(track: tr.id) case final r?)
                    Text(
                      '${(r * 100).round()}%',
                      style: TextStyle(fontWeight: FontWeight.w800, color: p.ink),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Progress while cards are paused: how well you know each space, page by
/// page (Weak · So-so · Confident), and where the weak spots are.
class _Understanding extends StatelessWidget {
  const _Understanding({required this.tile, this.onOpenPage, this.onOpenTrack});
  final ValueChanged<String>? onOpenPage, onOpenTrack;
  final Widget Function(String value, String label, IconData icon, List<Color> g) tile;
  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final pages = w.lcPages;
    int count(int level, [String? track]) => pages.where((x) => x.confidence == level && (track == null || x.track == track)).length;
    final open = w.lcQuestions.where((q) => q.open).length;
    Widget bar(String? track, int total) {
      if (total == 0) return const SizedBox(height: 10);
      return ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: SizedBox(
          height: 10,
          child: Row(
            children: [
              for (final level in [3, 2, 1, 0])
                if (count(level, track) > 0)
                  Expanded(
                    flex: count(level, track),
                    child: Tooltip(
                      message: '${level == 0 ? t('Not marked') : lcConfidenceName(t, level)}: ${count(level, track)}',
                      child: Container(color: level == 0 ? p.line : lcConfidenceColor(p, level)),
                    ),
                  ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: K.s14,
          runSpacing: K.s14,
          children: [
            tile('${pages.length}', t('pages'), LcIcons.notes, p.gradients[1]),
            tile('${count(3)}', t('confident'), Icons.verified_outlined, p.success),
            tile('${count(2)}', t('so-so'), Icons.adjust_rounded, p.warning),
            tile('${count(1)}', t('weak'), LcIcons.error, p.error),
            tile('$open', t('open questions'), LcIcons.quiz, p.gradients[3]),
          ],
        ),
        const SizedBox(height: K.s32),
        SectionLabel(t('How well you know each space')),
        Text(t('Mark pages Weak, So-so or Confident from the page header.'), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s12),
        for (final tr in w.lcTracks.where((x) => x.status != LcTrackStatus.archived))
          Padding(
            padding: const EdgeInsets.only(bottom: K.s12),
            child: Soft(
              onTap: onOpenTrack == null ? null : () => onOpenTrack!(tr.id),
              label: tr.name,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      LcSpaceBadge(track: tr, size: 36),
                      const SizedBox(width: K.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr.name,
                              style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                            ),
                            Text(t('{c} confident · {s} so-so · {w} weak', {'c': count(3, tr.id), 's': count(2, tr.id), 'w': count(1, tr.id)}), style: TextStyle(fontSize: 12.5, color: p.mute)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: K.s12),
                  bar(tr.id, pages.where((x) => x.track == tr.id).length),
                ],
              ),
            ),
          ),
        if (count(1) > 0) ...[
          const SizedBox(height: K.s22),
          SectionLabel(t('Weak pages')),
          for (final x in pages.where((x) => x.confidence == 1))
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: Soft(
                radius: K.rInput,
                padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
                label: x.title,
                onTap: onOpenPage == null ? null : () => onOpenPage!(x.id),
                child: Row(
                  children: [
                    Icon(lcConfidenceIcon(1), size: 18, color: lcConfidenceColor(p, 1)),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: Text(
                        x.title,
                        style: TextStyle(fontWeight: FontWeight.w700, color: p.ink),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        w.lcTrack(x.track)?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.mute),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// Simple bar chart with the value above each bar.
class LcBars extends StatelessWidget {
  const LcBars({super.key, required this.values, required this.labels, required this.gradient});
  final List<int> values;
  final List<String> labels;
  final List<Color> gradient;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final max = values.fold(0, (a, b) => a > b ? a : b);
    return Soft(
      child: SizedBox(
        height: 150,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (values[i] > 0)
                        Text(
                          '${values[i]}',
                          style: TextStyle(fontSize: 11, color: p.mute, fontWeight: FontWeight.w700),
                        ),
                      const SizedBox(height: 2),
                      Container(
                        height: max == 0 ? 2 : 2 + 92 * values[i] / max,
                        decoration: BoxDecoration(
                          gradient: values[i] == 0 ? null : LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [gradient[1], gradient[0]]),
                          color: values[i] == 0 ? p.line : null,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(fontSize: 10, color: p.mute),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
