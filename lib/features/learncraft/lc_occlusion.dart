import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_text.dart';

/// Image occlusion: draw boxes over parts of a diagram; each box becomes a
/// card that hides it ("what is under here?").
Future<List<LcCard>?> lcOcclusion(BuildContext context, {required LcPage page, required LcFileRef image}) =>
    lcSheet<List<LcCard>>(context, (_) => _Occlusion(page: page, image: image), maxWidth: 1000);

class _Occlusion extends StatefulWidget {
  const _Occlusion({required this.page, required this.image});
  final LcPage page;
  final LcFileRef image;
  @override
  State<_Occlusion> createState() => _OcclusionState();
}

class _OcclusionState extends State<_Occlusion> {
  late final Future<Uint8List?> _bytes = context.read<LcController>().imageBytes(widget.image);
  final _masks = <LcRect>[];
  Offset? _start;
  Rect? _draft;
  bool _busy = false;
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save(Uint8List bytes) async {
    final t = LcText.read(context);
    if (_masks.isEmpty) {
      lcSay(context, t('Draw at least one box.'), error: true);
      return;
    }
    final lc = context.read<LcController>();
    setState(() => _busy = true);
    final cards = [
      for (var i = 0; i < _masks.length; i++)
        LcCard(
          id: lcNewId(),
          front: _title.text.trim().isEmpty ? widget.page.title : _title.text.trim(),
          type: LcCardType.occlusion,
          track: widget.page.track,
          page: widget.page.id,
          lang: widget.page.lang,
          image: widget.image,
          masks: List.of(_masks),
          mask: i,
          created: lc.now,
        ),
    ];
    if (!mounted) return;
    final ok = await lcRun(context, () => lc.saveCards(cards));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, cards);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    return FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (context, snap) {
        final bytes = snap.data;
        return LcSheetFrame(
          title: t('Image occlusion cards'),
          icon: Icons.flip_to_front_rounded,
          action: bytes == null ? null : PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Make {n} cards', {'n': _masks.length}), busy: _busy, onTap: () => _save(bytes)),
          children: [
            Text(t('Drag over each label or part to hide. Each box becomes one card.'), style: TextStyle(color: p.mute, fontSize: 13)),
            const SizedBox(height: K.s12),
            TextField(
              controller: _title,
              decoration: lcInput(t('Question (optional)'), hint: t('e.g. Name the highlighted part')),
            ),
            const SizedBox(height: K.s12),
            if (bytes == null)
              const SizedBox(height: 200, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            else
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 560),
                  child: Stack(
                    children: [
                      Image.memory(bytes),
                      Positioned.fill(
                        child: LayoutBuilder(
                          builder: (context, box) {
                            Rect toRect(LcRect r) => Rect.fromLTWH(r.x * box.maxWidth, r.y * box.maxHeight, r.w * box.maxWidth, r.h * box.maxHeight);
                            return GestureDetector(
                              onPanStart: (d) => setState(() {
                                _start = d.localPosition;
                                _draft = Rect.fromPoints(d.localPosition, d.localPosition);
                              }),
                              onPanUpdate: (d) => setState(() => _draft = Rect.fromPoints(_start!, d.localPosition)),
                              onPanEnd: (_) => setState(() {
                                final r = _draft;
                                if (r != null && r.width > 8 && r.height > 8) {
                                  _masks.add(
                                    LcRect((r.left / box.maxWidth).clamp(0, 1), (r.top / box.maxHeight).clamp(0, 1), (r.width / box.maxWidth).clamp(0, 1), (r.height / box.maxHeight).clamp(0, 1)),
                                  );
                                }
                                _draft = null;
                              }),
                              child: Stack(
                                children: [
                                  const Positioned.fill(child: ColoredBox(color: Colors.transparent)),
                                  for (var i = 0; i < _masks.length; i++)
                                    Positioned.fromRect(
                                      rect: toRect(_masks[i]),
                                      child: GestureDetector(
                                        onTap: () => setState(() => _masks.removeAt(i)),
                                        child: Tooltip(
                                          message: t('Remove box'),
                                          child: Container(
                                            decoration: BoxDecoration(color: p.gradients[1][1].withAlpha(200), borderRadius: BorderRadius.circular(4)),
                                            child: Center(
                                              child: Text(
                                                '${i + 1}',
                                                style: TextStyle(color: Palette.on(p.gradients[1][1]), fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (_draft != null)
                                    Positioned.fromRect(
                                      rect: _draft!,
                                      child: Container(
                                        decoration: BoxDecoration(border: Border.all(color: p.gradients[1][1], width: 2)),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_masks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: K.s12),
                child: Text(t('Tap a box to remove it.'), style: TextStyle(color: p.mute, fontSize: 12.5)),
              ),
          ],
        );
      },
    );
  }
}
